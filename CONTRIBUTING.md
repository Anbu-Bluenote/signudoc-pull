# Contributing

Issues and pull requests are welcome – in English or German.

## Reporting bugs and ideas

Open a [GitHub issue](https://github.com/Anbu-Bluenote/signudoc-pull/issues) with:

- what you did, what you expected and what happened,
- your macOS version and the output of `bash setup-pull.sh --dry-run` (remove your server address and paths).

Security problems: **never** in a public issue – see [SECURITY.md](SECURITY.md).

## Pull requests

1. Fork the repository and create a branch.
2. Keep each pull request focused on one change and explain what and why.
3. **New behaviour needs a test** in `tests/run-tests.sh`. Bug fixes should add a test that fails without the fix.
4. Run all checks locally before you open the pull request:

   ```bash
   bash tests/run-tests.sh
   shellcheck -S style ./*.sh lib/*.sh server/*.sh tests/*.sh
   shfmt -d ./*.sh lib/*.sh server/*.sh tests/*.sh
   ```

5. GitHub Actions runs the same checks on Linux and macOS. A pull request is merged only when they pass.

## Style

- Bash that also runs on macOS bash 3.2: no associative arrays, no `mapfile`.
- `set -euo pipefail`, quote every variable, validate anything that goes into a command on the server.
- Never delete or overwrite user data. Never commit real server addresses, keys or contracts.
- Formatting follows `.editorconfig` (checked by `shfmt`).

## Versions

Releases follow [Semantic Versioning](https://semver.org). Changes are listed in [CHANGELOG.md](CHANGELOG.md).

By contributing you agree that your contribution is licensed under the [MIT License](LICENSE).
