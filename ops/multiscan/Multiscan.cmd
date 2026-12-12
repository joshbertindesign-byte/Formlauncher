@echo off
rem Starts Multiscan: a small helper window (leave it open) and the page in your browser.
rem Same way of starting as the scan copier window. Nothing is installed.
start "Multiscan" /min powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Multiscan-Server.ps1"
