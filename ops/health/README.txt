# Systems health checker (ops/health)

FpHealth.exe: one window for the host PC. Green/amber/red/grey rows with "last seen" age; a "..." button per row opens its commands.
Read-only status. Commands ask first and are written to the log at the bottom. No network listening, no hidden commands.

Build (scratch folder, never the share):  powershell -File ops\health\csharp\build.ps1     -> %TEMP%\FpHealth\FpHealth.exe
Text check without a window:  FpHealth.exe --dump        Screenshot test:  FpHealth.exe --shot out.png --size 1366x768

STATUS 7 Dec 2026
Built and tested in scratch only: row values checked against the live share (read-only); window fits 1366x768 and 1920x1080 without scrolling.
NOT tested: clicking the command buttons (start/stop/restart/run now); this needs the owner at the keyboard.
NOT deployed: the exe is not on the share. Waiting for IT's answer on compiled C# (see memory note on C# approval). Plan: copy to host\health, check it still exists a few minutes later, run once with the owner watching. If blocked: PowerShell fallback (not written yet; the checks in FpHealth.cs are plain file/task/process reads and map one to one).
Deployed already (host\): backup\backup-fp.ps1 (task FormPlatformBackup runs it), backup\backup-settings.json, tools\drift-check.ps1, retired\.

Files: INVENTORY.md (what is tracked), HOST-AUDIT-PROPOSAL.md (what moved), Apply-Batch[A-D].ps1 (the owner ran A-C; D prepared), ../tools/Sync-Host.ps1 (batch E).
