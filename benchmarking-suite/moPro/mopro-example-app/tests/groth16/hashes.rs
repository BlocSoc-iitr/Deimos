use serde::Deserialize;
use std::collections::HashMap;

#[derive(Deserialize)]
struct Recorded {
    input: Vec<String>,
    #[serde(flatten)]
    answers: HashMap<String, HashMap<String, Vec<String>>>,
}

pub fn input_values(json: &str) -> serde_json::Result<Vec<String>> {
    #[derive(Deserialize)]
    struct Input {
        r#in: Vec<String>,
    }
    serde_json::from_str(json).map(|input: Input| input.r#in)
}

/// The hash from circuit-tests/references.mjs. `circuits` is "circom" or "noir": a name such as
/// poseidon stands for another hash in each.
pub fn hash(circuits: &str, family: &str, values: &[String]) -> Result<Vec<String>, String> {
    let recorded: Vec<Recorded> = serde_json::from_str(include_str!(
        "../../../../frameworks/circuit-tests/app-hashes.json"
    ))
    .unwrap();
    recorded
        .into_iter()
        .find(|recorded| recorded.input == values)
        .and_then(|mut recorded| recorded.answers.get_mut(circuits)?.remove(family))
        .ok_or_else(|| {
            format!(
                "no {family} hash is recorded for {values:?}: run `node record.mjs` in \
                 frameworks/circuit-tests"
            )
        })
}

#[cfg(test)]
mod tests {
    #[test]
    fn an_input_file_that_is_not_an_object_is_an_error() {
        for json in [r#"["1", "2"]"#, r#""1""#, "1"] {
            assert!(super::input_values(json).is_err(), "{json}");
        }
    }

    #[test]
    fn an_input_without_a_recorded_hash_is_an_error_that_shows_it() {
        for (family, value) in [("sha256", "256"), ("poseidon", "12x")] {
            let error = super::hash("circom", family, &[value.to_string()]).unwrap_err();
            assert!(error.contains(value), "{family}: {error}");
        }
    }
}
