import { execFile } from "node:child_process";
import { createHash } from "node:crypto";
import fs from "node:fs";
import { createRequire } from "node:module";
import os from "node:os";
import path from "node:path";
import { promisify } from "node:util";
import { CIRCOM, LARGEST, NOIR } from "./references.mjs";

const run = promisify(execFile);
const require = createRequire(import.meta.url);
export const HERE = import.meta.dirname;
export const FRAMEWORKS = path.dirname(HERE);
export const ROOT = path.resolve(FRAMEWORKS, "../..");
export const CIRCOMLIB = path.join(FRAMEWORKS, "groth16/circuits/circomlib/circuits");
// Test programs that come with circomlib and the keccak library, not circuits of ours.
const UPSTREAM_PROGRAMS = /\/circomlib\/(test\/|circuits\/keccak256-circom\/test\/|circuits\/sha256\/main\.circom$)/;
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), "circuit-tests-"));
process.on("exit", () => fs.rmSync(TMP, { recursive: true, force: true }));
export const tmpDir = () => fs.mkdtempSync(path.join(TMP, "d-"));
export const rel = (file) => path.relative(ROOT, file);
export const read = (file) => fs.readFileSync(file, "utf8");
export const uncomment = (source) => source.replace(/\/\*[\s\S]*?\*\/|\/\/.*/g, (c) => c.replace(/[^\n]/g, ""));

export function walk(dir) {
  return fs.readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    if (["node_modules", "target"].includes(e.name) || path.join(dir, e.name) === HERE) return [];
    return e.isDirectory() ? walk(path.join(dir, e.name)) : [path.join(dir, e.name)];
  });
}

// Every file a Circom circuit is built from, including ones that no longer exist.
function includes(file, seen = new Set()) {
  if (seen.has(file)) return seen;
  seen.add(file);
  if (!fs.existsSync(file)) return seen;
  for (const [, name] of uncomment(read(file)).matchAll(/\binclude\s+"([^"]+)"/g)) {
    const beside = path.resolve(path.dirname(file), name);
    const library = path.resolve(CIRCOMLIB, name);
    includes(beside, seen);
    if (!fs.existsSync(beside)) includes(library, seen);
  }
  return seen;
}

// A Noir package and the local packages it depends on.
function packages(dir, seen = new Set()) {
  if (seen.has(dir)) return seen;
  seen.add(dir);
  const toml = path.join(dir, "Nargo.toml");
  if (!fs.existsSync(toml)) return seen;
  for (const [, local] of read(toml).matchAll(/\bpath\s*=\s*"([^"]+)"/g)) packages(path.resolve(dir, local), seen);
  return seen;
}

export function discover() {
  const circuits = [];
  for (const file of walk(FRAMEWORKS)) {
    if (file.endsWith(".circom") && !UPSTREAM_PROGRAMS.test(file)) {
      const source = uncomment(read(file));
      if (!/\bcomponent\s+main\b/.test(source)) continue;
      const [, template, size] = source.match(/\bcomponent\s+main\b[^=]*=\s*(\w+)\s*\(\s*(\d+)\s*\)/) ?? [];
      const family = path.basename(path.dirname(file));
      const reference = Object.hasOwn(CIRCOM, family) ? (CIRCOM[family][template] ?? CIRCOM[family]) : undefined;
      circuits.push({
        kind: "circom",
        name: rel(file),
        file,
        family,
        size: Number(size),
        input: reference?.input,
        hash: reference?.hash,
        files: [...includes(file)],
      });
    } else if (path.basename(file) === "Nargo.toml" && /^\s*type\s*=\s*"bin"/m.test(read(file))) {
      const dir = path.dirname(file);
      const main = path.join(dir, "src/main.nr");
      const [, parameter, type, size] =
        uncomment(read(main)).match(/\bfn\s+main\s*\(\s*(\w+)\s*:\s*\[\s*(u8|Field)\s*;\s*(\d+)/) ?? [];
      const family = path.basename(dir).replace(/_(bytes|field)_\d+$/, "");
      circuits.push({
        kind: "noir",
        name: rel(dir),
        dir,
        family,
        parameter,
        size: Number(size),
        input: type && (type === "u8" ? "byte" : "field"),
        hash: Object.hasOwn(NOIR, family) ? NOIR[family] : undefined,
        packages: [...packages(dir)],
      });
    }
  }
  return circuits.sort((a, b) => a.name.localeCompare(b.name));
}

export function messages(circuit) {
  const top = LARGEST[circuit.input];
  const random = (t, i) =>
    BigInt("0x" + createHash("sha256").update(`${circuit.family}:${circuit.size}:${t}:${i}`).digest("hex")) %
    (top + 1n);
  const build = (f) => Array.from({ length: circuit.size }, (_, i) => f(i));
  return [build(() => 0n), build(() => top), build((i) => random(0, i)), build((i) => random(1, i))];
}

export async function tool(command, args, cwd) {
  try {
    return (await run(command, args, { cwd, maxBuffer: 1 << 27 })).stdout;
  } catch (e) {
    if (e.code === "ENOENT") throw new Error(`${command} is not installed`);
    throw new Error(`${command} ${args[0]} failed:\n${(e.stderr || e.stdout).trim().slice(-2000)}`, { cause: e });
  }
}

export async function compileCircom(circuit, at, flags) {
  const out = tmpDir();
  await tool("circom", [at(circuit.file), ...flags, "--wasm", "-o", out, "-l", at(CIRCOMLIB)]);
  const name = path.basename(circuit.file, ".circom");
  const calculator = require(path.join(out, `${name}_js/witness_calculator.js`));
  const wasm = fs.readFileSync(path.join(out, `${name}_js/${name}.wasm`));
  const input = (message) => ({ in: message.map(String) });
  return {
    r1cs: path.join(out, `${name}.r1cs`),
    wasm,
    witness: async (message) => (await calculator(wasm)).calculateWitness(input(message), true),
    wtns: async (message) => Buffer.from(await (await calculator(wasm)).calculateWTNSBin(input(message), true)),
  };
}

// The sections of an iden3 file: .r1cs or .zkey.
export function sections(file) {
  const data = fs.readFileSync(file);
  const found = {};
  for (let at = 12, i = 0; i < data.readUInt32LE(8); i++) {
    const size = Number(data.readBigUInt64LE(at + 4));
    found[data.readUInt32LE(at)] = data.subarray(at + 12, at + 12 + size);
    at += 12 + size;
  }
  return found;
}

export const littleEndian = (bytes) => BigInt(`0x${Buffer.from(bytes).reverse().toString("hex")}`);

// The constraints come one by one, each as A, B and C: lists of a wire and the bytes of its coefficient.
export function readR1cs(file) {
  const { 1: header, 2: data } = sections(file);
  const [wires, outputs, inputs, count] = [36, 40, 44, 60].map((at) => header.readUInt32LE(at));
  function* constraints() {
    let at = 0;
    const next = (length) => data.subarray(at, (at += length));
    const term = () => [next(4).readUInt32LE(), next(32)];
    for (let i = 0; i < count; i++) {
      yield [0, 1, 2].map(() => Array.from({ length: next(4).readUInt32LE() }, term));
    }
  }
  return { wires, outputs, inputs, count, constraints: constraints() };
}

export async function inParallel(items, work) {
  const queue = [...items];
  const worker = async () => {
    for (let item; (item = queue.shift());) await work(item);
  };
  await Promise.all(Array.from({ length: os.availableParallelism() }, worker));
}
