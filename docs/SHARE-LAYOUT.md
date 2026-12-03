# The share folder: one package

The shared folder on the host PC is the whole deployment. One zip, `FormPlatform-Share-<version>.zip`, holds all of it, so setting up a site is: link the share, unzip into it, open `terminal-setup`, read its README.

## Layout (share layout 5; 2 = rack logger and ERP tools removed from terminal-setup/; 3 = terminal-setup/WebView2-Check/ added; 4 = `share-manifest.json` added, listing every path as program or data; 5 = `inbox/` and `scans/` data folders added for the scan copier's CSVs and scanner files)

| Path | What | Source in the repository |
|---|---|---|
| `READ ME FIRST.txt` | Start here: install, update, what is where, Test pack, troubleshooting | `kernel/dev/tools/SHARE-README.txt` |
| `launch.html`, `runtime/` | The platform, one folder per release | built by `build-package.js` into `dist/<ver>/` |
| `updates/kernel-X.Y.Z.zip` | The same release as an update file | `dist/kernel-<ver>.zip` |
| `packs/` | Test pack (test folders only) | `dist/<ver>/packs/` |
| `terminal-setup/` | Setting up each PC: README, `Setup-Terminal.ps1`, scan station notes, findings | `ops/terminal-setup/` (not `registered/`, credentials or per-PC settings) |
| `host-tools/backup/`, `host-tools/bridges/` | The host's backup scripts; bridge kit plans | `ops/backup/`, `ops/bridges/` |
| `docs/`, `docs/samples/` | Documentation and sanitized samples | `docs/` |
| `data/ library/ users/ sites/ media/ outbox/ status/ schedule/ launchers/ _terminals/ _health/ _stats/ _clock/ _changes/` | Data containers, empty in the zip; the platform fills them | none |
| `inbox/`, `scans/` | Data containers for the scan copier (`ops/scan-copier`): CSVs go to `inbox/` (with its `_state/` status copies), scanner `.png` and `.tls` files to `scans/`. `scans/` is left out of the nightly backup copy (`ops/backup/backup-fp.ps1`) | none |
| `terminal-setup/registered/` | Where each PC's record is saved by the setup script | none |
| `docs/SHARE-PERMISSIONS.md` | Who may write what (a request for IT) | `docs/` |
| `share-manifest.json` | Which paths are program (an update may replace them) and which are data (never): the update installer and Admin > Health use it | `docs/share-manifest.json` |
| `SHARE-VERSION.json` | Platform release, share layout number, build commit | made by the builder |

Production data, people, passwords and plant-specific names are never in the zip. The builder refuses credential files and per-PC records.

## Rules

0. **Every path in the share must be listed in `docs/share-manifest.json` as program or data.** `build-share.py` refuses a zip with an unlisted path, or with anything in a data folder.

1. **Any change that affects the shape of the share** (a new or moved folder, a script moved or renamed, a new container, a changed set-up step) means: bump `docs/share-layout.json`, rebuild, and send the owner the **complete** share zip, not a partial one.
2. A platform-only release is still built as a complete share zip; the owner may instead use `updates/kernel-X.Y.Z.zip` in Admin > Updates on a live share.
3. A zip is never unzipped over a share in use. (Planned, `docs/roadmap/shell-rollout.md`: once terminals run the shell, a live share is updated only from Admin by a "program update" that can never touch data folders or PC-held data; the complete zip is for a first install.) The README says what to copy instead.
4. Say which tests the zip was verified with (see `CLAUDE.md`).

## Building it

```
cd kernel && node dev/tools/build-package.js ../dist
python3 kernel/dev/tools/build-share.py
```

Output: `dist/FormPlatform-Share-<version>.zip` (the old zips in `dist/` are kept only for the current version).
