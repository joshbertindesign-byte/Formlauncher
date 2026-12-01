<#
  Fp-Common.ps1 - helpers shared by every script in ops/terminal-setup.   RUNS FROM THE SHARE (dot-sourced).

  Use it at the top of a script:   . (Join-Path $PSScriptRoot '..\lib\Fp-Common.ps1')

  The rule these helpers keep (see ../README.md, "What lives where"):
    SCRIPTS      live on the share and run from there. Nothing is copied to a PC except the startup stub.
    DATA         (history, audit trail, health log, settings, heartbeat, workbook) is written to the share.
                 If the share can't be reached, lines wait in a local OUTBOX and are sent when it comes back.
    SECRETS and  per-PC working state stay on this PC's local drive:  %LOCALAPPDATA%\FormPlatform\
                 (the encrypted ERP login only opens for this Windows user on this PC, so it can't live on the share).

  Reaching the share must never freeze a script that is watching the ERP. A dead share can make a plain file call
  hang for a long time, so every share call first asks "is the host answering on port 445?" (1.5 s at most) and
  remembers the answer for 20 seconds.

  Windows PowerShell 5.1 compatible. No Administrator rights. Nothing here touches the ERP.
#>

$script:FpLibVersion = '1'

# ======================= This PC (local drive) =======================
function Get-FpLocalRoot {
    $base = [Environment]::GetFolderPath('LocalApplicationData')
    if (-not $base) { $base = [IO.Path]::GetTempPath() }
    Join-Path $base 'FormPlatform'
}
function Get-FpLocalDir([string]$Name) {
    # 'startup' (the stub), 'state', 'outbox', 'secrets', 'logs', 'cache'
    $d = Join-Path (Get-FpLocalRoot) $Name
    if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
    return $d
}

# ======================= Where the share is =======================
$script:FpTermCache = $null
function Get-FpTerminal {
    # Reads this PC's pointer file (written by Setup-Terminal.ps1): where the scripts and the data are on the share.
    if ($script:FpTermCache) { return $script:FpTermCache }
    $f = Join-Path (Get-FpLocalRoot) 'terminal.json'
    if (-not (Test-Path -LiteralPath $f)) { throw "This PC isn't set up yet ($f is missing). Run Setup-Terminal.ps1 from the shared folder first (see the README next to it)." }
    $t = Get-Content -LiteralPath $f -Raw | ConvertFrom-Json
    if (-not $t.dataDir -or -not $t.toolsDir) { throw "$f is incomplete. Run Setup-Terminal.ps1 again." }
    $script:FpTermCache = [pscustomobject]@{ Pc = $env:COMPUTERNAME; ShareRoot = [string]$t.shareRoot; ToolsDir = [string]$t.toolsDir; DataDir = [string]$t.dataDir; File = $f }
    return $script:FpTermCache
}
function Join-FpData([string]$Rel) { Join-Path (Get-FpTerminal).DataDir $Rel }
function Get-UncHost([string]$Path) { if ($Path -match '^\\\\([^\\]+)\\') { return $Matches[1] } else { return '' } }

function Test-FpHostReachable([string]$HostName, [int]$TimeoutMs = 1500) {
    # Is anything answering file sharing (port 445) on that host? Gives up after $TimeoutMs.
    if (-not $HostName) { return $true }
    $c = New-Object System.Net.Sockets.TcpClient
    try {
        $iar = $c.BeginConnect($HostName, 445, $null, $null)
        if ($iar.AsyncWaitHandle.WaitOne($TimeoutMs, $false) -and $c.Connected) { return $true }
    } catch { } finally { try { $c.Close() } catch { } }
    return $false
}

$script:FpShareAt = [datetime]::MinValue
$script:FpShareUp = $false
function Test-ShareUp {
    # True when the shared data folder can be used right now. The answer is remembered for $CacheSec seconds.
    param([int]$CacheSec = 20)
    if (((Get-Date) - $script:FpShareAt).TotalSeconds -lt $CacheSec) { return $script:FpShareUp }
    $up = $false
    try {
        $t = Get-FpTerminal
        if (Test-FpHostReachable (Get-UncHost $t.DataDir)) { $up = [bool](Test-Path -LiteralPath $t.DataDir) }
    } catch { $up = $false }
    $script:FpShareAt = Get-Date; $script:FpShareUp = $up
    return $up
}
function Reset-ShareCheck { $script:FpShareAt = [datetime]::MinValue }   # a share call failed: look again next time

function Wait-ForShare {
    # Used at start-up: wait (Wi-Fi can come up after login) until the share answers, or give up after $Seconds.
    param([int]$Seconds = 120)
    $until = (Get-Date).AddSeconds($Seconds)
    while ($true) {
        Reset-ShareCheck
        if (Test-ShareUp -CacheSec 0) { return $true }
        if ((Get-Date) -gt $until) { return $false }
        Start-Sleep -Seconds 5
    }
}

# ======================= Writing data to the share =======================
$script:FpUtf8 = New-Object System.Text.UTF8Encoding($false)

function Write-FpDataFile {
    # Whole-file write (settings, heartbeat): written under a temporary name, then renamed, so a reader never sees half a file.
    # Returns $true when it reached the share, $false when it didn't (the caller decides whether that matters).
    param([string]$Rel, [string]$Text)
    if (-not (Test-ShareUp)) { return $false }
    try {
        $dest = Join-FpData $Rel
        $dir = Split-Path $dest
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $tmp = "$dest.tmp"
        [IO.File]::WriteAllText($tmp, $Text, $script:FpUtf8)
        Move-Item -LiteralPath $tmp -Destination $dest -Force
        return $true
    } catch { Reset-ShareCheck; return $false }
}

# --- The outbox: lines for a share file that couldn't be written yet. One local file per destination. ---
function ConvertTo-FpOutboxName([string]$Rel) { return (($Rel -replace '[\\/]', '~') + '.pending') }
function ConvertFrom-FpOutboxName([string]$Name) { return (($Name -replace '\.pending$', '') -replace '~', '\') }

function Send-FpOutbox {
    # Sends everything waiting in the outbox to the share. Returns $true when nothing is left waiting.
    $dir = Get-FpLocalDir 'outbox'
    $files = @(Get-ChildItem -LiteralPath $dir -Filter '*.pending' -ErrorAction SilentlyContinue)
    if ($files.Count -eq 0) { return $true }
    if (-not (Test-ShareUp)) { return $false }
    $allOk = $true
    foreach ($f in $files) {
        $rel = ConvertFrom-FpOutboxName $f.Name
        try {
            $header = ''; $lines = New-Object System.Collections.ArrayList
            foreach ($l in [IO.File]::ReadAllLines($f.FullName, $script:FpUtf8)) {
                if ($l.StartsWith('#H ')) { $header = $l.Substring(3) } elseif ($l -ne '') { [void]$lines.Add($l) }
            }
            if ($lines.Count -eq 0) { Remove-Item -LiteralPath $f.FullName -Force; continue }
            $dest = Join-FpData $rel
            $d = Split-Path $dest
            if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
            $text = ''
            if ($header -and (-not (Test-Path -LiteralPath $dest) -or (Get-Item -LiteralPath $dest).Length -eq 0)) { $text += $header + "`r`n" }
            foreach ($l in $lines) { $text += $l + "`r`n" }
            # Append, letting others read but not write at the same moment. If someone has the file open in Excel this throws,
            # the lines stay in the outbox, and the next try (a few seconds later) sends them.
            $fs = [IO.File]::Open($dest, [IO.FileMode]::Append, [IO.FileAccess]::Write, [IO.FileShare]::Read)
            try { $b = $script:FpUtf8.GetBytes($text); $fs.Write($b, 0, $b.Length); $fs.Flush() } finally { $fs.Dispose() }
            Remove-Item -LiteralPath $f.FullName -Force
        } catch { $allOk = $false; Reset-ShareCheck }
    }
    return $allOk
}
function Test-FpOutboxWaiting {
    @(Get-ChildItem -LiteralPath (Get-FpLocalDir 'outbox') -Filter '*.pending' -ErrorAction SilentlyContinue).Count -gt 0
}

function Add-FpDataLines {
    # Write-ahead: the lines go into the local outbox FIRST (so a crash or a dead share loses nothing), then the outbox is sent.
    # Reading rule for whoever reads these files: a line can appear twice (a crash between "sent" and "cleared"), so
    # ignore a repeated key (for racks: a repeated serial). Same rule as the scan export (scan-station/EXPORT-CONTRACT.md).
    param([string]$Rel, [string[]]$Lines, [string]$Header = '')
    $ob = Join-Path (Get-FpLocalDir 'outbox') (ConvertTo-FpOutboxName $Rel)
    $text = ''
    if ($Header -and -not (Test-Path -LiteralPath $ob)) { $text += '#H ' + $Header + "`r`n" }
    foreach ($l in $Lines) { $text += ($l -replace '[\r\n]+', ' ') + "`r`n" }
    [IO.File]::AppendAllText($ob, $text, $script:FpUtf8)
    [void](Send-FpOutbox)
}
function Add-FpCsvRow {
    # One CSV row on the share (header written when the file is new). Property names of $Row become the column names.
    param([string]$Rel, $Row)
    $clean = [ordered]@{}
    foreach ($p in $Row.PSObject.Properties) { $clean[$p.Name] = ([string]$p.Value) -replace '[\r\n]+', ' ' }
    $csv = @(([pscustomobject]$clean) | ConvertTo-Csv -NoTypeInformation)
    Add-FpDataLines -Rel $Rel -Lines @($csv[1]) -Header $csv[0]
}

# ======================= Per-PC settings: on the share, with a local copy =======================
$script:FpSettingsSource = ''
function Get-FpPcSettings {
    # This PC's settings for a role, from  <data>\config\<PC>\<role>.json . Every successful read refreshes a local copy,
    # which is used when the share can't be reached (so a logger can still start during an outage).
    param([string]$Role)
    $rel = "config\$($env:COMPUTERNAME)\$Role.json"
    $cache = Join-Path (Get-FpLocalDir 'cache') "$Role.json"
    if (Test-ShareUp) {
        try {
            $p = Join-FpData $rel
            if (Test-Path -LiteralPath $p) {
                $txt = [IO.File]::ReadAllText($p, $script:FpUtf8)
                [IO.File]::WriteAllText($cache, $txt, $script:FpUtf8)
                $script:FpSettingsSource = 'the shared folder'
                return ($txt | ConvertFrom-Json)
            }
        } catch { Reset-ShareCheck }
    }
    if (Test-Path -LiteralPath $cache) {
        try { $o = Get-Content -LiteralPath $cache -Raw | ConvertFrom-Json; $script:FpSettingsSource = 'this PC''s last saved copy (the shared folder was not reachable)'; return $o } catch { }
    }
    return $null
}
function Save-FpPcSettings {
    param([string]$Role, $Object)
    $json = $Object | ConvertTo-Json -Depth 5
    if (-not (Write-FpDataFile "config\$($env:COMPUTERNAME)\$Role.json" $json)) { return $false }
    [IO.File]::WriteAllText((Join-Path (Get-FpLocalDir 'cache') "$Role.json"), $json, $script:FpUtf8)
    return $true
}
function Get-FpWorkbookPath {
    # The Goal Tracker workbook: on the share by default; a PC's settings can name another place.
    param($Settings)
    if ($Settings -and $Settings.WorkbookPath) { return [string]$Settings.WorkbookPath }
    return (Join-FpData 'goal-tracker\Goal_Tracker_Picker.xlsx')
}

# ======================= Heartbeat and log mirror (so the host can see this PC is alive) =======================
$script:FpBeatAt = [datetime]::MinValue
function Write-FpHeartbeat {
    # <data>\<role>\heartbeat_<PC>.json  - status ok/error, when, and what is waiting. Best effort: skipped when the share is down.
    param([string]$Role, [string]$Status = 'ok', [hashtable]$Extra = @{}, [int]$EverySec = 60)
    if (((Get-Date) - $script:FpBeatAt).TotalSeconds -lt $EverySec) { return }
    $script:FpBeatAt = Get-Date
    $o = [ordered]@{
        v = 1; pc = $env:COMPUTERNAME; role = $Role; status = $Status; at = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss')
        outboxFiles = @(Get-ChildItem -LiteralPath (Get-FpLocalDir 'outbox') -Filter '*.pending' -ErrorAction SilentlyContinue).Count
    }
    foreach ($k in $Extra.Keys) { $o[$k] = $Extra[$k] }
    [void](Write-FpDataFile "$Role\heartbeat_$($env:COMPUTERNAME).json" ($o | ConvertTo-Json))
}

$script:FpMirrorAt = [datetime]::MinValue
function Copy-FpLogToShare {
    # Copies the tail (last 1 MB) of a local log to <data>\logs\<PC>\ so it can be read from the host. Every 5 minutes, or -Force.
    param([string]$LocalFile, [string]$Rel, [int]$EverySec = 300, [switch]$Force)
    if (-not $Force -and ((Get-Date) - $script:FpMirrorAt).TotalSeconds -lt $EverySec) { return }
    $script:FpMirrorAt = Get-Date
    if (-not (Test-Path -LiteralPath $LocalFile) -or -not (Test-ShareUp)) { return }
    try {
        $dest = Join-FpData $Rel
        $dir = Split-Path $dest
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $tmp = "$dest.tmp"
        $in = [IO.File]::Open($LocalFile, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        try {
            $out = [IO.File]::Create($tmp)
            try {
                if ($in.Length -gt 1048576) { [void]$in.Seek(-1048576, [IO.SeekOrigin]::End) }
                $in.CopyTo($out)
            } finally { $out.Dispose() }
        } finally { $in.Dispose() }
        Move-Item -LiteralPath $tmp -Destination $dest -Force
    } catch { Reset-ShareCheck }
}
function Rotate-FpLog([string]$Path, [long]$MaxBytes = 5242880) {
    # Keep a local log from growing forever: past 5 MB it becomes <name>.old (one generation).
    try { if ((Test-Path -LiteralPath $Path) -and (Get-Item -LiteralPath $Path).Length -gt $MaxBytes) { Move-Item -LiteralPath $Path -Destination "$Path.old" -Force } } catch { }
}

# ======================= Paths: share or local? =======================
function Test-FpNetworkPath([string]$Path) {
    if ($Path -like '\\*') { return $true }
    if ($Path -match '^([A-Za-z]):') {
        $d = Get-PSDrive -Name $Matches[1] -PSProvider FileSystem -ErrorAction SilentlyContinue
        if ($d -and $d.DisplayRoot -like '\\*') { return $true }
    }
    return $false
}
function Resolve-FpUnc([string]$Path) {
    # A path on a mapped drive (Z:\x) as its full share path (\\host\share\x). Other paths come back unchanged.
    if ($Path -match '^([A-Za-z]):(.*)$') {
        $d = Get-PSDrive -Name $Matches[1] -PSProvider FileSystem -ErrorAction SilentlyContinue
        if ($d -and $d.DisplayRoot -like '\\*') { return ($d.DisplayRoot.TrimEnd('\') + $Matches[2]) }
    }
    return $Path
}

# ======================= The startup items (the only things that must sit on this PC) =======================
# Master copies are in  <tools>\LOCAL-DRIVE-ONLY\ . Setup copies them to  %LOCALAPPDATA%\FormPlatform\startup\ .
$script:FpStubFiles = @('FpStart.vbs', 'FpStart.ps1')
function Get-FpStubVersion([string]$File) {
    if (-not (Test-Path -LiteralPath $File)) { return '' }
    $m = Select-String -LiteralPath $File -Pattern 'FpStartVersion\s*=\s*"?''?([0-9][0-9.]*)' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($m) { return $m.Matches[0].Groups[1].Value } else { return '' }
}
function Install-FpStartupFiles {
    param([string]$ToolsDir)
    $src = Join-Path $ToolsDir 'LOCAL-DRIVE-ONLY'
    $dst = Get-FpLocalDir 'startup'
    foreach ($f in $script:FpStubFiles) {
        if (-not (Test-Path -LiteralPath (Join-Path $src $f))) { throw "Can't find $f in $src" }
        Copy-Item -LiteralPath (Join-Path $src $f) -Destination (Join-Path $dst $f) -Force
        Unblock-File -LiteralPath (Join-Path $dst $f) -ErrorAction SilentlyContinue
    }
    return $dst
}
function Get-FpStartupStatus {
    param([string]$ToolsDir)
    $dst = Get-FpLocalDir 'startup'
    $r = [ordered]@{}
    foreach ($f in $script:FpStubFiles) {
        $r[$f] = [pscustomobject]@{
            Local = (Get-FpStubVersion (Join-Path $dst $f))
            Share = (Get-FpStubVersion (Join-Path (Join-Path $ToolsDir 'LOCAL-DRIVE-ONLY') $f))
        }
    }
    return $r
}

$script:FpStartupLink = Join-Path ([Environment]::GetFolderPath('Startup')) 'RackLogger.lnk'
$script:FpTaskName    = 'RackLogger watchdog'
function Register-FpRackLoggerStartup {
    # At login: a Startup-folder shortcut. Every 5 minutes: a Scheduled Task. Both start the LOCAL stub (never a file on the share),
    # which waits for the share and then starts the logger from there. A second start just exits (the logger holds a mutex).
    $vbs = Join-Path (Get-FpLocalDir 'startup') 'FpStart.vbs'
    if (-not (Test-Path -LiteralPath $vbs)) { throw "The startup stub isn't on this PC ($vbs). Run Setup-Terminal.ps1." }
    $wscript = Join-Path ([Environment]::SystemDirectory) 'wscript.exe'
    $sh = New-Object -ComObject WScript.Shell
    $lnk = $sh.CreateShortcut($script:FpStartupLink)
    $lnk.TargetPath = $wscript; $lnk.Arguments = '"' + $vbs + '" rack-logger -WaitSeconds 600'
    $lnk.Description = 'Rack logger (starts from the shared folder)'; $lnk.Save()
    $msg = 'Starts at login.'
    try {
        $action    = New-ScheduledTaskAction -Execute $wscript -Argument ('"' + $vbs + '" rack-logger -WaitSeconds 150')
        $every5    = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5)
        $atLogon   = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
        $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
        $settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 3)
        Register-ScheduledTask -TaskName $script:FpTaskName -Action $action -Trigger $every5, $atLogon -Principal $principal -Settings $settings -Force -ErrorAction Stop | Out-Null
        $msg += ' Watchdog set: Windows checks every 5 minutes and restarts the logger if it stopped.'
    } catch { $msg += " Couldn't create the watchdog task ($($_.Exception.Message)); the logger still starts at login." }
    return $msg
}
function Unregister-FpRackLoggerStartup {
    $out = @()
    if (Test-Path -LiteralPath $script:FpStartupLink) { Remove-Item -LiteralPath $script:FpStartupLink -Force; $out += 'Removed from Windows startup.' } else { $out += "It wasn't set to start at login." }
    if (Get-ScheduledTask -TaskName $script:FpTaskName -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $script:FpTaskName -Confirm:$false; $out += 'Removed the watchdog.' }
    return $out
}

# ======================= Excel =======================
$script:FpExcelError = ''
$script:FpExcelFallback = $false
if (-not ('FP.Win' -as [type])) {
    Add-Type -Namespace FP -Name Win -MemberDefinition '[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c); [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);'
}
function Get-FpExcel { try { return [Runtime.InteropServices.Marshal]::GetActiveObject('Excel.Application') } catch { return $null } }
function Open-FpWorkbook {
    # Opens a workbook THROUGH EXCEL's automation (not the Windows shell): a file on a share reached by IP address would otherwise open in
    # Protected View - read-only, and invisible to the logger. Starts Excel if it isn't running. Returns the Excel application, or $null
    # (then $script:FpExcelError says why, and $script:FpExcelFallback is $true if the file was opened the normal way instead).
    # A freshly started Excel doesn't register for automation until its window has been in front, so it is brought forward while we wait.
    # The open is retried while Excel loads. An untouched blank Book1 that Excel makes at start-up is closed once the real workbook is open.
    param([string]$Path, [int]$WaitSeconds = 40)
    $script:FpExcelError = ''; $script:FpExcelFallback = $false
    if (-not (Test-Path -LiteralPath $Path)) { $script:FpExcelError = "the workbook isn't there: $Path"; return $null }
    $xl = Get-FpExcel
    if (-not $xl) {
        if (-not (Get-Process EXCEL -ErrorAction SilentlyContinue)) {
            try { Start-Process -FilePath 'excel.exe' } catch { $script:FpExcelError = "couldn't start Excel: $($_.Exception.Message)"; return $null }
        }
        $until = (Get-Date).AddSeconds($WaitSeconds); $n = 0
        while (-not $xl -and (Get-Date) -lt $until) {
            Start-Sleep -Milliseconds 700; $n++
            $xl = Get-FpExcel
            if (-not $xl -and ($n % 3) -eq 0) {
                # wake it: restore and bring its window forward
                $px = Get-Process EXCEL -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero } | Select-Object -First 1
                if ($px) { [void][FP.Win]::ShowWindow($px.MainWindowHandle, 9); [void][FP.Win]::SetForegroundWindow($px.MainWindowHandle) }
            }
        }
    }
    if (-not $xl) {
        $px = Get-Process EXCEL -ErrorAction SilentlyContinue | Select-Object -First 1
        $why = if ($px -and -not $px.Path) { "an Excel is running but this window can't see it (it was probably started with 'Run as administrator': close it and open Excel normally)" }
               elseif ($px) { "Excel is running but isn't accepting commands (it hasn't registered for automation)" }
               else { "Excel didn't start or didn't become ready within $WaitSeconds seconds" }
        # last resort: open the file the normal way so the person at least gets the right workbook (it may open in Protected View: press Enable Editing)
        try { Start-Process -FilePath $Path; $script:FpExcelFallback = $true; $why += ". The workbook was opened the normal way instead; if a yellow Protected View bar shows, press Enable Editing" } catch { }
        $script:FpExcelError = $why
        return $null
    }
    $opened = $false
    for ($try = 1; $try -le 8 -and -not $opened; $try++) {
        try {
            $xl.Visible = $true
            foreach ($w in $xl.Workbooks) { if ($w.FullName -ieq $Path) { $opened = $true; break } }
            if (-not $opened) { [void]$xl.Workbooks.Open($Path); $opened = $true }
        } catch {
            $script:FpExcelError = $_.Exception.Message
            Start-Sleep -Seconds 2      # Excel is still loading ("call was rejected by callee") - try again
        }
    }
    if (-not $opened) { return $null }
    $script:FpExcelError = ''
    try { foreach ($w in @($xl.Workbooks)) { if ($w.Name -like 'Book*' -and $w.Saved -and $w.FullName -notlike '*\*') { $w.Close($false) } } } catch { }   # the untouched blank sheet
    Show-FpExcel $xl $Path
    return $xl
}
function Show-FpExcel {
    # Makes sure the person can SEE the workbook: an Excel started from a hidden script can come up with its window hidden or minimized.
    # Sets the application and the workbook's own windows visible and maximized, then brings Excel's main window forward by its own handle.
    param($Xl, [string]$Path = '')
    try { $Xl.Visible = $true } catch { }
    try { $Xl.WindowState = -4137 } catch { }       # xlMaximized
    try {
        foreach ($w in @($Xl.Workbooks)) {
            if ($Path -and $w.FullName -ine $Path) { continue }
            foreach ($ww in @($w.Windows)) { try { $ww.Visible = $true; $ww.WindowState = -4137 } catch { } }
            try { $w.Activate() } catch { }
        }
    } catch { }
    try {
        $h = [IntPtr][int]$Xl.Hwnd
        if ($h -ne [IntPtr]::Zero) { [void][FP.Win]::ShowWindow($h, 3); [void][FP.Win]::SetForegroundWindow($h) }
    } catch { }
}

# ======================= Clock: how far is this PC from the host (master time)? =======================
# Same method as the platform's universal clock (docs/roadmap/universal-clock.md): write a tiny probe file on the share, read back
# the last-modified time the HOST stamped on it, correct for half the round trip, take the median of three. One minute is the threshold.
$script:FpClock = @{ At = [datetime]::MinValue; OffsetSec = $null }
function Measure-FpClockOffset {
    # This PC's clock minus the host's, in seconds (positive = this PC is ahead). $null until measured. When the share can't be reached
    # it keeps the last value it measured and never invents one. Re-measures at most every $EverySec seconds.
    param([int]$EverySec = 600, [switch]$Force)
    if (-not $Force -and ((Get-Date) - $script:FpClock.At).TotalSeconds -lt $EverySec) { return $script:FpClock.OffsetSec }
    $script:FpClock.At = Get-Date
    if (-not (Test-ShareUp)) { return $script:FpClock.OffsetSec }
    $vals = New-Object System.Collections.ArrayList
    try {
        $dir = Join-FpData '_clock'
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $f = Join-Path $dir "$($env:COMPUTERNAME).probe"
        for ($i = 0; $i -lt 3; $i++) {
            $t0 = [datetime]::UtcNow
            [IO.File]::WriteAllText($f, $t0.ToString('o'), $script:FpUtf8)
            $t1 = [datetime]::UtcNow
            $rtt = ($t1 - $t0).TotalSeconds
            $hostUtc = [IO.File]::GetLastWriteTimeUtc($f)
            if ($rtt -le 2) { [void]$vals.Add(($t0.AddSeconds($rtt / 2) - $hostUtc).TotalSeconds) }   # a slow round trip is ignored
            Start-Sleep -Milliseconds 300
        }
    } catch { Reset-ShareCheck }
    if ($vals.Count -ge 1) {
        $sorted = @($vals | Sort-Object)
        $script:FpClock.OffsetSec = [Math]::Round($sorted[[int][Math]::Floor(($sorted.Count - 1) / 2)], 1)
    }
    return $script:FpClock.OffsetSec
}
function Get-FpClockNote {
    # For a rack the ERP stamped with $ErpTime (the ERP's own local time). Only a LIVE rack (seen within seconds of entering) says anything
    # about the ERP's clock: its entrance time should be a few seconds before "now". Returns the numbers and a plain-words flag (empty = fine).
    param([datetime]$ErpTime, [bool]$Live, [int]$PrecisionSec = 1)
    # $PrecisionSec: how fine the ERP's own time is (1 when it shows seconds, 60 when it only shows the minute). A minute-only time is up to
    # 60 s behind the real moment, so the normal band is wider; the one-minute threshold applies beyond that band.
    $off = $script:FpClock.OffsetSec
    $lowest = -($PrecisionSec + 15) - 60      # normal lag (rounding + up to ~15 s until we look) plus the one-minute threshold
    $highest = 60
    $o = [ordered]@{ PcClockOffsetSec = $(if ($null -ne $off) { $off } else { '' }); ErpVsPcSec = ''; ErpVsHostSec = ''; Live = $Live; ClockFlag = '' }
    $flags = @()
    if ($null -ne $off -and [Math]::Abs($off) -gt 60) { $flags += "this PC's clock is $off s from the host" }
    if ($Live -and $ErpTime -gt [datetime]::MinValue) {
        $vsPc = [Math]::Round(($ErpTime - (Get-Date)).TotalSeconds)
        $o.ErpVsPcSec = $vsPc
        if ($null -ne $off) {
            $vsHost = [Math]::Round(($ErpTime - (Get-Date).AddSeconds(-$off)).TotalSeconds)
            $o.ErpVsHostSec = $vsHost
            if ($vsHost -lt $lowest -or $vsHost -gt $highest) { $flags += "the ERP's time is $vsHost s from the host's" }
        } elseif ($vsPc -lt $lowest -or $vsPc -gt $highest) { $flags += "the ERP's time is $vsPc s from this PC's (host time unknown)" }
    }
    $o.ClockFlag = $flags -join '; '
    return $o
}

# ======================= Which build of the scripts is this? =======================
function Get-FpBuild {
    # The first line of terminal-setup\VERSION.txt (written by make-share-zip.py), e.g. "Built 2026-12-01 from commit abc1234".
    # Printed when a script starts, so you can see at once whether the share holds the version you think it does.
    $f = Join-Path $PSScriptRoot 'VERSION.txt'
    if (-not (Test-Path -LiteralPath $f)) { $f = Join-Path (Split-Path $PSScriptRoot -Parent) 'VERSION.txt' }
    if (Test-Path -LiteralPath $f) { return (Get-Content -LiteralPath $f -TotalCount 1) }
    return 'unknown build (no VERSION.txt)'
}

# ======================= The Goal Tracker icon (a shortcut on this PC, so it points at the LOCAL start-up file) =======================
function Get-FpShortcutPaths {
    $desk = [Environment]::GetFolderPath('Desktop')
    return [pscustomobject]@{
        Desktop = (Join-Path $desk 'Goal Tracker.lnk'); DesktopSynced = ($desk -match 'OneDrive')
        StartMenu = (Join-Path ([Environment]::GetFolderPath('Programs')) 'Goal Tracker.lnk')
    }
}
function New-FpGoalTrackerShortcuts {
    # A "Goal Tracker" icon on the Desktop and in the Start menu. Windows gives scripts no supported way to pin to the taskbar, so the
    # person pins it once: right-click the icon (Windows 11: Show more options) > Pin to taskbar. Returns plain-words lines about what it did.
    $vbs = Join-Path (Get-FpLocalDir 'startup') 'FpStart.vbs'
    if (-not (Test-Path -LiteralPath $vbs)) { throw "The startup stub isn't on this PC ($vbs). Run Setup-Terminal.ps1." }
    $wscript = Join-Path ([Environment]::SystemDirectory) 'wscript.exe'
    $excel = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\excel.exe' -ErrorAction SilentlyContinue).'(default)'
    $icon = if ($excel -and (Test-Path -LiteralPath $excel)) { "$excel,0" } else { (Join-Path ([Environment]::SystemDirectory) 'shell32.dll') + ',3' }
    $p = Get-FpShortcutPaths
    $out = @()
    $sh = New-Object -ComObject WScript.Shell
    $todo = @(@{ Path = $p.StartMenu; Name = 'the Start menu' })
    if ($p.DesktopSynced) { $out += "No Desktop icon: this PC's Desktop is synced by OneDrive, and an icon pointing at this PC's own files would copy to other PCs and break there. Use the Start menu one." }
    else { $todo += @{ Path = $p.Desktop; Name = 'the Desktop' } }
    foreach ($t in $todo) {
        try {
            $lnk = $sh.CreateShortcut($t.Path)
            $lnk.TargetPath = $wscript; $lnk.Arguments = '"' + $vbs + '" goal-tracker -WaitSeconds 30'
            $lnk.WorkingDirectory = Split-Path $vbs; $lnk.IconLocation = $icon; $lnk.Description = 'Open the Goal Tracker (from the shared folder)'
            $lnk.Save(); $out += "Goal Tracker icon made in $($t.Name)."
        } catch { $out += "Couldn't make the icon in $($t.Name): $($_.Exception.Message)" }
    }
    $out += "To pin it to the taskbar (once): right-click the Goal Tracker icon (Windows 11: Show more options) and choose Pin to taskbar. Windows doesn't let scripts do this."
    return $out
}
function Remove-FpGoalTrackerShortcuts {
    $p = Get-FpShortcutPaths
    foreach ($f in $p.Desktop, $p.StartMenu) { if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue } }
}
