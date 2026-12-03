@echo off
rem Part A only: changes nothing except a small test folder in %LOCALAPPDATA%\FormPlatformCheck
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Check-WebView2.ps1"
echo.
pause
