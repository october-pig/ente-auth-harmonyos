# Verification and reproducible tests

## Run locally

```sh
npm ci --prefix tools/host-tests
npm test --prefix tools/host-tests
npm run check:arkts --prefix tools/host-tests
```

`prepare.mjs` copies production ArkTS to a generated test directory and records
source hashes. Node's loader supplies explicit HarmonyOS platform models.
The syntax/import checker uses a locked local TypeScript dependency and fails if
it is missing; ArkUI declarative files need the actual ArkTS compiler.
Native HUKS/storage/camera/UI semantics cannot be established by host models.

Fixtures under `entry/src/test/fixtures` contain synthetic/public test secrets,
not accounts. `tools/host-tests/gen-fixtures.mjs` documents their generation.
Randomized encryption fixtures are checked by decryption where appropriate.
Do not replace these with real exports or QR data.

## v0.3.0-alpha verification scope

The UI regression tests check that recovery words can reflow and that compact
mode retains the next-code action. The API 26 emulator used an isolated test
app with synthetic data to check the production controls at 320, 360 and 440 vp.
The clipboard test used a test sink to compare the tapped value with the preview.
These component tests do not exercise recovery with a real account.

A separately signed debug build of the redesigned UI updated an existing
installation on a HUAWEI Mate 80 Pro Max and launched in the foreground.
This verifies startup only. The public unsigned release HAP was not installed
on that phone. See the [release](https://github.com/october-pig/ente-auth-harmonyos/releases/tag/v0.3.0-alpha)
for the build results and outstanding diagnostics.

## v0.2.0-alpha checks

A fresh checkout with the proposed source changes passed 639 host tests in
102 suites across 26 files. Syntax and import checks passed for 63 files.
The ArkTS build covered 22 declarative UI files and produced an unsigned release
HAP for arm64-v8a and x86_64. The separate DevEco checks still report three
navigation/resource errors and eight lint errors in `EntitiesTable.ets`.

The host suite checks English BIP39 vectors, recovery state, import formats,
backup I/O, tag filters, website metadata, icon consent and watch compatibility.
Run `npm run test:recovery --prefix tools/host-tests` for the focused recovery tests.

A separate API 26 emulator build with synthetic offline entries exercised
launcher icon switching, website icon opt-in and fallback, and watch omissions.
Wear Engine returned a service error. No connected watch or live account was
verified in that run.

## v0.1.0-alpha preparation evidence — 2026-09-29

The public source tree is verified independently with freshly installed project
and host dependencies; no private checkout dependencies or build outputs are copied.

| Check | Result / boundary |
| --- | --- |
| HOST regressions | 486/486 PASS, 81 suites, 20 files |
| Syntax/import check | 52 parsed files, zero errors/unresolved imports; 11 ArkUI files delegated to real compilation |
| Clean Release HAP | PASS, unsigned; target API 26, compatible API 23 |
| UnitTestBuild | PASS; compilation is not test execution |
| Lint | 0 errors / 16 advisories |
| Native ABI packaging | Both arm64-v8a and x86_64 contain libentecrypto.so and libc++_shared.so |
| Public artifact device installation | Not run; unsigned artifact is not a phone-installable package |

Earlier development-device observations on a Mate 80 Pro Max cover ordinary
login/session restart, cloud interoperability, offline storage/migration, selected
export/import flows and reported Home/Settings fixes. They are evidence for
those flows on that device, not a new test of the public artifact or all devices.
Synthetic fault scenarios remain host evidence. No independent security audit
or universal installation claim is made.

## Known coverage gaps

Host results do not verify complete recovery on a real account, external
passkey completion, hardware biometrics or account deletion. Signing, keyboard
behavior and tablet layouts also require device checks.

For SDK checks and native builds, use [BUILDING.md](BUILDING.md), then run Studio
tests explicitly where appropriate. Preserve the distinction between compiling
test code, executing host tests and executing device tests.
