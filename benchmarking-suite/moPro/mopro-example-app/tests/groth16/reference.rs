mod hashes;
pub use hashes::input_values;

pub fn check(family: &str, values: &[String], public_signals: &[String]) -> Result<String, String> {
    let hash = hashes::hash("circom", family, values)?;
    if public_signals.len() != hash.len() + values.len()
        || public_signals[hash.len()..] != values[..]
    {
        return Err(
            "the public signals are not the hash followed by the values in the input file"
                .to_string(),
        );
    }
    if public_signals[..hash.len()] != hash[..] {
        return Err("wrong hash".to_string());
    }
    Ok("PASS".to_string())
}
