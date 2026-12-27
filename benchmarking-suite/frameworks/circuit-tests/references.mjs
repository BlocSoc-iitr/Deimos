// What each circuit must answer. Nothing here may come from the circuits' code or constants:
// every answer is from a library, or written from the hash's specification.
import { execFileSync } from "node:child_process";
import { createHash } from "node:crypto";
import { blake3 } from "@noble/hashes/blake3.js";
import { sha256 as nobleSha256 } from "@noble/hashes/sha2.js";
import { keccak_256 } from "@noble/hashes/sha3.js";
import { poseidon2Hash } from "@zkpassport/poseidon2";
import * as circomlib from "circomlibjs";
import * as poseidonLite from "poseidon-lite";

export const P = 21888242871839275222246405745257275088548364400416034343698204186575808495617n;
const M31 = 2n ** 31n - 1n;
export const LARGEST = { bit: 1n, byte: 255n, field: P - 1n, u32: 2n ** 32n - 1n, m31: M31 - 1n };

const mimc7 = await circomlib.buildMimc7("bn128");
const pedersen = await circomlib.buildPedersenHash("bn128");
const babyJub = await circomlib.buildBabyjub("bn128");
const poseidon = await circomlib.buildPoseidonReference("bn128");

const digest = (hash) => (message) => [...hash(Buffer.from(message.map(Number)))].map(BigInt);
const sha256 = digest((b) => createHash("sha256").update(b).digest());
const blake2s256 = digest((b) => createHash("blake2s256").update(b).digest());
const keccak256 = digest(keccak_256);

const mimc = (message) => BigInt(mimc7.F.toObject(mimc7.multiHash(message, 0)));
const littleEndianBytes = (x) => Array.from({ length: 32 }, (_, i) => (x >> BigInt(8 * i)) & 255n);
const pedersenPoint = (bytes) => babyJub.unpackPoint(pedersen.hash(bytes)).map((c) => BigInt(babyJub.F.toObject(c)));

function field(p) {
  const mod = (x) => ((x % p) + p) % p;
  const pow = (b, e) => {
    let r = 1n;
    for (let base = mod(b); e > 0n; e >>= 1n, base = mod(base * base)) if (e & 1n) r = mod(r * base);
    return r;
  };
  // 1/5 modulo p-1, the exponent that undoes x^5.
  const fifthRoot = [1n, 2n, 3n, 4n].map((k) => k * (p - 1n) + 1n).find((n) => n % 5n === 0n) / 5n;
  return { mod, pow, fifthRoot };
}

// Rescue Prime, from the specification (eprint 2020/1143): 2 elements, capacity 1, 128-bit security.
function rescuePrime() {
  const [m, capacity, security, alpha, g] = [2, 1, 128, 5, 5n];
  const { mod, pow, fifthRoot } = field(P);
  const inverse = (x) => pow(x, P - 2n);

  const binomial = (n, k) => {
    let r = 1n;
    for (let i = 1n; i <= k; i++) r = (r * (n - k + i)) / i;
    return r;
  };
  let l1 = 1;
  for (; l1 < 25; l1++) {
    const degree = Math.floor(0.5 * (alpha - 1) * m * (l1 - 1) + 2);
    const variables = m * (l1 - 1) + (m - capacity);
    if (binomial(BigInt(variables + degree), BigInt(variables)) ** 2n > 1n << BigInt(security)) break;
  }
  const rounds = Math.ceil(1.5 * Math.max(5, l1));

  const size = Math.ceil(P.toString(2).length / 8) + 1;
  const stream = createHash("shake256", { outputLength: size * 2 * m * rounds })
    .update(`Rescue-XLIX(${P},${m},${capacity},${security})`)
    .digest();
  const constants = Array.from({ length: 2 * m * rounds }, (_, i) => {
    const chunk = Buffer.from(stream.subarray(size * i, size * (i + 1))).reverse();
    return mod(BigInt("0x" + chunk.toString("hex")));
  });

  // MDS matrix: the right half of the echelon form of V[i][j] = g^(ij), transposed.
  const v = Array.from({ length: m }, (_, i) => Array.from({ length: 2 * m }, (_, j) => pow(g, BigInt(i * j))));
  for (let col = 0; col < m; col++) {
    const scale = inverse(v[col][col]);
    v[col] = v[col].map((x) => mod(x * scale));
    for (let row = 0; row < m; row++) {
      if (row === col) continue;
      const factor = v[row][col];
      v[row] = v[row].map((x, j) => mod(x - factor * v[col][j]));
    }
  }
  const mds = Array.from({ length: m }, (_, i) => Array.from({ length: m }, (_, j) => v[j][m + i]));

  const permute = (state) => {
    for (let r = 0; r < rounds; r++) {
      for (const [half, exponent] of [BigInt(alpha), fifthRoot].entries()) {
        const s = state.map((x) => pow(x, exponent));
        state = mds.map((row, i) =>
          mod(row.reduce((sum, c, j) => sum + c * s[j], constants[2 * m * r + m * half + i])),
        );
      }
    }
    return state;
  };

  return (message) => {
    let state = Array(m).fill(0n);
    // Rate is 1, so the padding is a single 1.
    for (const x of [...message, 1n]) state = permute([mod(state[0] + x), ...state.slice(1)]);
    return state[0];
  };
}
const rescue = rescuePrime();

// Anemoi sponge (eprint 2022/840), 4 elements with rate 3, alpha 5, 14 rounds. g is the field's
// multiplicative generator.
export function anemoi(p, g) {
  const { mod, pow, fifthRoot } = field(p);
  const delta = pow(g, p - 2n);
  const pi0 = 1415926535897932384626433832795028841971693993751058209749445923078164062862089986280348253421170679n;
  const pi1 = 8214808651328230664709384460955058223172535940812848111745028410270193852110555964462294895493038196n;
  const constants = Array.from({ length: 14 }, (_, r) =>
    [0n, 1n].map((i) => {
      const [a, b] = [pow(pi0, BigInt(r)), pow(pi1, i)];
      const s = pow(a + b, 5n);
      return [mod(g * a * a + s), mod(g * b * b + s + delta)];
    }),
  );
  const mix = ([a, b]) => {
    const first = mod(a + g * b);
    return [first, mod(b + g * first)];
  };
  const linear = (x, y) => {
    x = mix(x);
    y = mix([y[1], y[0]]);
    y = y.map((v, i) => mod(v + x[i]));
    x = x.map((v, i) => mod(v + y[i]));
    return [x, y];
  };
  const permute = (state) => {
    let [x, y] = [state.slice(0, 2), state.slice(2)];
    for (const round of constants) {
      [x, y] = linear(
        x.map((v, i) => mod(v + round[i][0])),
        y.map((v, i) => mod(v + round[i][1])),
      );
      for (let i = 0; i < 2; i++) {
        x[i] = mod(x[i] + p - mod(g * y[i] * y[i]));
        y[i] = mod(y[i] + p - pow(x[i], fifthRoot));
        x[i] = mod(x[i] + g * y[i] * y[i] + delta);
      }
    }
    return linear(x, y).flat();
  };
  return (message) => {
    let state = [0n, 0n, 0n, 0n];
    let filled = 0;
    for (const v of message) {
      state[filled] = mod(state[filled] + v);
      if (++filled === 3) [state, filled] = [permute(state), 0];
    }
    if (message.length % 3 === 0) {
      state[3] = mod(state[3] + 1n);
    } else {
      state[filled] = mod(state[filled] + 1n);
      state = permute(state);
    }
    return state[0];
  };
}

// Vectors from the authors' code (anemoi-rust, which tests BN254's base field, where g is 3).
const BASE_FIELD = 21888242871839275222246405745257275088696311157297823662689037894645226208583n;
for (const [message, hash] of [
  [[0n, 0n, 0n, 0n], 19703523448579527760453009550979032245776004803110801804184952516345545484750n],
  [[1n, 1n, 1n, 1n], 12973666487717614852762188211803523490095093031801540563900817594202005308802n],
  [
    [
      8289464560404198616204720529986183270774203790697087289442138142574143472869n,
      6503388940210597606846052244948397415130784671702324184932677516073993902739n,
      12494012065067620673908783403934459855661412660221220810475843869523620741264n,
    ],
    7009524382317632623954448624714051899964168437588222778606975740262233707215n,
  ],
]) {
  if (anemoi(BASE_FIELD, 3n)(message) !== hash) {
    throw new Error(`the Anemoi reference disagrees with its authors' test vector for ${message}`);
  }
}

// Poseidon sponge of width 5 and rate 4, capacity first, as Noir's library defines it.
function poseidonSponge(message) {
  const permute = (s) => poseidon(s.slice(1), s[0], s.length).map((x) => BigInt(poseidon.F.toObject(x)));
  let state = [0n, 0n, 0n, 0n, 0n];
  let filled = 0;
  for (const x of message) {
    state[1 + filled] = (state[1 + filled] + x) % P;
    if (++filled === 4) [state, filled] = [permute(state), 0];
  }
  if (filled) state = permute(state);
  return state[1];
}

const RUST_DIR = new URL("./references-rs/", import.meta.url).pathname;
let binary;
function permutePoseidon2(field, state) {
  binary ??= execFileSync("cargo", ["build", "--release", "--locked", "--message-format=json"], {
    cwd: RUST_DIR,
    stdio: ["ignore", "pipe", "inherit"],
    maxBuffer: 1 << 27,
  })
    .toString()
    .split("\n")
    .filter(Boolean)
    .map((line) => JSON.parse(line))
    .find((m) => m.executable).executable;
  return execFileSync(binary, [field, ...state.map(String)]).toString().trim().split(" ").map(BigInt);
}

// How the Circom benchmarks build a hash of more than 16 elements out of smaller ones.
function tree(hash, m) {
  if (m.length === 17) return hash([hash(m.slice(0, 16)), m[16]]);
  if (m.length === 34) return hash([hash(m.slice(0, 16)), hash(m.slice(16, 32)), m[32], m[33]]);
}

function circomPoseidon(m) {
  const hash = (x) => poseidonLite[`poseidon${x.length}`](x);
  return m.length <= 16 ? hash(m) : tree(hash, m);
}

function circomPoseidon2(m) {
  const width = { 1: 2, 2: 2, 3: 3, 5: 8, 9: 12 }[m.length];
  const hash = (state) => permutePoseidon2("bn254", state)[0];
  return width ? hash([...m, ...Array(width - m.length).fill(0n)]) : tree(hash, m);
}

const one = (hash) => (m) => {
  const out = hash(m);
  return out === undefined ? undefined : [out];
};

// Keyed by the folder a circuit is in. `input` is what each element of the message is.
export const CIRCOM = {
  sha256: { input: "byte", hash: sha256 },
  blake2s256: { input: "byte", hash: blake2s256 },
  blake3: { input: "byte", hash: digest(blake3) },
  keccak256: { input: "byte", hash: keccak256 },
  mimc256: { input: "field", hash: (m) => littleEndianBytes(mimc(m)) },
  poseidon: { input: "field", hash: one(circomPoseidon) },
  poseidon2: { input: "field", hash: one(circomPoseidon2) },
  "rescue-prime": { input: "field", hash: one(rescue) },
  // PedersenBytes takes bytes. A bare Main takes the bits themselves, least significant first.
  pedersen: {
    PedersenBytes: { input: "byte", hash: (m) => pedersenPoint(Buffer.from(m.map(Number))) },
    Main: {
      input: "bit",
      hash: (m) => {
        if (m.length % 8) return undefined;
        const bytes = Buffer.alloc(m.length / 8);
        m.forEach((bit, i) => (bytes[i >> 3] |= Number(bit) << (i % 8)));
        return pedersenPoint(bytes);
      },
    },
  },
};

// Keyed by the package name without its `_bytes_N` or `_field_N`.
export const NOIR = {
  sha256,
  blake2: blake2s256,
  blake3: digest(blake3),
  keccak256,
  mimc: one(mimc),
  poseidon: one(poseidonSponge),
  poseidon2: one((m) => poseidon2Hash(m)),
  rescue_prime: one(rescue),
  anemoi: one(anemoi(P, 5n)),
};

const wordHash = (hash, endian) => (message) => {
  const bytes = Buffer.alloc(4 * message.length);
  message.forEach((word, i) => bytes[`writeUInt32${endian}`](Number(word), 4 * i));
  const out = Buffer.from(hash([...bytes]).map(Number));
  return Array.from({ length: out.length / 4 }, (_, i) => out[`readUInt32${endian}`](4 * i));
};

function sha256Unpadded(bytes) {
  const blocks = Buffer.alloc(64 * Math.ceil(bytes.length / 64));
  blocks.set(bytes);
  const state = Buffer.alloc(32);
  nobleSha256.create().update(blocks).get().forEach((word, i) => state.writeInt32BE(word, 4 * i));
  return [...state];
}

// Only the permutation is independent. The sponge around it is Deimos' own, from poseidon2.cm.
function m31Poseidon2(message) {
  let state = Array(16).fill(0n);
  message.forEach((x, i) => {
    state[i % 8] = (state[i % 8] + x) % M31;
    if (i % 8 === 7) state = permutePoseidon2("m31", state);
  });
  return permutePoseidon2("m31", state)[0];
}

// Keyed by the name of the .cm file. MiMC and Rescue Prime have constants of their own there, so
// no other implementation gives their hashes.
export const CAIRO = {
  sha256: { input: "u32", hash: wordHash(sha256, "BE") },
  // What sha256.cm answers without the padding that it expects from its caller.
  sha256_unpadded: { input: "u32", hash: wordHash(sha256Unpadded, "BE") },
  blake2s: { input: "u32", hash: wordHash(blake2s256, "LE") },
  blake3: { input: "u32", hash: wordHash(digest(blake3), "LE") },
  keccak256: { input: "u32", hash: wordHash(keccak256, "LE") },
  poseidon2: { input: "m31", hash: one(m31Poseidon2) },
};
