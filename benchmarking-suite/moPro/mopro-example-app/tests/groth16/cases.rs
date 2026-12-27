#[path = "reference.rs"]
pub mod reference;
mod report;
mod zkey;

use mopro_example_app::MoproError;
use std::{
    env, fs,
    path::{Path, PathBuf},
    process::{Command, ExitCode},
    time::Instant,
};

fn flutter() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("flutter")
}

pub fn app_file(path: &str) -> Result<String, String> {
    let path = flutter().join(path);
    zkey::check(&path)?;
    Ok(path.to_str().unwrap().to_string())
}

pub fn input_values(input: &str) -> Result<Vec<String>, String> {
    let json = fs::read_to_string(flutter().join(input))
        .map_err(|e| format!("cannot read {input}: {e}"))?;
    reference::input_values(&json).map_err(|e| format!("{input}: {e}"))
}

pub fn check_verification<P>(
    proof: P,
    with_another_hash: P,
    verify: impl Fn(P) -> Result<bool, MoproError>,
) -> Result<(), String> {
    if !verify(proof).map_err(|e| format!("verification failed: {e:?}"))? {
        return Err("the proof does not verify".to_string());
    }
    if verify(with_another_hash)
        .map_err(|e| format!("verification of a changed hash failed: {e:?}"))?
    {
        return Err("a proof with a changed hash is accepted".to_string());
    }
    Ok(())
}

/// Each case runs in a child process, so a crash in native code fails that case only.
pub fn main(system: &str, check: fn(&[String]) -> Result<String, String>) -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    match args.as_slice() {
        [flag, case @ ..] if flag == "--case" => match check(case) {
            Ok(line) => {
                println!("{line}");
                ExitCode::SUCCESS
            }
            Err(reason) => {
                println!("FAIL {reason}");
                ExitCode::FAILURE
            }
        },
        [] => run(system, None),
        [only] => run(system, Some(only)),
        _ => {
            eprintln!("usage: {system} [name of one case]");
            ExitCode::FAILURE
        }
    }
}

fn app_cases(system: &str) -> Vec<Vec<String>> {
    let dart = env::var("DART").unwrap_or_else(|_| "dart".to_string());
    let output = Command::new(&dart)
        .arg(format!("tool/{system}_circuits.dart"))
        .current_dir(flutter())
        .output()
        .unwrap_or_else(|e| panic!("cannot run `{dart}` (put it on PATH or set $DART): {e}"));
    assert!(
        output.status.success(),
        "listing the app's circuits failed:\n{}",
        String::from_utf8_lossy(&output.stderr)
    );
    let cases: Vec<Vec<String>> = String::from_utf8(output.stdout)
        .unwrap()
        .lines()
        .map(|line| line.split('\t').map(String::from).collect())
        .collect();
    assert!(!cases.is_empty(), "the app lists no {system} circuits");
    cases
}

fn run(system: &str, only: Option<&String>) -> ExitCode {
    let mut cases = app_cases(system);
    if let Some(only) = only {
        cases.retain(|case| case[0] == *only || case[0].split('/').next() == Some(only));
        if cases.is_empty() {
            eprintln!("no {system} circuit in the app is called {only}");
            return ExitCode::FAILURE;
        }
    }

    let start = Instant::now();
    let mut results = Vec::new();
    for case in &cases {
        report::add(&mut results, &case[0], run_in_child(case));
    }
    report::finish(&results, start)
}

fn run_in_child(case: &[String]) -> String {
    let output = Command::new(env::current_exe().unwrap())
        .arg("--case")
        .args(case)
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
