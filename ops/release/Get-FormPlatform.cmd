@echo off
rem Form Platform starter. ONE file: double-click it on a new PC. It downloads the current release, checks it, puts the programs
rem in C:\FormPlatform (or the folder you give it:  Get-FormPlatform.cmd D:\Somewhere), and opens the setup window. Run it again any time to bring
rem this PC's programs up to date (your sign-in, settings and data are never touched). No administrator rights needed.
set "FP_SELF=%~f0"
set "FP_ROOT=%~1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$s = [IO.File]::ReadAllText($env:FP_SELF); $i = $s.LastIndexOf('#PS-' + 'START'); & ([scriptblock]::Create($s.Substring($i)))"
if errorlevel 1 pause
exit /b
#PS-START
$ErrorActionPreference = 'Stop'
$Rel = 'https://github.com/joshbertindesign-byte/Formlauncher-release/raw/main'
$Root = $(if ($env:FP_ROOT) { $env:FP_ROOT.Trim('"').TrimEnd('\') } else { 'C:\FormPlatform' })
try {
  if ($Root -match '^\\\\') { throw 'That is a network folder. Use a folder on this PC''s own disk, for example C:\FormPlatform.' }
  Write-Host ''
  Write-Host 'Form Platform: getting the latest programs...'
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $txt = (Invoke-WebRequest -Uri ($Rel + '/LATEST.txt') -UseBasicParsing -TimeoutSec 30).Content; if ($txt -is [byte[]]) { $txt = [Text.Encoding]::UTF8.GetString($txt) }
  $ver = [regex]::Match($txt, 'version\s+(\d+\.\d+\.\d+)').Groups[1].Value
  $sha = [regex]::Match($txt, 'sha256\s+([0-9a-fA-F]{64})').Groups[1].Value
  if (-not $ver -or -not $sha) { throw 'The download site did not say which version is current. Try again in a few minutes.' }
  Write-Host ('  current version: ' + $ver)
  $tmp = Join-Path $env:TEMP ('FormPlatform-' + $ver)
  if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
  New-Item -ItemType Directory -Force $tmp | Out-Null
  $zip = Join-Path $tmp 'release.zip'
  Write-Host '  downloading...'
  Invoke-WebRequest -Uri ($Rel + '/FormlauncherApps-' + $ver + '.zip') -OutFile $zip -UseBasicParsing -TimeoutSec 300
  Write-Host '  checking the download...'
  if ((Get-FileHash $zip -Algorithm SHA256).Hash.ToLower() -ne $sha.ToLower()) { throw 'The download did not match its checksum, so it was not used. Try again; if it keeps failing, tell whoever manages this.' }
  $apps = Join-Path $tmp 'apps'
  Expand-Archive -LiteralPath $zip -DestinationPath $apps -Force
  New-Item -ItemType Directory -Force $Root | Out-Null
  Write-Host ('  putting the programs in ' + $Root + ' ...')
  $st = @{ n = 0; busy = @() }
  function Copy-Tree($from, $to, $label) {   # walks the folders one level at a time: no text arithmetic on paths (a short 8.3 TEMP path once put the files in the wrong folder)
    New-Item -ItemType Directory -Force $to | Out-Null
    foreach ($i in Get-ChildItem -LiteralPath $from -Force) {
      $name = $label + $i.Name; $dest = Join-Path $to $i.Name
      if ($i.PSIsContainer) { Copy-Tree $i.FullName $dest ($name + '\') } else { try { Copy-Item -LiteralPath $i.FullName -Destination $dest -Force; $st.n++ } catch { $st.busy += $name } }
    }
  }
  Copy-Tree $apps $Root ''
  $busy = @($st.busy); $n = $st.n
  try { Set-Content -LiteralPath (Join-Path $env:TEMP 'fp-starter-log.txt') -Value @(('time ' + (Get-Date -Format s)), ('version ' + $ver), ('root ' + $Root), ('temp ' + $env:TEMP), ('unpacked ' + $apps), ('files ' + $n), ('in use ' + ($busy -join ', '))) -Encoding ASCII } catch { }
  if (-not (Test-Path -LiteralPath (Join-Path $Root 'Setup.ps1'))) { throw ('The programs were copied, but Setup.ps1 is not in ' + $Root + '. Details: ' + (Join-Path $env:TEMP 'fp-starter-log.txt')) }
  if ($busy -contains 'Setup.ps1') { throw 'Setup.ps1 is in use. Close the setup window and run this again.' }
  Write-Host ('  done: ' + $n + ' files')
  if ($busy.Count) { Write-Host ('  note: ' + $busy.Count + ' file(s) are in use right now and were left as they were (' + ($busy -join ', ') + '). Run this again after stopping that program, or let the setup window restart it.') }
  Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
  Write-Host '  opening Form Platform Config (a few seconds)...'
  $err = Join-Path $env:TEMP 'fp-setup-error.txt'; Remove-Item $err -ErrorAction SilentlyContinue
  $p = Start-Process powershell.exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + (Join-Path $Root 'Setup.ps1') + '"'), '-Root', ('"' + $Root + '"'), '-NoUpdate') -PassThru -RedirectStandardError $err
  $up = $false; for ($i = 0; $i -lt 90; $i++) { Start-Sleep -Seconds 1; if (Get-Process powershell -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowTitle -like 'Form Platform Config*' }) { $up = $true; break }; $p.Refresh(); if ($p.HasExited -and $i -ge 3 -and -not (Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'powershell.exe' -and $_.ProcessId -ne $PID -and $_.CommandLine -match 'Setup\.ps1' })) { break } }
  if (-not $up) { $m = ''; if (Test-Path $err) { $m = (Get-Content $err -Raw) }; throw ('Form Platform Config did not open. ' + $m) }
  exit 0
} catch {
  Write-Host ''
  Write-Host ('Could not finish: ' + $_.Exception.Message) -ForegroundColor Red
  exit 1
}
