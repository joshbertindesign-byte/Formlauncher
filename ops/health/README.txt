# Systems health checker (ops/health)

FpHealth.exe: one window for the host PC. Green/amber/red/grey rows with "last seen" age; a "..." button per row opens its commands.
Read-only status. Commands ask first and are written to the log at the bottom. No network listening, no hidden commands.

Build (scratch folder, never the share):  powershell -File ops\health\csharp\build.ps1     -> %TEMP%\FpHealth\FpHealth.exe
Text check without a window:  FpHealth.exe --dump        Screenshot test:  FpHealth.exe --shot out.png --size 1366x768

STATUS 7 Dec 2026
Built and tested in scratch only: row values checked against the live share (read-only); window fits 1366x768 and 1920x1080 without scrolling.
TESTED 7 Dec 12:25-12:30 by the owner on the host: deployed copy at host\health\FpHealth.exe ran (not blocked, survived the wait); open folder/log, run task now, and Restart (stop, kill, start) all worked and were logged; feed came back ok in under 10 s. Not yet tried: Stop the feed alone, task enable/disable, run-script buttons (week report, W/S, backup).
DEPLOYED for testing at C:\BavarianApps\host\health\FpHealth.exe (owner ran Test-DeployHealth.ps1). Owner decided no IT answer is needed: we simply test it. Plan: copy to host\health, check it still exists a few minutes later, run once with the owner watching. If blocked: PowerShell fallback (not written yet; the checks in FpHealth.cs are plain file/task/process reads and map one to one).
Deployed already (host\): backup\backup-fp.ps1 (task FormPlatformBackup runs it), backup\backup-settings.json, tools\drift-check.ps1, retired\.

Files: INVENTORY.md (what is tracked), HOST-AUDIT-PROPOSAL.md (what moved), Apply-Batch[A-D].ps1 (the owner ran A-C; D prepared), ../tools/Sync-Host.ps1 (batch E).

ADDED 7 Dec (second version, scratch-built, read-only parts checked, NOT yet deployed): tab 'Set up this host' (what-would-change list, then numbered confirm buttons: folders, app files from repo, build exe, create/repair tasks via Install-TrackerFeed.ps1 -UseExe) and tab 'Reset host' (exports tasks to host\health\reset-backup\<time>\ first, typed RESET, stops/removes only inventory items, backup task off by default, Restore button). Reset and Restore are NOT tested yet: owner-watched test only. Extra options: --plan (prints both lists, changes nothing), --tab N with --shot.

STEP 1 of the manifest version (7 Dec ~13:05): source written and COMPILES clean in scratch (C# 5, /warnaserror): FpManifest.cs, rewritten FpHostOps.cs, host-manifest.json (embedded in the exe, a file beside the exe overrides it). Dashboard rows, setup plan and reset scope now come from the manifest. NOT VERIFIED: the freshly built exe was removed from the scratch folder within about 20 s and then launching it gave 'Access is denied' (same pattern as FormPlatformSetup.exe; endpoint security is the likely cause, not confirmed). No evasion attempted. The earlier build in host\health still runs. The before/after comparison (baseline saved: %TEMP%\FpHealth\base-dump.txt and base-plan.txt) therefore has NOT been done.
