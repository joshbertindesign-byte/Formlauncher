@echo off
rem Starts Scan Watch: the small scan helper (minimised; leave it open) when scanning is set up on this PC, then the Scan Watch window.
rem On a PC without scanning set up, only the "Drift and history" tab works. Nothing is installed by this file.
set "P="
if exist "%~dp0multiscan.ini" (
  set "P=8791"
  for /f "tokens=1,* delims==" %%A in ('findstr /i /b "port=" "%~dp0multiscan.ini"') do set "P=%%B"
  start "Scan Watch helper" /min powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Multiscan-Server.ps1" -NoBrowser
)
for %%I in ("%~dp0..") do set "R=%%~fI"
set "U=file:///%R:\=/%/pages/scanwatch.html"
if defined P set "U=%U%?port=%P%"
start "" msedge --app="%U%"
