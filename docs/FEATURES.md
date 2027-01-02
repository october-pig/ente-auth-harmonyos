# Feature status

This matrix covers v0.3.0-alpha. See [release notes](RELEASE_NOTES.md) for
the update summary and [TESTING.md](TESTING.md) for verification limits.

| Area | Status | Scope / limitation |
| --- | --- | --- |
| Home and settings | Implemented | Grouped list, countdown rings, search, pinned entries, tag ordering, untagged filter, trash, support and about |
| Account and security | Implemented | Password/SRP and email login, email verification, session controls, email/password changes, recovery key display and account deletion. Live changes need additional verification. |
| Passkeys | Partial | Browser handoff and challenge polling. Live completion still needs testing. |
| TOTP and HOTP | Implemented | Manual entry, scanning and code generation. Compact mode supports copying the next time-based code. Selected entries support QR or timed sharing. |
| Sync and offline mode | Implemented | Pending writes, encrypted local storage and guarded offline migration |
| Import and export | Implemented | Ente, otpauth, Google migration, Bitwarden, LastPass, Raivo, 2FAS, Aegis, andOTP, Proton Authenticator, OTP Auth and Open Authenticator import paths. Protect plaintext exports. |
| Local backups | Implemented | Manual and daily encrypted backups, five-file rotation. Folder options depend on device support. |
| Appearance | Implemented | Chinese and English, theme selection, compact view, icon size and optional website icons. Alternate launcher icons require API 26 support. |
| App lock | Implemented | PIN, password or supported device authentication and background timeout. Hiding codes is separate. |
| Account recovery | Partial | Hex and 24-word parsing with host tests. The numbered grid adapts to available width. End-to-end recovery needs device and account validation. Keep another recovery path. |
| Websites | Partial | Edit linked sites, search Home and copy matches manually. No systemwide OTP autofill. |
| Watches | Partial | Local compatibility check and Wear Engine discovery. No companion app or account transfer. |
| Tablets and 2-in-1 | Partial | Manifest support without device acceptance evidence |
