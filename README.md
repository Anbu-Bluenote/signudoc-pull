# signudoc-pull

macOS scripts that pull signed contracts and encrypted backups from a self-hosted [SignuDoc](https://github.com/NYLLON-SOFTWARE/signudoc) server to the Mac and to Proton Drive.

> Unofficial. Not part of SignuDoc and not made by its developers.

*Deutsche Version weiter unten.*

## What it does
- Every 5 minutes: pulls new contracts from `/opt/signudoc/export`.
- At most every 6 hours: pulls new encrypted backups (`*.age`) from `/opt/signudoc/backups`.
- Shows a macOS notification if the newest database backup is older than 2 days.
- Never deletes anything locally. Backups are never overwritten; contracts are only updated when they change.

## Security
- Two dedicated pull keys without a passphrase. On the server, each one is limited with `restrict,command=...` to a single read-only command.
- The admin key is only needed once, during setup.
- `config.sh` holds your real settings and is listed in `.gitignore`.
- Backups are encrypted on the server. That part is not included in this repo.

## Requirements
- macOS with Proton Drive
- A SignuDoc server with `/opt/signudoc/export` and `/opt/signudoc/backups`
- SSH access with an admin key

## Setup
```bash
cp config.example.sh config.sh   # fill in your values
bash setup-pull.sh
bash setup-app.sh                # small app, so only it gets Proton Drive access
```

## Check
```bash
tail ~/Library/Logs/signudoc-pull.log
tail ~/Library/Logs/signudoc-backup.log
```

## Restore a backup
Use [age](https://github.com/FiloSottile/age) with the key or passphrase used for encryption on the server:
```bash
age -d -i your-age-key.txt -o db-DATE db-DATE.age   # with a key file
age -d -o db-DATE db-DATE.age                       # with a passphrase
```

## Turn off
```bash
launchctl bootout "gui/$(id -u)/com.example.signudoc-app"
rm ~/Library/LaunchAgents/com.example.signudoc-app.plist
```

## Author
Shadow ([@anbu-bluenote](https://github.com/anbu-bluenote)), built with help from Claude (Anthropic).

## License
MIT, see [LICENSE](LICENSE). Use at your own risk, without warranty.

---

## Deutsch

macOS-Skripte, die signierte Verträge und verschlüsselte Backups von einem selbst gehosteten SignuDoc-Server auf den Mac und in Proton Drive holen. Inoffiziell, kein Teil von SignuDoc.

**Was passiert**
- Alle 5 Minuten: neue Verträge holen.
- Höchstens alle 6 Stunden: neue verschlüsselte Backups holen.
- Mitteilung, wenn das neueste Datenbank-Backup älter als 2 Tage ist.
- Lokal wird nie etwas gelöscht. Backups werden nie überschrieben, Verträge nur bei Änderung aktualisiert.

**Sicherheit**
- Zwei eigene Abhol-Schlüssel ohne Passphrase, auf dem Server auf je einen Lese-Befehl beschränkt.
- Der Admin-Schlüssel wird nur einmal beim Einrichten gebraucht.
- `config.sh` mit deinen echten Daten steht in `.gitignore`.

**Einrichten:** `config.example.sh` nach `config.sh` kopieren und ausfüllen, dann `bash setup-pull.sh` und `bash setup-app.sh`.

**Prüfen, Wiederherstellen, Abschalten:** siehe die Befehle oben.

**Autor:** Shadow (@anbu-bluenote), mit Unterstützung von Claude (Anthropic).
**Lizenz:** MIT. Nutzung auf eigene Verantwortung, ohne Gewähr.
