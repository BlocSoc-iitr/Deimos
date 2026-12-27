//! `circuit-refs <bn254 | m31> <field elements>` prints the output of the Poseidon2 permutation
//! over that field whose width is the number of elements given.

use std::{fmt::Display, str::FromStr};
use taceo_poseidon2::bn254::*;
use zkhash::{
    fields::m31::FpM31,
    poseidon2::{poseidon2::Poseidon2, poseidon2_instance_m31::POSEIDON2_M31_16_PARAMS},
};

fn parse<F: FromStr>(elements: &[String]) -> Vec<F> {
    let parse = |a: &String| {
        a.parse()
            .unwrap_or_else(|_| panic!("not a field element: {a}"))
    };
    elements.iter().map(parse).collect()
}

fn print(state: &[impl Display]) {
    let state: Vec<String> = state.iter().map(ToString::to_string).collect();
    println!("{}", state.join(" "));
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let (field, elements) = args.split_first().expect("no field given");
    macro_rules! permute {
        ($width:ident) => {
            print(&$width::permutation(&parse(elements).try_into().unwrap()))
        };
    }
    match (field.as_str(), elements.len()) {
        ("bn254", 2) => permute!(t2),
        ("bn254", 3) => permute!(t3),
        ("bn254", 4) => permute!(t4),
        ("bn254", 8) => permute!(t8),
        ("bn254", 12) => permute!(t12),
        ("bn254", 16) => permute!(t16),
        ("m31", 16) => {
            let state: Vec<u64> = parse(elements);
            let state: Vec<FpM31> = state.into_iter().map(FpM31::from).collect();
            print(&Poseidon2::new(&POSEIDON2_M31_16_PARAMS).permutation(&state))
        }
        (field, t) => panic!("no Poseidon2 permutation of width {t} over {field}"),
    }
}
