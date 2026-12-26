// Writes the hashes of the app's input files to app-hashes.json. The Rust tests compare with them.
import fs from "node:fs";
import { CIRCOM, NOIR, P } from "./references.mjs";

const INPUTS = new URL("../../moPro/mopro-example-app/flutter/inputs/", import.meta.url);
const LIMIT = { byte: 256n, field: P };

function read(folder, kind) {
  return fs.readdirSync(new URL(folder, INPUTS)).map((file) => {
    const input = JSON.parse(fs.readFileSync(new URL(folder + file, INPUTS))).in;
    const wrong = input.find((v) => !/^\d+$/.test(v) || BigInt(v) >= LIMIT[kind]);
    if (wrong !== undefined) throw new Error(`${folder}${file}: bad value "${wrong}"`);
    return input;
  });
}

const answers = (references, input) =>
  Object.fromEntries(Object.entries(references).map(([family, hash]) => [family, hash(input.map(BigInt)).map(String)]));

const circom = (kind) =>
  Object.fromEntries(
    Object.entries({ ...CIRCOM, pedersen: CIRCOM.pedersen.PedersenBytes })
      .filter(([, reference]) => reference.input === kind)
      .map(([family, reference]) => [family, reference.hash]),
  );
const { mimc, poseidon, rescue_prime, anemoi } = NOIR;

const recorded = [
  ...read("bytes/", "byte").map((input) => ({ input, circom: answers(circom("byte"), input) })),
  ...read("field_elements/", "field").map((input) => ({
    input,
    circom: answers(circom("field"), input),
    noir: answers({ mimc, poseidon, rescue_prime, anemoi }, input),
  })),
].sort((a, b) => a.input.length - b.input.length);

const oneLinePerList = (json) => json.replace(/\[\s+("[^\]]*")\s+\]/g, (_, items) => `[${items.replace(/\s+/g, " ")}]`);
fs.writeFileSync(new URL("app-hashes.json", import.meta.url), oneLinePerList(JSON.stringify(recorded, null, 2)) + "\n");
