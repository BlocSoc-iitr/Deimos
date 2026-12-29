//! ProveKit proving backend.
//!
//! Wraps the `provekit-core-prover` and `provekit-verifier` crates to provide
//! proof generation and verification for circuits compiled with the ProveKit
//! toolchain (an accelerated Noir backend). Enabled via the `provekit` feature flag.

use acvm::acir::native_types::WitnessMap;
use acvm::pwg::{ACVM, ACVMStatus};
use anyhow::{Context, Result, bail};
use bn254_blackbox_solver::Bn254BlackBoxSolver;
use provekit_common::{Format, NoirElement, NoirProof, Prover, Verifier, file::read};
use provekit_core_prover::Prove;
use provekit_verifier::Verify;
use std::path::Path;

pub fn solve(prover: &Prover, input_toml: &str) -> Result<WitnessMap<NoirElement>> {
    let abi = prover.witness_generator.abi();
    let inputs = Format::Toml
        .parse(input_toml, abi)
        .context("Failed to read the inputs")?;
    let circuit = &prover.program.functions[0];
    let mut acvm = ACVM::new(
        &Bn254BlackBoxSolver,
        &circuit.opcodes,
        abi.encode(&inputs, None)?,
        &prover.program.unconstrained_functions,
        &circuit.assert_messages,
    );
    match acvm.solve() {
        ACVMStatus::Solved => Ok(acvm.finalize()),
        status => bail!("Failed to solve the circuit: {status}"),
    }
}

/// Generates a ProveKit proof using a compiled prover key file.
///
/// # Arguments
/// - `prover_path`: path to the `.pkp` prover key file produced during setup
/// - `input_toml`: TOML-encoded circuit inputs
///
/// # Returns
/// `Ok(Vec<u8>)` containing the serialized proof, or an `anyhow::Error`.
pub fn prove(prover_path: &str, input_toml: &str) -> Result<Vec<u8>> {
    let prover: Prover = read(Path::new(prover_path)).context("Failed to read Prover pkp")?;
    let witness = solve(&prover, input_toml)?;
    let proof = prover
        .prove_with_witness(witness)
        .context("Failed to generate proof")?;
    postcard::to_stdvec(&proof).context("Failed to serialize proof")
}

/// Verifies a ProveKit proof using a compiled verifier key file.
///
/// # Arguments
/// - `verifier_path`: path to the `.pkv` verifier key file produced during setup
/// - `proof_bytes`: serialized proof bytes produced by [`prove`]
///
/// # Returns
/// `Ok(true)` if the proof is valid, or an `anyhow::Error` on failure.
pub fn verify(verifier_path: &str, proof_bytes: &[u8]) -> Result<bool> {
    let mut verifier: Verifier =
        read(Path::new(verifier_path)).context("Failed to read Verifier pkv")?;
    let proof: NoirProof =
        postcard::from_bytes(proof_bytes).context("Failed to deserialize proof")?;
    verifier.verify(&proof).context("Verification failed")?;
    Ok(true)
}
