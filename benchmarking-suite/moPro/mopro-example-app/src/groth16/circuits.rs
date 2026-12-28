//! The circuits that Groth16 can prove: a witness program for each key.

use circom_prover::witness::WitnessFn::{self, RustWitness};
use rust_witness::witness;

// Witness macro expects the file name without special characters.
// Each call generates a `<name>_witness` function used in the table below.
witness!(blake2s25616);
witness!(blake2s25632);
witness!(blake2s25664);
witness!(blake2s256128);

witness!(blake316);
witness!(blake332);
witness!(blake364);
witness!(blake3128);

witness!(keccak25616);
witness!(keccak25632);
witness!(keccak25664);
witness!(keccak256128);

witness!(sha25616);
witness!(sha25632);
witness!(sha25664);
witness!(sha256128);

witness!(pedersen16);
witness!(pedersen32);
witness!(pedersen64);
witness!(pedersen128);

witness!(mimc2561f);
witness!(mimc2562f);
witness!(mimc2563f);
witness!(mimc2565f);
witness!(mimc2569f);
witness!(mimc25617f);
witness!(mimc25634f);

witness!(poseidon1f);
witness!(poseidon2f);
witness!(poseidon3f);
witness!(poseidon5f);
witness!(poseidon9f);
witness!(poseidon17f);
witness!(poseidon34f);

witness!(poseidon21f);
witness!(poseidon22f);
witness!(poseidon23f);
witness!(poseidon25f);
witness!(poseidon29f);
witness!(poseidon217f);
witness!(poseidon234f);

witness!(rescueprime1f);
witness!(rescueprime2f);
witness!(rescueprime3f);
witness!(rescueprime5f);
witness!(rescueprime9f);
witness!(rescueprime17f);
witness!(rescueprime34f);

const CIRCUITS: &[(&str, WitnessFn)] = &[
    ("blake2s256_16.zkey", RustWitness(blake2s25616_witness)),
    ("blake2s256_32.zkey", RustWitness(blake2s25632_witness)),
    ("blake2s256_64.zkey", RustWitness(blake2s25664_witness)),
    ("blake2s256_128.zkey", RustWitness(blake2s256128_witness)),
    ("blake3_16.zkey", RustWitness(blake316_witness)),
    ("blake3_32.zkey", RustWitness(blake332_witness)),
    ("blake3_64.zkey", RustWitness(blake364_witness)),
    ("blake3_128.zkey", RustWitness(blake3128_witness)),
    ("keccak256_16.zkey", RustWitness(keccak25616_witness)),
    ("keccak256_32.zkey", RustWitness(keccak25632_witness)),
    ("keccak256_64.zkey", RustWitness(keccak25664_witness)),
    ("keccak256_128.zkey", RustWitness(keccak256128_witness)),
    ("sha256_16.zkey", RustWitness(sha25616_witness)),
    ("sha256_32.zkey", RustWitness(sha25632_witness)),
    ("sha256_64.zkey", RustWitness(sha25664_witness)),
    ("sha256_128.zkey", RustWitness(sha256128_witness)),
    ("pedersen_16.zkey", RustWitness(pedersen16_witness)),
    ("pedersen_32.zkey", RustWitness(pedersen32_witness)),
    ("pedersen_64.zkey", RustWitness(pedersen64_witness)),
    ("pedersen_128.zkey", RustWitness(pedersen128_witness)),
    ("mimc256_1f.zkey", RustWitness(mimc2561f_witness)),
    ("mimc256_2f.zkey", RustWitness(mimc2562f_witness)),
    ("mimc256_3f.zkey", RustWitness(mimc2563f_witness)),
    ("mimc256_5f.zkey", RustWitness(mimc2565f_witness)),
    ("mimc256_9f.zkey", RustWitness(mimc2569f_witness)),
    ("mimc256_17f.zkey", RustWitness(mimc25617f_witness)),
    ("mimc256_34f.zkey", RustWitness(mimc25634f_witness)),
    ("poseidon_1f.zkey", RustWitness(poseidon1f_witness)),
    ("poseidon_2f.zkey", RustWitness(poseidon2f_witness)),
    ("poseidon_3f.zkey", RustWitness(poseidon3f_witness)),
    ("poseidon_5f.zkey", RustWitness(poseidon5f_witness)),
    ("poseidon_9f.zkey", RustWitness(poseidon9f_witness)),
    ("poseidon_17f.zkey", RustWitness(poseidon17f_witness)),
    ("poseidon_34f.zkey", RustWitness(poseidon34f_witness)),
    ("poseidon2_1f.zkey", RustWitness(poseidon21f_witness)),
    ("poseidon2_2f.zkey", RustWitness(poseidon22f_witness)),
    ("poseidon2_3f.zkey", RustWitness(poseidon23f_witness)),
    ("poseidon2_5f.zkey", RustWitness(poseidon25f_witness)),
    ("poseidon2_9f.zkey", RustWitness(poseidon29f_witness)),
    ("poseidon2_17f.zkey", RustWitness(poseidon217f_witness)),
    ("poseidon2_34f.zkey", RustWitness(poseidon234f_witness)),
    ("rescue-prime_1f.zkey", RustWitness(rescueprime1f_witness)),
    ("rescue-prime_2f.zkey", RustWitness(rescueprime2f_witness)),
    ("rescue-prime_3f.zkey", RustWitness(rescueprime3f_witness)),
    ("rescue-prime_5f.zkey", RustWitness(rescueprime5f_witness)),
    ("rescue-prime_9f.zkey", RustWitness(rescueprime9f_witness)),
    ("rescue-prime_17f.zkey", RustWitness(rescueprime17f_witness)),
    ("rescue-prime_34f.zkey", RustWitness(rescueprime34f_witness)),
];

pub fn witness_fn(zkey: &str) -> Option<WitnessFn> {
    CIRCUITS
        .iter()
        .find(|(name, _)| *name == zkey)
        .map(|(_, witness_fn)| *witness_fn)
}
