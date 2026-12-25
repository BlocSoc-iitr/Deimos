#!/usr/bin/env node
// Runs every Circom and Noir circuit under frameworks/ on several messages and compares each
// answer with references.mjs.  node run.mjs [--base <git ref>]
import { execFile, execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import fs from "node:fs";
import { createRequire } from "node:module";
import os from "node:os";
import path from "node:path";
import { parseArgs, promisify } from "node:util";
import { CIRCOM, NOIR, P } from "./references.mjs";

const run = promisify(execFile);
const require = createRequire(import.meta.url);
const HERE = import.meta.dirname;
const FRAMEWORKS = path.dirname(HERE);
const ROOT = path.resolve(FRAMEWORKS, "../..");
const CIRCOMLIB = path.join(FRAMEWORKS, "groth16/circuits/circomlib/circuits");
// Test programs that come with circomlib and the keccak library, not circuits of ours.
const UPSTREAM_PROGRAMS = /\/circomlib\/(test\/|circuits\/keccak256-circom\/test\/|circuits\/sha256\/main\.circom$)/;
// Third-party code, whose hints we don't test. Rescue Prime is ours although it is inside circomlib.
const THIRD_PARTY = /\/circomlib\/(?!circuits\/rescue-prime\/)/;
const TMP = fs.mkdtempSync(path.join(os.tmpdir(), "circuit-tests-"));
process.on("exit", () => fs.rmSync(TMP, { recursive: true, force: true }));
const tmpDir = () => fs.mkdtempSync(path.join(TMP, "d-"));
const rel = (file) => path.relative(ROOT, file);
const read = (file) => fs.readFileSync(file, "utf8");
const uncomment = (source) => source.replace(/\/\*[\s\S]*?\*\/|\/\/.*/g, (c) => c.replace(/[^\n]/g, ""));

function walk(dir) {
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

function discover() {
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

function affected(circuits, base) {
  const git = (...args) =>
    execFileSync("git", ["-C", ROOT, ...args])
      .toString()
      .trim();
  const changed = [
    ...git("diff", "--name-only", "--no-renames", git("merge-base", base, "HEAD")).split("\n"),
    ...git("ls-files", "--others", "--exclude-standard").split("\n"),
  ].filter(Boolean);
  const tests = [rel(HERE) + "/", ".github/workflows/validate-circuits.yml"];
  if (changed.some((f) => tests.some((t) => f.startsWith(t)))) return circuits;
  const files = changed.map((f) => path.join(ROOT, f));
  return circuits.filter((c) =>
    c.kind === "circom"
      ? files.some((f) => c.files.includes(f))
      : files.some((f) => c.packages.some((dir) => f.startsWith(dir + path.sep))),
  );
}

function messages(circuit) {
  const top = { bit: 1n, byte: 255n, field: P - 1n }[circuit.input];
  const random = (t, i) =>
    BigInt("0x" + createHash("sha256").update(`${circuit.family}:${circuit.size}:${t}:${i}`).digest("hex")) %
    (top + 1n);
  const build = (f) => Array.from({ length: circuit.size }, (_, i) => f(i));
  return [build(() => 0n), build(() => top), build((i) => random(0, i)), build((i) => random(1, i))];
}

const show = (values) =>
  values.length > 2 && values.every((x) => x < 256n)
    ? Buffer.from(values.map(Number)).toString("hex")
    : `[${values.join(", ")}]`;
const same = (a, b) => a.length === b.length && a.every((x, i) => x === b[i]);

// Copies files to a scratch directory, keeping their places relative to each other.
function scratch(files, change = {}) {
  const dir = tmpDir();
  for (const file of files.filter((f) => fs.existsSync(f))) {
    const to = path.join(dir, rel(file));
    fs.mkdirSync(path.dirname(to), { recursive: true });
    fs.writeFileSync(to, change[file] ?? fs.readFileSync(file));
  }
  return (file) => path.join(dir, rel(file));
}

async function tool(command, args, cwd) {
  try {
    return (await run(command, args, { cwd, maxBuffer: 1 << 27 })).stdout;
  } catch (e) {
    if (e.code === "ENOENT") throw new Error(`${command} is not installed`);
    throw new Error(`${command} ${args[0]} failed:\n${(e.stderr || e.stdout).trim().slice(-2000)}`, { cause: e });
  }
}

async function compileCircom(circuit, at, flags) {
  const out = tmpDir();
  await tool("circom", [at(circuit.file), ...flags, "--wasm", "-o", out, "-l", at(CIRCOMLIB)]);
  const name = path.basename(circuit.file, ".circom");
  const calculator = require(path.join(out, `${name}_js/witness_calculator.js`));
  const wasm = fs.readFileSync(path.join(out, `${name}_js/${name}.wasm`));
  return {
    r1cs: path.join(out, `${name}.r1cs`),
    witness: async (message) => (await calculator(wasm)).calculateWitness({ in: message.map(String) }, true),
  };
}

// The number of outputs, and for each output wire the constraints that mention it.
function outputConstraints(file) {
  const data = fs.readFileSync(file);
  const sections = {};
  for (let at = 12, i = 0; i < data.readUInt32LE(8); i++) {
    const size = Number(data.readBigUInt64LE(at + 4));
    sections[data.readUInt32LE(at)] = at + 12;
    at += 12 + size;
  }
  let at = sections[1];
  const width = data.readUInt32LE(at);
  const outputs = data.readUInt32LE(at + 4 + width + 4);
  const count = data.readUInt32LE(at + 4 + width + 4 + 4 * 3 + 8);
  const value = (from) => {
    let x = 0n;
    for (let i = width - 8; i >= 0; i -= 8) x = (x << 64n) | data.readBigUInt64LE(from + i);
    return x;
  };
  const uses = Array.from({ length: outputs + 1 }, () => []);
  at = sections[2];
  for (let c = 0; c < count; c++) {
    const start = at;
    const touched = new Set();
    for (let side = 0; side < 3; side++) {
      const terms = data.readUInt32LE(at);
      at += 4;
      for (let t = 0; t < terms; t++, at += 4 + width) {
        const wire = data.readUInt32LE(at);
        if (wire >= 1 && wire <= outputs) touched.add(wire);
      }
    }
    if (!touched.size) continue;
    let from = start;
    const sides = [0, 1, 2].map(() => {
      const terms = data.readUInt32LE(from);
      from += 4;
      return Array.from({ length: terms }, () => {
        const term = [data.readUInt32LE(from), value(from + 4)];
        from += 4 + width;
        return term;
      });
    });
    for (const wire of touched) uses[wire].push(sides);
  }
  return { outputs, uses };
}

const holds = (witness, [a, b, c]) => {
  const sum = (terms) => terms.reduce((s, [wire, coefficient]) => (s + coefficient * witness[wire]) % P, 0n);
  return (sum(a) * sum(b) - sum(c)) % P === 0n;
};

// circomlib's Num2Bits, but with the witness holding the bits of in+p wherever n bits can.
// Those bits still add up to `in`, so only a range check elsewhere can reject them.
function aliasedNum2Bits(source) {
  const changed = source.replace(
    /(template Num2Bits\(n\) \{[\s\S]*?)(for \(var i = 0; i<n; i\+\+\) \{\s*out\[i\] <-- )\(in >> i\) & 1;/,
    `$1var q = -1;
    var carry = 1;
    var other[n];
    if (n >= 254) {
        for (var k = 0; k < n; k++) {
            var total = ((in >> k) & 1) + ((q >> k) & 1) + carry;
            other[k] = total & 1;
            carry = total >> 1;
        }
    }
    $2(n >= 254 && carry == 0) ? other[i] : (in >> i) & 1;`,
  );
  if (changed === source) throw new Error("cannot find Num2Bits in bitify.circom to test it");
  return changed;
}

// A prover chooses what a hint returns. Each entry makes one hint of ours answer wrongly, or has no
// source when we don't know how to.
function hint(file, source, from, to, replacement) {
  const text = source.slice(from, to).trim().replace(/\s+/g, " ");
  const line = source.slice(0, from).split("\n").length;
  return {
    file,
    line: text,
    where: `${rel(file)}:${line}: ${source
      .slice(source.lastIndexOf("\n", from) + 1, to)
      .trim()
      .replace(/\s+/g, " ")}`,
    source: replacement && source.slice(0, from) + replacement + source.slice(to),
  };
}

function circomLies(file) {
  const source = uncomment(read(file));
  return [...source.matchAll(/<--([^;]+);|-->[^;]+;/g)].map((m) =>
    hint(file, source, m.index, m.index + m[0].length, m[1] && `<-- 1 - (${m[1]});`),
  );
}

// Added to a Noir file to change a hint's value whatever its type. A type without an impl here does
// not compile.
const NOIR_LIE = `
trait CircuitTestLie { fn circuit_test_lie(self) -> Self; }
impl CircuitTestLie for Field { fn circuit_test_lie(self) -> Field { 1 - self } }
impl CircuitTestLie for bool { fn circuit_test_lie(self) -> bool { !self } }
${["u1", "u8", "u16", "u32", "u64", "u128"]
  .map((t) => `impl CircuitTestLie for ${t} { fn circuit_test_lie(self) -> ${t} { self ^ 1 } }`)
  .join("\n")}
impl<T, let N: u32> CircuitTestLie for [T; N] where T: CircuitTestLie {
    fn circuit_test_lie(self) -> [T; N] { self.map(|x: T| x.circuit_test_lie()) }
}
unconstrained fn circuit_test_lie<T>(x: T) -> T where T: CircuitTestLie { x.circuit_test_lie() }
`;

function noirLies(file) {
  const source = uncomment(read(file));
  return [...source.matchAll(/\bunsafe\s*\{/g)].map((m) => {
    const open = m.index + m[0].length;
    let end = open;
    for (let depth = 1; depth && end < source.length; end++) depth += { "{": 1, "}": -1 }[source[end]] ?? 0;
    const body = source.slice(open, end - 1);
    // Only the block's value can be changed, not what it assigns to variables.
    const assigns = /[^=!<>]=(?!=)|<<=|>>=/.test(body.replace(/\blet\b[^=;]*=/g, ""));
    const made = hint(file, source, m.index, end, !assigns && `unsafe { circuit_test_lie({${body}}) }`);
    return { ...made, source: made.source && `${made.source}\n${NOIR_LIE}` };
  });
}

// A lying circuit that cannot be built is reported, not failed: the circuit may well be correct.
async function lying({ source, where }, build, skip) {
  if (source) {
    try {
      return await build(source);
    } catch (e) {
      if (e.cause?.signal) throw e;
    }
  }
  skip(where);
}

// The cheating circuit must either refuse the message or still give the honest answer.
async function cheat(witness, cases, outputs) {
  for (const { message, honest } of cases) {
    let answer;
    try {
      answer = await witness(message);
    } catch {
      continue;
    }
    if (!same(outputs(answer), honest)) return { message, honest, got: outputs(answer) };
  }
}

async function testCircom(circuit, hints, fail, skip) {
  const at = scratch(circuit.files);
  const built = await compileCircom(circuit, at, ["--r1cs"]);
  const { outputs, uses } = outputConstraints(built.r1cs);
  const answer = (witness) => witness.slice(1, 1 + outputs);
  const cases = [];
  let wrong = false;
  for (const message of messages(circuit)) {
    const expected = circuit.hash(message);
    const witness = await built.witness(message);
    cases.push({ message, honest: answer(witness) });
    if (!wrong && !same(answer(witness), expected)) {
      wrong = true;
      fail("wrong answer", message, expected, answer(witness));
    }
    if (cases.length > 1) continue;
    for (let wire = 1; wire <= outputs; wire++) {
      if (!uses[wire].every((c) => holds(witness, c))) throw new Error("the honest witness breaks a constraint");
      const other = witness.slice();
      other[wire] = (other[wire] + 1n) % P;
      if (uses[wire].every((c) => holds(other, c))) {
        fail(`accepts a wrong answer: output ${wire - 1} can be changed`, message, answer(witness), answer(other));
        break;
      }
    }
  }

  const bitify = path.join(CIRCOMLIB, "bitify.circom");
  const build = async (file, source) =>
    (await compileCircom(circuit, scratch(circuit.files, { [file]: source }), [])).witness;
  const check = async (witness, line) => {
    const found = await cheat(witness, cases, answer);
    if (found) fail(`accepts a wrong answer when a hint lies (${line})`, found.message, found.honest, found.got);
  };
  for (const one of hints) {
    const witness = await lying(one, (source) => build(one.file, source), skip);
    if (witness) await check(witness, one.line);
  }
  if (circuit.files.includes(bitify)) {
    await check(await build(bitify, aliasedNum2Bits(read(bitify))), "Num2Bits returns in+p");
  }
  return cases.map((c) => c.honest);
}

async function testNoir(circuit, hints, fail, skip) {
  const files = circuit.packages.flatMap(walk);
  const execute = (at) => async (message) => {
    const dir = at(circuit.dir);
    fs.writeFileSync(
      path.join(dir, "Prover.toml"),
      `${circuit.parameter} = [${message.map((x) => `"${x}"`).join(", ")}]\n`,
    );
    const [, printed] = (await tool("nargo", ["execute"], dir)).split("Circuit output:");
    return [...printed.matchAll(/Field\((-?\d+)\)/g)].map(([, x]) => (BigInt(x) + P) % P);
  };
  const honest = execute(scratch(files));
  const cases = [];
  let wrong = false;
  for (const message of messages(circuit)) {
    const expected = circuit.hash(message);
    const got = await honest(message);
    cases.push({ message, honest: got });
    if (!wrong && !same(got, expected)) {
      wrong = true;
      fail("wrong answer", message, expected, got);
    }
  }
  for (const one of hints) {
    const build = async (source) => {
      const at = scratch(files, { [one.file]: source });
      await tool("nargo", ["compile"], at(circuit.dir));
      return execute(at);
    };
    const witness = await lying(one, build, skip);
    if (!witness) continue;
    const found = await cheat(witness, cases, (x) => x);
    if (found) fail(`accepts a wrong answer when a hint lies (${one.line})`, found.message, found.honest, found.got);
  }
  return cases.map((c) => c.honest);
}

const { values: options } = parseArgs({
  options: { base: { type: "string" } },
});
const all = discover();
if (!all.length) throw new Error("found no circuits");
const selected = options.base ? affected(all, options.base) : all;
console.log(`${selected.length} of ${all.length} circuits to test`);

// A Circom hint is in a file many circuits share: test it once, on the smallest circuit using it.
const hintsFor = new Map(selected.map((c) => [c, []]));
const tried = new Set();
const failures = [];
const answers = new Map();
const untested = [];
for (const circuit of [...selected].sort((a, b) => a.size - b.size)) {
  try {
    if (circuit.kind === "noir") {
      hintsFor.get(circuit).push(
        ...circuit.packages
          .flatMap(walk)
          .filter((f) => f.endsWith(".nr"))
          .flatMap(noirLies),
      );
      continue;
    }
    for (const file of circuit.files.filter((f) => !THIRD_PARTY.test(f) && fs.existsSync(f))) {
      if (tried.has(`${circuit.family} ${file}`)) continue;
      tried.add(`${circuit.family} ${file}`);
      hintsFor.get(circuit).push(...circomLies(file));
    }
  } catch (e) {
    failures.push({ name: circuit.name, text: e.message });
  }
}

const queue = [...selected];
async function worker() {
  for (let circuit; (circuit = queue.shift());) {
    const started = Date.now();
    const found = [];
    const fail = (what, message, expected, got) =>
      found.push({
        name: circuit.name,
        text: `${what}\n  message:  ${show(message)}\n  expected: ${show(expected)}\n  got:      ${show(got)}`,
      });
    try {
      if (
        !circuit.hash ||
        !circuit.input ||
        !circuit.size ||
        circuit.hash(Array(circuit.size).fill(0n)) === undefined
      ) {
        throw new Error(
          `no reference for ${circuit.family} of size ${circuit.size}: add it to circuit-tests/references.mjs`,
        );
      }
      const test = circuit.kind === "circom" ? testCircom : testNoir;
      const skip = (where) => untested.push(`NOT TESTED hint ${where} (in ${circuit.name})`);
      answers.set(circuit, await test(circuit, hintsFor.get(circuit), fail, skip));
    } catch (e) {
      found.push({ name: circuit.name, text: e.message });
    }
    failures.push(...found);
    const seconds = ((Date.now() - started) / 1000).toFixed(0);
    console.log(`${found.length ? "FAIL" : "ok  "} ${circuit.name} (${seconds}s)`);
  }
}
await Promise.all(Array.from({ length: os.availableParallelism() }, worker));

// A known fault is excused only while the circuit gives the same answers and fails in the same ways.
const known = JSON.parse(read(path.join(HERE, "known-faults.json")));
const excused = [];
const red = [];
for (const circuit of selected) {
  const { name } = circuit;
  const texts = failures
    .filter((f) => f.name === name)
    .map((f) => f.text)
    .sort();
  const fault = known[name];
  if (!texts.length) {
    if (fault) red.push(`${name}: #${fault.issue} is fixed, remove it from known-faults.json`);
    continue;
  }
  const fingerprint = createHash("sha256")
    .update(JSON.stringify([answers.get(circuit), texts], (_, x) => (typeof x === "bigint" ? String(x) : x)))
    .digest("hex");
  if (fault?.fingerprint === fingerprint) {
    excused.push(`KNOWN #${fault.issue} ${name}: ${texts.map((t) => t.split("\n")[0]).join("; ")}`);
    continue;
  }
  for (const text of texts) console.log(`\n${name}: ${text}`);
  red.push(
    fault
      ? `${name}: known fault #${fault.issue} changed or got worse, fingerprint is now ${fingerprint}`
      : `${name}: failed`,
  );
}
for (const [name, fault] of Object.entries(known)) {
  if (!all.some((c) => c.name === name)) {
    red.push(`${name}: listed in known-faults.json under #${fault.issue}, but there is no such circuit`);
  }
}

const summary = `${red.length} failures, ${excused.length} known faults, ${untested.length} hints not tested, ${selected.length} circuits tested`;
console.log(["", ...excused, ...untested, "", summary, ...red].join("\n"));
if (process.env.GITHUB_STEP_SUMMARY) {
  const list = [...red, ...untested, ...excused].map((line) => `- ${line}`);
  fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, ["## Circuit tests", summary, "", ...list, ""].join("\n"));
}
process.exitCode = red.length ? 1 : 0;
