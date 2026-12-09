# Watchdog for the tracker feed (run every 5 minutes by the "FP Tracker Feed - watchdog" task; see Install-TrackerFeed.ps1).
#   - no feed process      -> start the feed task
#   - feed process present but feed-status.json older than -StaleSeconds (hung, e.g. waiting on the ERP or starved of memory) -> stop it and start it again
# A feed process younger than -GraceMinutes is left alone: on a busy PC a fresh start can take several minutes before its first write.
param([string]$DataDir = '', [int]$StaleSeconds = 180, [int]$GraceMinutes = 8, [string]$Task = 'FP Tracker Feed - at sign-in')
$ErrorActionPreference = 'Stop'
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
# Plant settings (folders, warehouse names) come from plant.json next to this script on the host: never from the code, never in the public release.
$plant = $null; $pf = Join-Path $Here 'plant.json'; if (Test-Path -LiteralPath $pf) { $plant = Get-Content -LiteralPath $pf -Raw | ConvertFrom-Json }
function Plant($name, $given) { if ($given) { return $given }; if ($plant -and $plant.$name) { return [string]$plant.$name }; throw "Setting '$name' is missing: pass it as an option or put it in plant.json next to this script (see plant.example.json)." }
$DataDir = Plant 'dataDir' $DataDir
$log = Join-Path $DataDir 'feed-log.txt'
function Say($m) { Add-Content -LiteralPath $log -Value ('{0}  watchdog: {1}' -f (Get-Date).ToString('s'), $m) -Encoding UTF8 }
# the weekly report is written from here, on the host, whether or not the feed window is open (Write-WeekReport.ps1 sits beside this script)
$rep = Join-Path $PSScriptRoot 'Write-WeekReport.ps1'
if (Test-Path -LiteralPath $rep) { try { & $rep -DataDir $DataDir } catch { Say ('week report failed: ' + $_.Exception.Message) } }
# the W/S watcher (catalogues ERP parts whose name carries weatherstripping) runs here too, at most once an hour
$wsw = Join-Path $PSScriptRoot 'Watch-WsParts.ps1'
if (Test-Path -LiteralPath $wsw) { try { & $wsw -DataDir $DataDir | Out-Null } catch { Say ('W/S watcher failed: ' + $_.Exception.Message) } }
$me = "$($env:USERDOMAIN)\$($env:USERNAME)"
$procs = @(Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'FpTrackerFeed.exe' -or ($_.Name -eq 'powershell.exe' -and $_.CommandLine -match 'Update-Trackers\.ps1' -and $_.CommandLine -match '-Watch') })
$statusFile = Join-Path $DataDir 'feed-status.json'
$age = if (Test-Path -LiteralPath $statusFile) { ((Get-Date) - (Get-Item -LiteralPath $statusFile).LastWriteTime).TotalSeconds } else { [double]::MaxValue }
if (-not $procs.Count) { Say 'feed not running; starting it'; Start-ScheduledTask -TaskName $Task; exit 0 }
$youngest = ($procs | ForEach-Object { ((Get-Date) - $_.CreationDate).TotalMinutes } | Measure-Object -Minimum).Minimum
if ($age -gt $StaleSeconds -and $youngest -gt $GraceMinutes) {
  Say ('feed stale ({0:n0} s) and not starting up; restarting' -f $age)
  foreach ($p in $procs) { try { Stop-Process -Id $p.ProcessId -Force } catch { } }
  Start-Sleep 2; Start-ScheduledTask -TaskName $Task
}
