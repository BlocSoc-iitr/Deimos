pragma circom 2.1.2;

include "../circomlib/circuits/bitify.circom";
include "../circomlib/circuits/mimc.circom";

/**
 * Converts a field element to N bytes array
 * @input  in  The input field element
 * @output out The N bytes (little-endian)
 */
template HashToBytes(N) {
    signal input in;       // Field element
    signal output out[N]; // N bytes array
    
    // Strict, because 256 bits also have room for the number plus the field's size
    component num2bits = Num2Bits_strict();
    num2bits.in <== in;    

    component bits_to_bytes[N];
    
    for (var i = 0; i < N; i++) {
    bits_to_bytes[i] = Bits2Num(8);

        for (var j = 0; j < 8; j++) {
            bits_to_bytes[i].in[j] <== i*8 + j < 254 ? num2bits.out[i*8 + j] : 0;
        }
        
        out[i] <== bits_to_bytes[i].out;
    }
}

template Main(N) {
    signal input in[N];
    signal output out[32];

    component mimc = MultiMiMC7(N, 91);
    for (var i = 0; i < N; i++) {
        mimc.in[i] <== in[i];
    }
    mimc.k <== 0;

    component hashToBytes = HashToBytes(32);

    hashToBytes.in <== mimc.out;

    for (var i = 0; i < 32; i++) {
        out[i] <== hashToBytes.out[i];
    }
}
