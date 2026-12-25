import fs from "node:fs";
import { buildBabyjub, buildPedersenHash } from "circomlibjs";

const inputs = new URL("../flutter/inputs/bytes/", import.meta.url);
const pedersen = await buildPedersenHash();
const babyjub = await buildBabyjub();

const hashes = {};
for (const file of fs.readdirSync(inputs)) {
  const input = Buffer.from(JSON.parse(fs.readFileSync(new URL(file, inputs))).in.map(Number));
  const point = babyjub.unpackPoint(pedersen.hash(input));
  hashes[input.toString("hex")] = point.map((v) => babyjub.F.toObject(v).toString());
}
const sorted = Object.fromEntries(Object.entries(hashes).sort(([a], [b]) => a.length - b.length));
fs.writeFileSync(new URL("groth16_pedersen.json", import.meta.url), JSON.stringify(sorted, null, 2) + "\n");
