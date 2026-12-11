@echo off
rem Always-on mode for a terminal (8 Dec 2026).
rem Double-click or run from any folder. No admin, no install, nothing stays running.
rem Result: the screen stays on and the PC stays awake until nobody has touched it for 150 minutes (2.5 hours); then it sleeps.
rem Plugged in and on battery are both set. Screen saver and hibernate are turned off. Sign-in after waking is left as it is.
rem Setup runs it as  Set-AlwaysOn.cmd set nopause  or  Set-AlwaysOn.cmd undo nopause  (no waiting for a key).
rem  Set-AlwaysOn.cmd server nopause  is for PCs that must never sleep (host, backup host, hub, scanner PC): standby is set to NEVER, the screen still turns off after 150 minutes.
rem To undo: run  Set-AlwaysOn.cmd undo  (puts back Windows defaults: screen off 10 min, sleep 30 min plugged in / 15 min on battery).

set MIN=150
if /i "%1"=="undo" goto undo
if /i "%1"=="server" goto server

echo Setting always-on mode: screen and PC stay on until %MIN% minutes without use.
powercfg /change monitor-timeout-ac %MIN%
powercfg /change monitor-timeout-dc %MIN%
powercfg /change standby-timeout-ac %MIN%
powercfg /change standby-timeout-dc %MIN%
powercfg /change hibernate-timeout-ac 0
powercfg /change hibernate-timeout-dc 0
reg add "HKCU\Control Panel\Desktop" /v ScreenSaveActive /t REG_SZ /d 0 /f >nul
goto show

:server
echo Setting never-sleep mode: this PC must keep running; the screen may turn off after %MIN% minutes.
powercfg /change monitor-timeout-ac %MIN%
powercfg /change monitor-timeout-dc %MIN%
powercfg /change standby-timeout-ac 0
powercfg /change standby-timeout-dc 0
powercfg /change hibernate-timeout-ac 0
powercfg /change hibernate-timeout-dc 0
reg add "HKCU\Control Panel\Desktop" /v ScreenSaveActive /t REG_SZ /d 0 /f >nul
goto show

:undo
echo Putting back the Windows defaults.
powercfg /change monitor-timeout-ac 10
powercfg /change monitor-timeout-dc 5
powercfg /change standby-timeout-ac 30
powercfg /change standby-timeout-dc 15
reg add "HKCU\Control Panel\Desktop" /v ScreenSaveActive /t REG_SZ /d 1 /f >nul

:show
echo.
echo Current power plan:
powercfg /getactivescheme
echo.
echo Screen-off and sleep settings now in force (hex seconds; 0x2328 = 9000 s = 150 min; 0x0 = never):
powercfg /q SCHEME_CURRENT SUB_VIDEO VIDEOIDLE | findstr /i "Current"
powercfg /q SCHEME_CURRENT SUB_SLEEP STANDBYIDLE | findstr /i "Current"
echo.
echo If a value does not match, a company policy is overriding it: tell the owner.
if /i not "%2"=="nopause" pause
