use mopro_example_app::*;
use std::fmt::Display;

fn check<T, E: Display>(system: &str, result: Result<T, E>) {
    let error = result.err().expect("it answers").to_string();
    assert!(
        error.contains(&format!("{system} is switched off")),
        "{error}"
    );
}

#[test]
#[cfg_attr(feature = "groth16", ignore = "it is on")]
fn groth16_says_that_it_is_off() {
    let proof = || Groth16ProofResult {
        proof: Groth16Proof::default(),
        inputs: vec![],
    };
    let text = String::new;
    check(
        "Groth16",
        generate_groth16_proof(text(), text(), ProofLib::Arkworks),
    );
    check(
        "Groth16",
        verify_groth16_proof(text(), proof(), ProofLib::Arkworks),
    );
    check("Groth16", generate_rapidsnark_proof(text(), text()));
    check("Groth16", verify_rapidsnark_proof(text(), proof()));
}

#[test]
#[cfg_attr(feature = "barretenberg", ignore = "it is on")]
fn barretenberg_says_that_it_is_off() {
    let text = String::new;
    check(
        "Barretenberg",
        get_barretenberg_verification_key(text(), None, false, false),
    );
    check(
        "Barretenberg",
        generate_barretenberg_proof(text(), None, vec![], false, vec![], false),
    );
    check(
        "Barretenberg",
        verify_barretenberg_proof(text(), vec![], false, vec![], false),
    );
}

#[test]
#[cfg_attr(feature = "cairo_m", ignore = "it is on")]
fn cairo_m_says_that_it_is_off() {
    let text = String::new;
    check("Cairo-M", cairo_prove(text(), text(), text()));
    check("Cairo-M", cairo_verify(vec![]));
}

#[test]
#[cfg_attr(feature = "provekit", ignore = "it is on")]
fn provekit_says_that_it_is_off() {
    let text = String::new;
    check("ProveKit", provekit_prove(text(), text()));
    check("ProveKit", provekit_verify(text(), vec![]));
}

#[test]
#[cfg_attr(feature = "risc0", ignore = "it is on")]
fn risc_zero_says_that_it_is_off() {
    check("RISC Zero", risc0_prove(vec![]));
    check("RISC Zero", risc0_verify(vec![]));
}
