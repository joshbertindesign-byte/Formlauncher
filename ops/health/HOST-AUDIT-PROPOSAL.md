# Host script audit and migration PROPOSAL (step 2 of 3)

Read-only audit of BP-QC-TX, 7 Dec 2026. **Nothing has been moved, copied or re-pointed.** Each batch below needs the owner's yes first.

## 1. What lives outside the share today

| # | Item | Where now | Used by | Same as repo? |
|---|---|---|---|---|
| 1 | `backup-fp.ps1` (nightly backup, 02:00) | `C:\Scripts\` | backup task (see 4) | identical (SHA-256 checked) |
| 2 | `backup-settings.json` (source, destination, upload folder, keep days) | `C:\Scripts\` | the script | host-only settings (upload path is a per-user OneDrive folder) |
| 3 | Old copies `backup-fp.ps1.bak`, `.bak-20261203`, `backup-fp.v3.bak` | `C:\Scripts\` | nobody | old versions |
| 4 | **Backup scheduled task** | Task Scheduler, **not visible to this account** | runs item 1 | n/a |
| 5 | `Update-Share.cmd`, `Update-FromZip.ps1` | `C:\Scripts\` | manual only; owner says "can be dropped" | repo has newer copy under `ops/terminal-setup/host` |
| 6 | `FormPlatformSetup.exe` | `C:\Scripts\` | nobody (blocked by SentinelOne earlier) | build output, not in git |
| 7 | Backup output and logs (`backup-status.json`, `backup-history.txt`, `last-backup.log`, dated copies) | `C:\FPBackups\` | the script; the health app will read the status file | data |
| 8 | ERP SQL connection file `connection.xml`, snapshot work files | `%LOCALAPPDATA%\FpErp\` | feed and helpers | **protected, secret. Never moves, never read by the health app** |
| 9 | Clone of the repo | `C:\Users\btomme\src\Formlauncher` | development | the repo itself |
| 10 | `drift-check.ps1` | repo `ops\tools\` only (no live copy) | owner / sessions | n/a: it is run from the clone, so it needs a copy in `host\` to run without the clone |
| 11 | ERP explorer / print relay | `Documents\ErpExplorer` is empty; share has `ErpExplorerWork\`, `print-relay\`; ERP PC has `C:\ErpExplorer` | experiments | share copies are patched; keep ERP PC copy |
| 12 | Old test folder `C:\Users\btomme\FPBackupTest` | user profile | nobody | leftover, one dated test folder |
| 13 | Both feed tasks | Task Scheduler | already point **inside** the share | fine, nothing to migrate |

Also on the share root and loose (not on the host's script list, but untidy): `192.168.20.173.txt`, `check-output*.txt`, `fp-install-test-files*`, `WebView2-Check*`, `FormPlatformSetup.zip`, `FormPlatform-Share-0.73.1.zip`, `New folder`.

**Backup task name: CONFIRMED 7 Dec (elevated query): `FormPlatformBackup`, action `powershell -ExecutionPolicy Bypass -File C:\Scripts\backup-fp.ps1`. The text below is the earlier question, kept for the record.** The docs (`ops/backup/README.md`, `DataForms\host-tools\backup\README.md`) say it was created as `FormPlatformBackup`, an administrator one-liner. It ran last night at 02:00, so a task exists, but the owner's PowerShell does not find that name. Most likely it was created by another Windows account (for example `ctadmin`) or under another name. Command for the owner (elevated PowerShell, read-only):

```powershell
Get-ScheduledTask | Where-Object { $_.TaskName -match 'backup|FP|Form' -or $_.Actions.Execute -match 'backup|powershell' } | Select TaskName,TaskPath,State,@{n='Action';e={($_.Actions | % { $_.Execute + ' ' + $_.Arguments }) -join '; '}} | Format-Table -Auto -Wrap
```

Until that is answered the dashboard row is "backup task name unconfirmed" and reads only `backup-status.json`.

## 2. Proposed layout: `C:\BavarianApps\host\`

```
host\
  README.txt             what is here and who may change it
  backup\                backup-fp.ps1, backup-settings.json, README
  health\                Check-Health.ps1 (fallback), the app exe later, health-config.json
  tools\                 drift-check.ps1, other admin helpers
  retired\               old .bak copies, Update-Share.cmd, Update-FromZip.ps1 (kept, not used)
  (scan, erp, goal-tracker stay where they are: FpScanCopy\, GoalTracker\app\, ErpExplorerWork\)
```

Rules:
- `host\` is **admin-only**: no write access for the terminal account (terminals read pages, never run host scripts). It is covered by the nightly backup because it sits inside `C:\BavarianApps`.
- The repo stays the source: add `ops\health\` and a drift-check section so repo and `host\` are compared like `GoalTracker\app`.
- Secrets never go in `host\`: `connection.xml` stays in the user's profile; `backup-settings.json` has only folder paths (no keys), still per-host.
- Risk: SentinelOne has deleted some `.ps1` I wrote in two share folders before. Batches are copy first and verify the file is still there after a minute.

## 3. Move plan, in batches (each needs the owner's yes)

| Batch | Steps | Needs admin? | Undo |
|---|---|---|---|
| **A: create and copy (DONE 7 Dec, owner ran it elevated; 3 files hash-identical after 60 s, originals untouched)** | Create `host\` folders, copy (not move) `backup-fp.ps1`, `backup-settings.json`, `drift-check.ps1` in. Originals untouched, task untouched. Verify hashes. | Yes, share is write-denied for this session: the owner or an admin runs a 6-line command I prepare | delete `host\` |
| **B: re-point backup (DONE 7 Dec, owner ran it elevated: task now runs host\backup\backup-fp.ps1; manual run status=ok, uploaded=True, 12:04:18, 1395 files; script `Apply-BatchB.ps1`; checked that `backup-fp.ps1` reads `backup-settings.json` from its own folder and hard-codes no C:\Scripts path)** | After the task is found (above): change its script path to `host\backup\backup-fp.ps1`; run it once by hand with the owner watching; check `backup-status.json` updates and `uploaded:true`. | Yes (task owner / admin) | change the path back |
| **C: retire (DONE 7 Dec, owner ran it elevated: 3 .bak + Update-Share.cmd + Update-FromZip.ps1 moved to host\retired, MOVED.txt left; C:\Scripts now holds backup-fp.ps1, backup-settings.json, FormPlatformSetup.exe, MOVED.txt; script `Apply-BatchC.ps1`; moves .bak files and Update-* helpers, leaves backup-fp.ps1/settings and the setup exe)** | Move `.bak` files and `Update-*` helpers into `host\retired\` (move, not delete). Leave `C:\Scripts\` with a short `MOVED.txt`. Later (owner's choice) remove `C:\Scripts`. | Yes | move back |
| **D: tidy share root (DONE 7 Dec, owner ran it elevated and it verified; script `Apply-BatchD.ps1`; moves 7 old test items to host\retired\share-root, leaves 192.168.20.173.txt, heartbeat file, platform zips)** | Move loose test files and zips into `host\retired\` or an `_old\` folder. | Yes | move back |
| **E: repo sync (DONE 7 Dec: Sync-Host.ps1 written, drift-check learns host\; owner ran Sync-Host, host\tools copies hash-match the repo)** | `drift-check.ps1` learns `host\`; a `Sync-Host.ps1` copies repo to `host\` (visible, confirmed). | No | revert commit |

Not moving: feed and watchdog tasks (already inside the share), ERP PC / scan PC local copies (other machines), `FormPlatformSetup.exe` (leave in `C:\Scripts` until IT answers; it is a build output), `%LOCALAPPDATA%\FpErp`.

## 4. Open questions for the owner

1. Approve batch A (copy only)? I will write the exact command.
2. Run the task-finding command above and send back what it prints (backup is batch B's blocker).
3. OK to treat `C:\Scripts` as retired once B and C succeed?

## 5. Exe approval evidence (recorded 7 Dec, no test run)
Survived on the share today: GoalTracker\app\FpTrackerFeed.exe (rebuilt about 7 times, running), FpScanCopy\fp-scan-copy.exe and its background test copy, three fp-install-test exes. FormPlatformSetup.exe was never deleted (C:\Scripts and inside FormPlatformSetup.zip), so the earlier trouble was probably at run time. Caveats: the feed exe keeps one file name (approval may be by name, path or hash); surviving a copy does not prove it may run. Plan (owner's idea): the health app is the test: build in scratch, copy to host\health, check it still exists a few minutes later, run once with the owner watching; if blocked, use the PowerShell fallback.

Remaining: D (tidy share root, only if the owner wants it), E (Sync-Host.ps1 and drift-check learning host\).

Open: a stray C:\BavarianApps\ops\tools\Copy-OneDriveByName.ps1 appeared on the share root at 12:01 on 7 Dec (not from this session). Owner to say whose it is; candidate for host\tools (batch F).
Owner answer 7 Dec: Copy-OneDriveByName.ps1 is the owner's; leave it where it is. It will be integrated into the health program later (not a migration item now).
Owner decision 7 Dec: RackLogger (inventory C4/C5, incl. the ERP PC heartbeat file) is RETIRED. Dashboard rows removed in host-manifest.json (repo only, not deployed). Owner may remove its task/startup entry on the ERP PC later; the ERP PC is not touched from this session. The leftover share folder terminal-data\rack-logger and terminal-setup\rack-logger stay as they are (data; not moved).
