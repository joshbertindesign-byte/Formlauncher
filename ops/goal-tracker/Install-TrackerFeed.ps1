# Keeps the tracker feed (Update-Trackers.ps1 -Watch) running on THIS PC (the host), for the Windows user running this script.
#   .\Install-TrackerFeed.ps1            install (or re-install) the two scheduled tasks
#   .\Install-TrackerFeed.ps1 -Status    show the tasks, the feed status and the last log lines (read-only)
#   .\Install-TrackerFeed.ps1 -Remove    remove the tasks (the feed script itself is not touched)
# Tasks for this user only (no administrator rights, no new account, no password):
#   "FP Tracker Feed - at sign-in" : 30 seconds after this user signs in, start the feed hidden.
#   "FP Tracker Feed - watchdog"   : every 5 minutes (Check-TrackerFeed.ps1): start the feed if it is not running, and restart it if it is running but has not written for 3 minutes (hung).
# Like the scan copier guard, it runs only while this user is signed in: after a power cut the PC must sign this user in again.
# Run it from the folder that holds Update-Trackers.ps1 on THIS PC's own disk (not a network path).
param([switch]$Status, [switch]$Remove, [switch]$UseExe, [string]$DataDir = '')
Set-StrictMode -Off
$ErrorActionPreference = 'Stop'
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
# Plant settings (folders, warehouse names) come from plant.json next to this script on the host: never from the code, never in the public release.
$plant = $null; $pf = Join-Path $Here 'plant.json'; if (Test-Path -LiteralPath $pf) { $plant = Get-Content -LiteralPath $pf -Raw | ConvertFrom-Json }
function Plant($name, $given) { if ($given) { return $given }; if ($plant -and $plant.$name) { return [string]$plant.$name }; throw "Setting '$name' is missing: pass it as an option or put it in plant.json next to this script (see plant.example.json)." }
$DataDir = Plant 'dataDir' $DataDir
$Feed = Join-Path $Here 'Update-Trackers.ps1'
$T1 = 'FP Tracker Feed - at sign-in'; $T2 = 'FP Tracker Feed - watchdog'

function Show-Status {
  foreach ($n in $T1, $T2) {
    $t = Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue
    if (-not $t) { Write-Output "$n : NOT installed"; continue }
    $i = Get-ScheduledTaskInfo -TaskName $n
    Write-Output ("{0} : {1}; last run {2}; last result {3}; next run {4}" -f $n, $t.State, $i.LastRunTime, $i.LastTaskResult, $i.NextRunTime)
  }
  $st = Join-Path $DataDir 'feed-status.json'
  if (Test-Path -LiteralPath $st) { Write-Output '--- feed-status.json ---'; Get-Content -LiteralPath $st -Raw } else { Write-Output '(no feed-status.json yet)' }
  $log = Join-Path $DataDir 'feed-log.txt'
  if (Test-Path -LiteralPath $log) { Write-Output '--- last log lines ---'; Get-Content -LiteralPath $log -Tail 8 }
}
if ($Status) { Show-Status; exit 0 }
if ($Remove) { foreach ($n in $T1, $T2) { if (Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $n -Confirm:$false; Write-Output "Removed: $n" } }; exit 0 }

if (-not (Test-Path -LiteralPath $Feed)) { throw "Update-Trackers.ps1 is not beside this script ($Here)." }
if ($Here.StartsWith('\\')) { throw "This folder is a network path ($Here). Copy the folder to this PC's own disk and run the installer from there." }
$user = "$($env:USERDOMAIN)\$($env:USERNAME)"
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -Priority 4 -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Days 3650)
$arg = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$Feed`" -Watch -Open None -DataDir `"$DataDir`""
$exe = Join-Path $Here 'FpTrackerFeed.exe'
if ($UseExe) {
  if (-not (Test-Path -LiteralPath $exe)) { throw "FpTrackerFeed.exe is not beside this script (build it with csharp\build.ps1)." }
  $a = New-ScheduledTaskAction -Execute $exe -Argument "--data-dir `"$DataDir`""
} else { $a = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $arg }

# a task made earlier with higher rights (an older install run as administrator) cannot be replaced by a normal session: say so plainly
function Register-Mine($name, $trigger, $action) {
  try { Register-ScheduledTask -TaskName $name -Trigger $trigger -Action $action -Principal $principal -Settings $settings -Force -ErrorAction Stop | Out-Null }
  catch {
    if ($_.Exception.Message -match 'denied|is not valid') { throw "The scheduled task '$name' was made earlier with higher rights (by an older install run as administrator), so this window cannot replace it. Delete that task once in Task Scheduler (or in an administrator PowerShell: Unregister-ScheduledTask -TaskName '$name' -Confirm:`$false), then run this step again." }
    throw
  }
}
$logon = New-ScheduledTaskTrigger -AtLogOn -User $user; $logon.Delay = 'PT30S'
Register-Mine $T1 $logon $a

# the watchdog needs a trigger that starts NOW: a logon trigger with repetition only starts repeating after the next logon, so it never ran
$wd = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration (New-TimeSpan -Days 3650)
$wdLogon = New-ScheduledTaskTrigger -AtLogOn -User $user; $wdLogon.Delay = 'PT2M'
$check = Join-Path $Here 'Check-TrackerFeed.ps1'
# conhost --headless starts PowerShell with no window at all; "-WindowStyle Hidden" alone still flashes a console every 5 minutes
$a2 = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$check`" -DataDir `"$DataDir`""
Register-Mine $T2 @($wd, $wdLogon) $a2

Write-Output "Installed for $user, using $Feed."
Show-Status
