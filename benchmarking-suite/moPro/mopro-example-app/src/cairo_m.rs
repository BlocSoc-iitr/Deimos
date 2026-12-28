//! Cairo-M (Stwo STARKs) proving backend. Enabled via the `cairo_m` feature flag.
#![cfg_attr(not(feature = "cairo_m"), allow(unused_variables))]

#[cfg(not(feature = "cairo_m"))]
use crate::error::switched_off;
#[cfg(feature = "cairo_m")]
use cairo_m_prover::{prove, verify};

/// Error type for the Cairo-M (Stwo STARKs) backend.
#[derive(uniffi::Error, thiserror::Error, Debug)]
pub enum CairoError {
    /// Proof generation failed.
    #[error("Failed to prove: {0}")]
    ProveError(String),
    /// Proof verification failed.
    #[error("Failed to verify: {0}")]
    VerifyError(String),
    /// Proof serialization or deserialization failed.
    #[error("Serialization error: {0}")]
    SerializeError(String),
}

/// Output of a Cairo-M proof generation call.
#[derive(uniffi::Record, Clone)]
pub struct CairoProofOutput {
    /// Serialized proof bytes.
    pub proof: Vec<u8>,
}

/// Output of a Cairo-M proof verification call.
#[derive(uniffi::Record, Clone)]
pub struct CairoVerifyOutput {
    /// Whether the proof is valid.
    pub is_valid: bool,
}

/// Generates a Cairo-M STARK proof for a compiled Cairo program.
///
/// # Arguments
/// - `program_json`: JSON-encoded Cairo-M program
/// - `inputs_json`: JSON-encoded program inputs
///
/// # Returns
/// `Ok(CairoProofOutput)` with serialized proof, or a `CairoError`.
#[uniffi::export]
pub fn cairo_prove(
    program_json: String,
    inputs_json: String,
    entrypoint: String,
) -> Result<CairoProofOutput, CairoError> {
    #[cfg(not(feature = "cairo_m"))]
    return switched_off("Cairo-M").map_err(CairoError::ProveError);
    #[cfg(feature = "cairo_m")]
    {
        let proof = prove(&program_json, &inputs_json, &entrypoint)
            .map_err(|e| CairoError::ProveError(e.to_string()))?;
        Ok(CairoProofOutput { proof })
    }
}

/// Verifies a Cairo-M STARK proof.
///
/// # Arguments
/// - `proof`: serialized proof bytes produced by `cairo_prove`
///
/// # Returns
/// `Ok(CairoVerifyOutput)` with validation result, or a `CairoError`.
#[uniffi::export]
pub fn cairo_verify(proof: Vec<u8>) -> Result<CairoVerifyOutput, CairoError> {
    #[cfg(not(feature = "cairo_m"))]
    return switched_off("Cairo-M").map_err(CairoError::VerifyError);
    #[cfg(feature = "cairo_m")]
    {
        let is_valid = verify(&proof).map_err(|e| CairoError::VerifyError(e.to_string()))?;
        Ok(CairoVerifyOutput { is_valid })
    }
}

#[cfg(all(test, feature = "cairo_m"))]
mod tests {
    use super::*;
    use std::fs;

    #[test]
    fn test_cairo_prove_verify_sha256() {
        let inputs_json = r#"[
            [1633837952, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 24],
            1
        ]"#
        .to_string();

        let program_json = fs::read_to_string("flutter/assets/cairo-m/cairo_sha256.json")
            .expect("Failed to read cairo_sha256.json");

        println!("Generating proof...");
        let prove_result = cairo_prove(program_json, inputs_json, "sha256_hash".to_string());
        if let Err(e) = &prove_result {
            println!("Proving failed: {:?}", e);
        }
        assert!(prove_result.is_ok(), "Proving should succeed");

        let proof_output = prove_result.unwrap();
        println!("Proof generated. Size: {} bytes", proof_output.proof.len());

        let verify_result = cairo_verify(proof_output.proof);
        assert!(
            verify_result.is_ok(),
            "Verification should succeed: {:?}",
            verify_result.err()
        );
        assert!(verify_result.unwrap().is_valid, "Proof should be valid");
    }
}
