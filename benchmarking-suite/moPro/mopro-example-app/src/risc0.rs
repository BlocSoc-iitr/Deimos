//! RISC Zero zkVM proving backend. Enabled via the `risc0` feature flag.
#![cfg_attr(not(feature = "risc0"), allow(unused_variables))]

#[cfg(not(feature = "risc0"))]
use crate::error::switched_off;
#[cfg(feature = "risc0")]
use methods::{RISC0_CIRCUIT_ELF, RISC0_CIRCUIT_ID};
#[cfg(feature = "risc0")]
use risc0_zkvm::{ExecutorEnv, Receipt, default_prover};

/// Error type for the RISC0 zkVM backend.
#[derive(uniffi::Error, thiserror::Error, Debug)]
pub enum Risc0Error {
    /// Proof generation failed.
    #[error("Failed to prove: {0}")]
    ProveError(String),
    /// Receipt serialization or deserialization failed.
    #[error("Failed to serialize receipt: {0}")]
    SerializeError(String),
    /// Proof verification failed.
    #[error("Failed to verify: {0}")]
    VerifyError(String),
}

/// Output of a RISC0 proof generation call.
#[derive(uniffi::Record, Clone)]
pub struct Risc0ProofOutput {
    /// Serialized RISC0 receipt bytes.
    pub receipt: Vec<u8>,
}

/// Output of a RISC0 proof verification call.
#[derive(uniffi::Record, Clone)]
pub struct Risc0VerifyOutput {
    /// Whether the proof is valid.
    pub is_valid: bool,
    pub output: Vec<u8>,
}

#[uniffi::export]
pub fn risc0_prove(message: Vec<u8>) -> Result<Risc0ProofOutput, Risc0Error> {
    #[cfg(not(feature = "risc0"))]
    return switched_off("RISC Zero").map_err(Risc0Error::ProveError);
    #[cfg(feature = "risc0")]
    {
        let env = ExecutorEnv::builder()
            .write_slice(&message)
            .build()
            .map_err(|e| {
                Risc0Error::ProveError(format!("Failed to build executor environment: {}", e))
            })?;

        let prover = default_prover();

        let prove_info = prover
            .prove(env, RISC0_CIRCUIT_ELF)
            .map_err(|e| Risc0Error::ProveError(format!("Failed to generate proof: {}", e)))?;

        let receipt = prove_info.receipt;

        let receipt_bytes = bincode::serialize(&receipt).map_err(|e| {
            Risc0Error::SerializeError(format!("Failed to serialize receipt: {}", e))
        })?;

        Ok(Risc0ProofOutput {
            receipt: receipt_bytes,
        })
    }
}

/// Verifies a RISC0 zkVM proof and extracts the journal output.
///
/// # Arguments
/// - `receipt_bytes`: serialized RISC0 receipt produced by `risc0_prove`
#[uniffi::export]
pub fn risc0_verify(receipt_bytes: Vec<u8>) -> Result<Risc0VerifyOutput, Risc0Error> {
    #[cfg(not(feature = "risc0"))]
    return switched_off("RISC Zero").map_err(Risc0Error::VerifyError);
    #[cfg(feature = "risc0")]
    {
        let receipt: Receipt = bincode::deserialize(&receipt_bytes).map_err(|e| {
            Risc0Error::SerializeError(format!("Failed to deserialize receipt: {}", e))
        })?;

        receipt
            .verify(RISC0_CIRCUIT_ID)
            .map_err(|e| Risc0Error::VerifyError(format!("Failed to verify receipt: {}", e)))?;

        Ok(Risc0VerifyOutput {
            is_valid: true,
            output: receipt.journal.bytes,
        })
    }
}
