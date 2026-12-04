@echo off
rem Opens the scan copier window (no black console window). Closing the window does not stop the copier.
start "" /min powershell -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0FP-Scan-Copier-Window.ps1"
