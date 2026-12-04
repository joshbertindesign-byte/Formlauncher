@echo off
rem TEST: stops the invisible copier. Safe at any time: it only copies, and starts again from where it left off.
taskkill /im fp-scan-copy-BACKGROUND-TEST.exe
echo.
pause