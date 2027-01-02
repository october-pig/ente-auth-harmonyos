# v0.3.0-alpha

[Download the prerelease](https://github.com/october-pig/ente-auth-harmonyos/releases/tag/v0.3.0-alpha)
or read the [previous release notes](https://github.com/october-pig/ente-auth-harmonyos/blob/v0.2.0-alpha/docs/RELEASE_NOTES.md).

This unofficial HarmonyOS port is independent of Ente. It remains Alpha software
and has not received an independent security audit.

## Changes since v0.2.0-alpha

- Home groups pinned codes and uses circular countdowns, aligned digits,
  expiration cues and inline feedback when copying the current code.
- Light and dark themes now share consistent controls across sign-in,
  settings, account management, import, export and editing.
- Brand icons adapt to the theme. Unmatched entries use initials.
- Long recovery words now reflow in a numbered grid without ellipses.
- Compact mode keeps the next time-based code visible and tappable.
  Copying it gives a separate confirmation from copying the current code.

## Installation

The attachment `ente-auth-harmonyos-v0.3.0-alpha-unsigned.hap` is **unsigned**.
For physical devices, [build and sign with DevEco Studio](BUILDING.md).
Keep the same signing identity for updates. Verify your backup and keep a
separate recovery method before upgrading. Do not uninstall an existing
authenticator to resolve a signing mismatch without first securing your data.

The build targets SDK 26 with minimum API 23 and includes arm64-v8a and x86_64.
Download the HAP and `SHA256SUMS.txt` to one directory. On macOS run
`shasum -a 256 -c SHA256SUMS.txt` there to check the download.

See [test coverage](TESTING.md), [feature limits](FEATURES.md) and
[third-party notices](../THIRD_PARTY_NOTICES.md). Full account recovery,
live passkeys, hardware biometrics and connected watches still need testing.
