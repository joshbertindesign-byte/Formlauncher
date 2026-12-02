# Terminal setup (PowerShell)

Everything for setting up floor PCs with PowerShell: one setup script per PC, the scripts each kind of PC runs, the tools used to work out how the ERP behaves, what was learned, and the plans. Nothing here is part of the kernel. It is for whoever sets up the terminals.

Production data and plant-specific names stay out of this folder (see `CLAUDE.md`): no warehouse names or IDs, serial numbers, printer names or file paths from the plant. Each PC's own values are typed in once, on that PC, and saved in a settings file on the **share** (with a copy on that PC), never in the repository.

## The rule: everything runs from the shared folder

**This folder is copied once onto the shared drive and the scripts run from there.** No PC keeps its own copy of a script. To change a script, change it on the share; each PC picks the change up the next time its script starts. Data the scripts make is written back to the share too, so the host holds the one live copy (and the nightly backup covers it).

Only two kinds of thing stay on a PC, and the reason for each is below.

### What lives where

| Kind | Where it lives | Why | Examples |
|---|---|---|---|
| **Scripts** | **The share**, `terminal-setup\` (this folder). Run from there. | One copy to keep right | `Setup-Terminal.ps1`, `rack-logger\RackLogger.ps1`, `rack-logger\OpenGoalTracker.ps1`, `lib\Fp-Common.ps1`, `tools\` |
| **Start-up items** | **This PC's own drive**, `%LOCALAPPDATA%\FormPlatform\startup\`. Master copy is in `LOCAL-DRIVE-ONLY\` here. | Windows starts them by itself at login, before the network is necessarily up. If they sat on the share and the share was slow or down, nothing would start. | `FpStart.vbs`, `FpStart.ps1` (and the Windows start-up shortcut and the 5-minute watchdog task that point at them) |
| **Data and records** | **The share**, `terminal-data\` (a separate folder, so replacing the scripts never touches data) | The host holds the one live copy, and it's backed up | `rack-logger\rack-history_<PC>.csv`, `rack-logger\rack-events_<PC>.csv`, `rack-logger\article-map.csv`, `rack-logger\purges.csv`, `rack-logger\health.csv`, `rack-logger\backups\`, `rack-logger\heartbeat_<PC>.json`, `goal-tracker\Goal_Tracker_Picker.xlsx`, `config\<PC>\rack-logger.json`, `registered\<PC>.json`, `logs\<PC>\` |
| **Secrets** | **This PC only**, `%LOCALAPPDATA%\FormPlatform\secrets\` | Windows encrypts them for one user on one PC; another PC can't open them. Never on the share. | The ERP login (`RackLogger_erp.cred`) |
| **Working state** | **This PC only**, `%LOCALAPPDATA%\FormPlatform\` (`state\`, `outbox\`, `cache\`, `logs\`) | Per-PC and rebuilt if lost, or it is what carries a PC through a share outage | Racks already seen, the log, the **outbox**, this PC's pointer to the share (`terminal.json`), a last-known-good copy of its settings and of the scripts |

When the share can't be reached, nothing is lost: lines for the share (rack history, health log) wait in the PC's **outbox** and are sent when it comes back, and the logger keeps watching the ERP. A PC that restarts while the share is down starts the last-known-good copy of the scripts it saved earlier.

### The start-up items (the only files that must be on the PC)

They are in **`LOCAL-DRIVE-ONLY\`**, clearly set apart. **Do not run them from the share and do not point a shortcut at them there.** You don't copy them by hand: `Setup-Terminal.ps1` copies them to the PC's own drive and sets up the Windows start-up shortcut and watchdog so they point at the local copy. If one ever runs from a network path it logs a warning and shows a pop-up. Read `LOCAL-DRIVE-ONLY\READ-ME-FIRST.txt`. They are kept tiny so they almost never change; if one does, its version number goes up and `Setup-Terminal.ps1 -Check` shows which PCs are behind.

Every start-up file carries a banner at the top saying it must stay on the local drive. Any future start-up item (for example the scan station's scheduled task) goes in the same folder with the same banner.

## What's here

| Path | What it is | Runs from | State |
|---|---|---|---|
| `Setup-Terminal.ps1` | Run once on each PC: finds the share, checks it can be read and written, points the PC at it, puts the start-up stub on the PC's drive, records what the PC is, asks what it does, sets up each job | Share | **Draft 0.2, not yet run on a real PC** |
| `lib\Fp-Common.ps1` | Shared helpers: where the share is, "is the share up?" (never freezes a script), the outbox, settings with a local copy, heartbeat, log copy, start-up registration | Share | **Written 1 Dec 2026, untested** |
| `Make-ConnectPack.ps1` + `connect-pack\` | **Run once on the host.** Makes the *connect pack* (`<share>\terminal-connect\`): a folder a terminal runs with one double-click to connect itself to the share and start Setup. Holds the host IP, share name and share account name, **never the password** (each terminal asks once). See "Connecting a PC" below | Host, then each terminal runs the pack from the share, its OneDrive backup, or a USB stick | **Written 1 Dec 2026, untested** |
| `LOCAL-DRIVE-ONLY\` | The start-up stub (`FpStart.vbs`, `FpStart.ps1`) and its `READ-ME-FIRST.txt` | **This PC's own drive** (copied by Setup) | **Written 1 Dec 2026, untested** |
| `rack-logger\` | The rack logger and the Goal Tracker launcher. See `rack-logger\README.md` | Share | Logging on one floor PC since 30 Nov 2026 **from Documents**. The move to the share is **untested** |
| `scan-station\` | The scan station role: exports the profile scanner's database and files to the platform. Findings, the export contract and open questions. The verified export script still has to be copied in | Share (its scheduled-task start-up item will go in `LOCAL-DRIVE-ONLY\`) | **Documented, script not in the repo yet** |
| `tools\ErpMap.ps1` | Read-only: writes down what the ERP's main window shows to Windows accessibility (used to teach the logger to log in and open lists). Output goes to the share, `terminal-data\diagnostics\<PC>\` | Share | Used (before the move) |
| `tools\TabTest.ps1` | Read-only (presses Refresh only): checks whether a list can be read while its tab is behind another tab | Share | Used, 1 Dec 2026 |
| `tools\BarDump.ps1` | Read-only: lists what the ERP's toolbars (`customBar1`, `Navigator`) offer through MSAA, read from their own window handles, and highlights anything mentioning "doom". The logger already presses toolbar buttons this way | Share | **Written 1 Dec 2026, not yet run** |
| `tools\TabPressTest.ps1` | Presses each main ERP tab through the older accessibility interface (MSAA, default action "Press") and checks by itself, via Windows accessibility, whether the tab came to the front; then lists the items inside the sub-tab strips. Tests the fix for the Finished Goods / Doomed tab switching | Share | **Written 1 Dec 2026, not yet run** |
| `tools\ErpTree.ps1` | Read-only: maps the ERP window's WHOLE structure three ways (Windows window tree, UI Automation tree, older MSAA tree) and searches all of it for a word (default "Doomed"), printing the full path to every hit. Run once per front tab. Replaces guessing where tabs sit | Share | **Written 1 Dec 2026, not yet run** |
| `tools\SearchMap.ps1` | Read-only (except with `-ExpandCombos`, which opens each drop-down for a second): maps the screen in front, e.g. the ERP's Warehouse Search, with what every control can DO (value, tick state, actions), what each list reports (row/column count, scrolling, headers, first rows cell by cell), the main tab strip and a word search. Prints and copies a short summary; the full report goes to the share's `diagnostics` folder | Share | **Written 2 Dec 2026, not yet run** |
| `tools\SearchDrive.ps1` | Experiment, run by a person on the Warehouse Search screen: types a warehouse ID into the scan box with a window message, makes the search run (Enter key, posted click, button-click message, real click, in that order, stopping at the first that changes the results), presses Refresh and reads the list's row count and "of N" counter, then puts the original warehouse back. Changes nothing except that screen's search box and search | Share | **Written 2 Dec 2026, not yet run** |
| `tools\DropdownProbe.ps1` | Experiment on Warehouse Search: opens the "or choose Warehouse" drop-down with a real click, lists every window and control that appears (UI Automation and MSAA), picks a warehouse (`-Pick`, default Production Abilene), and unless `-NoSearch` presses Search and reads the results. Replaces the scan-box route of `SearchDrive.ps1`, which stuck | Share | **Written 2 Dec 2026, not yet run** |
| `tools\ErpApiDump.ps1` | Read-only (runs no ERP code, no database, no login): lists the public classes, functions and properties of the ERP's warehouse and store data-layer libraries with the .NET reflection-only loader, to see whether a simple "get this warehouse's racks" function exists and which database columns the row classes name | Terminal (needs the ERP folder) | **Written 2 Dec 2026, not yet run** |
| `tools\MdiTest.ps1` | Guided diagnostic for the Finished Goods problem: lists the ERP's tabs and the names it sees, tries to switch back to the Warehouses tab two ways, and asks you whether each worked. Writes a report to `terminal-data\diagnostics\<PC>\` | Share | **Written 1 Dec 2026, not yet run** |
| `tools\DoomedTest.ps1` | Read-only: reads the ERP's Doomed tab and writes down its columns, every cell of the first rows (check boxes included), any date-filter controls, and whether it can be read while another tab is in front. Needed to build the Doomed reader. Report to `terminal-data\diagnostics\<PC>\` | Share | **Written 1 Dec 2026, not yet run** |
| `SHARE-ACCESS.md` | Connecting a PC to the shared folder: preparing the host (share account, permissions, fixed IP), connecting a terminal, proving hidden scripts reach the share at login, and every error met on the way | | ERP floor PC connected, 1 Dec 2026 |
| `FINDINGS.md` | What was learned about the ERP, its rack tags (the QR code and barcode scans), printing and the floor workflow, including what did not work | | Kept up to date |
| `docs/roadmap/terminal-setup.md` | The plan: terminal self-registration, rack logger next steps, text alerts, email, badges, site map | | Agreed direction, not built |

## Putting the scripts on the share (admin, once, and again to update)

1. Copy this whole `terminal-setup` folder to the share, next to the platform's data folder, so you have `\\<host IP>\<share>\terminal-setup\`. (Any folder name works; the PCs are told where it is by Setup.) Use the host's **IP address** in paths, not its name (`SHARE-ACCESS.md`).
2. The data folder is created next to it by Setup: `\\<host IP>\<share>\terminal-data\`. **Never copy over `terminal-data\`**: it holds the live records. To update the scripts, copy over `terminal-setup\` only.
3. **Use `host\Update-FromZip.ps1` on the host** (it is inside the zip, and I give the full command with each zip). It finds the zip, checks the commit in its name against the one inside, **parses every script and stops if one has a syntax error**, saves the current scripts to `C:\FPBackups`, mirrors the new files over `terminal-setup\` (removing stale ones), and reads `VERSION.txt` back. It never touches `terminal-data`, `terminal-connect` or the platform's data folder. Then, to change a script by hand instead, replace it in `terminal-setup\` on the share. A running logger keeps running the version it started with; it picks up the new one the next time it restarts (`-Stop`, then the watchdog restarts it within 5 minutes, or restart the PC). If a change touches `LOCAL-DRIVE-ONLY\`, run `Setup-Terminal.ps1 -RecordOnly` on each PC again.

## Connecting a PC to the shared folder (the connect pack)

The scripts live on the share, so a PC has to reach the share before it can run them. The connect pack does that in one double-click.

**On the host, once** (normal PowerShell window; then again only if the host's IP, the share or the account changes):
```powershell
powershell -ExecutionPolicy Bypass -File "<terminal-setup folder>\Make-ConnectPack.ps1"
```
It lists the host's IP addresses and shares, asks which to use and for the share account's name, and writes `<share>\terminal-connect\`. That folder sits **outside** `terminal-setup\`, so unzipping new scripts never touches it, and the host's existing backup of the shared folder carries it to OneDrive.

**On each terminal, no stick needed:** press Windows key + R, type `\\<host IP>\<share>\terminal-connect` and press Enter. Windows asks you to sign in once (user `<host name>\<share account>`, the password, tick "Remember my credentials"). Then double-click **`Connect-Share.cmd`** right there in the share. Do not "Run as administrator". (If the share can't be reached at all yet, copy the folder over from a USB stick or the OneDrive backup instead; from OneDrive set the folder to "Always keep on this device" first and extract the zip.) The connector:
1. checks the host answers on port 445;
2. makes sure the login is saved for this user so it survives a restart (asks for the password, hidden, if Explorer didn't save it; **it is not kept in the pack**);
3. offers a drive letter (optional; the scripts use the full path);
4. proves the PC can **write** to the share;
5. checks `terminal-setup\` is there and offers to run `Setup-Terminal.ps1`.

It is safe to run again: it skips what is already done. It says in plain words which step failed, and notes what it did in `%LOCALAPPDATA%\FormPlatform\connect.log`. Windows may show a SmartScreen warning the first time (the files are your own and unsigned): More info, Run anyway.

What the pack exposes: the host's IP, the share name and the account name (not the password). That is internal to your network, but anyone who can open the OneDrive backup can read them, so keep that sharing private. Why no password in the pack: it would hand the account that can write your data folder to anyone who can open the pack (`SHARE-ACCESS.md`).

## Setting up a PC (admin)

1. **Connect the PC to the shared folder first**: run the connect pack above (or, by hand, `SHARE-ACCESS.md`, Part 2). The ERP floor PC is on a different subnet from the host but can reach it **by IP address** (not by name).
2. On the PC, open a **normal** PowerShell window (not "Run as administrator") and type, with the real path:
   ```powershell
   powershell -ExecutionPolicy Bypass -File "\\<host IP>\<share>\terminal-setup\Setup-Terminal.ps1"
   ```
   If the folder is on a mapped drive (`Z:\terminal-setup`) that works too: Setup turns it into the full share path.
3. Answer the questions. Setup first checks the share (it can be reached, read and written), then puts the start-up stub on the PC's own drive. For a rack logger PC it then walks you through the ERP login, picking the warehouses, and installing.
4. If it says the record couldn't be written to the share, copy the file it names into `terminal-data\registered\`.

To see a PC's state without changing anything, add `-Check` to the line in step 2: it says whether the share works, whether the start-up stub is up to date, whether the logger is installed and running, the last heartbeat, and whether anything is waiting in the outbox. To refresh a PC's record and its start-up stub without changing anything else, add `-RecordOnly`.

### Moving a PC from the older Documents setup

The rack logger first ran from Documents. On that PC: run Setup as above (it offers to migrate), or run the logger's `-Migrate` (`rack-logger\README.md`). It **copies** the old files to where they live now and deletes nothing; the old files can be removed by hand once the new setup is proven.

## Rules every script here follows

- **Read-only in the ERP.** Scripts read lists and press Refresh. They never edit, move or post anything in the ERP.
- **No Administrator rights**, and nothing that goes around IT (no font installs, no policy changes, no Windows security settings). Where a script *needs* something IT controls (for example Excel's Protected View for a file on a share), it says so and asks you to ask IT rather than changing it.
- **Passwords** are stored with Windows encryption for that user on that PC (`Export-Clixml`), on that PC only, never in a script, the repository or the shared drive.
- **Clicks only when the PC is idle** (2 seconds without keyboard or mouse use), and the mouse is put back afterwards.
- **Anything that removes data keeps a copy and a record** (who, when, why) and can be undone.
- **Reach the share by its full path** (`\\<host IP>\<share>\...`), never a drive letter, and **wait for the network** at start (`SHARE-ACCESS.md`).
- **Never let the share freeze a script.** Share calls first ask "is the host answering on port 445?" (1.5 seconds at most) and remember the answer for 20 seconds. A script that is watching something (the logger) keeps watching while the share is down.
- **Write data to the share through the outbox**: a line goes into the PC's local outbox first, then to the share. A reader of these files ignores a repeated key (for racks, a repeated serial), because a crash at the wrong moment can send a line twice.
- **Whole files** (settings, heartbeat) are written under a temporary name and renamed when complete, so a reader never sees half a file.
- **Every start-up item sits in `LOCAL-DRIVE-ONLY\`, carries the banner, and is never run from the share.**

## Not yet proven (read before relying on it)

Written on a Linux machine with no Windows, no ERP and no Excel, so **none of it has been run**. Checked so far: every script's brackets and quotes match (the same check passes on the older, working logger). Not checked: that it runs. In particular these are the unproven points, and the first real-PC test should look at each:

1. Running a script from `\\<IP>\<share>\...` with `-ExecutionPolicy Bypass` (a group policy can override Bypass; then the scripts won't start, and the fallback is the local last-known-good copy).
2. The start-up stub waiting for the network at login, then starting the logger, from both the Startup shortcut and the watchdog task.
3. The outbox: pull the network cable, let a few racks log, put it back, and check every rack appears in `rack-history_<PC>.csv` once.
4. Excel opening the Goal Tracker from the share **not** in Protected View (it is opened through Excel, not through Windows, to avoid that; if IT's settings still force Protected View, ask IT to trust the share).
5. Migration from Documents (`-Migrate`).
