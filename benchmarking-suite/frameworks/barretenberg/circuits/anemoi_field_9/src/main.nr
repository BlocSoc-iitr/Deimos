use anemoi::{anemoi_permutation, DIGEST_SIZE, RATE, STATE_WIDTH};

// Not anemoi::hash: nargo 1.0.0-beta.8 turns that into another circuit than the one the app has a key for.
fn main(input: [Field; 9]) -> pub [Field; DIGEST_SIZE] {
    let mut state = [0 as Field; STATE_WIDTH];
    let mut rate_idx: u32 = 0;
    for i in 0..9 {
        state[rate_idx] = state[rate_idx] + input[i];
        rate_idx += 1;
        if rate_idx == RATE {
            anemoi_permutation(&mut state);
            rate_idx = 0;
        }
    }
    // Compute sigma: sigma = (N % RATE == 0) ? 1 : 0
    let sigma: Field = if 9 % RATE == 0 { 1 } else { 0 };
    state[STATE_WIDTH - 1] = state[STATE_WIDTH - 1] + sigma;
    if sigma == 0 {
        state[rate_idx] = state[rate_idx] + 1;
        anemoi_permutation(&mut state);
    }
    [state[0]]
}
