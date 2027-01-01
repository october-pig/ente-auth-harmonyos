# Security

This is Alpha software and has not received an independent security audit.
Automated tests and selected device checks are useful evidence, not a security
certification. App lock is optional. Hiding codes alone does not lock the app.
Keep verified backups and independent recovery information. The v0.1.0-alpha
download lacks working 24-word recovery. The development branch includes the
English wordlist and parsing, with full device and account validation outstanding.

Website icons default to off. Enabling them sends the selected icon domain to
`icons.ente.com`, including icon domains on imported or synced entries. Linked
website lists stay out of image requests. Disable this option to clear the
in-memory icon cache. Watch checks do not transmit OTPs or account secrets.

Do not post credentials, OTP seeds, recovery phrases, account exports, signed
debug profiles or exploit details publicly. Use GitHub's private vulnerability
reporting interface **if enabled** on this repository. If unavailable, ask the
maintainer for a private reporting channel without sending sensitive details.
Do not assume Ente supports or maintains this port.

Contributors must keep signing configuration local, review staged files, and
use synthetic test accounts/keys. A discovered real credential must be treated
as potentially exposed and handled by its owner; deleting a source line does
not establish that the credential is safe.
