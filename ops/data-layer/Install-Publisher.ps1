# Install-Publisher.ps1 - run ONCE on the host. Puts the publisher on this PC's local disk and makes it run quietly in the background:
# starts at sign-in, restarts itself within 5 minutes if it stops, shows no window (conhost --headless).
#   powershell -ExecutionPolicy Bypass -File Install-Publisher.ps1 -From <GoalTracker folder>
# Uses this PC's device sign-in (config\device-config.js from Set-DeviceConfig.ps1; the account must have the host role).
param([Parameter(Mandatory)][string]$From, [string]$To = 'C:\FpHost', [string]$ConfigFrom = '', [string]$TaskName = 'FP Publisher')
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$tools = Join-Path $To 'tools'; $cfgDir = Join-Path $To 'config'; New-Item -ItemType Directory -Force $tools, $cfgDir | Out-Null
Copy-Item (Join-Path $here 'Publish-Docs.ps1') $tools -Force
$cfg = Join-Path $cfgDir 'device-config.js'
if (-not (Test-Path $cfg)) {
  $src = if ($ConfigFrom) { $ConfigFrom } else { Join-Path (Split-Path -Parent (Split-Path -Parent $here)) 'config\device-config.js' }
  if (-not (Test-Path $src)) { throw "No sign-in file found. Run Set-DeviceConfig.ps1 first, or pass -ConfigFrom <path to device-config.js>." }
  Copy-Item $src $cfg -Force
  foreach ($n in 'publish-state.json', 'publish-racks.json') { $s2 = Join-Path (Split-Path -Parent $src) $n; if (Test-Path $s2) { Copy-Item $s2 $cfgDir -Force } }   # keep what was already published, so nothing is re-sent
}
& icacls $cfg /inheritance:r /grant:r "$($env:USERDOMAIN)\$($env:USERNAME):(F)" 'SYSTEM:(F)' | Out-Null
$arg = '--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $tools 'Publish-Docs.ps1') + '" -From "' + $From + '" -Loop -Seconds 30'
$action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument $arg
$t1 = New-ScheduledTaskTrigger -AtLogOn -User "$($env:USERDOMAIN)\$($env:USERNAME)"
$t2 = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration (New-TimeSpan -Days 3650)
$set = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
$prin = New-ScheduledTaskPrincipal -UserId "$($env:USERDOMAIN)\$($env:USERNAME)" -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger @($t1, $t2) -Settings $set -Principal $prin -Force | Out-Null
Start-ScheduledTask -TaskName $TaskName
Write-Host "Installed '$TaskName'. Files are in $To (log: $cfgDir\publish-log.txt). To stop it: Stop-ScheduledTask / Unregister-ScheduledTask -TaskName '$TaskName'." -ForegroundColor Green
