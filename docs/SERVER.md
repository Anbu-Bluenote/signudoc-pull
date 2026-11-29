# Server side

signudoc-pull only **collects** files. Two folders must exist on your SignuDoc server and be filled by jobs on the server.

| Folder (default) | Content | Who fills it |
|---|---|---|
| `/opt/signudoc/export` | Signed contracts, e.g. one folder per document (events, history, signed PDF, certificate) | Your own export job – see below |
| `/opt/signudoc/backups` | Encrypted backups: `db-YYYYMMDD-HHMMSS.sql.gz.age`, `files-YYYYMMDD-HHMMSS.tar.gz.age` | `server/backup-example.sh` or your own job |

Both paths can be changed in `config.sh` (`REMOTE_EXPORT`, `REMOTE_BACKUPS`).

## Contract export

How you export contracts depends on how you run SignuDoc (database, storage, version). **This repository does not include an exporter yet.** Anything you place in the export folder is collected. Recommended:

- One folder per document, with a date in the name (`2026-11-20_contract-name/`).
- Write new files to a temporary name and rename them when complete.
- Run the export every few minutes with cron or a systemd timer.

## Encrypted backups

`server/backup-example.sh` is a tested **example**. Adapt it before use.

1. Create an age key pair **on another device**, not on the server:
   `age-keygen -o signudoc-backup-key.txt`
   Store the private key safely, e.g. in your password manager. Copy only the public key (`age1...`) to the server.
2. Find a command that writes your database dump to stdout, e.g. `pg_dump "$DATABASE_URL"`.
3. Copy the script to the server and add a cron line (03:15 every night):
   ```
   15 3 * * * AGE_RECIPIENT=age1... DB_DUMP_CMD='pg_dump "$DATABASE_URL"' FILES_DIR=/path/to/uploads /opt/signudoc/backup-example.sh
   ```
4. Old backups are deleted after `KEEP_DAYS` (default 14). Check your legal retention periods first.
5. **Test a restore** on a test system. A backup that was never restored is not proven.

The Mac warns you if the newest `db-*.age` file is older than 2 days.

---

## Deutsch

signudoc-pull **holt** nur Dateien ab. Auf dem Server müssen zwei Ordner existieren, die Jobs auf dem Server füllen:

- `/opt/signudoc/export`: signierte Verträge, z. B. ein Ordner pro Dokument. Wie du exportierst, hängt von deiner SignuDoc-Installation ab. **Ein Export-Skript ist noch nicht enthalten.**
- `/opt/signudoc/backups`: verschlüsselte Backups. Dafür gibt es das getestete Beispiel `server/backup-example.sh`.

Wichtig: Den privaten age-Schlüssel nie auf dem Server ablegen, Aufbewahrungsfristen prüfen und eine Wiederherstellung einmal testen.
