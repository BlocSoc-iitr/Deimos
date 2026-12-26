use risc0_zkvm::{
    guest::env,
    sha::{Impl, Sha256},
};
use std::io::Read;

fn main() {
    let mut message = Vec::new();
    // env::read would spend about 150 cycles per byte on decoding, more than the hash itself.
    env::stdin().read_to_end(&mut message).unwrap();
    env::commit_slice(Impl::hash_bytes(&message).as_bytes());
}
