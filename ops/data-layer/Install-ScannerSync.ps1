# Install-ScannerSync.ps1 - run ONCE on the HUB PC. Keeps a local copy of the scanner pictures and CSVs for ScanQC, in the background with no window.
#   powershell -ExecutionPolicy Bypass -File Install-ScannerSync.ps1                  (copy goes to C:\FpHub\Scanner; open that folder in ScanQC)
# Needs this PC's sign-in file (config\device-config.js made by Set-DeviceConfig.ps1) with the hub (admin) or host role.
param([string]$To = 'C:\FpHub', [string]$Dest = '', [string]$TaskName = 'FP Scanner Sync')
$ErrorActionPreference = 'Stop'
if (-not $Dest) { $Dest = Join-Path $To 'Scanner' }
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$tools = Join-Path $To 'tools'; $cfgDir = Join-Path $To 'config'; New-Item -ItemType Directory -Force $tools, $cfgDir | Out-Null
function Copy-Here($name) { $s = Join-Path $here $name; $d = Join-Path $tools $name; if ((Test-Path -LiteralPath $d) -and ((Resolve-Path -LiteralPath $s).Path -eq (Resolve-Path -LiteralPath $d).Path)) { return }; Copy-Item $s $tools -Force }   # running from the install folder already: nothing to copy
Copy-Here 'Sync-Scanner.ps1'
$cfg = Join-Path $cfgDir 'device-config.js'
if (-not (Test-Path $cfg)) {
  Copy-Here 'Set-DeviceConfig.ps1'
  Write-Host 'Enter the HUB account (hub-1@...) when asked, and answer hub for what this PC runs.' -ForegroundColor Yellow
  & (Join-Path $tools 'Set-DeviceConfig.ps1')
  if (-not (Test-Path $cfg)) { throw 'No sign-in file was saved, so the sync was not installed.' }
}
& icacls $cfg /inheritance:r /grant:r "$($env:USERDOMAIN)\$($env:USERNAME):(F)" 'SYSTEM:(F)' | Out-Null
$arg = '--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $tools 'Sync-Scanner.ps1') + '" -Dest "' + $Dest + '" -Loop -Seconds 60'
$action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument $arg
$t1 = New-ScheduledTaskTrigger -AtLogOn -User "$($env:USERDOMAIN)\$($env:USERNAME)"
$t2 = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration (New-TimeSpan -Days 3650)
$set = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
$prin = New-ScheduledTaskPrincipal -UserId "$($env:USERDOMAIN)\$($env:USERNAME)" -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger @($t1, $t2) -Settings $set -Principal $prin -Force | Out-Null
Start-ScheduledTask -TaskName $TaskName
Write-Host "Installed '$TaskName'. Scanner files are copied to $Dest (log: $cfgDir\sync-scanner-log.txt). Open that folder in ScanQC." -ForegroundColor Green