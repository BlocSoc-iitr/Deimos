//! Proves and verifies every IMP1 circuit of the app on an Android phone or
//! emulator, and checks each result against today's input.

mod reference;

use serde::Deserialize;
use std::{
    fs,
    io::Read,
    path::{Path, PathBuf},
    process::{Command, ExitCode},
    thread::sleep,
    time::{Duration, Instant},
};

const KNOWN_FAILURES: [(&str, &str); 1] = [("blake3", "#154")];

const APP: &str = "in.ac.iitr.blocsoc.deimos";
const ACTIVITY: &str = "com.example.mopro_flutter_example.MainActivity";
/// Written by flutter/tool/imp1_check.dart, relative to the app's data folder.
const RESULTS: &str = "files/imp1_check.jsonl";
/// Far longer than any proof takes: only a hang reaches it.
const HANG: Duration = Duration::from_secs(15 * 60);

/// One line of the results file.
#[derive(Deserialize)]
#[serde(untagged)]
enum Line {
    List { circuits: Vec<String> },
    Started { started: String },
    Finished { name: String, outcome: Outcome },
    Done { done: bool },
}

#[derive(Deserialize)]
#[serde(untagged)]
enum Outcome {
    #[serde(rename_all = "camelCase")]
    Proved {
        public_signals: Vec<String>,
        verified: bool,
        changed_proof_verified: bool,
    },
    Error {
        error: String,
    },
}

fn main() -> ExitCode {
    match run() {
        Ok(true) => ExitCode::SUCCESS,
        Ok(false) => ExitCode::FAILURE,
        Err(reason) => {
            eprintln!("{reason}");
            ExitCode::FAILURE
        }
    }
}

fn flutter() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../flutter")
}

fn command(program: &str, args: &[&str]) -> Result<String, String> {
    let output = Command::new(program)
        .args(args)
        .current_dir(flutter())
        .output()
        .map_err(|e| format!("cannot run `{program}` (is it on PATH?): {e}"))?;
    let stdout = String::from_utf8_lossy(&output.stdout).into_owned();
    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr);
        return Err(format!(
            "`{program} {}` failed:\n{stdout}{stderr}",
            args.join(" ")
        ));
    }
    Ok(stdout)
}

fn adb(args: &[&str]) -> Result<String, String> {
    command("adb", args)
}

fn check_zkeys() -> Result<(), String> {
    let folder = flutter().join("assets/groth16/zkey");
    let missing = || "no zkeys in the app: run `git lfs pull`".to_string();
    let mut zkeys = fs::read_dir(folder).map_err(|_| missing())?.peekable();
    zkeys.peek().ok_or_else(missing)?;
    for zkey in zkeys {
        let path = zkey.map_err(|e| e.to_string())?.path();
        let mut head = Vec::new();
        fs::File::open(&path)
            .and_then(|file| file.take(40).read_to_end(&mut head))
            .map_err(|e| format!("cannot read {}: {e}", path.display()))?;
        if head.starts_with(b"version https://git-lfs") {
            return Err(format!(
                "{} is a Git LFS pointer: run `git lfs pull`",
                path.display()
            ));
        }
    }
    Ok(())
}

fn install() -> Result<(), String> {
    println!("building the app...");
    command(
        "flutter",
        &[
            "build",
            "apk",
            "--debug",
            "--target-platform",
            "android-arm64",
            "--target",
            "tool/imp1_check.dart",
        ],
    )?;
    println!("installing it...");
    // IMP1 is arm64 only; an x86_64 emulator would otherwise not load it.
    adb(&[
        "install",
        "-r",
        "--abi",
        "arm64-v8a",
        "--no-incremental",
        "build/app/outputs/flutter-apk/app-debug.apk",
    ])?;
    Ok(())
}

fn stop() -> Result<(), String> {
    adb(&["shell", "am", "force-stop", APP]).map(drop)
}

fn start() -> Result<(), String> {
    let activity = format!("{APP}/{ACTIVITY}");
    adb(&["shell", "am", "start", "-W", "-n", &activity]).map(drop)
}

fn running() -> bool {
    // pidof fails when there is no such process.
    adb(&["shell", "pidof", APP]).is_ok()
}

/// The complete lines written so far.
fn read_results() -> Result<Vec<Line>, String> {
    let script = format!("run-as {APP} sh -c 'test ! -f {RESULTS} || cat {RESULTS}'");
    let text = adb(&["exec-out", &script])?;
    text.split_inclusive('\n')
        .filter(|line| line.ends_with('\n'))
        .map(|line| serde_json::from_str(line).map_err(|e| format!("{e} in {line}")))
        .collect()
}

fn run() -> Result<bool, String> {
    check_zkeys()?;
    install()?;
    stop()?;
    adb(&["shell", "run-as", APP, "rm", "-f", RESULTS])?;
    start()?;

    let mut circuits = Vec::new();
    // Circuits with a verdict, in the order they got it.
    let mut judged: Vec<(String, Verdict)> = Vec::new();
    let mut seen = 0;
    let mut seen_at_start = 0;
    let mut progress = Instant::now();
    loop {
        sleep(Duration::from_secs(2));
        // Asked first, so that a dead app's results are read complete.
        let alive = running();
        let lines = read_results()?;
        if lines.len() > seen {
            progress = Instant::now();
        }
        let mut current = None;
        let mut done = false;
        for (index, line) in lines.iter().enumerate() {
            match line {
                Line::List { circuits: list } => circuits.clone_from(list),
                Line::Started { started } => current = Some(started),
                Line::Finished { name, outcome } => {
                    current = None;
                    if index >= seen {
                        report(&mut judged, name, judge(name, outcome));
                    }
                }
                Line::Done { done: finished } => done = *finished,
            }
        }
        seen = lines.len();
        if done {
            break;
        }

        let hung = progress.elapsed() > HANG;
        if alive && !hung {
            continue;
        }
        let why = if hung { "hung" } else { "crashed the app" };
        if let Some(name) = current
            && !judged.iter().any(|(judged, _)| judged == name)
        {
            report(&mut judged, name, Verdict::Fail(why.to_string()));
        } else if seen == seen_at_start {
            // Starting again would end the same way.
            stop()?;
            return Err(format!(
                "the app {why} outside a proof: see `adb logcat -d`"
            ));
        }
        stop()?;
        seen_at_start = seen;
        progress = Instant::now();
        start()?;
    }
    stop()?;

    for name in &circuits {
        if !judged.iter().any(|(judged, _)| judged == name) {
            report(&mut judged, name, Verdict::Fail("no result".to_string()));
        }
    }
    let names = |wanted: fn(&Verdict) -> bool| -> Vec<&str> {
        judged
            .iter()
            .filter(|(_, verdict)| wanted(verdict))
            .map(|(name, _)| name.as_str())
            .collect()
    };
    let known = names(|v| matches!(v, Verdict::Known(_)));
    let failed = names(|v| matches!(v, Verdict::Fail(_)));
    println!(
        "\n{} circuits: {} passed, {} known failures, {} failed",
        judged.len(),
        judged.len() - known.len() - failed.len(),
        known.len(),
        failed.len()
    );
    for (title, names) in [("known failures", &known), ("failed", &failed)] {
        if !names.is_empty() {
            println!("{title}: {}", names.join(", "));
        }
    }
    Ok(!circuits.is_empty() && failed.is_empty())
}

enum Verdict {
    Pass,
    Known(String),
    Fail(String),
}

fn report(judged: &mut Vec<(String, Verdict)>, name: &str, verdict: Verdict) {
    let line = match &verdict {
        Verdict::Pass => "PASS".to_string(),
        Verdict::Known(reason) => format!("KNOWN FAILURE {reason}"),
        Verdict::Fail(reason) => format!("FAIL {reason}"),
    };
    println!("{name:<20} {line}");
    judged.push((name.to_string(), verdict));
}

fn judge(name: &str, outcome: &Outcome) -> Verdict {
    check(name, outcome).unwrap_or_else(Verdict::Fail)
}

fn input_values(json: &str) -> serde_json::Result<Vec<String>> {
    #[derive(Deserialize)]
    struct Input {
        r#in: Vec<String>,
    }
    serde_json::from_str(json).map(|input: Input| input.r#in)
}

fn check(name: &str, outcome: &Outcome) -> Result<Verdict, String> {
    let (public_signals, verified, changed_proof_verified) = match outcome {
        Outcome::Error { error } => return Err(error.clone()),
        Outcome::Proved {
            public_signals,
            verified,
            changed_proof_verified,
        } => (public_signals, *verified, *changed_proof_verified),
    };
    let (family, size) = name.rsplit_once('_').ok_or("unexpected circuit name")?;
    let folder = if size.ends_with('f') {
        "field_elements"
    } else {
        "bytes"
    };
    let input = format!("inputs/{folder}/input{size}.json");
    let json = fs::read_to_string(flutter().join(&input))
        .map_err(|e| format!("cannot read {input}: {e}"))?;
    let values = input_values(&json).map_err(|e| format!("{input}: {e}"))?;
    let hash = reference::hash(family, &values)?;

    if public_signals.len() != hash.len() + values.len()
        || public_signals[hash.len()..] != values[..]
    {
        return Err(format!(
            "public signals are not the hash followed by {input}: is the witness old?"
        ));
    }
    if !verified {
        return Err("the proof does not verify".to_string());
    }
    if changed_proof_verified {
        return Err("a changed proof is accepted".to_string());
    }

    let matches = public_signals[..hash.len()] == hash[..];
    let known = KNOWN_FAILURES.iter().find(|(known, _)| *known == family);
    match (matches, known) {
        (true, None) => Ok(Verdict::Pass),
        (false, None) => Err("wrong hash".to_string()),
        (false, Some((_, issue))) => Ok(Verdict::Known(format!("{issue}: wrong hash"))),
        (true, Some((_, issue))) => Err(format!(
            "the hash is right now ({issue}): delete {family} from KNOWN_FAILURES"
        )),
    }
}

#[cfg(test)]
mod tests {
    use super::input_values;

    #[test]
    fn an_input_file_that_is_not_an_object_is_an_error() {
        for json in [r#"["1", "2"]"#, r#""1""#, "1"] {
            assert!(input_values(json).is_err(), "{json}");
        }
    }
}
