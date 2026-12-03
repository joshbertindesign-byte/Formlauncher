# Form Platform setup program (`FormPlatformSetup.exe`)

One program that sets a PC up for what it is. **Version 0.1 does one role: the scan station.** The other roles (kiosk,
admin, ERP rack logger, host) and the Admin side (placeholders, matching) are designed in
`docs/roadmap/shell-rollout.md` ("Setup by roles") and not built yet.

## What it does on a scanning PC

1. **Finds the share** it was started from (a mapped drive is turned into its network path) and checks it is the platform folder.
2. **Checks the share accepts files** in `inbox\`, `scans\` and `terminal-setup\registered\`. If the share refuses this Windows
   account it asks once for the share account's sign-in and saves it in the Windows credential store (the same place
   `cmdkey` writes). The password is never written to a file or a log.
3. **Checks the scanner software**: the samples folder, the database file, and that the Microsoft Access ODBC driver is
   installed **in the same bitness as the copier program** (read from the copier's own header). Without them the file copy still
   works and the CSV export stays off, with the exact reason shown.
4. **Installs the copier** (`fp-scan-copy.exe`) and its settings into `C:\ProgramData\FormPlatform\scan-copier\` (one copy for
   every Windows account on the PC). This is the only step that needs an administrator; Windows asks for approval once.
   The settings send scanner files to `scans\` and CSVs to `inbox\`, with the copier's notes in `...\scan-copier\state\`.
5. **Tests the copier**: sets its starting point (files that already exist are never copied), checks the share is reachable,
   does one copy pass and reads its status.
6. **Starts it at sign-in** (a per-user start entry) and starts it now; waits until the copier reports it is running.
7. **Registers this PC**: `terminal-setup\registered\<PC>.json` on the share and `C:\ProgramData\FormPlatform\terminal.json`
   on the PC (an existing identity is never overwritten). An administrator matches it to a terminal in Admin.

Safe to run again. **Remove**: the window's "Remove setup from this PC" button (or `--undo`) stops the copier and removes its
program and settings; the notes (state), logs and this PC's identity stay. Nothing in the scanner's own folders is ever
changed, moved or deleted.

A log of every run is saved in `C:\ProgramData\FormPlatform\logs\` and next to the PC's record on the share.

## Running it

Open the share, open `terminal-setup`, double-click `FormPlatformSetup.exe`. For IT or tests there is a window-less mode:

```
FormPlatformSetup.exe --silent [--platform <folder>] [--name <name in Admin>] [--samples <folder>] [--mdb <file>]
                      [--export-start 2026-12-01] [--share-user <account> --share-password-env <ENV VAR NAME>]
FormPlatformSetup.exe --silent --undo
```
Exit code 0 = fine, 2 = fine with notes (for example the export is off), 1 = a step failed. Test-only switches: `--programdata`,
`--copier`, `--no-elevate`, `--no-run-key`, `--allow-local-share`, `--stable-seconds`.

## Building and testing

Needs nothing installed: it uses the C# compiler that ships in Windows (.NET Framework 4.8, C# 5).

```
powershell -ExecutionPolicy Bypass -File ops\setup\build.ps1
ops\setup\out\SetupTests.exe ops\scan-copier\fp-scan-copy.exe
```

The tests run in a temporary folder and finish with a start-to-finish run of the **real** scan copier against a fake share and
a fake scanner folder: files that existed before setup are not copied, a new scanner file reaches `scans\` complete,
running setup twice copies nothing twice, undo removes the copier and keeps the notes and identity.
**CI** (`.github/workflows/setup-windows.yml`) builds and runs them on a clean Windows machine and keeps the built program as
the `FormPlatformSetup` download. That download is the tested program: put it in the share's `terminal-setup\` folder.

## Endpoint security (important)

On the owner's PC, endpoint security (SentinelOne processes are running) **blocks this program and its test program from
starting** ("Access is denied"), while a small test program built the same way runs. Taking the program apart showed no single
behaviour was blamed (credential store, start-at-sign-in entry, starting and stopping programs and asking for administrator
rights each ran fine alone), so no code change was made to get round it. **IT has to allow the program** (by file hash or path,
or by signing it) on every PC where it is to run, the scanning PC included. Until then it can only be tested on a PC without
that product, which is what the CI job does.

## Design rules it follows

Plain words for the person at the PC; every step says what it did or what to do next; nothing is changed without showing it first;
no passwords in files or logs; no plant names in the program (the paths for the scanner software are the usual defaults and can be
changed in the window); the platform's data folder is only touched through the share, never by this program's own files.
