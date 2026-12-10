@echo off
rem Double-click to open Form Platform Config. Opens the window with no console window behind it. No system setting is changed.
rem If the window cannot start, the reason is shown here.
set "FP_DIR=%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$f = Join-Path $env:FP_DIR 'Setup.ps1'; $e = Join-Path $env:TEMP 'fp-setup-error.txt'; Remove-Item $e -ErrorAction SilentlyContinue; $p = Start-Process powershell.exe -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File',('\"' + $f + '\"')) -PassThru -RedirectStandardError $e; $up = $false; for ($i = 0; $i -lt 90; $i++) { Start-Sleep -Seconds 1; if (Get-Process powershell -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -like 'Form Platform Config*' }) { $up = $true; break }; $p.Refresh(); if ($p.HasExited -and $i -ge 3 -and -not (Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'powershell.exe' -and $_.ProcessId -ne $PID -and $_.CommandLine -match 'Setup\.ps1' })) { break } }; if (-not $up) { Write-Host 'Form Platform Config did not open.'; if (Test-Path $e) { Get-Content $e }; exit 1 }"
if errorlevel 1 pause
