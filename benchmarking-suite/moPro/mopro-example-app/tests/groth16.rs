#[path = "groth16/reference.rs"]
mod reference;
#[path = "groth16/zkey.rs"]
mod zkey;

use mopro_example_app::{ProofLib, generate_groth16_proof, verify_groth16_proof};
use num_bigint::BigUint;
use std::{
    env, fs,
    path::{Path, PathBuf},
    process::{Command, ExitCode},
    time::Instant,
};

struct Case {
    system: String,
    zkey: String,
    input: String,
}

impl Case {
    fn circuit(&self) -> &str {
        Path::new(&self.zkey).file_stem().unwrap().to_str().unwrap()
    }

    fn name(&self) -> String {
        format!("{}/{}", self.circuit(), self.system)
    }
}

fn flutter() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("flutter")
}

/// Each case runs in a child process, so a crash in native code fails that case only.
fn main() -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    match args.as_slice() {
        [flag, system, zkey, input] if flag == "--case" => {
            let case = Case {
                system: system.clone(),
                zkey: zkey.clone(),
                input: input.clone(),
            };
            match check(&case) {
                Ok(line) => {
                    println!("{line}");
                    ExitCode::SUCCESS
                }
                Err(reason) => {
                    println!("FAIL {reason}");
                    ExitCode::FAILURE
                }
            }
        }
        [] => run(None),
        [only] => run(Some(only)),
        _ => {
            eprintln!("usage: groth16 [circuit | circuit/system]");
            ExitCode::FAILURE
        }
    }
}

fn app_cases() -> Vec<Case> {
    let dart = env::var("DART").unwrap_or_else(|_| "dart".to_string());
    let output = Command::new(&dart)
        .arg("tool/groth16_circuits.dart")
        .current_dir(flutter())
        .output()
        .unwrap_or_else(|e| panic!("cannot run `{dart}` (put it on PATH or set $DART): {e}"));
    assert!(
        output.status.success(),
        "listing the app's circuits failed:\n{}",
        String::from_utf8_lossy(&output.stderr)
    );
    let cases: Vec<Case> = String::from_utf8(output.stdout)
        .unwrap()
        .lines()
        .map(|line| {
            let [system, zkey, input] = line.split('\t').collect::<Vec<_>>()[..] else {
                panic!("unexpected line from the circuit list: {line}");
            };
            Case {
                system: system.to_string(),
                zkey: zkey.to_string(),
                input: input.to_string(),
            }
        })
        .collect();
    assert!(!cases.is_empty(), "the app lists no Groth16 circuits");
    cases
}

fn run(only: Option<&String>) -> ExitCode {
    let mut cases = app_cases();
    if let Some(only) = only {
        cases.retain(|case| case.circuit() == only || case.name() == *only);
        if cases.is_empty() {
            eprintln!("no Groth16 circuit in the app is called {only}");
            return ExitCode::FAILURE;
        }
    }

    let start = Instant::now();
    let mut failed = Vec::new();
    let mut known = Vec::new();
    for case in &cases {
        let line = run_in_child(case);
        println!("{:<32} {line}", case.name());
        if line.starts_with("FAIL") {
            failed.push(case.name());
        } else if line.starts_with("KNOWN FAILURE") {
            known.push(case.name());
        }
    }

    println!(
        "\n{} run: {} passed, {} known failures, {} failed, in {:.1}s",
        cases.len(),
        cases.len() - failed.len() - known.len(),
        known.len(),
        failed.len(),
        start.elapsed().as_secs_f64()
    );
    for (title, names) in [("known failures", &known), ("failed", &failed)] {
        if !names.is_empty() {
            println!("{title}: {}", names.join(", "));
        }
    }
    if failed.is_empty() {
        ExitCode::SUCCESS
    } else {
        ExitCode::FAILURE
    }
}

fn run_in_child(case: &Case) -> String {
    let output = Command::new(env::current_exe().unwrap())
        .args(["--case", &case.system, &case.zkey, &case.input])
        .output()
        .unwrap();
    let stdout = String::from_utf8_lossy(&output.stdout);
    let last = stdout.lines().last().unwrap_or_default();
    let passed = last == "PASS" || last.starts_with("KNOWN FAILURE");
    if (output.status.success() && passed) || last.starts_with("FAIL ") {
        return last.to_string();
    }
    let stderr = String::from_utf8_lossy(&output.stderr);
    let mut tail: Vec<&str> = stderr
        .lines()
        .filter(|line| !line.is_empty() && !line.starts_with("note:"))
        .rev()
        .take(3)
        .collect();
    tail.reverse();
    format!("FAIL crashed ({}): {}", output.status, tail.join(" | "))
}

fn check(case: &Case) -> Result<String, String> {
    let zkey_path = flutter().join(&case.zkey);
    zkey::check(&zkey_path)?;
    let zkey = zkey_path.to_str().unwrap().to_string();

    let json = fs::read_to_string(flutter().join(&case.input))
        .map_err(|e| format!("cannot read {}: {e}", case.input))?;
    let values = reference::input_values(&json).map_err(|e| format!("{}: {e}", case.input))?;
    let inputs = serde_json::json!({ "in": values }).to_string();

    let (family, _) = case.circuit().rsplit_once('_').unwrap();

    let proof_lib = || match case.system.as_str() {
        "arkworks" => ProofLib::Arkworks,
        "rapidsnark" => ProofLib::Rapidsnark,
        other => panic!("unknown system {other}"),
    };
    let mut result = generate_groth16_proof(zkey.clone(), inputs, proof_lib())
        .map_err(|e| format!("no proof: {e:?}"))?;
    let known_failure = reference::check(family, &values, &result.inputs)?;

    let verified = verify_groth16_proof(zkey.clone(), result.clone(), proof_lib())
        .map_err(|e| format!("verification failed: {e:?}"))?;
    if !verified {
        return Err("the proof does not verify".to_string());
    }
    result.inputs[0] = (result.inputs[0].parse::<BigUint>().unwrap() + 1u8).to_string();
    let tampered = verify_groth16_proof(zkey, result, proof_lib())
        .map_err(|e| format!("verification of a changed hash failed: {e:?}"))?;
    if tampered {
        return Err("a proof with a changed hash is accepted".to_string());
    }

    Ok(known_failure.map_or("PASS".to_string(), |reason| {
        format!("KNOWN FAILURE {reason}")
    }))
}
