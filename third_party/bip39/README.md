# BIP39 English data provenance

Source: [Dart bip39 1.0.6 archive](https://pub.dev/api/archives/bip39-1.0.6.tar.gz),
`lib/src/wordlists/english.dart`; public test vectors are the entropy/mnemonic
columns of `test/vectors.json`. No seed derivation is used by account recovery.

Ente `3cc9103a3126de07f79a4465cf0b9922903de54b` locks this exact package in
[`mobile/pubspec.lock`](https://github.com/ente-io/ente/blob/3cc9103a3126de07f79a4465cf0b9922903de54b/mobile/pubspec.lock).
Archive SHA-256 (verified against that lock):
`de1ee27ebe7d96b84bb3a04a4132a0a3007dcdd5ad27dd14aa87a29d97c45edc`.

The ordered data contains **2048 distinct nonempty lowercase ASCII words**.
Canonical serialization is UTF-8 without BOM, one word per LF line, **including
the final LF**. SHA-256:
`2f5eed53a4727b4bf8880d8f3f199efc90e58503646d9ff8eff3a2ed3b24dbda`.
This is byte-identical to Bitcoin BIPs
[`bip-0039/english.txt` at ce1862ac6bcffa1dd20aad858380e51e66e949ea](https://github.com/bitcoin/bips/blob/ce1862ac6bcffa1dd20aad858380e51e66e949ea/bip-0039/english.txt).
This hash describes the data serialization, not the ArkTS wrapper file.

Copyright 2018, anicdh. The package's **BSD-3-Clause** license is reproduced
unmodified in [LICENSE](LICENSE). It permits source/binary redistribution with
modification subject to retaining the notice, conditions, disclaimer and no
endorsement. Retain this notice and license when distributing these components
within the AGPL project, including future public source and binary distribution.
The old source comment claiming public domain has been removed.

Reproduce data and fixtures from the downloaded, hash-verified package:

```powershell
node tools/generate-bip39.mjs .cache/bip39-authority/bip39-1.0.6
```

The script validates the canonical data hash before writing production words and
test fixtures. The adjacent `.tar.gz` must match Ente's locked archive digest.
HOST tests independently assert the production data hash and all 24 public vectors.
