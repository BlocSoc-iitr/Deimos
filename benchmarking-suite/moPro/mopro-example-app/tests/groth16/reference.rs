//! Compares a proof's public signals with the input file and with the hash from
//! implementations independent of the circuits.

use blake2::{Blake2s256, Digest};
use ff_ce::PrimeField as _;
use num_bigint::BigUint;
use serde::Deserialize;
use sha3::{
    Keccak256, Shake256,
    digest::{ExtendableOutput, Update, XofReader},
};
use std::collections::HashMap;
use taceo_poseidon2::bn254::{t2, t3, t4, t8, t12, t16};

const KNOWN_FAILURES: [(&str, &str); 1] = [("blake3", "#154")];

pub fn input_values(json: &str) -> serde_json::Result<Vec<String>> {
    #[derive(Deserialize)]
    struct Input {
        r#in: Vec<String>,
    }
    serde_json::from_str(json).map(|input: Input| input.r#in)
}

/// The known failure, if that is why the hash is wrong.
pub fn check(
    family: &str,
    values: &[String],
    public_signals: &[String],
) -> Result<Option<String>, String> {
    let hash = hash(family, values)?;
    if public_signals.len() != hash.len() + values.len()
        || public_signals[hash.len()..] != values[..]
    {
        return Err(
            "the public signals are not the hash followed by the values in the input file"
                .to_string(),
        );
    }
    let matches = public_signals[..hash.len()] == hash[..];
    let known = KNOWN_FAILURES.iter().find(|(known, _)| *known == family);
    match (matches, known) {
        (true, None) => Ok(None),
        (false, None) => Err("wrong hash".to_string()),
        (false, Some((_, issue))) => Ok(Some(format!("{issue}: wrong hash"))),
        (true, Some((_, issue))) => Err(format!(
            "the hash is right now ({issue}): delete {family} from KNOWN_FAILURES"
        )),
    }
}

fn hash(family: &str, values: &[String]) -> Result<Vec<String>, String> {
    Ok(match family {
        "sha256" => bytes(&sha2::Sha256::digest(to_bytes(values)?)),
        "keccak256" => bytes(&Keccak256::digest(to_bytes(values)?)),
        "blake2s256" => bytes(&Blake2s256::digest(to_bytes(values)?)),
        "blake3" => bytes(blake3::hash(&to_bytes(values)?).as_bytes()),
        "pedersen" => pedersen(&to_bytes(values)?)?,
        "mimc256" => mimc(values)?,
        "poseidon" => vec![poseidon(values)?],
        "poseidon2" => vec![poseidon2(values)?],
        "rescue-prime" => vec![rescue_prime(values)?],
        _ => return Err(format!("no independent reference for {family}")),
    })
}

fn read<T>(values: &[String], parse: impl Fn(&str) -> Option<T>) -> Result<Vec<T>, String> {
    values
        .iter()
        .map(|v| parse(v).ok_or_else(|| format!("cannot read the input value \"{v}\"")))
        .collect()
}

fn to_bytes(values: &[String]) -> Result<Vec<u8>, String> {
    read(values, |v| v.parse().ok())
}

fn bytes(digest: &[u8]) -> Vec<String> {
    digest.iter().map(u8::to_string).collect()
}

/// circomlib's Pedersen has no Rust implementation: these are circomlibjs's values.
fn pedersen(input: &[u8]) -> Result<Vec<String>, String> {
    let recorded: HashMap<String, Vec<String>> =
        serde_json::from_str(include_str!("../groth16_pedersen.json")).unwrap();
    let key: String = input.iter().map(|b| format!("{b:02x}")).collect();
    recorded.get(&key).cloned().ok_or_else(|| {
        "no recorded Pedersen hash for this input: run tests/groth16_pedersen.mjs".to_string()
    })
}

/// MultiMiMC7 with key 0, as 32 little-endian bytes.
fn mimc(values: &[String]) -> Result<Vec<String>, String> {
    let input = read(values, |v| v.parse().ok())?;
    let (_, mut digest) = mimc_rs::Mimc7::new().hash(input)?.to_bytes_le();
    digest.resize(32, 0);
    Ok(bytes(&digest))
}

/// Inputs longer than 16 are hashed as the benchmark's two-level tree.
fn poseidon(values: &[String]) -> Result<String, String> {
    let hasher = poseidon_rs::Poseidon::new();
    let hash = |v: &[poseidon_rs::Fr]| hasher.hash(v.to_vec()).unwrap();
    let x = read(values, poseidon_rs::Fr::from_str)?;
    let out = match x.len() {
        17 => hash(&[hash(&x[..16]), x[16]]),
        34 => hash(&[hash(&x[..16]), hash(&x[16..32]), x[32], x[33]]),
        1..=16 => hash(&x),
        n => {
            return Err(format!(
                "no independent reference for poseidon of {n} inputs"
            ));
        }
    };
    let limbs = out.into_repr().0;
    Ok(BigUint::from_bytes_le(&limbs.map(u64::to_le_bytes).concat()).to_string())
}

/// Each width is zero-padded to the next Poseidon2 state size; 17 and 34 use
/// the benchmark's two-level tree.
fn poseidon2(values: &[String]) -> Result<String, String> {
    use ark_bn254::Fr;

    fn padded<const T: usize>(x: &[Fr], permutation: impl Fn(&[Fr; T]) -> [Fr; T]) -> Fr {
        let mut state = [Fr::from(0u8); T];
        state[..x.len()].copy_from_slice(x);
        permutation(&state)[0]
    }
    let wide = |x: &[Fr]| padded(x, t16::permutation);
    let x: Vec<Fr> = read(values, |v| v.parse().ok())?;
    let out = match x.len() {
        1 | 2 => padded(&x, t2::permutation),
        3 => padded(&x, t3::permutation),
        5 => padded(&x, t8::permutation),
        9 => padded(&x, t12::permutation),
        17 => padded(&[wide(&x[..16]), x[16]], t2::permutation),
        34 => padded(
            &[wide(&x[..16]), wide(&x[16..32]), x[32], x[33]],
            t4::permutation,
        ),
        n => {
            return Err(format!(
                "no independent reference for poseidon2 of {n} inputs"
            ));
        }
    };
    Ok(out.to_string())
}

/// Rescue-Prime over BN254's scalar field with m=2, capacity 1, 128-bit
/// security and 20 rounds, written from the paper (no library has these
/// parameters). One element is absorbed per permutation, without padding.
fn rescue_prime(values: &[String]) -> Result<String, String> {
    const ROUNDS: usize = 20;
    let p: BigUint =
        "21888242871839275222246405745257275088548364400416034343698204186575808495617"
            .parse()
            .unwrap();
    let alpha = BigUint::from(5u8);
    let inverse_alpha = alpha.modinv(&(&p - 1u8)).unwrap();

    let mut shake = Shake256::default();
    shake.update(format!("Rescue-XLIX({p},2,1,128)").as_bytes());
    let mut reader = shake.finalize_xof();
    let constants: Vec<BigUint> = (0..4 * ROUNDS)
        .map(|_| {
            let mut chunk = [0u8; 33];
            XofReader::read(&mut reader, &mut chunk);
            BigUint::from_bytes_le(&chunk) % &p
        })
        .collect();
    let mds = [
        [&p - 5u8, BigUint::from(6u8)],
        [&p - 30u8, BigUint::from(31u8)],
    ];

    let mut state = [BigUint::default(), BigUint::default()];
    for value in read(values, |v| v.parse::<BigUint>().ok())? {
        state[0] = (&state[0] + value) % &p;
        for (half, c) in constants.chunks(2).enumerate() {
            let exponent = if half.is_multiple_of(2) {
                &alpha
            } else {
                &inverse_alpha
            };
            let s = [0, 1].map(|i| state[i].modpow(exponent, &p));
            state = [0, 1].map(|i| (&mds[i][0] * &s[0] + &mds[i][1] * &s[1] + &c[i]) % &p);
        }
    }
    Ok(state[0].to_string())
}

#[cfg(test)]
mod tests {
    #[test]
    fn an_input_file_that_is_not_an_object_is_an_error() {
        for json in [r#"["1", "2"]"#, r#""1""#, "1"] {
            assert!(super::input_values(json).is_err(), "{json}");
        }
    }

    #[test]
    fn an_unreadable_input_value_is_an_error_that_shows_it() {
        for (family, value) in [
            ("sha256", "256"),
            ("keccak256", "256"),
            ("blake2s256", "256"),
            ("blake3", "256"),
            ("pedersen", "256"),
            ("mimc256", "12x"),
            ("poseidon", "12x"),
            ("poseidon2", "12x"),
            ("rescue-prime", "12x"),
        ] {
            let error = super::hash(family, &[value.to_string()]).unwrap_err();
            assert!(error.contains(value), "{family}: {error}");
        }
    }

    #[test]
    fn a_mimc_input_outside_the_field_is_an_error() {
        let field_size =
            "21888242871839275222246405745257275088548364400416034343698204186575808495617";
        assert!(super::hash("mimc256", &[field_size.to_string()]).is_err());
    }
}
