@echo off
cd /d "%~dp0"
set /p OLD=Type or paste the folder that holds the OLD script CSV files, then press Enter: 
fp-scan-copy.exe --compare "%OLD%" "%LOCALAPPDATA%\FpScanCopy\export-test"
echo.
pause
