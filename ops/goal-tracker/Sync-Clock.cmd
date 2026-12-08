@echo off
rem Sync this terminal's clock with the host PC's clock (8 Dec 2026).
rem Double-click it as the normal signed-in user (NOT "run as administrator").
rem Step 1 (normal window): reads the host's clock with the signed-in user's own access.
rem Step 2: Windows asks for an administrator; that window only sets this PC's clock to the time read in step 1.
rem Why two steps: an administrator window uses a different account that the host does not know (system error 5).
rem Usage:  Sync-Clock.cmd            uses the host name below
rem         Sync-Clock.cmd OTHERPC    uses another PC as the time source
rem Nothing stays running. Accuracy is about the time it takes to answer the administrator prompt (seconds).

set HOST=BP-QC-TX
if not "%1"=="" if /i not "%1"=="set" set HOST=%1

if /i "%1"=="set" goto setclock

net session >nul 2>&1
if not errorlevel 1 (
  echo This window is already an administrator window. Close it and just double-click the file.
  pause
  exit /b 1
)

echo Host: %HOST%
set HD=
for /f "tokens=6,7,8" %%a in ('net time \\%HOST% ^| find /i "Current time"') do (set HD=%%a& set HT=%%b& set AP=%%c)
if not defined HD (
  echo.
  echo Could not read the clock of %HOST%. Check the terminal is on the network, the host name is right,
  echo and that this signed-in user can open the host's shared folder.
  net time \\%HOST%
  pause
  exit /b 1
)
echo Host clock:      %HD% %HT% %AP%
echo This PC now:     %DATE% %TIME%
echo.
echo Windows will now ask for an administrator to set the clock. Answer the prompt.
if defined DRYRUN (echo DRYRUN: would elevate with:  set %HD% %HT% %AP% & exit /b 0)
powershell -NoProfile -Command "Start-Process cmd -Verb RunAs -ArgumentList '/c \"\"%~f0\" set %HD% %HT% %AP%\"'"
if errorlevel 1 (
  echo.
  echo Could not start the administrator step. Open a Command Prompt as administrator and type these two lines instead:
  echo   date %HD%
  echo   time %HT% %AP%
  pause
)
exit /b 0

:setclock
echo Setting this PC's clock to the host's: %2 %3 %4
echo Before: %DATE% %TIME%
date %2
time %3 %4
echo After:  %DATE% %TIME%
echo.
echo If the hour is wrong but the minutes match, the time zone differs: set this PC's time zone to the same one as the host.
pause
exit /b 0
