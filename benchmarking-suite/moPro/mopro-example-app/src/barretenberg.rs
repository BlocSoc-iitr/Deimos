//! Barretenberg (Noir/UltraHonk) proving backend.
//!
//! This module wraps the `noir_rs` crate to provide UltraHonk proof generation
//! and verification for circuits compiled with the Noir language via the
//! Barretenberg proving library. Enabled via the `barretenberg` feature flag.
#![cfg_attr(not(feature = "barretenberg"), allow(unused_variables))]

#[cfg(feature = "barretenberg")]
use noir_rs::{
    barretenberg::{
        prove::{prove_ultra_honk, prove_ultra_honk_keccak},
        srs::setup_srs_from_bytecode,
        verify::{
            get_ultra_honk_keccak_verification_key, get_ultra_honk_verification_key,
            verify_ultra_honk, verify_ultra_honk_keccak,
        },
    },
    witness::from_vec_str_to_witness_map,
};

use crate::MoproError;
#[cfg(not(feature = "barretenberg"))]
use crate::error::switched_off;

#[cfg(feature = "barretenberg")]
const DISABLE_ZK: bool = false;

/// Generates a Barretenberg (UltraHonk) proof with automatic hash function selection.
///
/// Automatically chooses the appropriate hash function based on the intended use case:
/// - `on_chain = true`: Uses Keccak hash for Solidity verifier compatibility
/// - `on_chain = false`: Uses Poseidon hash for better performance
#[uniffi::export]
pub fn generate_barretenberg_proof(
    circuit_path: String,
    srs_path: Option<String>,
    inputs: Vec<String>,
    on_chain: bool,
    vk: Vec<u8>,
    low_memory_mode: bool,
) -> Result<Vec<u8>, MoproError> {
    #[cfg(not(feature = "barretenberg"))]
    let prove = || switched_off("Barretenberg");
    #[cfg(feature = "barretenberg")]
    let prove = || {
        let bytecode = load_circuit(circuit_path, srs_path)?;
        let witness = from_vec_str_to_witness_map(inputs.iter().map(|s| s.as_str()).collect())
            .map_err(|e| format!("Witness map failed: {}", e))?;
        if on_chain {
            prove_ultra_honk_keccak(&bytecode, witness, vk, DISABLE_ZK, low_memory_mode)
        } else {
            prove_ultra_honk(&bytecode, witness, vk, low_memory_mode)
        }
    };
    prove()
        .map_err(|e: String| MoproError::BarretenbergError(format!("Generate Proof error: {}", e)))
}

/// Verifies a Barretenberg (UltraHonk) proof with automatic hash function selection.
///
/// Automatically uses the correct verification method based on how the proof was generated:
/// - `on_chain = true`: Verifies Keccak-based proof (Solidity compatible)
/// - `on_chain = false`: Verifies Poseidon-based proof (performance optimized)
#[uniffi::export]
pub fn verify_barretenberg_proof(
    circuit_path: String,
    proof: Vec<u8>,
    on_chain: bool,
    vk: Vec<u8>,
    low_memory_mode: bool,
) -> Result<bool, MoproError> {
    // noir_rs has no low memory mode for verifying.
    let _ = low_memory_mode;
    #[cfg(not(feature = "barretenberg"))]
    let verify = || switched_off("Barretenberg");
    #[cfg(feature = "barretenberg")]
    let verify = || {
        get_bytecode(circuit_path)?;
        if on_chain {
            verify_ultra_honk_keccak(proof, vk, DISABLE_ZK)
        } else {
            verify_ultra_honk(proof, vk)
        }
        .map_err(|e| format!("Verification failed: {}", e))
    };
    verify().map_err(|e| MoproError::BarretenbergError(format!("Verify error: {}", e)))
}

/// Generates a verification key with automatic hash function selection.
///
/// - `on_chain = true`: Uses Keccak hash for Solidity verifier compatibility
/// - `on_chain = false`: Uses Poseidon hash for better performance
#[uniffi::export]
pub fn get_barretenberg_verification_key(
    circuit_path: String,
    srs_path: Option<String>,
    on_chain: bool,
    low_memory_mode: bool,
) -> Result<Vec<u8>, MoproError> {
    #[cfg(not(feature = "barretenberg"))]
    let get_key = || switched_off("Barretenberg");
    #[cfg(feature = "barretenberg")]
    let get_key = || {
        let bytecode = load_circuit(circuit_path, srs_path)?;
        if on_chain {
            get_ultra_honk_keccak_verification_key(&bytecode, DISABLE_ZK, low_memory_mode)
        } else {
            get_ultra_honk_verification_key(&bytecode, low_memory_mode)
        }
        .map_err(|e| format!("VK generation failed: {}", e))
    };
    get_key()
        .map_err(|e| MoproError::BarretenbergError(format!("Get Verification Key error: {}", e)))
}

#[cfg(feature = "barretenberg")]
fn load_circuit(circuit_path: String, srs_path: Option<String>) -> Result<String, String> {
    let bytecode = get_bytecode(circuit_path)?;
    setup_srs_from_bytecode(&bytecode, srs_path.as_deref(), false)
        .map_err(|e| format!("SRS setup failed: {}", e))?;
    Ok(bytecode)
}

/// Reads and extracts the bytecode from a Noir circuit JSON manifest.
pub fn get_bytecode(circuit_path: String) -> Result<String, String> {
    let circuit_txt = std::fs::read_to_string(&circuit_path)
        .map_err(|e| format!("Failed to read circuit file '{}': {}", circuit_path, e))?;
    let circuit: serde_json::Value = serde_json::from_str(&circuit_txt)
        .map_err(|e| format!("Failed to parse circuit JSON: {}", e))?;
    circuit["bytecode"]
        .as_str()
        .map(|s| s.to_string())
        .ok_or_else(|| "Circuit JSON missing 'bytecode' field".to_string())
}

#[cfg(all(test, feature = "barretenberg"))]
mod tests {
    use super::*;
    use serial_test::serial;

    const CIRCUIT: &str = "./test-vectors/noir/noir_multiplier2.json";
    const SRS: &str = "./test-vectors/noir/noir_multiplier2.srs";
    const VK: &str = "./test-vectors/noir/noir_multiplier2.vk";

    fn key(srs: Option<&str>, on_chain: bool, low_memory: bool) -> Vec<u8> {
        let srs = srs.map(String::from);
        get_barretenberg_verification_key(CIRCUIT.into(), srs, on_chain, low_memory).unwrap()
    }

    fn prove(srs: Option<&str>, on_chain: bool, vk: Vec<u8>, low_memory: bool) -> Vec<u8> {
        let srs = srs.map(String::from);
        let inputs = vec!["3".to_string(), "5".to_string()];
        generate_barretenberg_proof(CIRCUIT.into(), srs, inputs, on_chain, vk, low_memory).unwrap()
    }

    fn verify(proof: Vec<u8>, on_chain: bool, vk: Vec<u8>, low_memory: bool) -> bool {
        verify_barretenberg_proof(CIRCUIT.into(), proof, on_chain, vk, low_memory).unwrap()
    }

    fn check_round_trip(srs: Option<&str>, on_chain: bool, low_memory: bool) {
        let vk = key(srs, on_chain, low_memory);
        let proof = prove(srs, on_chain, vk.clone(), low_memory);
        assert!(verify(proof, on_chain, vk, low_memory));
    }

    #[test]
    #[serial]
    fn poseidon_proof_verifies() {
        check_round_trip(Some(SRS), false, false);
    }

    #[test]
    #[serial]
    fn poseidon_proof_verifies_with_low_memory() {
        check_round_trip(Some(SRS), false, true);
    }

    #[test]
    #[serial]
    fn poseidon_proof_verifies_without_srs_path() {
        check_round_trip(None, false, false);
    }

    #[test]
    #[serial]
    fn keccak_proof_verifies() {
        check_round_trip(Some(SRS), true, false);
    }

    #[test]
    #[serial]
    fn keccak_proof_verifies_with_low_memory() {
        check_round_trip(Some(SRS), true, true);
    }

    #[test]
    #[serial]
    fn both_keys_are_the_stored_one() {
        let stored = std::fs::read(VK).unwrap();
        assert!(key(Some(SRS), false, false) == stored);
        assert!(key(Some(SRS), true, false) == stored);
    }

    #[test]
    #[serial]
    fn on_chain_proofs_use_keccak_and_the_others_poseidon() {
        let vk = std::fs::read(VK).unwrap();
        for on_chain in [true, false] {
            let proof = prove(Some(SRS), on_chain, vk.clone(), false);
            let keccak = verify_ultra_honk_keccak(proof.clone(), vk.clone(), DISABLE_ZK);
            assert_eq!(keccak, Ok(on_chain));
            assert_eq!(verify_ultra_honk(proof.clone(), vk.clone()), Ok(!on_chain));
            assert!(!verify(proof, !on_chain, vk.clone(), false));
        }
    }
}
