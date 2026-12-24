#![cfg(feature = "groth16")]

use mopro_example_app::{ProofLib, generate_groth16_proof, verify_groth16_proof};
use std::{fs, path::Path};

#[test]
fn arkworks_proves_and_verifies_poseidon() {
    let flutter = Path::new(env!("CARGO_MANIFEST_DIR")).join("flutter");
    let zkey = flutter.join("assets/groth16/zkey/poseidon_1f.zkey");
    assert!(
        fs::read(&zkey).is_ok_and(|bytes| !bytes.starts_with(b"version https://git-lfs")),
        "{} is missing or is a Git LFS pointer: run `git lfs pull`",
        zkey.display()
    );
    let zkey = zkey.to_str().unwrap().to_string();

    let inputs = fs::read_to_string(flutter.join("inputs/field_elements/input1f.json")).unwrap();
    let input = serde_json::from_str::<serde_json::Value>(&inputs).unwrap()["in"][0]
        .as_str()
        .unwrap()
        .to_string();

    let mut result = generate_groth16_proof(zkey.clone(), inputs, ProofLib::Arkworks).unwrap();
    assert_eq!(result.proof.curve, "bn128");
    assert_eq!(
        result.inputs,
        [
            "13867097285378332134613469654970397821509974524395984306505708725854740238533",
            input.as_str(),
        ]
    );
    assert!(verify_groth16_proof(zkey.clone(), result.clone(), ProofLib::Arkworks).unwrap());

    result.inputs[0] = "1".to_string();
    assert!(!verify_groth16_proof(zkey, result, ProofLib::Arkworks).unwrap());
}
