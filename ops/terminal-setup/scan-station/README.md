# Scan station (the profile scanner PC): export to the platform

One of the roles a PC can have (see `../README.md`). The scan station is a dedicated scanning and QC PC that runs the profile-scanning software with a local Access database. This role **reads** that database and the scan files and sends them to the platform on a schedule. It **never changes, moves or deletes anything** on the scan PC.

Production data and plant-specific names stay out of this folder (see `CLAUDE.md`): no part numbers, scanner names or plant file paths. The PC's own values (database path, data folder, terminal ID) are typed in once, on the PC, and saved in a per-PC config that is never committed (see `../.gitignore`).

## State (1 Dec 2026)

| Piece | State |
|---|---|
| **The export script** (reads the database, writes the CSVs) | **Exists on the scan PC, verified there; it is not in this repository yet.** Put the verified copy here as `Export-Scans.ps1` (without any plant path or name in it: those belong in the config). Its behaviour is written down in `EXPORT-CONTRACT.md`. |
| Scan files and nominal overlays transfer | Specified (`EXPORT-CONTRACT.md`), not scripted |
| Spec records transfer | Specified, not scripted; one settings text file not yet read |
| Turning the CSVs into platform entries (one entry per scan) | Planned: the shared converter (`docs/roadmap/bridge-kits.md`, `docs/roadmap/scan-import.md`) |
| Setup role in `Setup-Terminal.ps1` | Not added yet |
| Image processing (overlays, failure maps) | Future work, not part of this role |

## What this role does, in order

1. Copies the database to a temporary file and reads only the copy (through the Access ODBC driver, in 64-bit PowerShell).
2. Writes the new rows as CSV files, one pair per data day (`EXPORT-CONTRACT.md`).
3. Copies the scan images and their companion files, and the nominal overlays, to a separate place (not the folder the terminals sync), with a manifest.
4. Keeps its own state (`last-export`, a heartbeat, a log) and updates the state only after the files are written.
5. Runs from Task Scheduler on a schedule, with catch-up after a missed start.

## Where the output goes

- **CSVs** go to the platform's shared data folder (an `inbox/` folder), where the shared converter turns them into entries. The scan station is on the **same network as the host PC** (owner, 25 Nov 2026), so the share can be mapped; test it first with `Test-NetConnection <host> -Port 445`. If it cannot be reached, fall back to a copy by USB, the way the ERP floor PC does (`../FINDINGS.md`, Network).
- **Images, companion files and overlays** go inside the data folder in their own `scans/` folder (the platform can only read files inside the folder the browser was given), **excluded from the nightly backup copy** and given their own backup and retention.
- The account used to write needs write access only to `inbox/` and `scans/`.

## Rules (same as the rest of this folder)

- **Read-only on the scan PC and its database.** Never edit, move or delete a source file. **Never copy the software's licence key files or its config file.**
- **No Administrator rights**, nothing that goes around IT.
- **Passwords** are stored with Windows encryption for that user on that PC (`Export-Clixml`), never in a script, the repository or the shared drive.
- **Safe to repeat and to miss:** each run re-reads from one day before the last time exported, and the converter ignores a repeated row ID. A missed day is caught up by the next run.
- Tell IT before anything is scheduled on this PC: it is a shared scanning station.
- **Runs from the share like every other role** (`../README.md`, "What lives where"): the export script lives in `terminal-setup\scan-station\` on the share, and writes to the share. The one thing that must be on this PC is the **start-up item**: the Task Scheduler entry's launcher goes in `../LOCAL-DRIVE-ONLY/` (the same stub, with a `scan-export` role added to it), with the banner, never run from the share. Until then the Task Scheduler step above is a local item by nature.

## Open questions (details in `FINDINGS.md` and `docs/roadmap/scan-import.md`)

1. **Structured fields instead of the free-text comment.** The owner is investigating whether the scanning software can save choice-list or required fields (ideally a rack or run identifier, then line, shift and operator), which would make scans joinable to racks and runs for traceability. Until then the converter may read a line code out of the comment with a simple pattern.
2. Should entries for the back-filled history carry the **scan time** or the export time? How is the repeated hour in autumn treated?
3. Image names: 24-hour or 12-hour hour in the afternoon? Does every scan have an image? Does each variant have its own companion file?
4. The settings text file (tolerances) has not been read: what does it hold, and should it transfer?
5. Task Scheduler: run only while signed in, or "whether or not anyone is signed in" (needs the account's password stored for the task)?
6. Retention of `scans/`, and a backup of the original scan folder (this process does not back it up).
7. IT sign-off for a scheduled task on the scan PC.
