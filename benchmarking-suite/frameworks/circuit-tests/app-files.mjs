#!/usr/bin/env node
// Compares the files the app gets from Circom and Noir circuits with today's circuits. With --make
// it writes those that don't belong to their circuit.  node app-files.mjs [--make] [circuit ...]
import { createHash } from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { parseArgs } from "node:util";
import * as snarkjs from "snarkjs";
import {
  HERE,
  ROOT,
  compileCircom,
  discover,
  inParallel,
  littleEndian,
  messages,
  read,
  readR1cs,
  rel,
  sections,
  tmpDir,
  tool,
} from "./circuits.mjs";
import { P } from "./references.mjs";

const VERSIONS = { circom: "2.2.3", nargo: "1.0.0-beta.8" };
// From the public ceremony, for up to 2^18 constraints, which keccak256_128 needs.
const POWERS_OF_TAU = {
  url: "https://pse-trusted-setup-ppot.s3.eu-central-1.amazonaws.com/pot28_0080/ppot_0080_18.ptau",
  sha256: "9693220206afab749e3d88d4ab5fdf5d36120ea102e7e587ccea0e7a5208e711",
};
const APP = path.join(ROOT, "benchmarking-suite/moPro/mopro-example-app");
const ASSETS = path.join(APP, "flutter/assets");
const SUMS = path.join(ASSETS, "groth16/zkey/SHA256SUMS");
const PROVEKIT = path.join(ASSETS, "provekit");
const PROVEKIT_KEYS = path.join(APP, "flutter/tool/make_provekit_keys.sh");

const {
  values: { make },
  positionals,
} = parseArgs({ allowPositionals: true, options: { make: { type: "boolean" } } });

const problems = [];
const outdated = new Set();
const sha256 = (file) => createHash("sha256").update(fs.readFileSync(file)).digest("hex");
const isFile = (file, sum) => fs.existsSync(file) && sha256(file) === sum;
const readSums = () =>
  new Map(
    read(SUMS)
      .trimEnd()
      .split("\n")
      .map((line) => line.split("  ").reverse()),
  );

function doesNotBelong(circuit, file) {
  problems.push(`${rel(file)} ${fs.existsSync(file) ? "doesn't belong to" : "is missing for"} ${circuit.name}`);
  outdated.add(circuit.short);
}

function compare(circuit, file, today, same = (a, b) => a.equals(b)) {
  if (fs.existsSync(file) && same(fs.readFileSync(file), today)) return;
  if (!make) return doesNotBelong(circuit, file);
  fs.writeFileSync(file, today);
  console.log(`made ${rel(file)}`);
}

// Section 4 of a key as snarkjs writes it (writeCoef in its zkey_new.js): A and B of every constraint,
// then one term for wire 0 and each public signal. The coefficients are multiplied by 2^512.
function keyTerms({ outputs, inputs, count, constraints }) {
  const scaled = new Map();
  const scale = (bytes) => {
    const id = bytes.toString("hex");
    if (!scaled.has(id)) {
      const hex = ((littleEndian(bytes) << 512n) % P).toString(16).padStart(64, "0");
      scaled.set(id, Buffer.from(hex, "hex").reverse());
    }
    return scaled.get(id);
  };
  const terms = [];
  const add = (side, constraint, wire, coefficient) => {
    const term = Buffer.alloc(44);
    [side, constraint, wire].forEach((x, i) => term.writeUInt32LE(x, 4 * i));
    scale(coefficient).copy(term, 12);
    terms.push(term);
  };
  let index = 0;
  for (const [a, b] of constraints) {
    for (const [wire, coefficient] of a) add(0, index, wire, coefficient);
    for (const [wire, coefficient] of b) add(1, index, wire, coefficient);
    index++;
  }
  const one = Buffer.alloc(32);
  one[0] = 1;
  for (let wire = 0; wire <= outputs + inputs; wire++) add(0, count + wire, wire, one);
  const length = Buffer.alloc(4);
  length.writeUInt32LE(terms.length);
  return Buffer.concat([length, ...terms]);
}

// A key has A and B of the constraints as numbers, but C only inside curve points, so C needs a proof.
async function keyBelongs(key, r1cs, wtns) {
  const { 2: header, 4: terms } = sections(key);
  const circuit = readR1cs(r1cs);
  if (header.readUInt32LE(72) !== circuit.wires || !terms.equals(keyTerms(circuit))) return false;
  const { proof, publicSignals } = await snarkjs.groth16.prove(key, { type: "mem", data: wtns });
  return snarkjs.groth16.verify(await snarkjs.zKey.exportVerificationKey(key), publicSignals, proof);
}

async function makeKey(r1cs, key) {
  const powers = path.join(HERE, path.basename(POWERS_OF_TAU.url));
  if (!isFile(powers, POWERS_OF_TAU.sha256)) {
    console.log(`getting ${POWERS_OF_TAU.url}`);
    await tool("curl", ["-fsSL", "--retry", "3", "-o", powers, POWERS_OF_TAU.url]);
    if (!isFile(powers, POWERS_OF_TAU.sha256)) throw new Error(`refused ${rel(powers)}: its SHA-256 is wrong`);
  }
  // Not next to the key, because the app takes everything in that folder.
  const start = path.join(tmpDir(), "start.zkey");
  await snarkjs.zKey.newZKey(r1cs, powers, start);
  // snarkjs adds random bytes of its own, but without a text it waits for the keyboard.
  await snarkjs.zKey.contribute(start, key, "Deimos", "Deimos");
  const sums = readSums().set(path.basename(key), sha256(key));
  const lines = [...sums].sort().map(([file, sum]) => `${sum}  ${file}\n`);
  fs.writeFileSync(SUMS, lines.join(""));
  console.log(`made ${rel(key)}: upload it as flutter/README.md says`);
}

// One at a time, because a large key takes 3 GB.
let lastKey = Promise.resolve();
const queueKey = (r1cs, key) => (lastKey = lastKey.catch(() => {}).then(() => makeKey(r1cs, key)));

async function circomFiles(circuit) {
  const name = circuit.short;
  const { r1cs, wasm, wtns } = await compileCircom(circuit, (file) => file, ["--r1cs"]);
  compare(circuit, path.join(APP, `test-vectors/circom/${name}.wasm`), wasm);
  const input =
    circuit.input === "byte" ? `bytes/input${circuit.size}.json` : `field_elements/input${circuit.size}f.json`;
  const message = JSON.parse(read(path.join(APP, "flutter/inputs", input))).in;
  compare(circuit, path.join(ASSETS, `groth16/wtns/${name}.wtns`), await wtns(message));

  const key = path.join(ASSETS, `groth16/zkey/${name}.zkey`);
  const sum = readSums().get(`${name}.zkey`);
  if (sum && !isFile(key, sum)) {
    problems.push(`${rel(key)} is missing or outdated: run flutter/tool/fetch_keys.sh`);
    return;
  }
  // The app's inputs are small numbers. A random message also reaches the high bits.
  if (!sum || !(await keyBelongs(key, r1cs, await wtns(messages(circuit)[2])))) {
    if (!make) return doesNotBelong(circuit, key);
    await queueKey(r1cs, key);
  }
  const vk = JSON.stringify(await snarkjs.zKey.exportVerificationKey(key), null, 1);
  compare(circuit, path.join(ASSETS, `groth16/vk/${name}_vk.json`), Buffer.from(vk));
}

async function noirFiles(circuit) {
  const out = tmpDir();
  await tool("nargo", ["compile", "--program-dir", circuit.dir, "--target-dir", out]);
  const file = `${circuit.short}.json`;
  // The rest of the file has paths of the computer that made it, and the app doesn't read it.
  const bytecode = (json) => JSON.parse(json).bytecode;
  const same = (a, b) => bytecode(a) === bytecode(b);
  compare(circuit, path.join(ASSETS, "barretenberg", file), fs.readFileSync(path.join(out, file)), same);
}

async function provekitFiles(circuits) {
  const out = tmpDir();
  await tool(PROVEKIT_KEYS, [out]);
  for (const circuit of circuits) {
    for (const file of [`${circuit.short}.pkp`, `${circuit.short}.pkv`]) {
      const today = path.join(out, file);
      if (fs.existsSync(today)) compare(circuit, path.join(PROVEKIT, file), fs.readFileSync(today));
      else problems.push(`${rel(PROVEKIT_KEYS)} doesn't make ${file} from ${circuit.name}`);
    }
  }
}

for (const [command, version] of Object.entries(VERSIONS)) {
  const [installed] = (await tool(command, ["--version"])).match(/\d\S*/);
  if (installed !== version) throw new Error(`needs ${command} ${version}, but ${installed} is installed`);
}

const circuits = new Map(
  discover().map((circuit) => {
    const short = path.basename(circuit.name, ".circom");
    return [short, { ...circuit, short }];
  }),
);
const names = (folder, kind) =>
  fs
    .readdirSync(folder)
    .filter((file) => kind.test(file))
    .map((file) => path.parse(file).name);
const provekit = names(PROVEKIT, /\.pk[pv]$/);
const all = [
  ...[...readSums().keys()].map((file) => path.parse(file).name),
  ...names(path.join(ASSETS, "barretenberg"), /\.json$/),
  ...provekit,
];
const selected = [];
for (const name of new Set(positionals.length ? positionals : all)) {
  if (circuits.has(name)) selected.push(circuits.get(name));
  else problems.push(`no circuit under frameworks/ is called ${name}`);
}

const jobs = selected.map((circuit) => ({
  of: circuit.name,
  work: () => (circuit.kind === "circom" ? circomFiles : noirFiles)(circuit),
}));
// By family, so that a new size gets its keys too.
const families = new Set(provekit.map((name) => circuits.get(name)?.family));
const withProvekit = selected.filter(({ kind, family }) => kind === "noir" && families.has(family));
if (withProvekit.length) jobs.unshift({ of: rel(PROVEKIT_KEYS), work: () => provekitFiles(withProvekit) });
await inParallel(jobs, async ({ of, work }) => {
  try {
    await work();
  } catch (e) {
    problems.push(`${of}: ${e.message}`);
  }
});

for (const problem of problems.sort()) console.log(`${process.env.GITHUB_ACTIONS ? "::error::" : ""}${problem}`);
const count = (kind) => selected.filter((circuit) => circuit.kind === kind).length;
console.log(
  `${problems.length} problems in the files of ${count("circom")} Circom and ${count("noir")} Noir circuits, ${withProvekit.length} of them with ProveKit keys`,
);
if (outdated.size) console.log(`To make them again: node app-files.mjs --make ${[...outdated].sort().join(" ")}`);
// The threads of snarkjs would keep Node running.
process.exit(problems.length ? 1 : 0);
