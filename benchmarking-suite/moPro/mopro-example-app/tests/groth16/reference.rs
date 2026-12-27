mod hashes;
pub use hashes::input_values;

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
    if public_signals[..hash.len()] != hash[..] {
        return Err("wrong hash".to_string());
    }
    Ok("PASS".to_string())
}
