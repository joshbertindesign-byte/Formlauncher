# Install-Publisher.ps1 - run ONCE on the host. Puts the publisher on this PC's local disk and makes it run quietly in the background:
# starts at sign-in, restarts itself within 5 minutes if it stops, shows no window (conhost --headless).
#   powershell -ExecutionPolicy Bypass -File Install-Publisher.ps1 -From <GoalTracker folder>
# Uses its own sign-in file in <To>\config (asks for the account the first time: host role, or admin when this PC is host and hub).
param([Parameter(Mandatory)][string]$From, [string]$To = 'C:\FpHost', [string]$TaskName = 'FP Publisher', [string]$Scanner = '')
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$tools = Join-Path $To 'tools'; $cfgDir = Join-Path $To 'config'; New-Item -ItemType Directory -Force $tools, $cfgDir | Out-Null
function Copy-Here($name) { $s = Join-Path $here $name; $d = Join-Path $tools $name; if ((Test-Path -LiteralPath $d) -and ((Resolve-Path -LiteralPath $s).Path -eq (Resolve-Path -LiteralPath $d).Path)) { return }; Copy-Item $s $tools -Force }   # running from the install folder already: nothing to copy
Copy-Here 'Publish-Docs.ps1'
$cfg = Join-Path $cfgDir 'device-config.js'
if (-not (Test-Path $cfg)) {   # this PC's sign-in for the HOST account: ask for it here (never copied from another account's file)
  Copy-Here 'Set-DeviceConfig.ps1'
  Write-Host 'Enter the HOST account (host-1@...) when asked. If this PC is also the hub, use the HUB account (hub-1@...) and answer host,hub for what it runs.' -ForegroundColor Yellow
  & (Join-Path $tools 'Set-DeviceConfig.ps1')
  if (-not (Test-Path $cfg)) { throw 'No sign-in file was saved, so the publisher was not installed.' }
}
& icacls $cfg /inheritance:r /grant:r "$($env:USERDOMAIN)\$($env:USERNAME):(F)" 'SYSTEM:(F)' | Out-Null
# the scanner PC sends its own files to the cloud now (Upload-Scanner.ps1); pass -Scanner only if this host should still upload a scanner folder
$plantFile = Join-Path $To 'feed\plant.json'
$arg = '--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' + (Join-Path $tools 'Publish-Docs.ps1') + '" -From "' + $From + '" -Loop -Seconds 10' + $(if (Test-Path $plantFile) { ' -Plant "' + $plantFile + '"' } else { '' }) + $(if ($Scanner) { ' -Scanner "' + $Scanner + '"' } else { '' })
$action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument $arg
$t1 = New-ScheduledTaskTrigger -AtLogOn -User "$($env:USERDOMAIN)\$($env:USERNAME)"
$t2 = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration (New-TimeSpan -Days 3650)
$set = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
$prin = New-ScheduledTaskPrincipal -UserId "$($env:USERDOMAIN)\$($env:USERNAME)" -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger @($t1, $t2) -Settings $set -Principal $prin -Force | Out-Null
Start-ScheduledTask -TaskName $TaskName
Write-Host "Installed '$TaskName'. Files are in $To (log: $cfgDir\publish-log.txt). To stop it: Stop-ScheduledTask / Unregister-ScheduledTask -TaskName '$TaskName'." -ForegroundColor Green
