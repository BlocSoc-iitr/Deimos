//! ProveKit proving backend. Enabled via the `provekit` feature flag.
#![cfg_attr(not(feature = "provekit"), allow(unused_variables))]

#[cfg(not(feature = "provekit"))]
use crate::error::switched_off;
#[cfg(feature = "provekit")]
use provekit_wrapper::{prove, verify};

/// Error type for the ProveKit backend.
#[derive(uniffi::Error, thiserror::Error, Debug)]
pub enum ProveKitError {
    /// Proof generation failed.
    #[error("Failed to prove: {0}")]
    ProveError(String),
    /// Proof verification failed.
    #[error("Failed to verify: {0}")]
    VerifyError(String),
}

/// Output of a ProveKit proof generation call.
#[derive(uniffi::Record, Clone)]
pub struct ProveKitProofOutput {
    /// Serialized proof bytes.
    pub proof: Vec<u8>,
}

/// Output of a ProveKit proof verification call.
#[derive(uniffi::Record, Clone)]
pub struct ProveKitVerifyOutput {
    /// Whether the proof is valid.
    pub is_valid: bool,
}

/// Generates a ProveKit proof using a compiled prover key.
///
/// # Arguments
/// - `prover_path`: path to the `.pkp` prover key file
/// - `input_toml`: TOML-encoded circuit inputs
///
/// # Returns
/// `Ok(ProveKitProofOutput)` with serialized proof, or a `ProveKitError`.
#[uniffi::export]
pub fn provekit_prove(
    prover_path: String,
    input_toml: String,
) -> Result<ProveKitProofOutput, ProveKitError> {
    #[cfg(not(feature = "provekit"))]
    return switched_off("ProveKit").map_err(ProveKitError::ProveError);
    #[cfg(feature = "provekit")]
    {
        let proof = prove(&prover_path, &input_toml)
            .map_err(|e| ProveKitError::ProveError(format!("{:?}", e)))?;
        Ok(ProveKitProofOutput { proof })
    }
}

/// Verifies a ProveKit proof using a compiled verifier key.
///
/// # Arguments
/// - `verifier_path`: path to the `.pkv` verifier key file
/// - `proof`: serialized proof bytes produced by `provekit_prove`
///
/// # Returns
/// `Ok(ProveKitVerifyOutput)` with validation result, or a `ProveKitError`.
#[uniffi::export]
pub fn provekit_verify(
    verifier_path: String,
    proof: Vec<u8>,
) -> Result<ProveKitVerifyOutput, ProveKitError> {
    #[cfg(not(feature = "provekit"))]
    return switched_off("ProveKit").map_err(ProveKitError::VerifyError);
    #[cfg(feature = "provekit")]
    {
        let is_valid = verify(&verifier_path, &proof)
            .map_err(|e| ProveKitError::VerifyError(format!("{:?}", e)))?;
        Ok(ProveKitVerifyOutput { is_valid })
    }
}

#[cfg(all(test, feature = "provekit"))]
mod tests {
    use super::*;
    use std::path::PathBuf;

    #[test]
    fn test_provekit_prove_verify_mimc() {
        let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
        let pkp_path = manifest_dir.join("test-vectors/provekit/mimc_field_1.pkp");
        let pkv_path = manifest_dir.join("test-vectors/provekit/mimc_field_1.pkv");

        assert!(pkp_path.exists(), "Prover key not found at {:?}", pkp_path);
        assert!(
            pkv_path.exists(),
            "Verifier key not found at {:?}",
            pkv_path
        );

        let input_toml = r#"
            input = ["123"]
        "#
        .to_string();

        println!("Generating ProveKit proof...");
        let prove_result = provekit_prove(pkp_path.to_string_lossy().to_string(), input_toml);
        assert!(
            prove_result.is_ok(),
            "Proving failed: {:?}",
            prove_result.err()
        );

        let proof_output = prove_result.unwrap();
        println!("Proof generated. Size: {} bytes", proof_output.proof.len());

        let verify_result =
            provekit_verify(pkv_path.to_string_lossy().to_string(), proof_output.proof);
        assert!(
            verify_result.is_ok(),
            "Verification failed: {:?}",
            verify_result.err()
        );
        assert!(verify_result.unwrap().is_valid, "Proof should be valid");
    }
}
