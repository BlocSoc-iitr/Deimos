#[path = "groth16/hashes.rs"]
mod hashes;

use mopro_example_app::{risc0_prove, risc0_verify};
use std::{fs, path::Path};

#[test]
fn proves_the_sha256_of_every_message_and_rejects_changed_proofs() {
    let inputs = Path::new(env!("CARGO_MANIFEST_DIR")).join("flutter/inputs/bytes");
    let mut tested = 0;
    for file in fs::read_dir(inputs).unwrap() {
        let file = file.unwrap().path();
        let values = hashes::input_values(&fs::read_to_string(&file).unwrap()).unwrap();
        let message = values.iter().map(|v| v.parse().unwrap()).collect();
        let receipt = risc0_prove(message).unwrap().receipt;

        let result = risc0_verify(receipt.clone()).unwrap();
        assert!(result.is_valid);
        assert_eq!(
            result.output.iter().map(u8::to_string).collect::<Vec<_>>(),
            hashes::hash("circom", "sha256", &values).unwrap(),
            "{}",
            file.display()
        );

        let hash_at = receipt
            .windows(result.output.len())
            .position(|bytes| bytes == result.output)
            .unwrap();
        let proof_at = receipt.len() / 2;
        for at in [hash_at, proof_at] {
            let mut changed = receipt.clone();
            changed[at] ^= 1;
            assert!(
                risc0_verify(changed).is_err(),
                "a receipt with byte {at} changed is accepted"
            );
        }
        tested += 1;
    }
    assert_ne!(tested, 0);
}
