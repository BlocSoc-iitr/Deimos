#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../assets/groth16/zkey"
release=${KEYS_URL:-https://github.com/BlocSoc-iitr/Deimos/releases/download/proving-keys}
# Not in this folder, because the app takes everything in it.
download=../download.zkey
trap 'rm -f "$download"' EXIT

matches() { [ -f "$2" ] && echo "$1  $2" | shasum -a 256 -c --status; }

while read -r sum key; do
  if matches "$sum" "$key"; then continue; fi
  file=${key%.zkey}-${sum:0:12}.zkey
  echo "Getting $file"
  curl -fsSL --connect-timeout 10 --retry 3 -o "$download" "$release/$file"
  if ! matches "$sum" "$download"; then
    echo "Refused it: its SHA-256 isn't the one in SHA256SUMS." >&2
    exit 1
  fi
  mv "$download" "$key"
done < SHA256SUMS
echo "All proving keys are in place."
