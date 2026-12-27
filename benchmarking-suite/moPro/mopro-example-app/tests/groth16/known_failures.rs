pub fn allow(
    result: Result<String, String>,
    known: Option<&(&str, &str)>,
) -> Result<String, String> {
    match (result, known) {
        (Ok(_), Some((listed, _))) => {
            Err(format!("it works now: delete {listed} from KNOWN_FAILURES"))
        }
        (Err(failure), Some((_, expected))) if failure.contains(expected) => {
            Ok(format!("KNOWN FAILURE {failure}"))
        }
        (result, _) => result,
    }
}
