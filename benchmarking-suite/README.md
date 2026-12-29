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
    │       ├── lib.rs            # Crate entry, puts the backends together
    │       ├── groth16.rs        # Groth16 (Arkworks/Circom) backend, its circuits in groth16/
    │       ├── rapidsnark.rs     # Groth16 with Rapidsnark
    │       ├── barretenberg.rs   # Barretenberg (Noir/UltraHonk) backend
    │       ├── cairo_m.rs        # Cairo-M (Stwo) backend
    │       ├── provekit.rs       # ProveKit backend
    │       ├── risc0.rs          # RISC0 zkVM backend
    │       └── error.rs          # Shared MoproError type, error of a switched-off backend
    ├── cairo-m-prover/       # Cairo-M STARK prover library
    ├── provekit-wrapper/     # ProveKit prover wrapper
    └── risc0-circuit/        # RISC0 zkVM guest program
```

## Backends

| Name | Proving System | Feature Flag |
|------|---------------|--------------|
| groth16 | Groth16 via Arkworks | `groth16` (default) |
| barretenberg | UltraHonk via Barretenberg | `barretenberg` (default) |
| cairo_m | STARKs via Stwo (M31 field) | `cairo_m` (default) |
| provekit | ProveKit accelerated Noir | `provekit` (default) |
| risc0 | RISC0 zkVM | `risc0` (default) |

To leave a backend out of the app, take it out of `default` in `moPro/mopro-example-app/Cargo.toml`. Its functions then return an error.

## Building

On a clean Ubuntu machine, install the system packages, [rustup](https://rustup.rs) and RISC Zero's Rust toolchain:

```bash
sudo apt-get update && sudo apt-get install -y build-essential cmake git curl unzip pkg-config libssl-dev
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
source "$HOME/.cargo/env"
curl -L https://risczero.com/install | bash
"$HOME/.risc0/bin/rzup" install rust 1.97.0
```

Then build and test for the host. rustup picks up the pinned nightly from `moPro/rust-toolchain.toml`.

```bash
cd benchmarking-suite/moPro
rustup toolchain install

# Build for the host (dev/test)
cargo build

# Build with only specific backends. Without -p, cargo also builds RISC Zero's folder
cargo build -p mopro-example-app --no-default-features --features groth16,cairo_m

# Run the tests
cargo test

# provekit-wrapper is a workspace of its own, so its tests run separately
cd provekit-wrapper && cargo test
```

The platform SDKs are also needed to build the app for Android or iOS.

For cross-compilation to Android/iOS, use `mopro build` in `moPro/mopro-example-app/`, which has the `Config.toml`.

## Circuit tests

Every Circom and Noir circuit under `frameworks/` is run on several messages and compared with an independent implementation. It also must not accept another answer: a changed output, a lying hint (`<--`, `unsafe`) or a second bit split of a field element. On a PR, CI runs the circuits it affects; after a merge into `dev`, it runs all of them. No proving keys are needed, only circom 2.2.2, nargo 1.0.0-beta.8, Node 22 and Rust.

```bash
cd frameworks/circuit-tests
npm ci
node run.mjs                     # all circuits
node run.mjs --base origin/dev   # only those affected by your changes
node record.mjs                  # after changing references.mjs, an input of the app or a length in cairo_lengths.json
```

New circuits are found by themselves: a `.circom` file with `component main`, or a `Nargo.toml` of type `bin`. A new size of an existing hash usually needs nothing. A new hash needs an entry in `references.mjs`, keyed by its folder, taken from a library or the hash's specification and never from the circuit; without one the run fails with "no reference".

`record.mjs` writes the hashes of the app's input files to `app-hashes.json`, for Cairo-M also those of the lengths in the app's `tool/cairo_lengths.json`. The Rust tests of Groth16, Barretenberg, IMP1, ProveKit, RISC Zero and Cairo-M compare with those.

A hint is tested by changing what it returns and checking that the circuit then refuses or still gives the right answer. This works for:

- Noir: an `unsafe` block whose value is a `Field`, a `bool`, an unsigned integer or an array of these, and which assigns to no variable.
- Circom: `x <-- value` with a single field element.

Any other hint, such as a struct, a tuple, a Circom array or `value --> x`, doesn't fail the run. It is listed as `NOT TESTED` with its file and line, so check its constraints by hand. A Circom hint is tried only on the smallest selected circuit of each family that includes its file.

`known-faults.json` lists the circuits already known to be faulty, each with its issue number. They are reported as `KNOWN` and don't fail the run. A listed circuit does fail it if its answers or failures change, or if it passes: the PR that fixes a fault removes its entry.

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
