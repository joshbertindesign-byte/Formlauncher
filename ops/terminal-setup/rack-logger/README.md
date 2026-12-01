# Rack logger

Puts each new rack's serial number into the Goal Tracker workbook the moment the rack is scanned into the Production warehouse in the ERP, with no help from the ERP vendor and no extra ERP seat.

## How it works

- The logger runs hidden on the floor PC and keeps **its own second copy of the ERP** (the "watcher"), moved off-screen and off the taskbar, titled `[RACK WATCHER - leave open]`.
- In the watcher, the Production warehouse list is the tab in front. Every 10 seconds (every 3 seconds for two minutes after a label prints) the logger presses the list's **Refresh** button through Windows accessibility. That needs no mouse and works while the window is hidden. It then reads the list.
- Each new rack goes into the next empty row of the workbook's **Entry** sheet: Serial#, Profile#, Color, Time and ERP Article. Profile# and Color come from the tables on the **Lists** tab. Line, Shift, Operator and Comments stay for the operator. Every rack also goes into `RackLogger_history.csv`.
- If the watcher crashes, freezes or is closed, the logger opens a new copy, logs in, and opens the list again. It clicks only after 2 seconds with no keyboard or mouse use, and catches up on racks it missed. A watchdog task restarts the logger itself every 5 minutes if needed. A pop-up warns if logging has stopped.
- Every 20 minutes it reads the **Finished Goods** list (if one is set up) and writes any rack that arrived there without ever appearing in Production to the **health log**.

## Files

| File | Where it goes on the PC |
|---|---|
| `RackLogger.ps1` | Documents (the setup script copies it) |
| `OpenGoalTracker.ps1` + `.vbs` | Next to the workbook. The pinned taskbar icon points at the `.vbs`: it brings the open workbook forward **maximized**, or opens it maximized on the Entry tab. The logger also opens it maximized at login if Excel isn't running (1 Dec 2026, **untested**) |

| `Goal_Tracker_Picker_template.xlsx` | A clean copy of the Goal Tracker workbook. Copy it to Documents and rename it `Goal_Tracker_Picker.xlsx`, then fill the Lists tab (profiles, operators, ERP article patterns) and the Goals tab |

The live workbook is **not** in the repository. The template was made from it on 1 Dec 2026 with every personal and plant value removed: goals, part codes, ERP article patterns, operator names (the Lists tab holds obvious examples instead), saved results of formulas, the file's author, its OneDrive/SharePoint location and comment author names. Entry is protected with **no password**, matching `$SheetPassword = ''` in `RackLogger.ps1`. Its Doomed column is locked for operators (see below), and it opens normal-sized instead of minimized.

Files the logger makes in Documents: `RackLogger_config_<PC>.json` (this PC's warehouses, ERP path, printer), `RackLogger_erp.cred` (ERP login, encrypted for this Windows user), `RackLogger_log.txt`, `RackLogger_history.csv`, `RackLogger_seen.txt`, `RackLogger_lastgood.txt`, `RackLogger_purges.csv` (audit trail), `RackLogger_backups\` (workbook copies before each purge/restore), `RackLogger_health.csv`, `RackLogger_fg_baseline.txt`, `RackLogger_fg_reported.txt`.

## Commands

Type these in a **normal** PowerShell window in Documents (`cd ([Environment]::GetFolderPath('MyDocuments'))`). After saving a new copy of the script, run `Unblock-File .\RackLogger.ps1` first.

| Command | What it does |
|---|---|
| `.\RackLogger.ps1 -SetErpLogin` | Saves the ERP login (encrypted) so the watcher can be restarted |
| `.\RackLogger.ps1 -Setup` | Reads the ERP's Warehouses list. You pick Production (logged) and Finished Goods (cross-check) by ID, plus the ERP program and the label printer |
| `.\RackLogger.ps1 -Install` | Starts at Windows login (hidden) with the watchdog, and starts now |
| `.\RackLogger.ps1 -Status` | Last 25 lines of the log |
| `.\RackLogger.ps1 -Health` | Last 30 lines of the health log |
| `.\RackLogger.ps1 -Stop` / `-Uninstall` | Stop now / stop starting at login |
| `.\RackLogger.ps1 -TestRestart` | Closes the watcher and builds a new one (to test, or to open the Finished Goods list too) |
| `.\RackLogger.ps1 -ShowWatcher` | Brings the hidden watcher back on screen |
| `.\RackLogger.ps1 -Backfill "<date time>"` | Adds racks still on the Production list since then that aren't on Entry |
| `.\RackLogger.ps1 -Purge "<serials>"` or `-Purge "<from> to <to>"` | Removes rows from Entry: shows them, asks for a reason, needs `PURGE` typed, saves a copy of the workbook first, records every value. Purged racks are never re-added |
| `.\RackLogger.ps1 -Restore <purge ID or serials>` | Puts purged rows back in time order (recorded too) |
| `.\RackLogger.ps1 -PurgeLog` | Every purge and restore so far |
| `.\RackLogger.ps1 -FixColors` | Fills blank Profile#/Color from the ERP Article (after adding a code to the Lists tab) |

## Known limits

- The ERP only reports the tab in front. Lists behind it can be read through their window handle, but whether Refresh reloads a background tab is not proven, so the Finished Goods check brings its tab to the front inside the hidden watcher for a moment and then switches back.
- The ERP spells some colors several ways (for example W, WH, WHITE). Color lookup tries the exact code, then the full color name, then a short form that fits exactly one color.
- Doomed racks: the Doomed tab (all sites) defaults to today's date. The reader that ticks Doomed in Excel waits until we have seen a real doomed row's columns.
- **Doomed comes only from the ERP** (decided 1 Dec 2026): ticking it in Excel can't doom the rack in the ERP, so the workbook's Doomed column is **locked** on the protected Entry sheet. Operators edit Line, Shift, Operator and Comments only. The logger unlocks the sheet to write, so the future Doomed reader can still tick it; a supervisor with the sheet password can too.
