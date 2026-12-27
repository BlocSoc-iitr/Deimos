mod hashes;

use std::{fs, path::Path};

const KNOWN_FAILURES: [(&str, &str); 1] = [("anemoi", "#172")];

pub fn input_values(flutter: &Path, input: &str) -> Result<Vec<String>, String> {
    let json =
        fs::read_to_string(flutter.join(input)).map_err(|e| format!("cannot read {input}: {e}"))?;
    hashes::input_values(&json).map_err(|e| format!("{input}: {e}"))
}

pub fn check(
    circuits: &str,
    family: &str,
    values: &[String],
    public_signals: &[String],
) -> Result<String, String> {
    let hash = hashes::hash(circuits, family, values)?;
    let public_input = if circuits == "circom" { values } else { &[] };
    if public_signals.len() != hash.len() + public_input.len()
        || public_signals[hash.len()..] != *public_input
    {
        return Err("the public signals are not the hash followed by the public input".to_string());
    }
    let matches = public_signals[..hash.len()] == hash[..];
    let known = KNOWN_FAILURES.iter().find(|(known, _)| *known == family);
    match (matches, known) {
        (true, None) => Ok("PASS".to_string()),
        (false, None) => Err("wrong hash".to_string()),
        (false, Some((_, issue))) => Ok(format!("KNOWN FAILURE {issue}: wrong hash")),
        (true, Some((_, issue))) => Err(format!(
            "the hash is right now ({issue}): delete {family} from KNOWN_FAILURES"
        )),
    }
}
