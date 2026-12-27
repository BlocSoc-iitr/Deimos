global RATE: u32 = 3;
global CAPACITY: u32 = 1;
// The smallest generator of BN254's scalar field, which Noir calculates in. The base field's is 3.
global GROUP_GENERATOR: Field = 5;
global NUM_HASH_ROUNDS: u32 = 14;
global NUM_COLUMNS: u32 = 2;
global DELTA: Field = 1 / GROUP_GENERATOR;
global STATE_WIDTH: u32 = RATE + CAPACITY;
global DIGEST_SIZE: u32 = 1;

// Decimals 1 to 100 and 101 to 200 of pi, in halves because Noir refuses a number larger than the field.
global TEN_TO_50: Field = 100000000000000000000000000000000000000000000000000;
global PI_0: Field = 14159265358979323846264338327950288419716939937510 * TEN_TO_50
    + 58209749445923078164062862089986280348253421170679;
global PI_1: Field = 82148086513282306647093844609550582231725359408128 * TEN_TO_50
    + 48111745028410270193852110555964462294895493038196;

global ROUND_CONSTANTS: [[Field; STATE_WIDTH]; NUM_HASH_ROUNDS] = round_constants();

global INV_ALPHA: Field = 17510594297471420177797124596205820070838691520332827474958563349260646796493;

// The formulas of anemoi.sage, the authors' script: github.com/anemoi-hash/anemoi-hash
fn round_constants() -> [[Field; STATE_WIDTH]; NUM_HASH_ROUNDS] {
    let mut constants = [[0; STATE_WIDTH]; NUM_HASH_ROUNDS];
    let mut a = 1;
    for round in 0..NUM_HASH_ROUNDS {
        let mut b = 1;
        for i in 0..NUM_COLUMNS {
            let power = (a + b).pow_32(5);
            constants[round][i] = GROUP_GENERATOR * a * a + power;
            constants[round][i + NUM_COLUMNS] = GROUP_GENERATOR * b * b + power + DELTA;
            b *= PI_1;
        }
        a *= PI_0;
    }
    constants
}

fn mul_by_generator(x: Field) -> Field {
    x * GROUP_GENERATOR
}

unconstrained fn pow_unconstrained(base: Field) -> Field {
    let exp = INV_ALPHA;
    let mut res: Field = 1;
    let bits = exp.to_le_bits::<254>();
    for i in 0..254 {
        res *= res;
        if bits[253 - i] == 1 {
            res *= base;
        }
    }
    res
}

fn exp_by_inv_alpha(x: Field) -> Field {
    let out = unsafe { pow_unconstrained(x) };
    let out_2 = out * out;
    let out_4 = out_2 * out_2;
    assert(x == out_4 * out);
    out
}

fn apply_ark_layer(state: &mut [Field; STATE_WIDTH], round_counter: u32) {
    for i in 0..STATE_WIDTH {
        state[i] += ROUND_CONSTANTS[round_counter][i];
    }
}

fn apply_mds_layer(state: &mut [Field; STATE_WIDTH]) {
    state[0] += mul_by_generator(state[1]);
    state[1] += mul_by_generator(state[0]);
    state[3] += mul_by_generator(state[2]);
    state[2] += mul_by_generator(state[3]);
    let x = state[2];
    state[2] = state[3];
    state[3] = x;
    state[2] += state[0];
    state[3] += state[1];
    state[0] += state[2];
    state[1] += state[3];
}

fn apply_sbox(state: &mut [Field; STATE_WIDTH]) {
    let mut x: [Field; NUM_COLUMNS] = [state[0], state[1]];
    let mut y: [Field; NUM_COLUMNS] = [state[2], state[3]];
    for i in 0..NUM_COLUMNS {
        let y2 = y[i] * y[i];
        x[i] = x[i] - mul_by_generator(y2);
    }
    let mut x_alpha_inv: [Field; NUM_COLUMNS] = [0; NUM_COLUMNS];
    for i in 0..NUM_COLUMNS {
        x_alpha_inv[i] = exp_by_inv_alpha(x[i]);
    }
    for i in 0..NUM_COLUMNS {
        y[i] = y[i] - x_alpha_inv[i];
    }
    for i in 0..NUM_COLUMNS {
        let y2 = y[i] * y[i];
        x[i] = x[i] + GROUP_GENERATOR * y2 + DELTA;
    }
    for i in 0..NUM_COLUMNS {
        state[i] = x[i];
        state[i + NUM_COLUMNS] = y[i];
    }
}

fn anemoi_permutation(state: &mut [Field; STATE_WIDTH]) {
    for round in 0..NUM_HASH_ROUNDS {
        apply_ark_layer(state, round);
        apply_mds_layer(state);
        apply_sbox(state);
    }
    apply_mds_layer(state);
}

pub fn hash<let N: u32>(input: [Field; N]) -> [Field; DIGEST_SIZE] {
    let mut state = [0 as Field; STATE_WIDTH];
    let mut rate_idx: u32 = 0;
    for i in 0..N {
        state[rate_idx] = state[rate_idx] + input[i];
        rate_idx += 1;
        if rate_idx == RATE {
            anemoi_permutation(&mut state);
            rate_idx = 0;
        }
    }
    // Compute sigma: sigma = (N % RATE == 0) ? 1 : 0
    let sigma: Field = if N % RATE == 0 { 1 } else { 0 };
    state[STATE_WIDTH - 1] = state[STATE_WIDTH - 1] + sigma;
    if sigma == 0 {
        state[rate_idx] = state[rate_idx] + 1;
        anemoi_permutation(&mut state);
    }
    [state[0]]
}
