//! Groth16 (Arkworks-based) proving backend.
//!
//! This module wraps the `circom-prover` crate to provide Groth16 proof generation
//! and verification for circuits compiled with Circom. Enabled via the `groth16` feature flag.
#![cfg_attr(not(feature = "groth16"), allow(unused_variables))]

#[cfg(feature = "groth16")]
mod circuits;
#[cfg(feature = "groth16")]
mod convert;

use crate::MoproError;
#[cfg(not(feature = "groth16"))]
use crate::error::switched_off;
#[cfg(feature = "groth16")]
use circom_prover::{
    CircomProver,
    prover::circom::{CURVE_BLS12_381, CURVE_BN254, Proof as CircomProverProof},
};

/// The result of a Groth16 proof generation, containing the proof and public inputs.
#[derive(Debug, Clone, uniffi::Record)]
pub struct Groth16ProofResult {
    /// The Groth16 proof.
    pub proof: Groth16Proof,
    /// The public inputs as string-encoded field elements.
    pub inputs: Vec<String>,
}

/// A Groth16 proof in G1/G2 representation.
#[derive(Debug, Clone, Default, uniffi::Record)]
pub struct Groth16Proof {
    /// First G1 element (A).
    pub a: G1,
    /// G2 element (B).
    pub b: G2,
    /// Second G1 element (C).
    pub c: G1,
    /// Proof protocol identifier (e.g. "groth16").
    pub protocol: String,
    /// Elliptic curve identifier (e.g. "bn254").
    pub curve: String,
}

/// A point on a G1 elliptic curve group, represented as string-encoded coordinates.
#[derive(Debug, Clone, Default, uniffi::Record)]
pub struct G1 {
    /// X coordinate.
    pub x: String,
    /// Y coordinate.
    pub y: String,
    /// Z coordinate (projective).
    pub z: String,
}

/// A point on a G2 elliptic curve group, represented as string-encoded coordinate pairs.
#[derive(Debug, Clone, Default, uniffi::Record)]
pub struct G2 {
    /// X coordinates (degree-2 extension field).
    pub x: Vec<String>,
    /// Y coordinates (degree-2 extension field).
    pub y: Vec<String>,
    /// Z coordinates (projective, degree-2 extension field).
    pub z: Vec<String>,
}

/// Selects the proof backend library for Groth16 proof generation.
#[derive(Debug, Clone, Default, uniffi::Enum)]
pub enum ProofLib {
    /// Use the Arkworks Rust library (default).
    #[default]
    Arkworks,
    /// Use the Rapidsnark C++ library.
    Rapidsnark,
}

/// Generates a Groth16 proof for a Circom circuit.
///
/// # Arguments
/// - `zkey_path`: path to the `.zkey` proving key file
/// - `circuit_inputs`: JSON-encoded circuit inputs
/// - `proof_lib`: which backend library to use (Arkworks or Rapidsnark)
///
/// # Returns
/// `Ok(Groth16ProofResult)` containing the proof and public inputs, or a `MoproError`.
#[uniffi::export]
pub fn generate_groth16_proof(
    zkey_path: String,
    circuit_inputs: String,
    proof_lib: ProofLib,
) -> Result<Groth16ProofResult, MoproError> {
    #[cfg(not(feature = "groth16"))]
    return switched_off("Groth16").map_err(MoproError::Groth16Error);
    #[cfg(feature = "groth16")]
    {
        let name = std::path::Path::new(zkey_path.as_str())
            .file_name()
            .ok_or_else(|| {
                MoproError::Groth16Error("failed to parse file name from zkey_path".to_string())
            })?;

        let witness_fn = circuits::witness_fn(name.to_str().ok_or_else(|| {
            MoproError::Groth16Error("zkey file name contains invalid UTF-8".to_string())
        })?)
        .ok_or_else(|| {
            MoproError::Groth16Error(format!("Unknown ZKEY: {}", name.to_string_lossy()))
        })?;

        let ret = CircomProver::prove(proof_lib.into(), witness_fn, circuit_inputs, zkey_path)
            .map_err(|e| MoproError::Groth16Error(format!("Generate Proof error: {}", e)))?;

        let (proof, pub_inputs) = match ret.proof.curve.as_ref() {
            CURVE_BN254 | CURVE_BLS12_381 => (ret.proof.into(), ret.pub_inputs.into()),
            _ => {
                return Err(MoproError::Groth16Error(format!(
                    "Unsupported curve: {}",
                    ret.proof.curve
                )));
            }
        };

        Ok(Groth16ProofResult {
            proof,
            inputs: pub_inputs,
        })
    }
}

/// Verifies a Groth16 proof for a Circom circuit.
///
/// # Arguments
/// - `zkey_path`: path to the `.zkey` proving key file
/// - `proof_result`: the proof and public inputs to verify
/// - `proof_lib`: which backend library was used to generate the proof
///
/// # Returns
/// `Ok(true)` if the proof is valid, `Err(MoproError)` on failure.
#[uniffi::export]
pub fn verify_groth16_proof(
    zkey_path: String,
    proof_result: Groth16ProofResult,
    proof_lib: ProofLib,
) -> Result<bool, MoproError> {
    #[cfg(not(feature = "groth16"))]
    return switched_off("Groth16").map_err(MoproError::Groth16Error);
    #[cfg(feature = "groth16")]
    {
        let chosen_proof_lib = proof_lib.into();
        let proof: CircomProverProof = proof_result.proof.try_into().map_err(|e: MoproError| e)?;
        CircomProver::verify(
            chosen_proof_lib,
            circom_prover::prover::CircomProof {
                proof,
                pub_inputs: proof_result.inputs.into(),
            },
            zkey_path,
        )
        .map_err(|e| MoproError::Groth16Error(format!("Verification error: {}", e)))
    }
}
