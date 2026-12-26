use mopro_example_app::{ProofLib, generate_groth16_proof, verify_groth16_proof};
use num_bigint::BigUint;
use std::{
    collections::HashMap,
    env, fs,
    io::Read,
    path::{Path, PathBuf},
    process::{Command, ExitCode},
    time::Instant,
};

const KNOWN_FAILURES: [(&str, &str); 1] = [("blake3", "#154")];

struct Case {
    system: String,
    zkey: String,
    input: String,
}

impl Case {
    fn circuit(&self) -> &str {
        Path::new(&self.zkey).file_stem().unwrap().to_str().unwrap()
    }

    fn name(&self) -> String {
        format!("{}/{}", self.circuit(), self.system)
    }
}

fn flutter() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("flutter")
}

/// Each case runs in a child process, so a crash in native code fails that case only.
fn main() -> ExitCode {
    let args: Vec<String> = env::args().skip(1).collect();
    match args.as_slice() {
        [flag, system, zkey, input] if flag == "--case" => {
            let case = Case {
                system: system.clone(),
                zkey: zkey.clone(),
                input: input.clone(),
            };
            match check(&case) {
                Ok(line) => {
                    println!("{line}");
                    ExitCode::SUCCESS
                }
                Err(reason) => {
                    println!("FAIL {reason}");
                    ExitCode::FAILURE
                }
            }
        }
        [] => run(None),
        [only] => run(Some(only)),
        _ => {
            eprintln!("usage: groth16 [circuit | circuit/system]");
            ExitCode::FAILURE
        }
    }
}

fn app_cases() -> Vec<Case> {
    let dart = env::var("DART").unwrap_or_else(|_| "dart".to_string());
    let output = Command::new(&dart)
        .arg("tool/groth16_circuits.dart")
        .current_dir(flutter())
        .output()
        .unwrap_or_else(|e| panic!("cannot run `{dart}` (put it on PATH or set $DART): {e}"));
    assert!(
        output.status.success(),
        "listing the app's circuits failed:\n{}",
        String::from_utf8_lossy(&output.stderr)
    );
    let cases: Vec<Case> = String::from_utf8(output.stdout)
        .unwrap()
        .lines()
        .map(|line| {
            let [system, zkey, input] = line.split('\t').collect::<Vec<_>>()[..] else {
                panic!("unexpected line from the circuit list: {line}");
            };
            Case {
                system: system.to_string(),
                zkey: zkey.to_string(),
                input: input.to_string(),
            }
        })
        .collect();
    assert!(!cases.is_empty(), "the app lists no Groth16 circuits");
    cases
}

fn run(only: Option<&String>) -> ExitCode {
    let mut cases = app_cases();
    if let Some(only) = only {
        cases.retain(|case| case.circuit() == only || case.name() == *only);
        if cases.is_empty() {
            eprintln!("no Groth16 circuit in the app is called {only}");
            return ExitCode::FAILURE;
        }
    }

    let start = Instant::now();
    let mut failed = Vec::new();
    let mut known = Vec::new();
    for case in &cases {
        let line = run_in_child(case);
        println!("{:<32} {line}", case.name());
        if line.starts_with("FAIL") {
            failed.push(case.name());
        } else if line.starts_with("KNOWN FAILURE") {
            known.push(case.name());
        }
    }

    println!(
        "\n{} run: {} passed, {} known failures, {} failed, in {:.1}s",
        cases.len(),
        cases.len() - failed.len() - known.len(),
        known.len(),
        failed.len(),
        start.elapsed().as_secs_f64()
    );
    for (title, names) in [("known failures", &known), ("failed", &failed)] {
        if !names.is_empty() {
            println!("{title}: {}", names.join(", "));
        }
    }
    if failed.is_empty() {
        ExitCode::SUCCESS
    } else {
        ExitCode::FAILURE
    }
}

fn run_in_child(case: &Case) -> String {
    let output = Command::new(env::current_exe().unwrap())
        .args(["--case", &case.system, &case.zkey, &case.input])
        .output()
        .unwrap();
    let stdout = String::from_utf8_lossy(&output.stdout);
    let last = stdout.lines().last().unwrap_or_default();
    let passed = last == "PASS" || last.starts_with("KNOWN FAILURE");
    if (output.status.success() && passed) || last.starts_with("FAIL ") {
        return last.to_string();
    }
    let stderr = String::from_utf8_lossy(&output.stderr);
    let mut tail: Vec<&str> = stderr
        .lines()
        .filter(|line| !line.is_empty() && !line.starts_with("note:"))
        .rev()
        .take(3)
        .collect();
    tail.reverse();
    format!("FAIL crashed ({}): {}", output.status, tail.join(" | "))
}

fn check(case: &Case) -> Result<String, String> {
    let zkey_path = flutter().join(&case.zkey);
    let mut head = Vec::new();
    fs::File::open(&zkey_path)
        .and_then(|file| file.take(40).read_to_end(&mut head))
        .map_err(|e| format!("cannot read {}: {e}", case.zkey))?;
    if head.starts_with(b"version https://git-lfs") {
        return Err(format!(
            "{} is a Git LFS pointer: run `git lfs pull`",
            case.zkey
        ));
    }
    let zkey = zkey_path.to_str().unwrap().to_string();

    let json = fs::read_to_string(flutter().join(&case.input))
        .map_err(|e| format!("cannot read {}: {e}", case.input))?;
    let mut json: serde_json::Value = serde_json::from_str(&json).unwrap();
    let values: Vec<String> =
        serde_json::from_value(json["in"].take()).map_err(|e| format!("{}: {e}", case.input))?;
    let inputs = serde_json::json!({ "in": values }).to_string();

    let (family, _) = case.circuit().rsplit_once('_').unwrap();
    let hash = reference::hash(family, &values)?;

    let proof_lib = || match case.system.as_str() {
        "arkworks" => ProofLib::Arkworks,
        "rapidsnark" => ProofLib::Rapidsnark,
        other => panic!("unknown system {other}"),
    };
    let mut result = generate_groth16_proof(zkey.clone(), inputs, proof_lib())
        .map_err(|e| format!("no proof: {e:?}"))?;
    if result.inputs.len() != hash.len() + values.len() || result.inputs[hash.len()..] != values[..]
    {
        return Err(format!(
            "public signals are not {} hash values followed by the input",
            hash.len()
        ));
    }
    let matches = result.inputs[..hash.len()] == hash[..];

    let verified = verify_groth16_proof(zkey.clone(), result.clone(), proof_lib())
        .map_err(|e| format!("verification failed: {e:?}"))?;
    if !verified {
        return Err("the proof does not verify".to_string());
    }
    result.inputs[0] = (result.inputs[0].parse::<BigUint>().unwrap() + 1u8).to_string();
    let tampered = verify_groth16_proof(zkey, result, proof_lib())
        .map_err(|e| format!("verification of a changed hash failed: {e:?}"))?;
    if tampered {
        return Err("a proof with a changed hash is accepted".to_string());
    }

    let known = KNOWN_FAILURES.iter().find(|(name, _)| *name == family);
    match (matches, known) {
        (true, None) => Ok("PASS".to_string()),
        (false, None) => Err("wrong hash".to_string()),
        (false, Some((_, issue))) => Ok(format!("KNOWN FAILURE {issue}: wrong hash")),
        (true, Some((_, issue))) => Err(format!(
            "the hash is right now ({issue}): delete {family} from KNOWN_FAILURES"
        )),
    }
}

/// The expected public hash, from implementations independent of the circuits.
mod reference {
    use super::*;
    use blake2::{Blake2s256, Digest};
    use ff_ce::PrimeField as _;
    use sha3::{
        Keccak256, Shake256,
        digest::{ExtendableOutput, Update, XofReader},
    };
    use taceo_poseidon2::bn254::{t2, t3, t4, t8, t12, t16};

    pub fn hash(family: &str, values: &[String]) -> Result<Vec<String>, String> {
        Ok(match family {
            "sha256" => bytes(&sha2::Sha256::digest(to_bytes(values))),
            "keccak256" => bytes(&Keccak256::digest(to_bytes(values))),
            "blake2s256" => bytes(&Blake2s256::digest(to_bytes(values))),
            "blake3" => bytes(blake3::hash(&to_bytes(values)).as_bytes()),
            "pedersen" => pedersen(&to_bytes(values))?,
            "mimc256" => mimc(values),
            "poseidon" => vec![poseidon(values)],
            "poseidon2" => vec![poseidon2(values)?],
            "rescue-prime" => vec![rescue_prime(values)],
            _ => return Err(format!("no independent reference for {family}")),
        })
    }

    fn to_bytes(values: &[String]) -> Vec<u8> {
        values.iter().map(|v| v.parse().unwrap()).collect()
    }

    fn bytes(digest: &[u8]) -> Vec<String> {
        digest.iter().map(u8::to_string).collect()
    }

    /// circomlib's Pedersen has no Rust implementation: these are circomlibjs's values.
    fn pedersen(input: &[u8]) -> Result<Vec<String>, String> {
        let recorded: HashMap<String, Vec<String>> =
            serde_json::from_str(include_str!("groth16_pedersen.json")).unwrap();
        let key: String = input.iter().map(|b| format!("{b:02x}")).collect();
        recorded.get(&key).cloned().ok_or_else(|| {
            "no recorded Pedersen hash for this input: run tests/groth16_pedersen.mjs".to_string()
        })
    }

    /// MultiMiMC7 with key 0, as 32 little-endian bytes.
    fn mimc(values: &[String]) -> Vec<String> {
        let input = values.iter().map(|v| v.parse().unwrap()).collect();
        let (_, mut digest) = mimc_rs::Mimc7::new().hash(input).unwrap().to_bytes_le();
        digest.resize(32, 0);
        bytes(&digest)
    }

    /// Inputs longer than 16 are hashed as the benchmark's two-level tree.
    fn poseidon(values: &[String]) -> String {
        let hasher = poseidon_rs::Poseidon::new();
        let hash = |v: &[poseidon_rs::Fr]| hasher.hash(v.to_vec()).unwrap();
        let x: Vec<_> = values
            .iter()
            .map(|v| poseidon_rs::Fr::from_str(v).unwrap())
            .collect();
        let out = match x.len() {
            17 => hash(&[hash(&x[..16]), x[16]]),
            34 => hash(&[hash(&x[..16]), hash(&x[16..32]), x[32], x[33]]),
            _ => hash(&x),
        };
        let limbs = out.into_repr().0;
        BigUint::from_bytes_le(&limbs.map(u64::to_le_bytes).concat()).to_string()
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
        let x: Vec<Fr> = values.iter().map(|v| v.parse().unwrap()).collect();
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
    /// parameters). One element is absorbed per permutation, and the padding is a single 1.
    fn rescue_prime(values: &[String]) -> String {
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
        for value in values.iter().map(String::as_str).chain(["1"]) {
            state[0] = (&state[0] + value.parse::<BigUint>().unwrap()) % &p;
            for (half, c) in constants.chunks(2).enumerate() {
                let exponent = if half % 2 == 0 {
                    &alpha
                } else {
                    &inverse_alpha
                };
                let s = [0, 1].map(|i| state[i].modpow(exponent, &p));
                state = [0, 1].map(|i| (&mds[i][0] * &s[0] + &mds[i][1] * &s[1] + &c[i]) % &p);
            }
        }
        state[0].to_string()
    }
}
