#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
keys=${1:-$PWD/assets/provekit}
circuits=$(mktemp -d)
trap 'rm -rf "$circuits"' EXIT
cp -R ../../../frameworks/barretenberg/circuits/{anemoi,mimc_field,poseidon_field,rescue_prime}* "$circuits"
cd "$circuits"

# Barretenberg needs these circuits in Noir 1.0.0-beta.8, and ProveKit 1.2.1 in Noir 1.0.0.
# No version of the mimc and poseidon libraries works with both.
perl -pi -e 's/\bdep:://; s/ == 1 \{/ as bool {/' */src/*.nr
perl -pi -e 's/v0\.1\.0/v0.1.1/' mimc_field_*/Nargo.toml
perl -pi -e 's/v0\.1\.1/v0.4.0/' poseidon_field_*/Nargo.toml

for circuit in *_field_*; do
  provekit-cli prepare "$circuit" --pkp "$keys/$circuit.pkp" --pkv "$keys/$circuit.pkv"
done
