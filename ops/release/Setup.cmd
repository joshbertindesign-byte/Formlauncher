@echo off
rem Double-click to set up this PC. Starts Setup.ps1 for this one run only (no system setting is changed).
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Setup.ps1"
if errorlevel 1 pause
