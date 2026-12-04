@echo off
rem TEST: keeps copying with NO window. Close the old "4-Keep-Copying" window first: only one copy may run.
cd /d "%~dp0"
if not exist fp-scan-copy-BACKGROUND-TEST.exe (
  echo fp-scan-copy-BACKGROUND-TEST.exe is not in this folder.
  pause
  exit /b 1
)
tasklist /fi "imagename eq fp-scan-copy-BACKGROUND-TEST.exe" | find /i "fp-scan-copy-BACKGROUND-TEST.exe" >nul
if not errorlevel 1 (
  echo It is already running (invisibly).
  pause
  exit /b 0
)
start "" "%~dp0fp-scan-copy-BACKGROUND-TEST.exe"
echo Started. There is no window. To check it, run 8-Status.bat. To stop it, run 9b-TEST-Stop-Invisible.bat.
timeout /t 8 >nul