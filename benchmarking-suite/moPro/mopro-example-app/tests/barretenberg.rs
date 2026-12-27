#[path = "groth16/cases.rs"]
mod cases;

use cases::reference;
use mopro_example_app::{
    generate_barretenberg_proof, get_barretenberg_verification_key, verify_barretenberg_proof,
};
use noir_rs::{
    circuit::get_program,
    utils::{combine_proof_and_public_inputs, parse_proof_with_public_inputs},
};
use num_bigint::BigUint;
use std::{fs, process::ExitCode};

const LOW_MEMORY_MODE: bool = false;

fn main() -> ExitCode {
    cases::main("barretenberg", check)
}

fn check(case: &[String]) -> Result<String, String> {
    let [name, circuit, srs, on_chain, input] = case else {
        panic!("unexpected line from the circuit list: {case:?}");
    };
    let family = name.rsplitn(3, '_').last().unwrap();
    let on_chain: bool = on_chain.parse().unwrap();

    let circuit = cases::app_file(circuit)?;
    let srs = cases::app_file(srs)?;
    let values = cases::input_values(input)?;

    let vk = get_barretenberg_verification_key(
        circuit.clone(),
        Some(srs.clone()),
        on_chain,
        LOW_MEMORY_MODE,
    )
    .map_err(|e| format!("no verification key: {e:?}"))?;
    let proof = generate_barretenberg_proof(
        circuit.clone(),
        Some(srs),
        values.clone(),
        on_chain,
        vk.clone(),
        LOW_MEMORY_MODE,
    )
    .map_err(|e| format!("no proof: {e:?}"))?;

    let json: serde_json::Value = serde_json::from_slice(&fs::read(&circuit).unwrap()).unwrap();
    let program = get_program(json["bytecode"].as_str().unwrap())?;
    let public = program.functions[0].public_inputs().0.len();
    let mut parts = parse_proof_with_public_inputs(&proof, public)?;
    let public_signals: Vec<String> = parts
        .public_inputs
        .iter()
        .map(|value| BigUint::from_bytes_be(value).to_string())
        .collect();
    let line = reference::check("noir", family, &values, &public_signals)?;

    parts.public_inputs[0][31] ^= 1;
    let changed = combine_proof_and_public_inputs(parts.proof, parts.public_inputs);
    cases::check_verification(proof, changed, |proof| {
        verify_barretenberg_proof(
            circuit.clone(),
            proof,
            on_chain,
            vk.clone(),
            LOW_MEMORY_MODE,
        )
    })?;
    Ok(line)
}
