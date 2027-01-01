# v0.2.0-alpha

[Download the prerelease](https://github.com/october-pig/ente-auth-harmonyos/releases/tag/v0.2.0-alpha)
or read the [previous release notes](https://github.com/october-pig/ente-auth-harmonyos/blob/v0.1.0-alpha/docs/RELEASE_NOTES.md).

This unofficial community port is independent of Ente. It is Alpha software
and has not had an independent security audit.

## Changes since v0.1.0-alpha

- Account settings now include session controls, email and password changes,
  recovery key display and a passkey handoff. App lock supports a PIN,
  password or supported device authentication.
- The full English BIP39 wordlist and 24-word parsing are included. Keep a
  verified backup and another recovery method. End-to-end recovery, live
  passkeys and hardware biometrics still need device testing.
- Encrypted local backups can run manually or daily. File operations are
  asynchronous. Import options include multi-frame Google migration, 2FAS,
  Aegis, andOTP, Proton Authenticator, OTP Auth and Open Authenticator.
- Home and Settings add tag ordering, temporary code reveal, timed sharing,
  language and theme choices. Supported API 26 devices offer launcher icons.
- Linked websites can be searched locally. Website icons default to off.
  Enabling downloads sends chosen icon domains to `icons.ente.com`.
- Watch compatibility and connection checks are available. A watch connection
  is unverified. Watch sync and systemwide OTP autofill remain unavailable.

## Download and installation

The `ente-auth-harmonyos-v0.2.0-alpha-unsigned.hap` attachment is **unsigned**.
Use [DevEco Studio with your own signing identity](BUILDING.md) for physical
devices. Keep the same signing identity when updating an existing installation.
Back up your codes before making changes.

The build targets SDK 26, supports API 23 and later, and packages arm64-v8a
and x86_64 libraries. Download the HAP and `SHA256SUMS.txt` together, then run
`shasum -a 256 -c SHA256SUMS.txt` from their directory. The tag provides
matching source, [license](../LICENSE) and [component notices](../THIRD_PARTY_NOTICES.md).
See [verification scope](TESTING.md) for test and device limitations.
