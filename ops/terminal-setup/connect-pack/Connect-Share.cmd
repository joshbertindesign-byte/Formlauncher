@echo off
rem Double-click this. It connects this PC to the shared folder (see READ-ME-FIRST.txt).
rem Do not "Run as administrator".
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Connect-Share.ps1"
echo.
pause
