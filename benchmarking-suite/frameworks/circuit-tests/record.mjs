import fs from "node:fs";
import { CAIRO, CIRCOM, LARGEST, NOIR } from "./references.mjs";

const INPUTS = new URL("../../moPro/mopro-example-app/flutter/inputs/", import.meta.url);

function read(folder, kind) {
  return fs.readdirSync(new URL(folder, INPUTS)).map((file) => {
    const input = JSON.parse(fs.readFileSync(new URL(folder + file, INPUTS))).in;
    const wrong = input.find((v) => !/^\d+$/.test(v) || BigInt(v) > LARGEST[kind]);
    if (wrong !== undefined) throw new Error(`${folder}${file}: bad value "${wrong}"`);
    return input;
  });
}

const answers = (references, input) =>
  Object.fromEntries(Object.entries(references).map(([family, hash]) => [family, hash(input.map(BigInt)).map(String)]));

const taking = (kind, references) =>
  Object.fromEntries(
    Object.entries(references)
      .filter(([, reference]) => reference.input === kind)
      .map(([family, reference]) => [family, reference.hash]),
  );
const circom = (kind) => taking(kind, { ...CIRCOM, pedersen: CIRCOM.pedersen.PedersenBytes });
const { mimc, poseidon, poseidon2, rescue_prime, anemoi, ...noirBytes } = NOIR;

const lengths = JSON.parse(fs.readFileSync(new URL("../tool/cairo_lengths.json", INPUTS)));
function cairo(folder, kind) {
  const inputs = read(folder, kind);
  const largest = Math.max(...inputs.map((input) => input.length));
  const whole = taking(kind, CAIRO);
  const starts = Object.fromEntries(
    Object.entries(whole).flatMap(([family, hash]) =>
      lengths[family].map((length) => [`${family}/${length}`, (message) => hash(message, length)]),
    ),
  );
  return inputs.map((input) => ({
    input,
    cairo: answers(input.length === largest ? { ...whole, ...starts } : whole, input),
  }));
}

const recorded = [
  ...read("bytes/", "byte").map((input) => ({
    input,
    circom: answers(circom("byte"), input),
    noir: answers(noirBytes, input),
  })),
  ...read("field_elements/", "field").map((input) => ({
    input,
    circom: answers(circom("field"), input),
    noir: answers({ mimc, poseidon, poseidon2, rescue_prime, anemoi }, input),
  })),
  ...cairo("u32/", "u32"),
  ...cairo("m31_field/", "m31"),
].sort((a, b) => a.input.length - b.input.length);

const oneLinePerList = (json) => json.replace(/\[\s+("[^\]]*")\s+\]/g, (_, items) => `[${items.replace(/\s+/g, " ")}]`);
fs.writeFileSync(new URL("app-hashes.json", import.meta.url), oneLinePerList(JSON.stringify(recorded, null, 2)) + "\n");
