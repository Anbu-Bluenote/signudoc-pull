# signudoc-pull

[![CI](https://github.com/Anbu-Bluenote/signudoc-pull/actions/workflows/ci.yml/badge.svg)](https://github.com/Anbu-Bluenote/signudoc-pull/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/Anbu-Bluenote/signudoc-pull/badge)](https://scorecard.dev/viewer/?uri=github.com/Anbu-Bluenote/signudoc-pull)
![Platform: macOS](https://img.shields.io/badge/platform-macOS-lightgrey)

macOS scripts that pull signed contracts and encrypted backups from a self-hosted [SignuDoc](https://github.com/NYLLON-SOFTWARE/signudoc) server to your Mac and to Proton Drive – with SSH keys that can only read.

> Unofficial. Not part of SignuDoc and not made by its developers.

*Deutsche Version weiter unten.*

![How signudoc-pull works](docs/flow.svg)

## Features
- **Read-only access:** two dedicated SSH keys. On the server, each one can run exactly one `tar` command – nothing else.
- **Optional IP lock:** with `ALLOW_FROM`, the keys only work from your own addresses.
- **Post-quantum key exchange:** every connection prefers a hybrid key exchange (ML-KEM or NTRU Prime, combined with X25519), so recorded traffic stays safe even against future quantum computers. See [Post-quantum](#post-quantum).
- **Never deletes:** contracts are only added or updated; backups are never overwritten.
- **Backup check:** a macOS notification if the newest database backup is older than 2 days.
- **Dry run:** `--dry-run` shows every step before anything changes.
- **Clean uninstall:** `uninstall.sh` removes jobs, app and scripts – your data stays.

## Status
Version 0.2.0. It runs daily in the author's small business, with post-quantum ssh and post-quantum backups. Automated tests run on Linux and macOS with a fake server and fake macOS tools; see [`tests/run-tests.sh`](tests/run-tests.sh). Feedback and issues are welcome.

## Requirements
- macOS with Proton Drive
- A SignuDoc server that fills two folders – see **[docs/SERVER.md](docs/SERVER.md)**:
  - `/opt/signudoc/export` – signed contracts
  - `/opt/signudoc/backups` – encrypted `*.age` backups ([example script](server/backup-example.sh))
- SSH access to the server with an admin key (only needed for setup and uninstall)

## Setup
```bash
git clone https://github.com/Anbu-Bluenote/signudoc-pull.git
cd signudoc-pull
cp config.example.sh config.sh     # fill in your values
bash setup-pull.sh --dry-run       # shows what will happen, changes nothing
bash setup-pull.sh
bash setup-app.sh                  # small app, so only it gets Proton Drive access
```

![Dry run output with example data](docs/terminal-dry-run.png)

## Check
```bash
tail ~/Library/Logs/signudoc-pull.log
tail ~/Library/Logs/signudoc-backup.log
bash ~/.local/share/signudoc/pull-contracts.sh --dry-run   # what would be copied now
```

## Restore a backup
Use [age](https://github.com/FiloSottile/age) with the private key that belongs to the server's `AGE_RECIPIENT`:
```bash
age -d -i your-age-key.txt -o db-DATE.sql.gz db-DATE.sql.gz.age
```
Test a restore once on a test system. A backup that was never restored is not proven.

## Verify a release
Every release archive comes with signed SLSA build provenance (`*.intoto.jsonl`). Check it with [slsa-verifier](https://github.com/slsa-framework/slsa-verifier):
```bash
slsa-verifier verify-artifact signudoc-pull-v0.2.0.tar.gz \
  --provenance-path signudoc-pull-v0.2.0.intoto.jsonl \
  --source-uri github.com/Anbu-Bluenote/signudoc-pull --source-tag v0.2.0
```

## Uninstall
```bash
bash uninstall.sh --dry-run
bash uninstall.sh                        # jobs, app and scripts
bash uninstall.sh --remove-server-keys   # also removes the pull keys on the server
```

## Configuration
All settings live in `config.sh`. Optional values: `REMOTE_EXPORT`, `REMOTE_BACKUPS`, `ALLOW_FROM`, `SSH_PQ`, `LOCAL_CONTRACTS`, `LOCAL_BACKUPS`, `PROTON_CONTRACTS`, `PROTON_BACKUPS`, `LABEL_PREFIX`. See [`config.example.sh`](config.example.sh).

## Post-quantum
Every ssh connection (setup, pulls, uninstall) asks for a hybrid post-quantum key exchange: `mlkem768x25519-sha256` (OpenSSH 9.9 or newer) or `sntrup761x25519-sha512@openssh.com` (OpenSSH 8.5 or newer). Only algorithms your ssh knows are used. `SSH_PQ` in `config.sh` controls this:

| `SSH_PQ` | Behaviour |
|---|---|
| `prefer` (default) | Post-quantum first, classical fallback for old servers. |
| `require` | Refuse to connect without post-quantum key exchange. Recommended when your server runs OpenSSH 8.5 or newer. |
| `off` | Keep the ssh defaults. |

`bash setup-pull.sh --dry-run` shows what your ssh supports. To check what your server agrees to:

```bash
ssh -v -o KexAlgorithms=sntrup761x25519-sha512@openssh.com you@your-server true 2>&1 | grep "kex: algorithm"
```

Limits: this protects the encryption of the connection. Login keys stay Ed25519, because OpenSSH has no post-quantum signatures yet; an attacker would need a quantum computer *during* the connection to abuse them. The backups themselves can be post-quantum too: age 1.3+ with an `age1pq1...` key (ML-KEM-768 + X25519) – see [docs/SERVER.md](docs/SERVER.md).

## Tests and quality checks
```bash
bash tests/run-tests.sh                                       # 63 automated tests
shellcheck -S style ./*.sh lib/*.sh server/*.sh tests/*.sh    # static analysis
shfmt -d ./*.sh lib/*.sh server/*.sh tests/*.sh               # formatting
```
The tests never touch a real server or your Mac's background jobs. GitHub Actions runs all checks on Linux and macOS for every change, CodeQL scans the workflows, and [OpenSSF Scorecard](https://scorecard.dev) rates the repository's security practices every week. All actions are pinned to fixed commits; Dependabot keeps them up to date.

## Security
Please report security problems privately, not in a public issue – see [SECURITY.md](SECURITY.md). Problems in SignuDoc itself belong to the [SignuDoc project](https://github.com/NYLLON-SOFTWARE/signudoc).

## Author
Shadow ([@anbu-bluenote](https://github.com/anbu-bluenote)), built with help from Claude (Anthropic).

## License
MIT, see [LICENSE](LICENSE). Use at your own risk, without warranty.

---

## Deutsch

macOS-Skripte, die signierte Verträge und verschlüsselte Backups von einem selbst gehosteten SignuDoc-Server auf den Mac und in Proton Drive holen. Die SSH-Schlüssel dürfen dabei nur lesen. Inoffiziell, kein Teil von SignuDoc.

**Funktionen**
- Zwei eigene Schlüssel, auf dem Server auf je einen Lese-Befehl beschränkt. Optional nur von deiner IP-Adresse aus (`ALLOW_FROM`).
- Post-Quanten-Schlüsselaustausch für jede Verbindung (`SSH_PQ`, Standard `prefer`, streng mit `require`).
- Löscht nie etwas. Backups werden nie überschrieben.
- Mitteilung, wenn das neueste Datenbank-Backup älter als 2 Tage ist.
- `--dry-run` zeigt vorher alles an. `uninstall.sh` entfernt alles außer deinen Daten.

**Voraussetzung:** Auf dem Server müssen zwei Ordner gefüllt werden, siehe [docs/SERVER.md](docs/SERVER.md).

**Einrichten:** `config.example.sh` nach `config.sh` kopieren und ausfüllen. Dann `bash setup-pull.sh --dry-run`, `bash setup-pull.sh` und `bash setup-app.sh`.

**Prüfen, Wiederherstellen, Abschalten:** siehe die Befehle oben.

**Autor:** Shadow (@anbu-bluenote), mit Unterstützung von Claude (Anthropic).
**Lizenz:** MIT. Nutzung auf eigene Verantwortung, ohne Gewähr.
