#[path = "groth16/cases.rs"]
mod cases;

use cases::reference;
use mopro_example_app::{ProofLib, generate_groth16_proof, verify_groth16_proof};
use num_bigint::BigUint;
use std::process::ExitCode;

fn main() -> ExitCode {
    cases::main("groth16", check)
}

fn check(case: &[String]) -> Result<String, String> {
    let [name, zkey, input] = case else {
        panic!("unexpected line from the circuit list: {case:?}");
    };
    let (circuit, system) = name.split_once('/').unwrap();
    let (family, _) = circuit.rsplit_once('_').unwrap();

    let zkey = cases::app_file(zkey)?;
    let values = reference::input_values(&cases::flutter(), input)?;
    let inputs = serde_json::json!({ "in": values }).to_string();

    let proof_lib = || match system {
        "arkworks" => ProofLib::Arkworks,
        "rapidsnark" => ProofLib::Rapidsnark,
        other => panic!("unknown system {other}"),
    };
    let result = generate_groth16_proof(zkey.clone(), inputs, proof_lib())
        .map_err(|e| format!("no proof: {e:?}"))?;
    let line = reference::check("circom", family, &values, &result.inputs)?;

    let mut changed = result.clone();
    changed.inputs[0] = (changed.inputs[0].parse::<BigUint>().unwrap() + 1u8).to_string();
    cases::check_verification(result, changed, |proof| {
        verify_groth16_proof(zkey.clone(), proof, proof_lib())
    })?;
    Ok(line)
}
