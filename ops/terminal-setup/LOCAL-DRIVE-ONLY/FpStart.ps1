<#
  ==========================================================================================
   LOCAL-DRIVE-ONLY  -  this file must run from THIS PC'S OWN LOCAL DRIVE, never from the share.
   It is a start-up item: it has to work before the network is up, so it can't depend on the share
   being there. Setup-Terminal.ps1 copies it to  %LOCALAPPDATA%\FormPlatform\startup\ .
  ==========================================================================================

  FpStart.ps1 - the one small piece of the terminal scripts that lives on the PC.
  It waits for the shared folder, then starts the real script FROM the shared folder. Everything else stays on the share.
  Each time it starts from the share it also keeps a last-known-good copy of the scripts on this PC (cache\tools\). That copy is used
  ONLY when the share can't be reached at start-up (for example the PC restarted while the host was off), so the logger still runs
  and queues its lines in the local outbox until the share is back.
  Keep it tiny and rarely changed: a change here has to be copied to every PC again (Setup-Terminal.ps1 -Check shows which are behind).

  Usage (from FpStart.vbs, or by hand):
      FpStart.ps1 <role> [-WaitSeconds N] [anything else is passed to the script]
  Roles:
      rack-logger    <tools>\rack-logger\RackLogger.ps1
      goal-tracker   <tools>\rack-logger\OpenGoalTracker.ps1
  Its own notes go to  %LOCALAPPDATA%\FormPlatform\logs\FpStart.log
#>
$FpStartVersion = '1'

$root   = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'FormPlatform'
$logDir = Join-Path $root 'logs'
$log    = Join-Path $logDir 'FpStart.log'
function Log([string]$m) {
    try {
        if (-not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
        if ((Test-Path -LiteralPath $log) -and (Get-Item -LiteralPath $log).Length -gt 1048576) { Move-Item -LiteralPath $log -Destination "$log.old" -Force }
        Add-Content -LiteralPath $log -Value ("{0:yyyy-MM-dd HH:mm:ss} [{1}] {2}" -f (Get-Date), $role, $m)
    } catch { }
}

# ---- what we were asked ----
$role = ''; $wait = 120; $rest = @()
for ($i = 0; $i -lt $args.Count; $i++) {
    $a = [string]$args[$i]
    if (-not $role -and $a -notlike '-*') { $role = $a }
    elseif ($a -ieq '-WaitSeconds' -and ($i + 1) -lt $args.Count) { $i++; $wait = [int]$args[$i] }
    else { $rest += $a }
}
$targets = @{ 'rack-logger' = 'rack-logger\RackLogger.ps1'; 'goal-tracker' = 'rack-logger\OpenGoalTracker.ps1' }
if (-not $role -or -not $targets.ContainsKey($role)) { Log "Unknown role '$role'."; exit 1 }

# ---- a stub that sits on the share is a mistake: it would not start at login ----
if ($PSScriptRoot -like '\\*') {
    Log "WARNING: this stub is running from a network path ($PSScriptRoot). Start-up items must be on the local drive."
    try { (New-Object -ComObject WScript.Shell).Popup("This start-up file is running from the shared folder.`nIt must be on this PC's own drive, or it won't start at login.`nRun Setup-Terminal.ps1 on this PC.", 20, 'Form platform', 48) | Out-Null } catch { }
}

# ---- the logger holds a mutex while it runs: if it is already running there is nothing to do (and no need to touch the share) ----
if ($role -eq 'rack-logger') {
    $m = $null
    if ([System.Threading.Mutex]::TryOpenExisting('Local\RackLogger', [ref]$m)) { $m.Dispose(); exit 0 }
}

# ---- where the scripts are (written by Setup-Terminal.ps1) ----
$tf = Join-Path $root 'terminal.json'
if (-not (Test-Path -LiteralPath $tf)) { Log "$tf is missing - run Setup-Terminal.ps1 on this PC."; exit 1 }
try { $t = Get-Content -LiteralPath $tf -Raw | ConvertFrom-Json } catch { Log "Can't read $tf."; exit 1 }
$target = Join-Path $t.toolsDir $targets[$role]
$hostName = ''
if ($t.toolsDir -match '^\\\\([^\\]+)\\') { $hostName = $Matches[1] }

function Test-Up {
    # file sharing answering on the host (1.5 s at most), and the script itself there
    if ($hostName) {
        $c = New-Object System.Net.Sockets.TcpClient
        try {
            $iar = $c.BeginConnect($hostName, 445, $null, $null)
            if (-not ($iar.AsyncWaitHandle.WaitOne(1500, $false) -and $c.Connected)) { return $false }
        } catch { return $false } finally { try { $c.Close() } catch { } }
    }
    return [bool](Test-Path -LiteralPath $target)
}

# ---- wait for the share (Wi-Fi and the saved share login can come up after login) ----
$until = (Get-Date).AddSeconds($wait)
$waited = $false
$useCache = $false
$cacheRoot = Join-Path $root 'cache\tools'
while (-not (Test-Up)) {
    $waited = $true
    if ((Get-Date) -gt $until) {
        $cached = Join-Path $cacheRoot $targets[$role]
        if (Test-Path -LiteralPath $cached) { $useCache = $true; $target = $cached; Log "The shared folder wasn't reachable after $wait s - starting the last-known-good copy kept on this PC ($cached). It queues its data locally until the share is back."; break }
        Log "The shared folder wasn't reachable after $wait s ($target) and there is no local copy yet. The watchdog will try again."; exit 2
    }
    Start-Sleep -Seconds 5
}
if ($waited -and -not $useCache) { Log "Shared folder reachable after waiting." }

# ---- share reachable: refresh the last-known-good copy (best effort; mirrors only the folders the scripts need) ----
if (-not $useCache) {
    try {
        foreach ($d in 'lib', 'rack-logger') {
            & robocopy.exe (Join-Path $t.toolsDir $d) (Join-Path $cacheRoot $d) /MIR /XF *.xlsx /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
        }
    } catch { Log "Couldn't refresh the local copy: $($_.Exception.Message)" }
}

# ---- start the real script, from the share ----
$argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $target) + $rest
$quoted = ($argList | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
try {
    Start-Process -FilePath 'powershell.exe' -ArgumentList $quoted -WindowStyle Hidden
    Log "Started $target"
} catch { Log "Couldn't start $target : $($_.Exception.Message)" }
