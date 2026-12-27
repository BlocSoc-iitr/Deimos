use std::{env, process::ExitCode, time::Instant};

pub fn add(results: &mut Vec<(String, String)>, name: &str, line: String) {
    println!("{name:<32} {line}");
    results.push((name.to_string(), line));
}

pub fn finish(results: &[(String, String)], start: Instant) -> ExitCode {
    let names = |outcome: &str| -> Vec<&str> {
        results
            .iter()
            .filter(|(_, line)| line.starts_with(outcome))
            .map(|(name, _)| name.as_str())
            .collect()
    };
    let not_compared = names("PASS, hash not compared");
    let known = names("KNOWN FAILURE");
    let failed = names("FAIL");
    println!(
        "\n{} run: {} passed, {} passed without comparing the hash, {} known failures, {} failed, in {:.1}s",
        results.len(),
        results.len() - failed.len() - known.len() - not_compared.len(),
        not_compared.len(),
        known.len(),
        failed.len(),
        start.elapsed().as_secs_f64()
    );
    let on_github = env::var_os("GITHUB_ACTIONS").is_some();
    let failed_title = if on_github {
        "::error::failed"
    } else {
        "failed"
    };
    for (title, names) in [
        ("hash not compared", &not_compared),
        ("known failures", &known),
        (failed_title, &failed),
    ] {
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
