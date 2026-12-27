#[path = "../../mopro-example-app/tests/groth16/cases.rs"]
mod cases;

use cairo_m_common::{InputValue, Program, abi_codec::CairoMValue};
use cairo_m_compiler::{CompilerOptions, compile_cairo};
use cairo_m_prover::{prove, verify};
use cairo_m_prover_core::Proof;
use cairo_m_runner::{RunnerOptions, run_cairo_program};
use cases::reference;
use std::{fs, path::Path, process::ExitCode};
use stwo_prover::core::{fields::m31::M31, vcs::blake2_merkle::Blake2sMerkleHasher};

/// Their constants are their own, so no other implementation gives the same hash.
const HASH_NOT_COMPARED: [&str; 2] = ["mimc", "rescue_prime"];

const UNPADDED: &str = "the hash is SHA-256 without its padding";
const INCOMPLETE: &str = "the proof leaves out the end of the run";
const NOT_VERIFIED: &str = "the proof does not verify";
const NOT_RUN: &str = "Cannot project value at address 0";

/// A program or one of its sizes, and the failure it must show. One size goes before its program.
const KNOWN_FAILURES: [(&str, &str); 13] = [
    ("sha256", UNPADDED),
    ("keccak256/256u", INCOMPLETE),
    ("keccak256", "wrong hash"),
    ("blake2s/16u", NOT_VERIFIED),
    ("blake2s/32u", NOT_VERIFIED),
    ("blake2s/64u", NOT_VERIFIED),
    ("blake2s/128u", NOT_VERIFIED),
    ("blake2s/256u", NOT_VERIFIED),
    ("blake3/16u", NOT_RUN),
    ("blake3/32u", NOT_RUN),
    ("blake3/64u", NOT_RUN),
    ("blake3/128u", NOT_RUN),
    ("blake3/256u", NOT_RUN),
];

fn main() -> ExitCode {
    cases::main("cairo", check)
}

fn check(case: &[String]) -> Result<String, String> {
    let name = &case[0];
    let (program, _) = name.split_once('/').unwrap();
    let known = KNOWN_FAILURES
        .iter()
        .find(|(listed, _)| listed == name || *listed == program);
    match (check_program(program, case), known) {
        (Ok(()), Some((listed, _))) => {
            Err(format!("it works now: delete {listed} from KNOWN_FAILURES"))
        }
        (Ok(()), None) if HASH_NOT_COMPARED.contains(&program) => {
            Ok("PASS, hash not compared: no independent implementation".to_string())
        }
        (Ok(()), None) => Ok("PASS".to_string()),
        (Err(failure), Some((_, expected))) if failure.contains(expected) => {
            Ok(format!("KNOWN FAILURE {failure}"))
        }
        (Err(failure), _) => Err(failure),
    }
}

fn check_program(program: &str, case: &[String]) -> Result<(), String> {
    let [_, path, entrypoint, args, input] = case else {
        panic!("unexpected line from the circuit list: {case:?}");
    };
    let path = cases::app_file(path)?;
    let json = fs::read_to_string(&path).map_err(|e| format!("cannot read {path}: {e}"))?;
    let app: Program = serde_json::from_str(&json).map_err(|e| format!("{path}: {e}"))?;
    let today = compile(program)?;
    if app.data != today.data || app.entrypoints != today.entrypoints {
        return Err(format!(
            "the app's program is not today's {program}.cm: run `cargo run` in frameworks/cairo-m"
        ));
    }

    let values: Vec<InputValue> = serde_json::from_str(args).unwrap();
    let run = run_cairo_program(&app, entrypoint, &values, RunnerOptions::default())
        .map_err(|e| format!("the program does not run: {e}"))?;

    let bytes = prove(&json, args, entrypoint).map_err(|e| format!("no proof: {e:?}"))?;
    let mut proof: Proof<Blake2sMerkleHasher> = bincode::deserialize(&bytes).unwrap();
    let end = proof.public_data.final_registers.clone();
    let (_, value, _) = proof.public_data.public_memory.output[0].as_mut().unwrap();
    *value += M31::from(1);
    let changed = bincode::serialize(&proof).unwrap();
    cases::check_verification(bytes, changed, |proof| match verify(&proof) {
        Err(e) if e.to_string() == "Failed to verify proof" => Ok(false),
        other => other,
    })?;
    if end != run.vm.state {
        return Err(INCOMPLETE.to_string());
    }

    if HASH_NOT_COMPARED.contains(&program) {
        return Ok(());
    }
    let message = cases::input_values(input)?;
    let hash: Vec<String> = run.return_values.iter().flat_map(numbers).collect();
    let compare = |family| reference::check("cairo", family, &message, &hash).map(drop);
    compare(program).map_err(|failure| {
        if program == "sha256" && compare("sha256_unpadded").is_ok() {
            UNPADDED.to_string()
        } else {
            failure
        }
    })
}

fn compile(program: &str) -> Result<Program, String> {
    let file = format!("{program}.cm");
    let path = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../frameworks/cairo-m/circuits")
        .join(&file);
    let source =
        fs::read_to_string(&path).map_err(|e| format!("cannot read {}: {e}", path.display()))?;
    let compiled = compile_cairo(source, file.clone(), CompilerOptions::default())
        .map_err(|e| format!("{file} does not compile: {e:?}"))?;
    Ok((*compiled.program).clone())
}

fn numbers(value: &CairoMValue) -> Vec<String> {
    match value {
        CairoMValue::Felt(number) => vec![number.0.to_string()],
        CairoMValue::U32(number) => vec![number.to_string()],
        CairoMValue::Array(values) => values.iter().flat_map(numbers).collect(),
        other => panic!("unexpected value in a hash: {other:?}"),
    }
}
