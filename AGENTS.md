# Instructions for coding agents

## Proving keys

The Groth16 proving keys (`*.zkey`) belong in the GitHub release [`proving-keys`](https://github.com/BlocSoc-iitr/Deimos/releases/tag/proving-keys), not in Git LFS. LFS allows our whole organization 10 GB of downloads a month, and the keys are 800 MB. A release has no limit.

- A new or changed key is a new file in the release, named `<key>-<first 12 characters of its SHA-256>.zkey`, such as `sha256_16-d1336017c49c.zkey`.
- Never replace or delete a file in the release, so that every version of the code finds its own keys.
- Uploading needs write access: `gh release upload proving-keys <file> -R BlocSoc-iitr/Deimos`. Without it, say in the PR which keys a maintainer has to upload.
- Don't let a script or a GitHub check download keys from Git LFS.
- For now the app still reads its keys from Git LFS, in `benchmarking-suite/moPro/mopro-example-app/flutter/assets/groth16/zkey`. Until that changes, a new key has to be in both places.
