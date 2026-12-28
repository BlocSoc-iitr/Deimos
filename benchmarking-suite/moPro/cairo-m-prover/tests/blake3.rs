use cairo_m_common::{InputValue, Program, abi_codec::CairoMValue};
use cairo_m_runner::{RunnerOptions, run_cairo_program};

#[test]
fn a_partial_block_after_a_full_one_is_hashed_right() {
    let program: Program = serde_json::from_str(include_str!(
        "../../mopro-example-app/flutter/assets/cairo-m/cairo_blake3.json"
    ))
    .unwrap();
    let message: Vec<u8> = (0..65).collect();
    let words = message.chunks(4).map(|chunk| {
        let mut word = [0; 4];
        word[..chunk.len()].copy_from_slice(chunk);
        InputValue::Number(u32::from_le_bytes(word).into())
    });
    let args = [
        InputValue::List(words.collect()),
        InputValue::Number(message.len() as i64),
    ];

    let run = run_cairo_program(&program, "blake3_hash", &args, RunnerOptions::default()).unwrap();

    // input_len 65 in https://github.com/BLAKE3-team/BLAKE3/blob/master/test_vectors/test_vectors.json
    let hash = [
        0xde1e5fa0u32,
        0xbe70df6d,
        0x2be8fffd,
        0x0e99ceaa,
        0x8eb6e8c9,
        0x3a63f2d8,
        0xd1c30ecb,
        0x6b263dee,
    ]
    .map(|word| CairoMValue::U32(word.swap_bytes()));
    assert_eq!(run.return_values, [CairoMValue::Array(hash.to_vec())]);
}
