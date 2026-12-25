//! `circuit-refs <field elements>` prints the first element of the Poseidon2 permutation
//! whose width is the number of elements given.

use ark_bn254::Fr;
use std::str::FromStr;
use taceo_poseidon2::bn254::*;

fn main() {
    let state: Vec<Fr> = std::env::args()
        .skip(1)
        .map(|a| Fr::from_str(&a).unwrap_or_else(|_| panic!("not a field element: {a}")))
        .collect();
    macro_rules! permute {
        ($width:ident) => {
            $width::permutation(&state.try_into().unwrap())[0]
        };
    }
    let out = match state.len() {
        2 => permute!(t2),
        3 => permute!(t3),
        4 => permute!(t4),
        8 => permute!(t8),
        12 => permute!(t12),
        16 => permute!(t16),
        t => panic!("no Poseidon2 permutation of width {t}"),
    };
    println!("{out}");
}
