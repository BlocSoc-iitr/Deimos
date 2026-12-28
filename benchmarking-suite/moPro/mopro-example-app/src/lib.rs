//! Deimos benchmarking-suite FFI entry point.
//!
//! Exposes proving/verifying functions for the following backends to Flutter
//! via [UniFFI](https://mozilla.github.io/uniffi-rs/):
//!
//! | Feature flag   | Proving system                        |
//! |----------------|---------------------------------------|
//! | `groth16`      | Groth16 via Arkworks (Circom circuits)|
//! | `barretenberg` | UltraHonk via Barretenberg (Noir)     |
//! | `cairo_m`      | STARKs via Stwo (Cairo-M)             |
//! | `provekit`     | ProveKit accelerated Noir             |
//! | `risc0`        | RISC0 zkVM                            |
//!
//! A backend whose feature is off keeps its functions, because the app's bindings look all of them up.
//! They return an error then.

mod barretenberg;
mod cairo_m;
mod error;
mod groth16;
mod provekit;
mod rapidsnark;
mod risc0;

pub use barretenberg::*;
pub use cairo_m::*;
pub use error::MoproError;
pub use groth16::*;
pub use provekit::*;
pub use rapidsnark::*;
pub use risc0::*;

// Initializes the shared UniFFI scaffolding and defines the `MoproError` enum.
mopro_ffi::app!();

/// Returns a simple greeting string to verify FFI connectivity.
#[uniffi::export]
fn mopro_uniffi_hello_world() -> String {
    "Hello, World!".to_string()
}

#[cfg(test)]
mod uniffi_tests {
    #[test]
    fn test_mopro_uniffi_hello_world() {
        assert_eq!(super::mopro_uniffi_hello_world(), "Hello, World!");
    }
}
