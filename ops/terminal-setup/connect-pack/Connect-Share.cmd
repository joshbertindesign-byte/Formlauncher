@echo off
rem Double-click this. It connects this PC to the shared folder (see READ-ME-FIRST.txt).
rem Do not "Run as administrator".
rem pushd lets this run straight from the shared folder (cmd can't start in a network path otherwise)
pushd "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Connect-Share.ps1"
popd
echo.
pause
