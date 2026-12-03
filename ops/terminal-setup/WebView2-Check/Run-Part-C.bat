@echo off
rem Part C: opens a small WebView2 window for a few seconds using the runtime already on this PC.
rem Needs the three Microsoft files in the "files" folder next to this file (the zip you were sent includes them).
rem Changes nothing except a small test folder in %LOCALAPPDATA%\FormPlatformCheck. Output is saved to check-output-C.txt here and on the Desktop.
set OUT=%~dp0check-output-C.txt
powershell -NoProfile -ExecutionPolicy Bypass -Command "Get-ChildItem -LiteralPath '%~dp0files' | Unblock-File" > "%OUT%" 2>&1
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Check-WebView2.ps1" -WebView2DllFolder "%~dp0files" >> "%OUT%" 2>&1
type "%OUT%"
copy /y "%OUT%" "%USERPROFILE%\Desktop\WebView2-check-output-C.txt" >nul 2>&1
echo.
echo Saved: %OUT%
echo Also on the Desktop as WebView2-check-output-C.txt
pause
