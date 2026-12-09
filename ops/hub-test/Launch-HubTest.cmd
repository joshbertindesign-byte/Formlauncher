@echo off
rem Launch-HubTest.cmd - starts the test hub from the folder this file is in (copy the whole HubTest folder to a LOCAL disk first).
rem The PowerShell window stays open if something goes wrong, and everything it prints is saved in run-transcript.txt.
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -NoExit -Command "Get-ChildItem -LiteralPath '%~dp0' -Recurse -File | Unblock-File; Start-Transcript -LiteralPath '%~dp0run-transcript.txt' -Force | Out-Null; & '%~dp0Hub-Test.ps1'; Stop-Transcript | Out-Null"