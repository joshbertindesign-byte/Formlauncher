# Systems health: inventory (step 1 of 3)

Read from the live host BP-QC-TX on 7 Dec 2026, 11:45. Read-only: nothing was changed, started or stopped.
Plain meaning of the columns: **Healthy when** = what the health app will check. **Restarted by** = who brings it back if it stops. **Commands** = what the app's buttons would run.

Legend for "Seen": what I actually observed today. "Not visible" = this session's account cannot see it (needs the owner's admin view).

## A. Programs and scheduled tasks on the host

| # | What it is | Where it lives | Healthy when | Restarted by | Commands (app buttons) | Seen 7 Dec |
|---|---|---|---|---|---|---|
| A1 | **Tracker feed** `FpTrackerFeed.exe`: reads the ERP every 10 s, writes erp-feed.json and both tracker pages | `GoalTracker\app\FpTrackerFeed.exe`, data in `GoalTracker\` | process exists AND `GoalTracker\feed-status.json` `at` is under 60 s old and `ok:true` (watchdog treats over 180 s as stale) | A2 at sign-in; A3 watchdog | Start = `Start-ScheduledTask "FP Tracker Feed - at sign-in"`; Stop = end process (confirm); Restart = stop + start; Logs = open `feed-log.txt`; Folder = open `GoalTracker` | running (PID 1884), status ok, 0 s old |
| A2 | Scheduled task **FP Tracker Feed - at sign-in** (starts A1 when btomme signs in; priority 4) | Windows Task Scheduler, user btomme | State = Running; last result 267009 ("running") is normal | Windows (at logon) / A3 | `Start-ScheduledTask`, `Stop-ScheduledTask`, show task info | Running |
| A3 | Scheduled task **FP Tracker Feed - watchdog** (every 5 min; also at sign-in; hidden PowerShell) | Task Scheduler; runs `GoalTracker\app\Check-TrackerFeed.ps1` | last run under 10 min ago, last result 0 | Windows | Run now = `Start-ScheduledTask`; Disable/Enable (confirm); open `Check-TrackerFeed.ps1` | Ready, last run 11:41, result 0 |
| A4 | Script `Check-TrackerFeed.ps1` (restarts missing or stale feed; also calls A5 and A6 each run) | `GoalTracker\app\` | writes `feed-log.txt` lines "watchdog: ..." only when it acts | A3 | Run once from the app (visible window) | present, matches repo |
| A5 | Script `Write-WeekReport.ps1` (weekly report json) | `GoalTracker\app\`, output `GoalTracker\week-reports\week-YYYY-MM-DD.json` | this week's file exists and is under 10 min old | called by A4 | Run now; open folder | present; `week-2026-12-07.json` 11:41 |
| A6 | Script `Watch-WsParts.ps1` (W/S catalogue, at most hourly, read-only ERP) | `GoalTracker\app\`, output `ws-catalogue.json`, `ws-watch-status.json`, `ws-watch-log.txt`, `ws-part-review.csv` | `ws-watch-status.json` `checked` under 70 min, `ok:true` | called by A4 | Run now; open log | ok, checked 11:31 |
| A7 | **Nightly backup** `backup-fp.ps1` (02:00) task named in the docs **FormPlatformBackup** | **Outside the share:** `C:\Scripts\backup-fp.ps1`, `backup-settings.json`; output `C:\FPBackups\` | `C:\FPBackups\backup-status.json` `status:ok`, `time` under 26 h, `uploaded:true` | Task Scheduler | Run now (needs the task's name confirmed; see questions); open `backup-history.txt` / `last-backup.log` | status ok, 7 Dec 02:00:36, uploaded. **Task CONFIRMED by owner (elevated query): FormPlatformBackup, path ``, Ready, action `powershell -ExecutionPolicy Bypass -File C:\Scripts\backup-fp.ps1`** (invisible to non-elevated queries). Context: IT also runs a Datto Backup Agent on the host (IT's own backup; read-only context, never touched) |
| A8 | Platform launcher/runtime: `DataForms\launch.html`, `runtime\`, `SHARE-VERSION.json` | `DataForms\` | `SHARE-VERSION.json` readable; platform release matches what terminals report | owner via Admin > Updates | Open launch page; open folder; show version | 0.73.1 (repo kernel is 0.74.0: known drift) |
| A9 | Old update helpers `Update-Share.cmd`, `Update-FromZip.ps1` | `C:Scripts` | owner: "can be dropped": NOT on the dashboard; listed as retire candidates in HOST-AUDIT-PROPOSAL.md | nobody | none | present, unused |
| A10 | `FormPlatformSetup.exe` (setup program v0.1, scan-station role) | `C:\Scripts\`, zip on share `FormPlatformSetup.zip` | not a service; no health | n/a | open folder only | present |
| A11 | **ERP read-only SQL access** (used by A1/A6 and the explorer) | credentials file in the user's profile (never read or shown); server at a dynamic port on 192.168.1.x | the feed's status says `ok:true` with `sqlMs` (311 ms now). Banner "ERP UNREACHABLE" appears in `outage-history.jsonl` | n/a (ERP server is IT's) | "Test ERP now" would reuse the feed's own helper, read-only; no secrets shown | ok |
| A12 | Endpoint **watcher on the ERP PC** (publishes SQL IP and port) | not built | n/a | n/a | n/a | planned, not built |

## B. Platform status folders (data streams written by the platform itself)

All under `DataForms\`. Today they are almost empty: the platform on this share is not in live use (last writes 2-3 Dec).

| # | Stream | Where | Healthy when | Writer | Seen 7 Dec |
|---|---|---|---|---|---|
| B1 | Terminal heartbeats | `DataForms\_terminals\<ID>.json` (`lastSeen`, kernel, screen) | `lastSeen` under 5 min for each terminal that should be on | each terminal's browser | only T03, last 3 Dec 15:54 = **stale (4 days)** |
| B2 | Terminal stats | `DataForms\_stats\*.json` (T03, EDITOR-E463) | updated while terminal in use | terminals | last 3 Dec |
| B3 | Clock probe | `DataForms\_clock\<ID>.json` + `.probe.json` | clock offset small; updated | terminals | last 3 Dec |
| B4 | Platform health check | `DataForms\_health\last-check.json` (`worst`, counts) | `worst` = good; file under 7 days old | Admin > Health (manual) | last run 2 Dec, worst = **warn** (no library/data folder at that time) |
| B5 | Changes feed | `DataForms\_changes\` | n/a | platform | empty |
| B6 | Rack notes written from Goal Tracker pages (operator, line, notes) | `DataForms\data\rack-notes\<date>\*.jsonl` | newest file under the working-day (info only; not an alarm outside shifts) | trackers on terminals | 7 Dec 11:02 |
| B7 | Form submissions, sign-ins, users, sites, lines | `DataForms\data\...` | info only (counts, last write) | terminals | submissions last 3 Dec |
| B8 | `DataForms\inbox`, `outbox`, `scans`, `status`, `updates`, `launchers` | share | inbox/outbox should be empty (a growing outbox = stuck); `updates` holds kernel-0.73.1.zip | platform | empty |
| B9 | Weekly/needs/goals data (plant-entered) | `GoalTracker\schedule.json`, `goals.json`, `schedule-history\`, `goals-history\` | `sample` flag false once real; schedule for this week exists | `enter-needs.html`, `enter-goals.html` on terminals | **still SAMPLE** (goals.json 4 Dec; schedule.json 11:32) |
| B10 | Tracker pages | `GoalTracker\tracker-goals.html`, `tracker-schedule.html` | modified under 60 s ago | A1 | 11:44 ok |

## C. Reports from other terminals

| # | What | Where | Healthy when | Seen 7 Dec |
|---|---|---|---|---|
| C1 | **Scan PC copier** `fp-scan-copy.exe` 0.3 (runs on the scan PC; window `FP-Scan-Copier-Window.ps1`) | program on the scan PC's local folder, copy on share `FpScanCopy\`; state `terminal-data\Scanner\_state\scanner-copy.json` | `time` under 2 min, `status:ok`, `shareReachable:true`, `failed:0` | ok, 11:44:45 |
| C2 | Scan exporter heartbeat (vendor software export script) | `terminal-data\Scanner\_state\heartbeat.json` | `time` under 10 min, `status:ok` | ok, 11:30:27 |
| C3 | Scan files (png/tls/csv) | `terminal-data\Scanner\` (outside the DataForms data folder: owner decision pending, see handover section 8) | newest file age (info only) | 11:32:39 |
| C4 | **RackLogger** (RETIRED 7 Dec 2026, owner confirmed; no longer on the dashboard). Was ERP UI scraping on the ERP PC "PRODUCTION"; replaced by the Goal Tracker's direct SQL feed. Owner may remove its task/startup entry on the ERP PC later (not touched from here). | `terminal-setup\rack-logger\` | n/a | n/a | n/a |
| C5 | ERP PC terminal heartbeat `_heartbeat_PRODUCTION.txt` (RETIRED 7 Dec 2026 with RackLogger; no longer on the dashboard) | share top | n/a | n/a | n/a |
| C6 | **Print relay** (ERP PC, step 1 fake print only) | `print-relay\` (PrintRelay.ps1, Install-Startup.ps1, RUN-PrintRelay.cmd); queues under `terminal-data\print-relay` (not created) | not in use; no health yet | not running |
| C7 | **ERP Explorer** (probe tool on ERP PC; patched copy `ErpExplorerWork\` on the share) | share `ErpExplorerWork\`, ERP PC `C:\ErpExplorer` | manual tool, no health | `Documents\ErpExplorer` on this host is empty |
| C8 | Terminal-connect / terminal-setup packs | `terminal-connect\`, `terminal-setup\`, `DataForms\terminal-setup\` | install material, not live: no health, only "present/matches repo" | present |

## D. Host machine facts the app should show (read-only)

| Item | How read | Why |
|---|---|---|
| Free RAM (host has ~6 GB and was starved before) | WMI | amber under 700 MB, red under 300 MB |
| Free disk on C: | WMI | amber under 10 GB |
| Last boot / uptime; sleeping? (Modern Standby caused the weekend gap) | WMI | tells whether the host slept |
| SentinelOne agent services running | service query | context only, never touched |
| Share reachable by name, write test? | **no write test**; just folder listing | read-only app |

## E. Not rolled into the platform yet (the owner's concern)

1. **Backup** (A7): its script, settings and task live in `C:\Scripts` / Task Scheduler, outside the share. Only a copy exists in `DataForms\host-tools\backup`.
2. **Scan copier** logon self-start and restart-on-failure: not installed (Guard / Install-Autostart not on share on purpose; owner decision pending).
3. **ERP endpoint watcher** (A12): not built.
4. **Print relay / ERP explorer** (C6, C7): experiments, no health stream, SentinelOne deleted some `.ps1` earlier.
5. ~~RackLogger (C4)~~: RETIRED, confirmed by the owner on 7 Dec 2026; the Goal Tracker's direct SQL replaces it. Dashboard rows C4/C5 removed.
6. **Platform health** (B1 to B4): frozen since 2-3 Dec because the platform is not in live use, so those will read red/amber until it is.
7. Drift today: repo is 40 commits unpushed (deliberate); share platform 0.73.1 vs repo 0.74.0; `FpScanCopy\README.txt` and `GoalTracker\app\README.txt` differ from repo; Guard/Install-Autostart not on share.

## F. Things I could not see (owner or an admin view needed)

- Whether the backup task exists under that name and what it runs (not visible to a non-elevated query).
- Tasks of other accounts (e.g. `ctadmin`), and anything running on the scan PC or ERP PC (I can only see what they write to the share).
- Whether anything listens on a network port from our software: **nothing does** (listening ports are only Windows services).

## G. Questions for the owner before step 2 (ANSWERED 7 Dec: print relay = grey reserved row; update helpers dropped; RackLogger = grey "retired? (owner to confirm)"; platform streams B1-B4 grey "not in use" with a switch to real alarms; info-only rows show age, never alarm; backup task name unconfirmed, see HOST-AUDIT-PROPOSAL.md)

1. Which of these is *not* needed any more and should be dropped from the dashboard: RackLogger (C4/C5), print relay (C6), old update helpers (A9)?
2. Should platform streams (B1-B4) show red while the platform is not in use, or grey "not in use"? (I suggest grey with a switch.)
3. Alarm hours: should "no new racks" or stale terminals only matter during shifts? (I suggest age is shown, never alarmed, for info-only rows.)
4. Can you run, in an elevated PowerShell, `Get-ScheduledTask -TaskName FormPlatformBackup | Format-List *` and `schtasks /query /v /fo list | findstr /i "FP Backup"`, so I can record the backup task's exact action?

## H. Concepts (short, for later)

- **Heartbeat**: a small file a program rewrites every so often; "old" means the program stopped.
- **Watchdog**: a scheduled task that checks the feed and restarts it.
- **Read-only status**: the app only reads files and asks Windows; it changes nothing until you press a button and confirm.
