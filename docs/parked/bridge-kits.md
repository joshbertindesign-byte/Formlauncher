> **PARKED (3 Dec 2026): not a plan.** Kept for reference only. No long-term roadmap until the one-terminal trial has run; the only plan is docs/roadmap/rescope-first-terminal.md. Features come back only when the trial needs them.

# Roadmap: Bridge kits (droppable, ready-to-use script folders for the ERP PC and the scan station)

Status: **Proposed (owner, 30 Nov 2026). Not built.** Generic: no company names, paths or credentials.

## Goal

The scan station and the ERP PC each run scripts that feed the platform (`docs/roadmap/scan-import.md`, `docs/roadmap/erp-rack-feed.md`). Because **different sites use them**, each must be a **self-contained folder you can drop onto a PC and run**, with a README anyone can follow, and **site-specific values in one config file**, never in the scripts. Same kit, many sites.

## What a kit is

A folder `bridge-<name>/` (and the same folder as a zip), versioned. Names: `scan-station`, `erp`; later any other feed (including the email sender, `docs/roadmap/responsibility-center-email.md`).

```
bridge-<name>/
  README.md              plain steps: what it does, what you need, install, check it works, uninstall, what to do when it fails
  VERSION                the kit version, and the platform entry-format version it writes
  config.example.json    every site-specific value, with comments; the person copies it to config.json and edits it
  Install.ps1            asks the questions, writes config.json, stores credentials in the Windows credential store,
                         creates the scheduled task (run whether or not anyone is signed in, catch up after a missed start)
  Run.ps1                the job itself: read the source, convert, write records and files, write the heartbeat
  Test.ps1               a dry run on the kit's sample data: shows what it would write, writes nothing to the real folder
  Uninstall.ps1          removes the task and the stored credential; leaves the data alone
  lib/                   the shared converter and helpers (the same code in every kit, stamped with its version)
  sample/                a tiny made-up input and the output expected from it
  logs/ and _state/      created at run time: export log, last-export state, heartbeat.json
```

## Rules

1. **No site value in a script.** Site code, terminal ID of the feed (for example `SCANPC`, `ERP`), the data folder path, the source (database path or CSV path and column mapping), the start date, the schedule, files to exclude: all in `config.json`. A different site changes only `config.json` (and the column-mapping file, if its export differs).
2. **No credentials in files or in the repository.** Install asks for them and stores them in the Windows credential store. The feed account is separate and can write only to its own folders (`inbox/`, `scans/`, ...).
3. **Reads only, changes nothing on the source PC.** Copies the database to a temp file before reading it; never edits, moves or deletes the source.
4. **One converter, many kits.** The code that turns rows into platform entries (the entry format, the optional tamper-chain hash, ignoring repeated rows) lives once in `ops/bridges/common/` and is copied into each kit at build time. The entry format is a written contract; a test proves the platform reads what the converter writes.
5. **Idempotent and catch-up safe.** A run can be repeated or missed without duplicates or gaps.
6. **Heartbeat and status.** Every run writes `heartbeat.json` (`ok` or `error`, counts, the newest time seen, kit version) so the platform's health check can say "no data from this feed for N hours". The same convention for every kit.
7. **Safe to run by hand.** `Test.ps1` first, then `Install.ps1`; every step says what it will do and asks before changing the PC.
8. **Works on Windows PowerShell 5.1** (the one already on the PCs), not only on newer PowerShell.

## Per-site differences

A site may differ in: where the source is, the column layout of the export, the terminal ID and site code, the schedule, the start date, and what to exclude (never copy licence or config files). These are `config.json` and a small column-mapping file per site. **To confirm:** how many sites use each kit, and what actually differs between them.

## Build and release

- Source in `ops/bridges/<name>/` and `ops/bridges/common/`; a **CI job builds each kit into a zip** (`bridge-<name>-<version>.zip`) and keeps it as a downloadable artifact on a tagged release, the same way the platform package is built.
- **Tests on a GitHub Windows machine** (it has Windows PowerShell 5.1): the converter on sample input, the output read back by the platform's own validator and loader, `Test.ps1` on the sample, and a check that no kit contains a site value or credential.
- Kit version and platform compatibility are checked: the kit declares the entry-format version it writes; the platform's health check shows the kit version from the heartbeat.

## Fit with the other plans
- **Terminal setup app** (`docs/roadmap/terminal-setup-app.md`): for a terminal whose collection profile is a file feed, the setup script installs the right kit and fills its `config.json`.
- **Scan import** and **ERP rack feed**: these two kits are their delivery form.
- **Email sender:** the same kit layout.

## Build order (proposed)
1. The kit layout, the README template, the shared converter, the heartbeat contract, and the CI Windows test with sample data (no real source yet).
2. **`scan-station`** (from the owner's existing export script, once supplied).
3. **`erp`** (from an example ERP CSV).
4. The CI job that builds the zips on a tagged release.

## Needed from the owner
- The **existing scan export script** (the version already verified against the database), and the notes on how it is scheduled.
- An **example ERP CSV** (made-up or scrambled values, real column names) and how the ERP currently produces and uploads it.
- **Which sites** use each kit, and what differs between them.
- **Who installs a kit** at a site, and whether they can run an administrator PowerShell script.
