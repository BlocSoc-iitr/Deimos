use std::fs;
use std::path::Path;

use cairo_m_common::InputValue;
use cairo_m_compiler::{CompilerOptions, compile_cairo};
use cairo_m_prover::adapter::import_from_runner_output;
use cairo_m_prover::prover::prove_cairo_m;
use cairo_m_prover::verifier::verify_cairo_m;
use cairo_m_runner::{RunnerOptions, run_cairo_program};
use stwo_prover::core::vcs::blake2_merkle::Blake2sMerkleChannel;

struct Program {
    title: &'static str,
    /// `circuits/<file>.cm`, compiled to `cairo_<file>.json`.
    file: &'static str,
    entrypoint: &'static str,
    message: &'static [i64],
    /// The arguments after the message.
    rest: &'static [i64],
}

const PROGRAMS: [Program; 7] = [
    // The padded block of "abc", and the number of blocks.
    Program {
        title: "SHA-256",
        file: "sha256",
        entrypoint: "sha256_hash",
        message: &[0x61626380, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x18],
        rest: &[1],
    },
    // "abc" in a big-endian word, and its length in bytes.
    Program {
        title: "BLAKE2S",
        file: "blake2s",
        entrypoint: "blake2s_hash",
        message: &[0x61626300, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        rest: &[3],
    },
    // "abc" in a little-endian word, and its length in bytes.
    Program {
        title: "BLAKE3",
        file: "blake3",
        entrypoint: "blake3_hash",
        message: &[0x00636261, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        rest: &[3],
    },
    // The number of elements, and k = 0.
    Program {
        title: "MiMC",
        file: "mimc",
        entrypoint: "multi_mimc7",
        message: &[123456789, 987654321, 1500000000, 2000000000],
        rest: &[4, 0],
    },
    // The number of elements: two absorption rounds of 8.
    Program {
        title: "POSEIDON2",
        file: "poseidon2",
        entrypoint: "poseidon2_hash",
        message: &[
            123456789, 987654321, 1500000000, 2000000000, 750000000, 1234567890, 2100000000, 42,
            314159265, 271828182, 1618033988, 1414213562, 1732050808, 2000000, 999999999,
            1073741824,
        ],
        rest: &[16],
    },
    // Three zero bytes, and their number.
    Program {
        title: "KECCAK-256",
        file: "keccak256",
        entrypoint: "keccak256_hash",
        message: &[0; 16],
        rest: &[3],
    },
    // The number of elements: one absorption round of 8.
    Program {
        title: "RESCUE PRIME",
        file: "rescue_prime",
        entrypoint: "rescue_prime_hash",
        message: &[
            123456789, 987654321, 1500000000, 2000000000, 750000000, 1234567890, 2100000000, 42,
        ],
        rest: &[8],
    },
];

fn main() -> anyhow::Result<()> {
    let output_dir = Path::new("../../moPro/mopro-example-app/flutter/assets/cairo-m");
    let compiled_dir = Path::new("compiled");
    fs::create_dir_all(output_dir)?;
    fs::create_dir_all(compiled_dir)?;

    for program in &PROGRAMS {
        run(program, &[output_dir, compiled_dir])?;
    }
    Ok(())
}

fn run(program: &Program, output_dirs: &[&Path]) -> anyhow::Result<()> {
    let Program {
        title,
        file,
        entrypoint,
        message,
        rest,
    } = program;
    println!("--- {title} ---");
    let source = fs::read_to_string(format!("circuits/{file}.cm"))?;
    let compiled = match compile_cairo(source, format!("{file}.cm"), CompilerOptions::default()) {
        Ok(compiled) => compiled,
        Err(e) => {
            println!("{title} COMPILE ERROR DUMP: {e:#?}");
            std::process::exit(1);
        }
    };
    let json = serde_json::to_string_pretty(&compiled.program)?;
    for dir in output_dirs {
        fs::write(dir.join(format!("cairo_{file}.json")), &json)?;
    }

    let mut args = vec![InputValue::List(
        message.iter().copied().map(InputValue::Number).collect(),
    )];
    args.extend(rest.iter().copied().map(InputValue::Number));
    let output = run_cairo_program(
        &compiled.program,
        entrypoint,
        &args,
        RunnerOptions::default(),
    )?;
    let mut prover_input = import_from_runner_output(
        output.vm.segments.into_iter().next().unwrap(),
        output.public_address_ranges,
    )?;
    let proof = prove_cairo_m::<Blake2sMerkleChannel>(&mut prover_input, None)?;
    verify_cairo_m::<Blake2sMerkleChannel>(proof, None)?;
    println!("{title} Proof verified successfully");
    Ok(())
}
