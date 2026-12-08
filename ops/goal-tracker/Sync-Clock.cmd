@echo off
rem Sync this terminal's clock with the host PC's clock (8 Dec 2026).
rem Copy to the terminal and right-click, Run as administrator (Windows only lets an administrator set the clock).
rem Usage:  Sync-Clock.cmd            uses the host name below
rem         Sync-Clock.cmd OTHERPC    uses another PC as the time source
rem Nothing stays running. It only reads the host's time and sets this PC to it.

set HOST=BP-QC-TX
if not "%1"=="" set HOST=%1

net session >nul 2>&1
if errorlevel 1 (
  echo This needs administrator rights to set the clock.
  echo Right-click this file and choose Run as administrator.
  echo If that is not allowed on this terminal, ask IT to allow it or to run it once.
  pause
  exit /b 1
)

echo Host: %HOST%
echo.
echo Host clock:
net time \\%HOST% >nul 2>&1
if not errorlevel 1 goto readok

rem An administrator window does not carry the sign-in used in a normal window (system error 5), so sign in to the host here.
echo The host refused the administrator window ^(system error 5^). Sign in to it for this one step.
set /p ACC=Account that opens the host's shared folder, as HOST\name or name: 
set TRIES=0
:again
set /a TRIES+=1
echo Type the password and press Enter. Nothing shows while you type: that is normal.
net use \\%HOST%\IPC$ /user:%ACC% *
if not errorlevel 1 goto signedin
echo.
echo That did not work ^(wrong account or password, or the host is not reachable^).
if %TRIES% GEQ 3 (
  echo Giving up after 3 tries.
  pause
  exit /b 1
)
echo Try again.
goto again
:signedin
set SIGNEDIN=1

:readok
net time \\%HOST%
if errorlevel 1 (
  echo.
  echo Could not read the clock of %HOST%. Check the terminal is on the network and the host name is right.
  if defined SIGNEDIN net use \\%HOST%\IPC$ /delete >nul 2>&1
  pause
  exit /b 1
)
echo This PC before: %DATE% %TIME%
net time \\%HOST% /set /y
echo This PC after:  %DATE% %TIME%
if defined SIGNEDIN net use \\%HOST%\IPC$ /delete >nul 2>&1
echo.
echo If the hour is wrong but the minutes match, the time zone differs: set this PC's time zone to the same one as the host.
pause
