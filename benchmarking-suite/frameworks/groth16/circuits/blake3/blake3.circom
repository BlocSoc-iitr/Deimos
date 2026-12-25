/*
	Common functionality for Blake3.
*/

pragma circom 2.0.0;

//------------------------------------------------------------------------------

/*
	BLAKE3 applies the same permutation to the message between rounds.
	This is different from BLAKE2 which cycles through 10 different permutations.
	
	BLAKE3's MSG_PERMUTATION applied to message indices:
	[2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8]
*/
template Blake3Permute() {
	signal input inp[16];
	signal output out[16];

	// BLAKE3's message permutation (same between all rounds)
	var sigma[16] = [2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8];

	for(var j=0; j<16; j++) { 
		out[j] <== inp[sigma[j]]; 
	}
}

//------------------------------------------------------------------------------
// XOR 2 bits together

template XOR2() {
	signal input  x;
	signal input  y;
	signal output out;

	// If x = 0, then out = y and vice versa
	// If both are 1, the output is 0
	out <== x + y - 2*x*y;
}

//------------------------------------------------------------------------------
// XOR 2 words together

template XorWord2(n) {
	signal input  x;
	signal input  y;

	signal out_bits[n];
	signal output out_word;

	component tb_x = ToBits(n); 
	component tb_y = ToBits(n);

	tb_x.inp <== x;
	tb_y.inp <== y;  

	component xor[n];

	var acc = 0;
	for(var i=0; i<n; i++) { 
		xor[i] = XOR2();
		xor[i].x   <== tb_x.out[i];
		xor[i].y   <== tb_y.out[i];
		xor[i].out ==> out_bits[i];
		acc += out_bits[i] * (2**i);
	}

	out_word <== acc;
}

//------------------------------------------------------------------------------
// decompose an n-bit number into bits

template ToBits(n) {
	signal input  inp;
	signal output out[n];

	var sum = 0;
	for(var i=0; i<n; i++) {
		out[i] <-- (inp >> i) & 1;
		out[i] * (1-out[i]) === 0;
		sum += (1<<i) * out[i];
	}

	inp === sum;
}

//------------------------------------------------------------------------------
// decompose a 33-bit number into the low 32 bits and the remaining 1 bit

template Bits33() {
	signal input  inp;
	signal output out_bits[32];
	signal output out_word;
	signal u;

	var sum = 0;
	for(var i=0; i<32; i++) {
		out_bits[i] <-- (inp >> i) & 1;
		out_bits[i] * (1-out_bits[i]) === 0;
		sum += (1<<i) * out_bits[i];
	}

	u <-- (inp >> 32) & 1;
	u*(1-u) === 0;

	inp === sum + (1<<32)*u;
	out_word <== sum;
}

//------------------------------------------------------------------------------
// decompose a 34-bit number into the low 32 bits and the remaining 2 bits

template Bits34() {
	signal input  inp;
	signal output out_bits[32];
	signal output out_word;
	signal u,v;

	var sum = 0;
	for(var i=0; i<32; i++) {
		out_bits[i] <-- (inp >> i) & 1;
		out_bits[i] * (1-out_bits[i]) === 0;
		sum += (1<<i) * out_bits[i];
	}

	u <-- (inp >> 32) & 1;
	v <-- (inp >> 33) & 1;
	u*(1-u) === 0;
	v*(1-v) === 0;

	inp === sum + (1<<32)*u + (1<<33)*v;
	out_word <== sum;
}

//------------------------------------------------------------------------------
// decompose a 65-bit number into the low 64 bits and the remaining 1 bit

template Bits65() {
	signal input  inp;
	signal output out_bits[64];
	signal output out_word;
	signal u;

	var sum = 0;
	for(var i=0; i<64; i++) {
		out_bits[i] <-- (inp >> i) & 1;
		out_bits[i] * (1-out_bits[i]) === 0;
		sum += (1<<i) * out_bits[i];
	}

	u <-- (inp >> 64) & 1;
	u*(1-u) === 0;

	inp === sum + (1<<64)*u;
	out_word <== sum;
}

//------------------------------------------------------------------------------
// decompose a 66-bit number into the low 64 bits and the remaining 2 bits

template Bits66() {
	signal input  inp;
	signal output out_bits[64];
	signal output out_word;
	signal u,v;

	var sum = 0;
	for(var i=0; i<64; i++) {
		out_bits[i] <-- (inp >> i) & 1;
		out_bits[i] * (1-out_bits[i]) === 0;
		sum += (1<<i) * out_bits[i];
	}

	u <-- (inp >> 64) & 1;
	v <-- (inp >> 65) & 1;
	u*(1-u) === 0;
	v*(1-v) === 0;

	inp === sum + (1<<64)*u + (1<<65)*v;
	out_word <== sum;
}

//------------------------------------------------------------------------------
// Rotate right operation for 32-bit words
// R is the rotation amount

template RotRight(R) {
	signal input inp_bits[32];
	signal output out_bits[32];
	signal output out_word;
	
	var acc = 0;
	for(var i=0; i<32; i++) {
		out_bits[i] <== inp_bits[(i+R) % 32];
		acc += out_bits[i] * (2**i);
	}
	out_word <== acc;
}

template RotRightWord(R) {
	signal input inp_word;
	signal output out_word;
	
	component tb = ToBits(32);
	component rot = RotRight(R);
	
	tb.inp <== inp_word;
	tb.out ==> rot.inp_bits;
	out_word <== rot.out_word;
}

//------------------------------------------------------------------------------
// Blake3 G function (mixing function)
// Operates on 4 words: a, b, c, d
// Uses message words x and y

template Blake3G(a, b, c, d) {
	signal input v[16];
	signal input x;
	signal input y;
	signal output out[16];
	
	// Copy unchanged words
	for(var i=0; i<16; i++) {
		if ((i!=a) && (i!=b) && (i!=c) && (i!=d)) {
			out[i] <== v[i];
		}
	}
	
	// Blake3 G function operations (sequential state updates):
	// a = (a + b + x)
	// d = (d ^ a) >>> 16
	// c = (c + d)  
	// b = (b ^ c) >>> 12
	// a = (a + b + y)
	// d = (d ^ a) >>> 8
	// c = (c + d)
	// b = (b ^ c) >>> 7
	
	component add1 = Bits34();  // a + b + x needs 34 bits
	component add2 = Bits33();  // c + d needs 33 bits
	component add3 = Bits34();  // a + b + y needs 34 bits
	component add4 = Bits33();  // c + d needs 33 bits
	
	component rot1 = RotRightWord(16);
	component rot2 = RotRightWord(12);
	component rot3 = RotRightWord(8);
	component rot4 = RotRightWord(7);
	
	component xor1 = XorWord2(32);
	component xor2 = XorWord2(32);
	component xor3 = XorWord2(32);
	component xor4 = XorWord2(32);
	
	// Intermediate state signals
	signal a1, a2, b1, b2, c1, c2, d1, d2;
	
	// First half: a1 = (a + b + x)
	add1.inp <== v[a] + v[b] + x;
	a1 <== add1.out_word;
	
	// d1 = (d ^ a1) >>> 16
	xor1.x <== v[d];
	xor1.y <== a1;
	rot1.inp_word <== xor1.out_word;
	d1 <== rot1.out_word;
	
	// c1 = (c + d1)
	add2.inp <== v[c] + d1;
	c1 <== add2.out_word;
	
	// b1 = (b ^ c1) >>> 12
	xor2.x <== v[b];
	xor2.y <== c1;
	rot2.inp_word <== xor2.out_word;
	b1 <== rot2.out_word;
	
	// Second half: a2 = (a1 + b1 + y)
	add3.inp <== a1 + b1 + y;
	a2 <== add3.out_word;
	
	// d2 = (d1 ^ a2) >>> 8
	xor3.x <== d1;
	xor3.y <== a2;
	rot3.inp_word <== xor3.out_word;
	d2 <== rot3.out_word;
	
	// c2 = (c1 + d2)
	add4.inp <== c1 + d2;
	c2 <== add4.out_word;
	
	// b2 = (b1 ^ c2) >>> 7
	xor4.x <== b1;
	xor4.y <== c2;
	rot4.inp_word <== xor4.out_word;
	b2 <== rot4.out_word;
	
	// Assign final outputs
	out[a] <== a2;
	out[b] <== b2;
	out[c] <== c2;
	out[d] <== d2;
}

//------------------------------------------------------------------------------
// Blake3 single round (7 rounds total)

template Blake3Round() {
	signal input inp[16];
	signal input msg[16];
	signal output out[16];
	
	component GS[8];
	signal vs[9][16];
	
	inp ==> vs[0];
	
	GS[0] = Blake3G(0, 4, 8, 12);  GS[0].x <== msg[0];  GS[0].y <== msg[1];
	GS[1] = Blake3G(1, 5, 9, 13);  GS[1].x <== msg[2];  GS[1].y <== msg[3];
	GS[2] = Blake3G(2, 6, 10, 14); GS[2].x <== msg[4];  GS[2].y <== msg[5];
	GS[3] = Blake3G(3, 7, 11, 15); GS[3].x <== msg[6];  GS[3].y <== msg[7];
	
	GS[4] = Blake3G(0, 5, 10, 15); GS[4].x <== msg[8];  GS[4].y <== msg[9];
	GS[5] = Blake3G(1, 6, 11, 12); GS[5].x <== msg[10]; GS[5].y <== msg[11];
	GS[6] = Blake3G(2, 7, 8, 13);  GS[6].x <== msg[12]; GS[6].y <== msg[13];
	GS[7] = Blake3G(3, 4, 9, 14);  GS[7].x <== msg[14]; GS[7].y <== msg[15];
	
	for(var i=0; i<8; i++) {
		GS[i].v <== vs[i];
		GS[i].out ==> vs[i+1];
	}
	
	out <== vs[8];
}

//------------------------------------------------------------------------------
// Blake3 compression function
// 7 rounds (simpler than Blake2's 10 rounds)

template Blake3Compress() {
	signal input h[8];      // chaining value (8 words)
	signal input m[16];     // message block (16 words)
	signal input t[2];      // counter (low, high)
	signal input b;         // block length in bytes
	signal input d;         // flags
	signal output out[8];   // new chaining value

	// Blake3 IV
	var iv[4] = [0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A];

	signal vs[8][16];
	for(var i=0; i<8; i++) {
		vs[0][i] <== h[i];
	}
	for(var i=0; i<4; i++) {
		vs[0][i+8] <== iv[i];
	}
	vs[0][12] <== t[0];
	vs[0][13] <== t[1];
	vs[0][14] <== b;
	vs[0][15] <== d;

	// 7 rounds, the message is permuted between them
	signal ms[7][16];
	ms[0] <== m;
	component rounds[7];
	component perms[6];
	for(var i=0; i<7; i++) {
		rounds[i] = Blake3Round();
		rounds[i].msg <== ms[i];
		rounds[i].inp <== vs[i];
		rounds[i].out ==> vs[i+1];
		if (i < 6) {
			perms[i] = Blake3Permute();
			perms[i].inp <== ms[i];
			perms[i].out ==> ms[i+1];
		}
	}

	// Finalize: XOR the two halves of the state
	component fin[8];
	for(var i=0; i<8; i++) {
		fin[i] = XorWord2(32);
		fin[i].x <== vs[7][i];
		fin[i].y <== vs[7][i+8];
		fin[i].out_word ==> out[i];
	}
}

//------------------------------------------------------------------------------
// Blake3 hash function - bytes input/output wrapper

template Blake3Bytes(n) {
	signal input in[n];
	signal output out[32];

	// One chunk. Longer messages need BLAKE3's tree of chunks.
	assert(n > 0 && n <= 1024);

	var num_blocks = (n + 63) \ 64;  // Number of 64-byte blocks

	// Initial state (Blake3 IV)
	var iv[8] = [0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A,
	             0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19];

	signal hs[num_blocks+1][8];
	for(var i=0; i<8; i++) {
		hs[0][i] <== iv[i];
	}

	signal blocks[num_blocks][16];
	component compress[num_blocks];
	for(var i=0; i<num_blocks; i++) {
		// Pack bytes into words
		for(var k=0; k<16; k++) {
			var acc = 0;
			for(var q=0; q<4; q++) {
				var idx = i*64 + k*4 + q;
				if (idx < n) {
					acc += in[idx] * (256**q);
				}
			}
			blocks[i][k] <== acc;
		}

		var last = (i == num_blocks-1);
		compress[i] = Blake3Compress();
		compress[i].h <== hs[i];
		compress[i].m <== blocks[i];
		compress[i].t <== [0, 0];
		compress[i].b <== last ? n - 64*i : 64;
		// CHUNK_START = 1, CHUNK_END = 2, ROOT = 8
		compress[i].d <== ((i == 0) ? 1 : 0) + (last ? 2 + 8 : 0);
		compress[i].out ==> hs[i+1];
	}

	// Convert output words to bytes
	component tbs[8];
	for(var j=0; j<8; j++) {
		tbs[j] = ToBits(32);
		tbs[j].inp <== hs[num_blocks][j];
	}
	
	// Pack bits into bytes
	for(var j=0; j<32; j++) {
		var word_idx = j \ 4;
		var byte_idx = j % 4;
		var bit_start = byte_idx * 8;
		var acc = 0;
		for(var b=0; b<8; b++) {
			acc += tbs[word_idx].out[bit_start + b] * (2**b);
		}
		out[j] <== acc;
	}
}

//------------------------------------------------------------------------------