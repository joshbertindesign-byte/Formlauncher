@echo off
rem Part A only. Changes nothing except a small test folder in %LOCALAPPDATA%\FormPlatformCheck
rem The whole output (and any error) is also saved to check-output.txt in this folder AND on the Desktop.
set OUT=%~dp0check-output.txt
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Check-WebView2.ps1" > "%OUT%" 2>&1
type "%OUT%"
copy /y "%OUT%" "%USERPROFILE%\Desktop\WebView2-check-output.txt" >nul 2>&1
echo.
echo Saved: %OUT%
echo Also on the Desktop as WebView2-check-output.txt
pause
