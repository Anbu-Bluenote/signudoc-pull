# Changelog

## v0.2.0 – 2026-12-08

Post-quantum release: every ssh connection and the backups can now resist recorded-now, decrypted-later attacks.

- `server/backup-example.sh`: post-quantum backups. New `AGE_RECIPIENT_FILE` (for long `age1pq1...` keys) and `AGE`; warns about classic keys. `docs/SERVER.md` explains the switch and re-encrypting old backups.
- Pull scripts no longer ask the server for a terminal (`ssh -T`), so the logs no longer show "Pseudo-terminal will not be allocated".
- Post-quantum key exchange for every ssh connection (`mlkem768x25519-sha256`, `sntrup761x25519-sha512@openssh.com`). New setting `SSH_PQ`: `prefer` (default), `require` or `off`. The dry run shows what your ssh supports.
- CodeQL static analysis for the GitHub Actions workflows.
- Release archives with signed SLSA build provenance; README explains how to verify them.
- `main` is protected: changes go through pull requests with passing checks.

## v0.1.0 – 2026-11-29

First release.

- `setup-pull.sh`: creates two read-only pull keys, registers them on the server, installs the pull scripts and background jobs. New: `--dry-run`.
- `setup-app.sh`: small app, so only it gets Proton Drive access.
- `uninstall.sh`: removes jobs, app and scripts; with `--remove-server-keys` also the keys on the server. Never touches contracts or backups.
- Optional `ALLOW_FROM`: pull keys only work from your IP addresses.
- Re-running setup replaces old key lines on the server, so changed restrictions take effect.
- Configurable server paths, folder names and label prefix.
- `server/backup-example.sh`: tested example for encrypted nightly backups with age.
- `docs/SERVER.md`: what the server must provide.
- Automated tests (fake server, fake macOS tools) in GitHub Actions on Linux and macOS.
- Quality checks: ShellCheck, shfmt formatting (`.editorconfig`), actionlint for workflows.
- Security: OpenSSF Scorecard, actions pinned to commit SHAs, Dependabot for actions, least-privilege workflow permissions, `SECURITY.md`.
