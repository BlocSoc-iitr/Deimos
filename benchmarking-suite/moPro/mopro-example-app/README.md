# Mopro example app

This is the example app of mopro. You can use the following commands to build native bindings for your iOS and/or Android app.

**📚 To learn more about mopro, visit: https://zkmopro.org**

## Getting Started

To set up and build bindings, follow these steps.

### 1. Install the Mopro CLI Tool

-   Get published CLI

```sh
cargo install mopro-cli
```

-   Or get the latest CLI on GitHub

```sh
git clone https://github.com/zkmopro/mopro
cd mopro/cli
cargo install --path .
```

### 2. Initialize adapter

Navigate to the Mopro example app directory and initialize setup by running:

```sh
mopro init
```

### 3. Generate Native Bindings

Build bindings for your project by executing:

```sh
mopro build
```

### 4. Create Platform-Specific Templates

To generate templates tailored to your target platform, use:

```sh
mopro create
```

### 5. Open the project

Follow the instructions to open the development tools

For iOS:

```sh
open ios/MoproApp.xcodeproj
```

For Android:

```sh
open android -a Android\ Studio
```

For Web:

```sh
cd web && yarn && yarn start
```

For React Native:
Follow the README in the `react-native` directory. Or [zkmopro/react-native-app/README.md](https://github.com/zkmopro/react-native-app/blob/main/README.md)

For Flutter:
Follow the README in the `flutter` directory. Or [zkmopro/flutter-app/README.md](https://github.com/zkmopro/flutter-app/blob/main/README.md)

### 6. Update bindings

After creating templates, you may still need to update the bindings.

`mopro build` will prompt you to run `mopro update` to refresh the bindings in each template. You can also run it automatically:

```sh
mopro build --auto-update
```

Or manually:
```sh
mopro update
```

## Customize Bindings

### UniFFI

For mobile native apps (iOS and Android), you can use `#[uniffi::export]` to define custom functions that will be included in the generated bindings. For example:

```rust
#[uniffi::export]
fn mopro_hello_world() -> String {
    "Hello, World!".to_string()
}
```

After defining your custom functions, run the standard Mopro commands (`mopro build`, `mopro create`, or `mopro update`) to regenerate and update the bindings for each target platform.

### `wasm_bindgen`

For web (WASM) apps, you can use `#[wasm_bindgen]` in [`mopro-wasm-lib/src/lib.rs`](mopro-wasm-lib/src/lib.rs) to expose custom functions to JavaScript. For example:

```rust
#[wasm_bindgen(js_name = "moproWasmHelloWorld")]
pub fn mopro_wasm_hello_world() -> String {
    "Hello, World!".to_string()
}
```

After running `mopro build`, be sure to run `mopro update` to refresh the bindings in each template. This command automatically finds the appropriate bindings folders and updates them accordingly.

## Test

Run tests before building bindings

```sh
cargo test
```

### Groth16 circuits

Proves and verifies every Groth16 circuit in the app, in Arkworks and Rapidsnark, and compares each hash with an independent implementation. It needs the [keys](flutter/README.md#proving-keys) (`flutter/tool/fetch_keys.sh`) and `dart` (on `PATH`, or set `$DART`). GitHub runs it on every PR that can change its result, and on `dev` after each merge.

```sh
cargo test -p mopro-example-app --test groth16
# one circuit, or one circuit in one system
cargo test -p mopro-example-app --test groth16 -- sha256_16
cargo test -p mopro-example-app --test groth16 -- sha256_16/rapidsnark
```

### Barretenberg circuits

Proves and verifies every Barretenberg circuit in the app, with the app's files, inputs and mode, and compares each hash with an independent implementation. It needs `dart` (on `PATH`, or set `$DART`), but no keys. GitHub runs it on every PR that can change its result, and on `dev` after each merge.

```sh
cargo test -p mopro-example-app --test barretenberg
# one circuit
cargo test -p mopro-example-app --test barretenberg -- sha256_bytes_16
```

### Expected hashes

The expected hashes come from the [circuit tests](../../README.md#circuit-tests), which record them for the input files in `flutter/inputs`. After changing an input or a length in `flutter/tool/cairo_lengths.json`, record them again:

```sh
cd ../../frameworks/circuit-tests
npm ci
node record.mjs
```

### Cairo-M programs

Proves and verifies every Cairo-M program in the app at every size, with the app's own files and inputs. It also checks that each program comes from today's source in `frameworks/cairo-m/circuits`, that a changed proof is rejected, that the proof covers the whole run and states the hash that the program returned, and that the hash is the one an independent implementation gives. It also tries the lengths in `flutter/tool/cairo_lengths.json`, which lie around a full block and aren't sizes of the app: `blake2s/65` hashes the first 65 bytes of the largest input. It needs `dart` (on `PATH`, or set `$DART`), but no keys. Run it from the `moPro` folder, without `-p`:

```sh
cargo test --test cairo
# the smallest size of every program, and its shortest extra length
cargo test --test cairo -- smallest
# one program, or one size of it
cargo test --test cairo -- blake2s
cargo test --test cairo -- blake2s/16u
cargo test --test cairo -- blake2s/65
```

`HASH_NOT_COMPARED` in [`cairo.rs`](../cairo-m-prover/tests/cairo.rs) names the programs whose hash has no independent implementation.

Run wasm tests with `wasm-pack`

```sh
cd mopro-wasm-lib
```

> [!NOTE]  
> The `mopro-wasm-lib` crate is created during `mopro build` if you’ve selected the `web` platform.

```sh
wasm-pack test --safari  # For Safari
# or
wasm-pack test --chrome  # For Chrome
# or
wasm-pack test --firefox # For Firefox
```

### IMP1 circuits

IMP1 only runs on Android, so this check needs an arm64 phone, or an emulator that can run arm64 apps. It also needs `adb`, `flutter`, Rust and the [keys](flutter/README.md#proving-keys) (`flutter/tool/fetch_keys.sh`). From this folder:

```sh
cargo run --release --manifest-path imp1-check/Cargo.toml
```

It installs a build of the app that proves and verifies every IMP1 circuit, **replacing the Deimos app on that device** until you install the app again. A circuit passes when its proof verifies, a changed proof is rejected, and the proof's public signals are today's input and the hash that another implementation gives for it. With more than one device connected, choose one with `ANDROID_SERIAL`.

IMP1 proves the witness files in `flutter/assets/groth16/wtns`. After changing an input or a circuit, make them again with [`app-files.mjs --make`](../../README.md#the-apps-files). The expected hashes, Pedersen included, are the ones the [Groth16 test](#groth16-circuits) uses.

## Community

-   X account: <a href="https://twitter.com/zkmopro"><img src="https://img.shields.io/twitter/follow/zkmopro?style=flat-square&logo=x&label=zkmopro"></a>
-   Telegram group: <a href="https://t.me/zkmopro"><img src="https://img.shields.io/badge/telegram-@zkmopro-blue.svg?style=flat-square&logo=telegram"></a>
