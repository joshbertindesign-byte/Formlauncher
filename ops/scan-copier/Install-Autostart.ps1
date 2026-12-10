# Install the scan copier's restart / power-cut guard on THIS PC, for the Windows user running this script (run it once,
# on the scan PC, from the LOCAL folder that holds fp-scan-copy.exe, as the same Windows user that runs the copier).
#   .\Install-Autostart.ps1            install (or re-install) the two scheduled tasks
#   .\Install-Autostart.ps1 -Status    show the tasks and the last guard log lines (read-only)
#   .\Install-Autostart.ps1 -Remove    remove the two tasks (the copier itself is not touched)
# It creates two tasks for this user only (no administrator rights, no new account, no password):
#   "FP Scan Copier - at sign-in"  : 45 seconds after this user signs in: start the copier if it is not running, open the status window.
#   "FP Scan Copier - watchdog"    : every 5 minutes: start the copier if it is not running (covers a crash or someone ending it).
# The tasks run only while this user is signed in. After a power cut the PC must sign this user in again (automatic sign-in
# is a Windows / IT setting, not set up by this script).
param([switch]$Status, [switch]$Remove)

Set-StrictMode -Off
$ErrorActionPreference = 'Stop'
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Guard = Join-Path $Here 'FP-Scan-Copier-Guard.ps1'
$T1 = 'FP Scan Copier - at sign-in'
$T2 = 'FP Scan Copier - watchdog'
$State = Join-Path $env:LOCALAPPDATA 'FpScanCopy'; $iniF = Join-Path $Here 'fp-scan-copy.ini'; if (Test-Path -LiteralPath $iniF) { foreach ($ln in Get-Content -LiteralPath $iniF) { if ($ln -match '^\s*state\s*=\s*(.+?)\s*$') { $State = $Matches[1].Trim('"') } } }   # the notes folder named in the settings file, else the per-user default

function Show-Status {
  foreach ($n in $T1, $T2) {
    $t = Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue
    if (-not $t) { Write-Output "$n : NOT installed"; continue }
    $i = Get-ScheduledTaskInfo -TaskName $n
    Write-Output ("{0} : {1}; last run {2}; last result {3}; next run {4}" -f $n, $t.State, $i.LastRunTime, $i.LastTaskResult, $i.NextRunTime)
  }
  $log = Join-Path $State 'guard-log.txt'
  if (Test-Path -LiteralPath $log) { Write-Output '--- last guard log lines ---'; Get-Content -LiteralPath $log -Tail 12 } else { Write-Output '(no guard log yet: the guard has not had to start the copier)' }
  Write-Output ('Copier running now: ' + [bool](Get-Process -Name 'fp-scan-copy', 'fp-scan-copy-BACKGROUND-TEST' -ErrorAction SilentlyContinue))
}

if ($Status) { Show-Status; exit 0 }
if ($Remove) {
  foreach ($n in $T1, $T2) { if (Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $n -Confirm:$false; Write-Output "Removed: $n" } }
  exit 0
}

if (-not (Test-Path -LiteralPath $Guard)) { throw "FP-Scan-Copier-Guard.ps1 is not beside this script ($Here)." }
if (-not (Test-Path -LiteralPath (Join-Path $Here 'fp-scan-copy.exe'))) { throw "fp-scan-copy.exe is not in $Here. Run this from the folder that holds the copier." }
if ($Here.StartsWith('\\')) { throw "This folder is on the network ($Here). Copy the FpScanCopy folder to this PC first and run the installer from there: a task that starts from the share would not run when the share is down." }

$user = "$($env:USERDOMAIN)\$($env:USERNAME)"
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
$argBase = "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$Guard`""   # conhost --headless: no window at all, not even a flash every 5 minutes

function Register-Mine($name, $trigger, $action) {
  try { Register-ScheduledTask -TaskName $name -Trigger $trigger -Action $action -Principal $principal -Settings $settings -Force -ErrorAction Stop | Out-Null }
  catch { if ($_.Exception.Message -match 'denied|is not valid') { throw "The scheduled task '$name' was made earlier with higher rights (by an older install run as administrator), so this window cannot replace it. Delete that task once in Task Scheduler (or in an administrator PowerShell: Unregister-ScheduledTask -TaskName '$name' -Confirm:`$false), then run this step again." }; throw }
}

# 1. At sign-in
$logon = New-ScheduledTaskTrigger -AtLogOn -User $user
$logon.Delay = 'PT45S'
$a1 = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument ($argBase + ' -AtLogon')
Register-Mine $T1 $logon $a1

# 2. Watchdog: at sign-in too, then every 5 minutes for as long as the user stays signed in
$wd = New-ScheduledTaskTrigger -AtLogOn -User $user
$rep = (New-ScheduledTaskTrigger -Once -At '00:00' -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration (New-TimeSpan -Days 3650)).Repetition
$wd.Repetition = $rep
$wd.Delay = 'PT2M'
$a2 = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument $argBase
Register-Mine $T2 $wd $a2

Write-Output "Installed for $user, using $Guard."
Show-Status
