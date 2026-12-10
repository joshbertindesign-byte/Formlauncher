# Host-Lease.ps1 - runs quietly on a BACKUP host. It does nothing except ask the service, every 20 seconds, "may I do the host work?".
#   * While the main host is alive the answer is "waiting": this PC's ERP feed and publisher stay switched off.
#   * When the main host (or the backup that took over) has been silent for 5 minutes, the service hands the lease to the first backup that asks:
#     this PC switches its ERP feed and publisher on.
#   * The second the main host reports in again the lease goes back to it; the next question (within 20 seconds) says so and this PC switches them off again.
# All times are the service's clock. The service functions are in supabase-draft\0009_host_lease.sql (until that is run, this PC just waits).
#   powershell -File Host-Lease.ps1 -Root C:\FormPlatform            (started by the task "FP Host Lease")
param([string]$Root = 'C:\FormPlatform', [int]$Seconds = 20, [int]$Gap = 300, [switch]$Once, [string]$Holder = '', [string[]]$Tasks = @(), [switch]$NoKill)   # -Tasks / -NoKill / -Holder are for testing
$ErrorActionPreference = 'Stop'
$made = $false; $mutex = New-Object System.Threading.Mutex($true, 'Local\FormPlatformHostLease', [ref]$made); if (-not $made) { return }   # one watcher per Windows user
$cfgDir = Join-Path $Root 'config'; $cfgFile = Join-Path $cfgDir 'device-config.js'; $stateFile = Join-Path $cfgDir 'host-lease.json'; $logFile = Join-Path $cfgDir 'host-lease-log.txt'
if (-not $Holder) { $Holder = $env:COMPUTERNAME }
$Tasks = @($Tasks | ForEach-Object { $_ -split ',' } | Where-Object { $_ })   # a started program passes a list as one comma-separated text
$HostTasks = $(if ($Tasks.Count) { $Tasks } else { @('FP Tracker Feed - at sign-in', 'FP Tracker Feed - watchdog', 'FP Publisher') }); $StartTasks = $(if ($Tasks.Count) { $Tasks } else { @('FP Tracker Feed - at sign-in', 'FP Publisher') })
function Log($t) { $l = '{0}  {1}' -f (Get-Date -Format 's'), $t; Write-Host $l; try { if ((Test-Path $logFile) -and (Get-Item $logFile).Length -gt 512KB) { Move-Item $logFile ($logFile + '.old') -Force }; Add-Content -LiteralPath $logFile -Value $l } catch { } }
function ReadCfg { $t = [IO.File]::ReadAllText($cfgFile); $t = $t -replace '^\s*window\.FP_DEVICE\s*=\s*', '' -replace ';\s*$', ''; $t | ConvertFrom-Json }
$sess = @{ token = ''; exp = [DateTime]::MinValue }
function SignIn { $c = ReadCfg; $body = (@{ email = $c.email; password = $c.password } | ConvertTo-Json -Compress)
  $r = Invoke-RestMethod -Uri ($c.url + '/auth/v1/token?grant_type=password') -Method POST -Headers @{ apikey = $c.key } -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json' -TimeoutSec 30
  $sess.token = $r.access_token; $sess.exp = (Get-Date).AddSeconds($r.expires_in - 120) }
function Rpc($name, $bodyJson) {   # returns the answer object; throws with .Data['code'] set to the HTTP status when the service refuses
  $c = ReadCfg; if ($sess.exp -lt (Get-Date)) { SignIn }
  try { return Invoke-RestMethod -Uri ($c.url + '/rest/v1/rpc/' + $name) -Method POST -Headers @{ apikey = $c.key; Authorization = "Bearer $($sess.token)" } -Body ([Text.Encoding]::UTF8.GetBytes($bodyJson)) -ContentType 'application/json' -TimeoutSec 30 }
  catch { $code = 0; try { $code = [int]$_.Exception.Response.StatusCode } catch { }; if ($code -eq 401) { $sess.exp = [DateTime]::MinValue }; $e = New-Object Exception($_.Exception.Message); $e.Data['code'] = $code; throw $e }
}
function HostPrograms { Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessId -ne $PID -and ($_.Name -eq 'FpTrackerFeed.exe' -or (($_.Name -eq 'powershell.exe' -or $_.Name -eq 'conhost.exe') -and $_.CommandLine -match '(Update-Trackers|Publish-Docs)\.ps1')) } }
function Hold {   # host work OFF: tasks disabled and stopped, programs ended
  foreach ($n in $HostTasks) { if (Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue) { try { Disable-ScheduledTask -TaskName $n -ErrorAction Stop | Out-Null; Stop-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue } catch { Log ("could not switch off '$n': " + $_.Exception.Message) } } }
  if ($NoKill) { return }
  for ($i = 0; $i -lt 3; $i++) { foreach ($p in @(HostPrograms)) { try { Stop-Process -Id $p.ProcessId -Force -ErrorAction Stop } catch { } }; Start-Sleep -Milliseconds 300 }
}
function Release {   # host work ON
  foreach ($n in $HostTasks) { if (Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue) { try { Enable-ScheduledTask -TaskName $n -ErrorAction Stop | Out-Null } catch { Log ("could not switch on '$n': " + $_.Exception.Message) } } }
  foreach ($n in $StartTasks) { if (Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue) { try { Start-ScheduledTask -TaskName $n -ErrorAction Stop } catch { Log ("could not start '$n': " + $_.Exception.Message) } } }
}
function SaveState($mine, $result, $note) { try { [IO.File]::WriteAllText($stateFile, (@{ holder = $Holder; mine = [bool]$mine; result = $result; note = $note; at = (Get-Date).ToString('s') } | ConvertTo-Json -Compress), (New-Object Text.UTF8Encoding($false))) } catch { } }

$mine = $null; $lastNote = ''   # $mine: $null = not known yet (first answer decides), then $true / $false
Log "Backup watcher started on $Holder (asks every $Seconds s; takes over after $Gap s of silence)."
do {
  $note = ''; $answer = $null
  try {
    $answer = Rpc 'fp_host_standby' ((@{ p_holder = $Holder; p_gap = $Gap } | ConvertTo-Json -Compress))
    switch ([string]$answer.result) {
      'took'    { $note = "Took over the host work from $($answer.from) (it had been silent for $($answer.silentSeconds) s)."; if ($mine -ne $true) { Release; $mine = $true } }
      'active'  { $note = 'Doing the host work (the main host is still silent).'; if ($mine -ne $true) { Release; $mine = $true } }
      'waiting' { $note = "Waiting: $($answer.active) is doing the host work (quiet for $($answer.silentSeconds) s)."; if ($mine -ne $false) { if ($mine -eq $true) { Log 'The main host is back: switching the host work off.' }; Hold; $mine = $false } }
      'no-host' { $note = 'The service has no main host registered for this site yet. Waiting.'; if ($mine -ne $false) { Hold; $mine = $false } }
      'is-primary' { $note = 'This PC is registered as the MAIN host, not a backup: the watcher does nothing here.' }
      default   { $note = "The service said '$($answer.result)': waiting." ; if ($mine -ne $false) { Hold; $mine = $false } }
    }
    SaveState ($mine -eq $true) ([string]$answer.result) $note
  } catch {
    $code = 0; try { $code = [int]$_.Exception.Data['code'] } catch { }
    if ($code -in 404, 400) { $note = 'The service has no host-lease functions yet (0009_host_lease.sql was not run), so this backup stays asleep.' } else { $note = 'Cannot reach the service (' + $_.Exception.Message + '): keeping things as they are.' }
    if ($null -eq $mine -and $code -in 404, 400) { Hold; $mine = $false }   # never run the host work without the lease
    SaveState ($mine -eq $true) 'error' $note
  }
  if ($note -ne $lastNote) { Log $note; $lastNote = $note }
  if (-not $Once) { Start-Sleep -Seconds $Seconds }
} while (-not $Once)
