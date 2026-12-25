use provekit_common::{FieldElement, NoirProof};
use provekit_wrapper::{prove, verify};
use serde_json::Value;
use std::path::PathBuf;
use std::process::Command;
use std::{env, fs};

// Helper to run proof and verification. Returns the proof's public outputs.
fn run_prove_verify_for_circuit(
    pkp_path: &str,
    pkv_path: &str,
    input_toml: &str,
) -> Vec<FieldElement> {
    let pkp_path_buf = PathBuf::from(pkp_path);
    let pkv_path_buf = PathBuf::from(pkv_path);
    assert!(
        pkp_path_buf.exists(),
        "Prover key not found at {:?}",
        pkp_path
    );
    assert!(
        pkv_path_buf.exists(),
        "Verifier key not found at {:?}",
        pkv_path
    );

    println!("Proving with input: {}", input_toml);

    let proof_result = prove(pkp_path, input_toml);
    assert!(
        proof_result.is_ok(),
        "Proving failed: {:?}",
        proof_result.err()
    );

    let proof_bytes = proof_result.unwrap();
    println!("Proof generated. Size: {} bytes", proof_bytes.len());

    let verify_result = verify(pkv_path, &proof_bytes);
    assert!(
        verify_result.is_ok(),
        "Verification failed: {:?}",
        verify_result.err()
    );

    let is_valid = verify_result.unwrap();
    assert!(is_valid, "Proof verification returned false");

    let mut proof: NoirProof = postcard::from_bytes(&proof_bytes).unwrap();
    let outputs = proof.public_inputs.0.clone();
    proof.public_inputs.0[0] += FieldElement::from(1);
    let changed = postcard::to_stdvec(&proof).unwrap();
    assert!(
        !verify(pkv_path, &changed).unwrap_or(false),
        "a proof with a changed hash is accepted"
    );
    outputs
}

fn run_test_case(algo: &str, size: usize) {
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let pkp_path = manifest_dir.join(format!(
        "../mopro-example-app/flutter/assets/provekit/{}_field_{}.pkp",
        algo, size
    ));
    let pkv_path = manifest_dir.join(format!(
        "../mopro-example-app/flutter/assets/provekit/{}_field_{}.pkv",
        algo, size
    ));

    let inputs_dir = manifest_dir.join("../mopro-example-app/flutter/inputs/field_elements");
    let input_json_path = inputs_dir.join(format!("input{}f.json", size));
    let json_str = fs::read_to_string(&input_json_path)
        .unwrap_or_else(|_| panic!("Failed to read input json: input{}f.json", size));

    let json_val: Value = serde_json::from_str(&json_str).expect("Failed to parse json");
    let in_array = json_val
        .get("in")
        .expect("No 'in' field")
        .as_array()
        .expect("'in' is not an array");

    let toml_array = in_array
        .iter()
        .map(|v| {
            if let Some(s) = v.as_str() {
                format!("\"{}\"", s)
            } else if let Some(n) = v.as_u64() {
                format!("\"{}\"", n)
            } else {
                panic!("Unexpected type in array")
            }
        })
        .collect::<Vec<_>>()
        .join(", ");

    let input_toml = format!("input = [{}]\n", toml_array);
    let outputs = run_prove_verify_for_circuit(
        pkp_path.to_str().unwrap(),
        pkv_path.to_str().unwrap(),
        &input_toml,
    );

    let input: Vec<FieldElement> = in_array
        .iter()
        .map(|v| v.as_str().unwrap().parse().unwrap())
        .collect();
    assert_eq!(outputs, [reference::hash(algo, &input)], "wrong hash");
}

/// Names the circuits that are in the app but have no test below.
#[test]
fn test_every_circuit_in_the_app() {
    let list = Command::new(env::current_exe().unwrap())
        .arg("--list")
        .output()
        .unwrap();
    let tests = String::from_utf8(list.stdout).unwrap();
    let keys = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../mopro-example-app/flutter/assets/provekit");
    let untested: Vec<String> = fs::read_dir(keys)
        .unwrap()
        .map(|file| file.unwrap().path())
        .filter(|path| path.extension().is_some_and(|extension| extension == "pkp"))
        .map(|path| path.file_stem().unwrap().to_str().unwrap().to_string())
        .filter(|name| !tests.contains(&format!("test_prove_and_verify_{name}: test")))
        .collect();
    assert!(
        untested.is_empty(),
        "in the app but not tested: {untested:?}"
    );
}

macro_rules! test_circuit {
    ($name:ident, $algo:expr, $size:expr) => {
        #[test]
        fn $name() {
            run_test_case($algo, $size);
        }
    };
}

/// A circuit whose hash is known to be wrong. Once it's right this fails: use `test_circuit!` then.
macro_rules! test_wrong_circuit {
    ($name:ident, $algo:expr, $size:expr) => {
        #[test]
        #[should_panic(expected = "wrong hash")]
        fn $name() {
            run_test_case($algo, $size);
        }
    };
}

// anemoi: wrong until #172. The circuits use the constants of BN254's base field.
test_wrong_circuit!(test_prove_and_verify_anemoi_field_1, "anemoi", 1);
test_wrong_circuit!(test_prove_and_verify_anemoi_field_2, "anemoi", 2);
test_wrong_circuit!(test_prove_and_verify_anemoi_field_3, "anemoi", 3);
test_wrong_circuit!(test_prove_and_verify_anemoi_field_5, "anemoi", 5);
test_wrong_circuit!(test_prove_and_verify_anemoi_field_9, "anemoi", 9);
test_wrong_circuit!(test_prove_and_verify_anemoi_field_17, "anemoi", 17);
test_wrong_circuit!(test_prove_and_verify_anemoi_field_34, "anemoi", 34);

// mimc
test_circuit!(test_prove_and_verify_mimc_field_1, "mimc", 1);
test_circuit!(test_prove_and_verify_mimc_field_2, "mimc", 2);
test_circuit!(test_prove_and_verify_mimc_field_3, "mimc", 3);
test_circuit!(test_prove_and_verify_mimc_field_5, "mimc", 5);
test_circuit!(test_prove_and_verify_mimc_field_9, "mimc", 9);
test_circuit!(test_prove_and_verify_mimc_field_17, "mimc", 17);
test_circuit!(test_prove_and_verify_mimc_field_34, "mimc", 34);

// poseidon
test_circuit!(test_prove_and_verify_poseidon_field_1, "poseidon", 1);
test_circuit!(test_prove_and_verify_poseidon_field_2, "poseidon", 2);
test_circuit!(test_prove_and_verify_poseidon_field_3, "poseidon", 3);
test_circuit!(test_prove_and_verify_poseidon_field_5, "poseidon", 5);
test_circuit!(test_prove_and_verify_poseidon_field_9, "poseidon", 9);
test_circuit!(test_prove_and_verify_poseidon_field_17, "poseidon", 17);
test_circuit!(test_prove_and_verify_poseidon_field_34, "poseidon", 34);

// rescue_prime
test_circuit!(
    test_prove_and_verify_rescue_prime_field_1,
    "rescue_prime",
    1
);
test_circuit!(
    test_prove_and_verify_rescue_prime_field_2,
    "rescue_prime",
    2
);
test_circuit!(
    test_prove_and_verify_rescue_prime_field_3,
    "rescue_prime",
    3
);
test_circuit!(
    test_prove_and_verify_rescue_prime_field_5,
    "rescue_prime",
    5
);
test_circuit!(
    test_prove_and_verify_rescue_prime_field_9,
    "rescue_prime",
    9
);
test_circuit!(
    test_prove_and_verify_rescue_prime_field_17,
    "rescue_prime",
    17
);
test_circuit!(
    test_prove_and_verify_rescue_prime_field_34,
    "rescue_prime",
    34
);

/// The expected hash, from implementations independent of the circuits.
mod reference {
    use ark_bn254::{Fq, Fr};
    use ark_crypto_primitives::sponge::{
        CryptographicSponge, FieldBasedCryptographicSponge,
        poseidon::{PoseidonConfig, PoseidonSponge, find_poseidon_ark_and_mds},
    };
    use ark_ff::PrimeField;
    use num_bigint::BigUint;
    use sha3::{
        Shake256,
        digest::{ExtendableOutput, Update, XofReader},
    };

    pub fn hash(algo: &str, input: &[Fr]) -> Fr {
        match algo {
            "mimc" => mimc(input),
            "poseidon" => poseidon(input),
            "rescue_prime" => rescue_prime(input),
            "anemoi" => anemoi(input),
            _ => panic!("no independent implementation of {algo}"),
        }
    }

    /// MiMC-7 with 91 rounds and key 0.
    fn mimc(input: &[Fr]) -> Fr {
        let input = input
            .iter()
            .map(|x| x.to_string().parse().unwrap())
            .collect();
        let hash = mimc_rs::Mimc7::new().hash(input).unwrap();
        hash.to_string().parse().unwrap()
    }

    /// arkworks' sponge: 5 elements with rate 4, 8 full and 60 partial rounds.
    fn poseidon(input: &[Fr]) -> Fr {
        let (ark, mds) = find_poseidon_ark_and_mds(254, 4, 8, 60, 0);
        let mut sponge = PoseidonSponge::new(&PoseidonConfig::new(8, 60, 5, mds, ark, 4, 1));
        sponge.absorb(&input.to_vec());
        sponge.squeeze_native_field_elements(1)[0]
    }

    /// The exponent that undoes x^5.
    fn fifth_root<F: PrimeField>() -> Vec<u64> {
        let order: BigUint = F::MODULUS.into() - 1u8;
        BigUint::from(5u8).modinv(&order).unwrap().to_u64_digits()
    }

    /// Written from the paper (eprint 2020/1143), as no library has these parameters: 2 elements,
    /// capacity 1, 128-bit security, 20 rounds. With rate 1, the padding is a single 1.
    fn rescue_prime(input: &[Fr]) -> Fr {
        let mut shake = Shake256::default();
        shake.update(format!("Rescue-XLIX({},2,1,128)", Fr::MODULUS).as_bytes());
        let mut stream = shake.finalize_xof();
        let constants: Vec<Fr> = (0..80)
            .map(|_| {
                let mut chunk = [0; 33];
                stream.read(&mut chunk);
                Fr::from_le_bytes_mod_order(&chunk)
            })
            .collect();
        let mds = [[-5, 6], [-30, 31]].map(|row| row.map(Fr::from));
        let exponents = [vec![5], fifth_root::<Fr>()];

        let mut state = [Fr::from(0); 2];
        for x in input.iter().chain([&Fr::from(1)]) {
            state[0] += x;
            for (c, exponent) in constants.chunks(2).zip(exponents.iter().cycle()) {
                let s = state.map(|x| ark_ff::Field::pow(&x, exponent));
                state = [0, 1].map(|i| mds[i][0] * s[0] + mds[i][1] * s[1] + c[i]);
            }
        }
        state[0]
    }

    /// Written from the paper (eprint 2022/840), as the authors' code has BN254's base field only:
    /// 4 elements with rate 3, alpha 5, 14 rounds.
    fn anemoi<F: PrimeField>(input: &[F]) -> F {
        let g = F::GENERATOR;
        let delta = g.inverse().unwrap();
        let root = fifth_root::<F>();
        let pi = [
            "1415926535897932384626433832795028841971693993751058209749445923078164062862089986280348253421170679",
            "8214808651328230664709384460955058223172535940812848111745028410270193852110555964462294895493038196",
        ]
        .map(|digits| F::from(digits.parse::<BigUint>().unwrap()));

        let mix = |[a, b]: [F; 2]| {
            let first = a + g * b;
            [first, b + g * first]
        };
        let linear = |[x, y]: [[F; 2]; 2]| {
            let x = mix(x);
            let y = mix([y[1], y[0]]);
            let y = [y[0] + x[0], y[1] + x[1]];
            [[x[0] + y[0], x[1] + y[1]], y]
        };
        let permute = |[mut x, mut y]: [[F; 2]; 2]| {
            for round in 0..14 {
                for i in 0..2 {
                    let (a, b) = (pi[0].pow([round]), pi[1].pow([i as u64]));
                    let power = (a + b).pow([5]);
                    x[i] += g * a * a + power;
                    y[i] += g * b * b + power + delta;
                }
                [x, y] = linear([x, y]);
                for i in 0..2 {
                    x[i] -= g * y[i] * y[i];
                    y[i] -= x[i].pow(&root);
                    x[i] += g * y[i] * y[i] + delta;
                }
            }
            linear([x, y])
        };

        let mut state = [[F::zero(); 2]; 2];
        for block in input.chunks(3) {
            for (i, v) in block.iter().enumerate() {
                state[i / 2][i % 2] += v;
            }
            if block.len() < 3 {
                state[block.len() / 2][block.len() % 2] += F::one();
            }
            state = permute(state);
        }
        if input.len().is_multiple_of(3) {
            state[1][1] += F::one();
        }
        state[0][0]
    }

    /// Vectors from the authors' code, github.com/anemoi-hash/anemoi-rust.
    #[test]
    fn anemoi_matches_its_authors() {
        let expected =
            "12973666487717614852762188211803523490095093031801540563900817594202005308802";
        assert_eq!(anemoi(&[Fq::from(1); 4]).to_string(), expected);
        let three = [
            "8289464560404198616204720529986183270774203790697087289442138142574143472869",
            "6503388940210597606846052244948397415130784671702324184932677516073993902739",
            "12494012065067620673908783403934459855661412660221220810475843869523620741264",
        ]
        .map(|x| x.parse::<Fq>().unwrap());
        let expected =
            "7009524382317632623954448624714051899964168437588222778606975740262233707215";
        assert_eq!(anemoi(&three).to_string(), expected);
    }
}
