pragma circom 2.0.0;

include "./pedersen.circom";

component main {public[in]} = PedersenBytes(128);
