# Deimos Benchmarking Suite

Mobile zkVM benchmarking platform built by BlocSoc IITR. Measures proof generation and verification times for multiple ZK proving systems on Android and iOS via Flutter.

## Workspace Structure

```
benchmarking-suite/
├── frameworks/               # Circuit source files (non-Rust)
│   ├── groth16/              # Circom circuits for Groth16 proving
│   ├── barretenberg/         # Noir circuits for Barretenberg (UltraHonk)
│   └── cairo-m/              # Cairo-M example program
│
└── moPro/                    # Rust workspace
    ├── Cargo.toml            # Workspace root
    ├── mopro-example-app/    # Main FFI library (UniFFI → Flutter)
    │   └── src/
    │       ├── lib.rs            # Crate entry, all backend exports
    │       ├── groth16.rs        # Groth16 (Arkworks/Circom) backend
    │       ├── barretenberg.rs   # Barretenberg (Noir/UltraHonk) backend
    │       ├── error.rs          # Shared MoproError type
    │       └── stubs.rs          # Feature-gated FFI stubs
    ├── cairo-m-prover/       # Cairo-M STARK prover library
    ├── provekit-wrapper/     # ProveKit prover wrapper
    └── risc0-circuit/        # RISC0 zkVM guest + host
```

## Backends

| Name | Proving System | Feature Flag |
|------|---------------|--------------|
| groth16 | Groth16 via Arkworks | `groth16` (default) |
| barretenberg | UltraHonk via Barretenberg | `barretenberg` (default) |
| cairo_m | STARKs via Stwo (M31 field) | `cairo_m` (default) |
| provekit | ProveKit accelerated Noir | `provekit` (default) |
| risc0 | RISC0 zkVM | always enabled |

## Building

On a clean Ubuntu machine, install the system packages, [rustup](https://rustup.rs) and RISC Zero's Rust toolchain:

```bash
sudo apt-get update && sudo apt-get install -y build-essential cmake git curl unzip pkg-config libssl-dev
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
source "$HOME/.cargo/env"
curl -L https://risczero.com/install | bash
"$HOME/.risc0/bin/rzup" install rust 1.97.0
```

Then build and test for the host. rustup picks up the pinned nightly from `moPro/rust-toolchain.toml`. Git LFS is not needed: it only holds the app's proving keys.

```bash
cd benchmarking-suite/moPro
rustup toolchain install

# Build for the host (dev/test)
cargo build

# Build with only specific backends
cargo build --no-default-features --features groth16,cairo_m

# Run the tests
cargo test
```

The platform SDKs are also needed to build the app for Android or iOS.

For cross-compilation to Android/iOS, use `mopro build` with the `Config.toml` in `moPro/`.

## Architecture

See [ARCHITECTURE.md](ARCHITECTURE.md) for a full technical reference covering:
- Stack overview (Flutter → UniFFI → Rust → proving backends)
- FFI binding layer (RustBuffer, FfiConverter, JNA, C headers)
- Complete call stack trace for a proof generation request
- Per-backend proof system flows
- Feature flags and backend naming convention
- Memory ownership rules

## Backend Naming Convention

Backends are named after their **proving system**, not the circuit language. See [ARCHITECTURE.md §9](ARCHITECTURE.md#9-backend-naming-convention) for the full rationale and naming table.
