use super::{G1, G2, Groth16Proof, ProofLib};
use crate::MoproError;
use circom_prover::prover::{
    ProofLib as CircomProverProofLib,
    circom::{G1 as CircomProverG1, G2 as CircomProverG2, Proof as CircomProverProof},
};
use num_bigint::BigUint;
use std::str::FromStr;

impl From<CircomProverProof> for Groth16Proof {
    fn from(proof: CircomProverProof) -> Self {
        Groth16Proof {
            a: proof.a.into(),
            b: proof.b.into(),
            c: proof.c.into(),
            protocol: proof.protocol,
            curve: proof.curve,
        }
    }
}

impl TryFrom<Groth16Proof> for CircomProverProof {
    type Error = MoproError;

    fn try_from(proof: Groth16Proof) -> Result<Self, Self::Error> {
        Ok(CircomProverProof {
            a: proof.a.try_into()?,
            b: proof.b.try_into()?,
            c: proof.c.try_into()?,
            protocol: proof.protocol,
            curve: proof.curve,
        })
    }
}

impl From<CircomProverG1> for G1 {
    fn from(g1: CircomProverG1) -> Self {
        G1 {
            x: g1.x.to_string(),
            y: g1.y.to_string(),
            z: g1.z.to_string(),
        }
    }
}

impl TryFrom<G1> for CircomProverG1 {
    type Error = MoproError;

    fn try_from(g1: G1) -> Result<Self, Self::Error> {
        Ok(CircomProverG1 {
            x: BigUint::from_str(g1.x.as_str())
                .map_err(|e| MoproError::Groth16Error(format!("Invalid G1.x: {}", e)))?,
            y: BigUint::from_str(g1.y.as_str())
                .map_err(|e| MoproError::Groth16Error(format!("Invalid G1.y: {}", e)))?,
            z: BigUint::from_str(g1.z.as_str())
                .map_err(|e| MoproError::Groth16Error(format!("Invalid G1.z: {}", e)))?,
        })
    }
}

impl From<CircomProverG2> for G2 {
    fn from(g2: CircomProverG2) -> Self {
        let x = vec![g2.x[0].to_string(), g2.x[1].to_string()];
        let y = vec![g2.y[0].to_string(), g2.y[1].to_string()];
        let z = vec![g2.z[0].to_string(), g2.z[1].to_string()];
        G2 { x, y, z }
    }
}

impl TryFrom<G2> for CircomProverG2 {
    type Error = MoproError;

    fn try_from(g2: G2) -> Result<Self, Self::Error> {
        let parse = |v: &[String], coord: &str| -> Result<Vec<BigUint>, MoproError> {
            v.iter()
                .map(|p| {
                    BigUint::from_str(p.as_str()).map_err(|e| {
                        MoproError::Groth16Error(format!("Invalid G2.{}: {}", coord, e))
                    })
                })
                .collect()
        };
        let x = parse(&g2.x, "x")?;
        let y = parse(&g2.y, "y")?;
        let z = parse(&g2.z, "z")?;
        Ok(CircomProverG2 {
            x: [x[0].clone(), x[1].clone()],
            y: [y[0].clone(), y[1].clone()],
            z: [z[0].clone(), z[1].clone()],
        })
    }
}

impl Into<CircomProverProofLib> for ProofLib {
    fn into(self) -> CircomProverProofLib {
        match self {
            ProofLib::Arkworks => CircomProverProofLib::Arkworks,
            ProofLib::Rapidsnark => CircomProverProofLib::Rapidsnark,
        }
    }
}
