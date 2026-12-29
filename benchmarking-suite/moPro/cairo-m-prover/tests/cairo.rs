#[path = "../../mopro-example-app/tests/groth16/cases.rs"]
mod cases;

use cairo_m_common::{InputValue, Program, abi_codec::CairoMValue};
use cairo_m_compiler::{CompilerOptions, compile_cairo};
use cairo_m_prover::{prove, verify};
use cairo_m_prover_core::Proof;
use cairo_m_runner::{RunnerOptions, run_cairo_program};
use cases::reference;
use std::{fs, path::Path, process::ExitCode, sync::Arc};
use stwo_prover::core::{
    fields::{m31::M31, qm31::QM31},
    vcs::blake2_merkle::Blake2sMerkleHasher,
};

const HASH_NOT_COMPARED: [&str; 2] = ["mimc", "rescue_prime"];

fn main() -> ExitCode {
    cases::main("cairo", check)
}

fn check(case: &[String]) -> Result<String, String> {
    let (program, _) = case[0].split_once('/').unwrap();
    check_program(program, case).map(|()| {
        if HASH_NOT_COMPARED.contains(&program) {
            "PASS, hash not compared: no independent implementation".to_string()
        } else {
            "PASS".to_string()
        }
    })
}

fn check_program(program: &str, case: &[String]) -> Result<(), String> {
    let [name, path, entrypoint, args, input] = case else {
        panic!("unexpected line from the circuit list: {case:?}");
    };
    let path = cases::app_file(path)?;
    let json = fs::read_to_string(&path).unwrap();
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

    if !HASH_NOT_COMPARED.contains(&program) {
        let hash: Vec<String> = run.return_values.iter().map(number).collect();
        let part_of_the_input = name.ends_with(|c: char| c.is_ascii_digit());
        let family = if part_of_the_input { name } else { program };
        reference::check("cairo", family, &cases::input_values(input)?, &hash)?;
    }

    let bytes = prove(&json, args, entrypoint).map_err(|e| format!("no proof: {e:?}"))?;
    let mut proof: Proof<Blake2sMerkleHasher> = bincode::deserialize(&bytes).unwrap();
    let end = proof.public_data.final_registers.clone();
    let stated_input = proof.public_data.public_memory.get_input_values();
    let stated_output = proof.public_data.public_memory.get_output_values();
    let (_, value, _) = proof.public_data.public_memory.output[0].as_mut().unwrap();
    *value += M31::from(1);
    let changed = bincode::serialize(&proof).unwrap();
    cases::check_verification(bytes, changed, |proof| match verify(&proof) {
        Err(e) if e.to_string() == "Failed to verify proof" => Ok(false),
        other => other,
    })?;
    if end != run.vm.state {
        return Err("the proof leaves out the end of the run".to_string());
    }
    let returned: Vec<_> = run.return_values.iter().flat_map(cells).collect();
    if stated_output != returned {
        return Err("the proof does not state the hash that the program returned".to_string());
    }
    let InputValue::Number(length) = values[1] else {
        panic!("no length after the message: {args}");
    };
    if stated_input[1] != Some(M31::from(length as u32).into()) {
        return Err("the proof does not state the length of the message".to_string());
    }
    Ok(())
}

fn compile(program: &str) -> Result<Arc<Program>, String> {
    let file = format!("{program}.cm");
    let path = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../frameworks/cairo-m/circuits")
        .join(&file);
    let source =
        fs::read_to_string(&path).map_err(|e| format!("cannot read {}: {e}", path.display()))?;
    let compiled = compile_cairo(source, file.clone(), CompilerOptions::default())
        .map_err(|e| format!("{file} does not compile: {e:?}"))?;
    Ok(compiled.program)
}

fn number(value: &CairoMValue) -> String {
    match value {
        CairoMValue::Felt(number) => number.0.to_string(),
        CairoMValue::U32(number) => number.to_string(),
        other => panic!("unexpected value in a hash: {other:?}"),
    }
}

fn cells(value: &CairoMValue) -> Vec<Option<QM31>> {
    let cells = match value {
        CairoMValue::Felt(number) => vec![*number],
        CairoMValue::U32(number) => vec![M31::from(number & 0xffff), M31::from(number >> 16)],
        other => panic!("unexpected value in a hash: {other:?}"),
    };
    cells.into_iter().map(|cell| Some(cell.into())).collect()
}
