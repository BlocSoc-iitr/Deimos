use std::{process::ExitCode, time::Instant};

pub fn add(results: &mut Vec<(String, String)>, name: &str, line: String) {
    println!("{name:<32} {line}");
    results.push((name.to_string(), line));
}

pub fn finish(results: &[(String, String)], start: Instant) -> ExitCode {
    let failed: Vec<&str> = results
        .iter()
        .filter(|(_, line)| line.starts_with("FAIL"))
        .map(|(name, _)| name.as_str())
        .collect();
    println!(
        "\n{} run: {} passed, {} failed, in {:.1}s",
        results.len(),
        results.len() - failed.len(),
        failed.len(),
        start.elapsed().as_secs_f64()
    );
    if failed.is_empty() {
        ExitCode::SUCCESS
    } else {
        println!("failed: {}", failed.join(", "));
        ExitCode::FAILURE
    }
}
