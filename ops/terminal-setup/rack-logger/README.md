# Rack logger

Puts each new rack's serial number into the Goal Tracker workbook the moment the rack is scanned into the Production warehouse in the ERP, with no help from the ERP vendor and no extra ERP seat.

## How it works

- The logger runs hidden on the floor PC and keeps **its own second copy of the ERP** (the "watcher"), moved off-screen and off the taskbar, titled `[RACK WATCHER - leave open]`.
- In the watcher, the Production warehouse list is the tab in front. Every 10 seconds (every 3 seconds for two minutes after a label prints) the logger presses the list's **Refresh** button through Windows accessibility. That needs no mouse and works while the window is hidden. It then reads the list.
- Each new rack goes into the next empty row of the workbook's **Entry** sheet: Serial#, Profile#, Color, Time and ERP Article. Profile# and Color come from the tables on the **Lists** tab. Line, Shift, Operator and Comments stay for the operator. Every rack also goes into the history CSV on the shared folder (`history_<PC>.csv`).
- If the watcher crashes, freezes or is closed, the logger opens a new copy, logs in, and opens the list again. It clicks only after 2 seconds with no keyboard or mouse use, and catches up on racks it missed. A watchdog task restarts the logger itself every 5 minutes if needed (through the start-up stub on the PC, which runs the script from the shared folder). A pop-up warns if logging has stopped.
- **Three hidden ERP copies, one per list** (designed 1 Dec 2026 after tests showed the ERP ignores tab switching from scripts): the **Production** copy (the original), a **Finished Goods** copy and a **Doomed** copy. Each stays on its own list for good, so nothing ever has to switch tabs. They are found by a marker in their window title (`[RACK WATCHER - leave open]`, `[RACK WATCHER FG - leave open]`, `[RACK WATCHER DOOMED - leave open]`) and are started one at a time, only when the PC has been idle for 2 seconds, after Production's own copy is settled.
  - **Finished Goods** (if a warehouse is set in `-Setup`): logs in and double-clicks the Finished Goods row like the Production copy does, then is refreshed and read every 2 minutes (only the columns it needs, because the list has 400+ racks). Each rack that arrives after the first read is recorded as an event; racks never seen in Production also go to the health log.
  - **Doomed** (if turned on in `-Setup`): lands on Warehouse Management > Warehouses and presses **Ctrl+Tab** until the list with a `Doomed reason` column shows (three presses on the QC terminal's ERP: Warehouses, Unconfirmed, Delivered, Doomed, Diagram), then is refreshed and read every 5 minutes. Each doomed rack **this terminal has seen in Production** is recorded as a `Doomed` event (its reason, the ERP's "Change date", the ERP user) and **Doomed is ticked on its Entry row by serial**. The first read records the month's existing doomed racks once, marked `baseline`. The list shows one month, so the copy is rebuilt when the month changes.
  - **A problem in either extra copy never stops Production logging**: each is guarded, rebuilt on its own with a back-off (5 minutes, an hour after 3 failures), and shows its state and memory in the heartbeat.

## Where it runs and where it writes

**It runs from the shared folder** (`terminal-setup\rack-logger\RackLogger.ps1`), started by a small stub on the PC (`../LOCAL-DRIVE-ONLY/`). **It writes its data to the shared folder.** Only its secret and its own working state stay on the PC. Overview of the whole folder: `../README.md`, "What lives where".

| What | Where | Notes |
|---|---|---|
| The script, the Goal Tracker launcher | Share: `terminal-setup\rack-logger\` | Edit once on the share. Takes effect the next time the logger restarts |
| Start-up stub (`FpStart.vbs`, `FpStart.ps1`), the login shortcut, the 5-minute watchdog | **This PC's own drive** (`%LOCALAPPDATA%\FormPlatform\startup\`) | Master copy in `../LOCAL-DRIVE-ONLY/`. **Must not run from the share.** Setup puts it there |
| Every rack logged: `rack-history_<PC>.csv` | Share: `terminal-data\rack-logger\` | One file per PC, **schema 2**: `Schema, Pc, WarehouseId, WarehouseName, Serial, Article, ArticleName, EntranceText, EntranceIso, ErpUser, LoggedAt, LoggedAtIso, Live, PcClockOffsetSec, ErpVsPcSec, ErpVsHostSec, ClockFlag, Raw`. `Raw` is every cell the ERP list showed for that rack (JSON), so a column the platform wants later is already there. The ERP's times are **never changed**: `EntranceText` is exactly what the ERP showed and `EntranceIso` is the same time in ISO form (local time, no zone). The clock columns say how far apart the clocks were (see "Master time" below). **A reader ignores a repeated serial.** The older 6-column `history_<PC>.csv` is only ever copied across by `-Migrate` and never written to: a reader reads both |
| A rack's later steps: `rack-events_<PC>.csv` | Share: `terminal-data\rack-logger\` | One row per event, one column set for every kind: `Schema, Pc, Event, Source, WarehouseId, WarehouseName, Serial, Article, ArticleName, EntranceText, EntranceIso, EventTimeText, EventTimeIso, Reason, Location, SeenInProduction, ErpUser, SeenAtIso, PcClockOffsetSec, Raw`. **`Event` = `FinishedGoods`** (EventTime = the ERP's entrance time in Finished Goods) or **`Doomed`** (EventTime = the ERP's Change date; `Reason` = the person's `Doomed reason`; `Location` = where the ERP says the rack is). `Source` = `live` or `baseline` (already there at the first read). `ErpUser` is the ERP's own text, which includes the person's name, kept for audit. With the history file this gives a rack's journey: Production, Finished Goods, doomed. A rack that came and went inside a read interval is missed, because the lists only show what is there when they are read |
| Copy of the Lists-tab maps: `article-map.csv` and `article-map-history\` | Share: `terminal-data\rack-logger\` | ERP article start -> Profile#/Color, and ERP color code -> color name, exactly as the workbook uses them (`Kind`, `Key`, `Profile`, `Color`). Written when the logger starts and every 30 minutes **only if it changed**; each change also keeps a dated copy, so an old rack can be mapped the way it was then. `-ExportMap` does it now. Needs the workbook open in Excel |
| Health log `health.csv`, purge audit trail `purges.csv`, workbook copies from before each purge `backups\` | Share: `terminal-data\rack-logger\` | Purge and restore need the share (below) |
| Heartbeat `heartbeat_<PC>.json` | Share: `terminal-data\rack-logger\` | Written every minute: `status` (`ok` or `error`), when, racks known, racks waiting for Excel, files waiting in the outbox. The host (or the platform later) can see the logger is alive |
| This PC's settings `config\<PC>\rack-logger.json` | Share: `terminal-data\` | Made by `-Setup`. A copy is kept on the PC and used if the share is down at start |
| The log | PC: `%LOCALAPPDATA%\FormPlatform\logs\` | The last 1 MB is copied to the share (`terminal-data\logs\<PC>\`) every 5 minutes and when the logger stops. A local log over 5 MB is rolled over |
| **The ERP login** `RackLogger_erp.cred` | **This PC only**: `%LOCALAPPDATA%\FormPlatform\secrets\` | Windows encrypts it for this user on this PC. Another PC can't open it, so it is never on the share. Run `-SetErpLogin` on each PC |
| Racks already seen, last good read, Finished Goods baseline | This PC only: `...\FormPlatform\state\` | Safe to lose: rebuilt at start (the Entry sheet also refuses a serial it already has) |
| Lines waiting for the share | This PC only: `...\FormPlatform\outbox\` | See "When the share is down" |
| **The Goal Tracker workbook** | Share: `terminal-data\goal-tracker\Goal_Tracker_Picker.xlsx` (unless `-Setup` chose another place) | See below |
| `Goal_Tracker_Picker_template.xlsx` | Share: here | A clean copy to start a new workbook from |

The live workbook is **not** in the repository. The template was made from it on 1 Dec 2026 with every personal and plant value removed: goals, part codes, ERP article patterns, operator names (the Lists tab holds obvious examples instead), saved results of formulas, the file's author, its OneDrive/SharePoint location and comment author names. Entry is protected with **no password**, matching `$SheetPassword = ''` in `RackLogger.ps1`. Its Doomed column is locked for operators (see below), and it opens normal-sized instead of minimized. To start a new workbook: copy the template to `terminal-data\goal-tracker\` and rename it `Goal_Tracker_Picker.xlsx`, then fill the Lists tab (profiles, operators, ERP article patterns) and the Goals tab.

### Master time (the host's clock) and the ERP's times

The ERP's own times are the record and are **never altered**. What is recorded is how far they were from the **host's clock**, which is the platform's master time (`docs/roadmap/universal-clock.md`):

- **This PC against the host:** every 10 minutes the logger measures its own PC's clock against the host the way the platform does (a tiny probe file in `terminal-data\_clock\`; the host stamps the file; median of three, slow round trips ignored). Result in `PcClockOffsetSec` (positive = this PC is ahead), also in the heartbeat. If the share can't be reached it keeps the last value and never invents one.
- **The ERP against the host:** a rack seen within a minute of the last good read is **live**, so its ERP entrance time should be a few seconds before now. `ErpVsHostSec` is the ERP's entrance time minus the host's time at that moment (normally a few seconds below zero); `ErpVsPcSec` is the same against this PC's clock. Racks found after a gap (a restart, a watcher outage, `-Backfill`) have `Live` = False and no ERP figure, because their lateness says nothing about the clock.
- **Minute-only ERP times:** the ERP may give a time only to the minute (1:33 PM, no seconds), which makes it up to a minute older than the moment we see the rack. The logger checks whether the text has seconds and, if not, widens the normal band by a minute before applying the rule (checked against a real rack on 1 Dec 2026, which the first version flagged by mistake). `EntranceText` always shows exactly what the ERP gave.
- **The one-minute rule:** when this PC or the ERP differs from the host by more than a minute (beyond that allowance), the rack's `ClockFlag` says so in plain words and a line goes to the health log (at most once an hour). Nothing is blocked and no time is changed.
- **Limits:** the host stamps files to a second or two, and the ERP time is local time with no zone, so this finds a clock that is minutes off, not seconds. It assumes the ERP and this PC are in the same time zone.

### When the share is down

- **The logger keeps logging.** It never waits on the share: it first asks "is the host answering?" (1.5 seconds at most) and remembers the answer for 20 seconds.
- **Lines for the share** (history, health) go into the PC's outbox first, then to the share. If it can't be reached, or someone has the CSV open in Excel, they stay in the outbox and are retried every 20 seconds. When the share is back the log says "the shared folder has caught up". If the PC is switched off with lines waiting, they are sent the next time the logger runs.
- **Racks still go into the workbook** if it's open in Excel on this PC. If the workbook itself is on the share and the share drops, Excel keeps what is in memory; save it again when the share is back. (The history CSV is the durable record; the workbook is the stop-gap.)
- **A PC that restarts while the share is down** starts the last-known-good copy of the scripts it saved the last time it started from the share, uses its saved copy of its settings, and queues everything. If it has never started from the share it can't start until the share is back (the watchdog keeps trying).
- **Purge and restore refuse** while the share is down: they keep an audit record and a workbook copy there, and must not run without them.
- **`-Setup`, `-Health`, `-PurgeLog`** need the share and say so.

### The Goal Tracker workbook on the share

Decided as the starting point because OneDrive sync of live files was unreliable (`docs/DEPLOYMENT.md`) and the workbook is replaced by a platform form later (`docs/roadmap/terminal-setup.md`). Know the limits:
- **One PC at a time.** Excel locks the file for the first person who opens it.
- **Open it from the taskbar icon.** The icon opens it through Excel itself. If someone double-clicks it from the share instead, Excel may open it in **Protected View** (a yellow bar; the file comes from a network place named by IP address), and the logger can't write to it until they click **Enable Editing**. A permanent fix (trusting the share in Excel) is for IT, not for these scripts.
- **If the PC's IT policy keeps it local**, `-Setup` lets you give a local path instead. The history CSV on the share is still written, so the data isn't lost; only the workbook then sits outside the share's backup.

### The Goal Tracker icon (made on each PC; it must point at the local start-up file)

`-Install` (or `-Shortcuts` on its own) makes a **Goal Tracker** icon on the Desktop and in the Start menu, with the Excel icon. It runs the local stub, which waits for the share and then opens the workbook from it. **Pin it to the taskbar yourself, once:** right-click the icon (Windows 11: Show more options) and choose Pin to taskbar. Windows gives scripts no supported way to pin, and the tricks that exist break without warning, so this stays a manual two-click step. IT can also push a taskbar layout by policy if you ever want it on every PC.

If the Desktop is synced by OneDrive on that PC, no Desktop icon is made (an icon pointing at that PC's own files would copy to other PCs and break there); use the Start menu one. `-Uninstall` removes both icons. A shortcut made by hand should have this target:

```
C:\Windows\System32\wscript.exe "C:\Users\<the floor user>\AppData\Local\FormPlatform\startup\FpStart.vbs" goal-tracker -WaitSeconds 30
```

## Commands

Type these in a **normal** PowerShell window on the floor PC. The script is on the share; set a shortcut name once per window with the real path:

```powershell
$rl = "\\<host IP>\<share>\terminal-setup\rack-logger\RackLogger.ps1"
powershell -ExecutionPolicy Bypass -File $rl -Status
```

Put the command you want where `-Status` is:

| Command | What it does |
|---|---|
| `-SetErpLogin` | Saves the ERP login (encrypted, on this PC only) so the watcher can be restarted |
| `-Setup` | Reads the ERP's Warehouses list. You pick Production (logged) and Finished Goods (cross-check) by ID, plus the ERP program, the label printer and where the Goal Tracker workbook is. Saved to the share |
| `-Install` | Copies the start-up stub to this PC, sets up the login shortcut and the 5-minute watchdog (both pointing at the local stub), makes the Goal Tracker icons, and starts the logger now |
| `-Shortcuts` | Makes (or remakes) just the Goal Tracker icon on the Desktop and in the Start menu |
| `-Status` | Last 25 lines of the log, and a note if the share is unreachable or lines are waiting |
| `-Health` | Last 30 lines of the health log (from the share) |
| `-Stop` / `-Uninstall` | Stop now / stop starting at login |
| `-TestRestart` | Closes the watcher and builds a new one (to test, or to open the Finished Goods list too) |
| `-ShowWatcher` | Brings the hidden watcher back on screen |
| `-Backfill "<date time>"` | Adds racks still on the Production list since then that aren't on Entry |
| `-Purge "<serials>"` or `-Purge "<from> to <to>"` | Removes rows from Entry: shows them, asks for a reason, needs `PURGE` typed, saves a copy of the workbook first, records every value. Purged racks are never re-added. Needs the share |
| `-Restore <purge ID or serials>` | Puts purged rows back in time order (recorded too). Needs the share |
| `-PurgeLog` | Every purge and restore so far |
| `-FixColors` | Fills blank Profile#/Color from the ERP Article (after adding a code to the Lists tab) |
| `-ExportMap` | Writes the copy of the Lists-tab maps to the share now (the workbook must be open) |
| `-Migrate` | One time, on a PC that ran the older Documents-based logger: **copies** its files to where they live now. Deletes nothing, overwrites nothing |

### Moving the existing floor PC from Documents (first time, untested)

1. Make sure the share works from that PC (`../SHARE-ACCESS.md`) and that `terminal-setup\` is on the share.
2. Close the Goal Tracker in Excel (so the copy has the latest rows). Stop the old logger: `powershell -ExecutionPolicy Bypass -File "<Documents>\RackLogger.ps1" -Stop`.
3. Run `Setup-Terminal.ps1` from the share and answer the questions; choose the rack logger role and say yes to copying the old files. Or run the new script's `-Migrate`, then `-Install`.
4. Open the Goal Tracker from the taskbar icon (re-point it as above). Check `-Status`, and that a new rack lands in the workbook **and** in `rack-history_<PC>.csv` on the share.
5. Only when that works for a full shift: delete the old files in Documents and the old OneDrive copy of the workbook by hand.

## Known limits

- **The old way of doing Finished Goods did not work, so it was replaced (1 Dec 2026).** The first real try opened the Finished Goods list as a second tab inside the Production copy and switched tabs; the ERP ignored every tab switch a script sent (the standard activate message, MSAA Press), so the restart failed. Finished Goods and Doomed now have their own hidden ERP copies. **The new copies have not been run yet** (written 1 Dec 2026, to be tested). What is unproven: pressing Ctrl+Tab from the script into the hidden Doomed copy (you did it by hand), whether the Doomed page has a Refresh button (otherwise it presses Apply filter), and how long a read of the 400-rack Finished Goods list takes (Production checks wait while it is read; the logger notes any read over 20 seconds).

- The ERP only reports the tab in front. Lists behind it can be read through their window handle, but whether Refresh reloads a background tab is not proven, so the Finished Goods check brings its tab to the front inside the hidden watcher for a moment and then switches back.
- The ERP spells some colors several ways (for example W, WH, WHITE). Color lookup tries the exact code, then the full color name, then a short form that fits exactly one color.
- Doomed racks: the Doomed tab (all sites) defaults to today's date. The reader that ticks Doomed in Excel waits until we have seen a real doomed row's columns.
- **Doomed comes only from the ERP** (decided 1 Dec 2026): ticking it in Excel can't doom the rack in the ERP, so the workbook's Doomed column is **locked** on the protected Entry sheet. Operators edit Line, Shift, Operator and Comments only. The logger unlocks the sheet to write, so the future Doomed reader can still tick it; a supervisor with the sheet password can too.
