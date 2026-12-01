<#
  Setup-Terminal.ps1 - DRAFT (version 0.2, not yet run on a real terminal).

  One script an admin runs on each floor PC to set it up for its job and record what the PC is.
  It never needs Administrator rights, and it changes nothing in the ERP.

  RUN IT FROM THE SHARED FOLDER, not from a copy:
      powershell -ExecutionPolicy Bypass -File "\\<host IP>\<share>\terminal-setup\Setup-Terminal.ps1"
  Every PC then uses the one set of scripts on the share. NOTHING is copied onto the PC except the small start-up stub
  (LOCAL-DRIVE-ONLY\) - Windows has to start that by itself at login, before the network is necessarily up.

  What it does:
    1. Finds the shared folder from where it was started, checks it can be reached and written to, and saves a small pointer
       file on this PC (%LOCALAPPDATA%\FormPlatform\terminal.json) so every script knows where the share is.
    2. Copies the start-up stub from LOCAL-DRIVE-ONLY\ to this PC's own drive.
    3. Records the PC's details: name, Windows user, Windows version, screens and their sizes, memory, network addresses,
       printers, and whether the ERP, Excel and Edge are on it.
    4. Asks which jobs ("roles") this PC does - one or several - and sets each one up (for the rack logger: the ERP login,
       the warehouses, and the start-up items).
    5. Saves the record to  <data folder>\registered\<PC name>.json  on the share, and adds a line to
       registered\<PC name>.history.jsonl so every re-setup is kept.

  Switches:
    -RecordOnly   refresh this PC's record and the start-up stub; change nothing else
    -Check        only look: share reachable? start-up stub up to date? logger installed and running? (changes nothing)
    -DataDir      where scripts write data on the share (default: <share>\terminal-data)
#>
param([switch]$RecordOnly, [switch]$Check, [string]$DataDir = '')

$ScriptVersion = '0.2-draft'
$Here      = $PSScriptRoot
. (Join-Path $Here 'lib\Fp-Common.ps1')
Add-Type -AssemblyName System.Windows.Forms
Write-Host "Terminal scripts: $(Get-FpBuild)" -ForegroundColor DarkGray

function Ask($q, $default = '') {
    $a = (Read-Host ($(if ($default) { "$q [Enter = $default]" } else { $q }))).Trim()
    if ($a) { $a } else { $default }
}
function Pause-Exit([int]$Code = 0) {
    # Keep the window open so the last message can be read when Setup was started by a double-click or from the connect pack.
    Write-Host ''
    [void](Read-Host 'Press Enter to close this window')
    exit $Code
}
function Get-ParseErrors([string]$File) {
    # Asks PowerShell itself whether a script is valid, before running it. Returns plain-words problems (none = fine).
    $err = $null; $tok = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($File, [ref]$tok, [ref]$err)
    return @($err | ForEach-Object { "$(Split-Path $_.Extent.File -Leaf) line $($_.Extent.StartLineNumber): $($_.Message)" })
}
function Run-Child([string]$File, [string[]]$More = @()) {
    # A role's own script, run from the share in a child PowerShell in THIS window (so its messages and questions show), and its exit code returned.
    # (Not "& powershell.exe ..." inside a function: that would swallow the script's messages into the function's return value.)
    $argText = (@('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $File) + $More | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
    $p = Start-Process -FilePath 'powershell.exe' -ArgumentList $argText -NoNewWindow -Wait -PassThru
    return $p.ExitCode
}

if ((New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole('Administrators')) {
    Write-Host "This window is 'Run as administrator'. Close it and use a normal PowerShell window: the rack logger can't reach Excel from an administrator window." -ForegroundColor Yellow
    Pause-Exit 1
}

# ---------- 1. Where is the share? ----------
$ToolsDir = Resolve-FpUnc $Here                       # a mapped drive (Z:\terminal-setup) becomes \\host\share\terminal-setup
if (-not ($ToolsDir -like '\\*')) {
    Write-Host "This copy of the scripts is on a local drive ($Here), not on the shared folder." -ForegroundColor Yellow
    Write-Host "The scripts are meant to run from the share, so every PC uses the same copy. Type the share path of the terminal-setup folder,"
    Write-Host "for example  \\<host IP>\<share>\terminal-setup   (the host's IP address, not its name)."
    $typed = Ask 'Share path of the terminal-setup folder'
    if (-not $typed -or -not ($typed -like '\\*')) { Write-Host "That isn't a share path (it must start with two backslashes). Nothing changed." -ForegroundColor Red; Pause-Exit 1 }
    $ToolsDir = $typed.TrimEnd('\')
}
$ShareRoot = Split-Path $ToolsDir -Parent
if (-not $DataDir) { $DataDir = Join-Path $ShareRoot 'terminal-data' }
$DataDir = Resolve-FpUnc $DataDir                     # never store a drive letter: it doesn't exist for scheduled tasks or other accounts

# The pointer file is read by every script; until it exists the share helpers can't work, so write it first (the checks come right after).
$localRoot = Get-FpLocalRoot
if (-not $Check) {
    if (-not (Test-Path $localRoot)) { New-Item -ItemType Directory -Path $localRoot -Force | Out-Null }
    $ptr = [ordered]@{ v = 1; pc = $env:COMPUTERNAME; shareRoot = $ShareRoot; toolsDir = $ToolsDir; dataDir = $DataDir; savedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); savedBy = $env:USERNAME }
    $ptr | ConvertTo-Json | Set-Content (Join-Path $localRoot 'terminal.json') -Encoding UTF8
    $script:FpTermCache = $null
}

# ---------- 2. Can this PC use the share? ----------
Write-Host "`nChecking the shared folder ($ShareRoot)..."
$hostName = Get-UncHost $ToolsDir
$problems = @()
if (-not (Test-FpHostReachable $hostName 3000)) { $problems += "Nothing answers file sharing on $hostName (port 445). Use the host's IP address, check the host is on, and see SHARE-ACCESS.md, Part 2, step 1." }
elseif (-not (Test-Path -LiteralPath $ToolsDir)) { $problems += "Can't open $ToolsDir. The share login may be missing or wrong: SHARE-ACCESS.md, Part 2, step 2 (cmdkey / net use) and the Troubleshooting table." }
else {
    if (-not (Test-Path -LiteralPath $DataDir)) {
        if ($Check) { $problems += "The data folder doesn't exist yet: $DataDir" }
        else {
            $mk = Ask "The data folder $DataDir doesn't exist. Create it? (y/n)" 'y'
            if ($mk -match '^y') { try { New-Item -ItemType Directory -Path $DataDir -Force -ErrorAction Stop | Out-Null } catch { $problems += "Couldn't create $DataDir ($($_.Exception.Message)). The share account needs Change permission on the share AND Modify on the folder (SHARE-ACCESS.md, Part 1, step 5)." } }
            else { $problems += "No data folder - the scripts have nowhere to write." }
        }
    }
    if ((Test-Path -LiteralPath $DataDir) -and -not $problems) {
        $probe = Join-Path $DataDir "_writetest_$($env:COMPUTERNAME).txt"
        try {
            'test' | Out-File -LiteralPath $probe -ErrorAction Stop
            if ((Get-Content -LiteralPath $probe -ErrorAction Stop) -ne 'test') { throw 'read back something different' }
            Remove-Item -LiteralPath $probe -Force
        } catch { $problems += "Can read the share but can't write to $DataDir ($($_.Exception.Message)). Usually the share permission is still Read: SHARE-ACCESS.md, Troubleshooting, 'Logged in fine, writes are denied'." }
    }
}
if ($problems) {
    $problems | ForEach-Object { Write-Host "  FAILED: $_" -ForegroundColor Red }
    Write-Host "`nThe PC can't use the shared folder yet, so nothing was set up. Fix the above and run this again." -ForegroundColor Red
    Pause-Exit 1
}
Write-Host "  OK: the share answers, and this PC can read and write $DataDir"
$script:FpTermCache = $null; Reset-ShareCheck

# ---------- -Check: only look ----------
if ($Check) {
    Write-Host "`nStart-up stub on this PC ($((Get-FpLocalDir 'startup'))):"
    $st = Get-FpStartupStatus $ToolsDir
    foreach ($k in $st.Keys) {
        $v = $st[$k]
        $state = if (-not $v.Local) { 'MISSING on this PC - run Setup-Terminal.ps1' } elseif ($v.Local -ne $v.Share) { "BEHIND (this PC $($v.Local), share $($v.Share)) - run Setup-Terminal.ps1 -RecordOnly" } else { "up to date (version $($v.Local))" }
        Write-Host "  $k : $state"
    }
    Write-Host "`nStart at login: $(if (Test-Path $script:FpStartupLink) { 'yes (Startup shortcut)' } else { 'no' });  watchdog task: $(if (Get-ScheduledTask -TaskName $script:FpTaskName -ErrorAction SilentlyContinue) { 'yes' } else { 'no' })"
    $m = $null
    if ([System.Threading.Mutex]::TryOpenExisting('Local\RackLogger', [ref]$m)) { $m.Dispose(); Write-Host "Rack logger: running" } else { Write-Host "Rack logger: not running" }
    $hb = Join-Path $DataDir "rack-logger\heartbeat_$($env:COMPUTERNAME).json"
    if (Test-Path $hb) { $b = Get-Content $hb -Raw | ConvertFrom-Json; Write-Host ("Last heartbeat on the share: {0} ({1})" -f $b.at, $b.status) }
    $ob = @(Get-ChildItem (Get-FpLocalDir 'outbox') -Filter '*.pending' -ErrorAction SilentlyContinue).Count
    Write-Host "Files waiting on this PC to go to the share: $ob"
    $old = [Environment]::GetFolderPath('MyDocuments')
    if (Test-Path (Join-Path $old 'RackLogger.ps1')) { Write-Host "Note: an older RackLogger.ps1 is still in $old. Run the new rack logger with -Migrate (README.md, 'Moving a PC from the older Documents setup')." -ForegroundColor Yellow }
    Pause-Exit 0
}

# ---------- 3. The start-up stub goes on this PC's own drive ----------
$dst = Install-FpStartupFiles $PSScriptRoot
Write-Host "`nStart-up stub copied to this PC's own drive: $dst   (version $(Get-FpStubVersion (Join-Path $dst 'FpStart.ps1')))"

# ---------- 4. What this PC is ----------
Write-Host "Reading this PC's details..."
$os  = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
$cs  = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
$screens = @([System.Windows.Forms.Screen]::AllScreens | ForEach-Object {
    [ordered]@{ name = $_.DeviceName; primary = $_.Primary; width = $_.Bounds.Width; height = $_.Bounds.Height; x = $_.Bounds.X; y = $_.Bounds.Y }
})
$nets = @(Get-NetIPConfiguration -ErrorAction SilentlyContinue | Where-Object { $_.IPv4Address } | ForEach-Object {
    [ordered]@{ adapter = $_.InterfaceAlias; ipv4 = ($_.IPv4Address | ForEach-Object { $_.IPAddress }) -join ', '; mac = (Get-NetAdapter -InterfaceIndex $_.InterfaceIndex -ErrorAction SilentlyContinue).MacAddress }
})
$erpRunning = Get-Process | Where-Object { $_.MainWindowTitle -like '*ProvenSys*' -and $_.Path } | Select-Object -First 1
$excel = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\excel.exe' -ErrorAction SilentlyContinue).'(default)'
$edge  = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe' -ErrorAction SilentlyContinue).'(default)'
$drives = @(Get-PSDrive -PSProvider FileSystem | Where-Object { $_.DisplayRoot } | ForEach-Object { [ordered]@{ letter = $_.Name; path = $_.DisplayRoot } })

$device = [ordered]@{
    pc         = $env:COMPUTERNAME
    windowsUser = $env:USERNAME
    windows    = $(if ($os) { "$($os.Caption) $($os.Version)" } else { '' })
    model      = $(if ($cs) { "$($cs.Manufacturer) $($cs.Model)" } else { '' })
    memoryGB   = $(if ($cs) { [Math]::Round($cs.TotalPhysicalMemory / 1GB, 1) } else { $null })
    screens    = $screens
    network    = $nets
    mappedDrives = $drives
    printers   = @(Get-Printer -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
    erpProgram = $(if ($erpRunning) { $erpRunning.Path } else { '' })
    excel      = [bool]$excel
    edge       = [bool]$edge
    powershell = $PSVersionTable.PSVersion.ToString()
    localRoot  = $localRoot
    startupStubVersion = (Get-FpStubVersion (Join-Path $dst 'FpStart.ps1'))
}
Write-Host ("  {0}: {1} screen(s), {2} printer(s), ERP {3}, Excel {4}" -f $device.pc, $screens.Count, $device.printers.Count,
    $(if ($device.erpProgram) { 'running' } else { 'not running' }), $(if ($device.excel) { 'yes' } else { 'no' }))

# ---------- 5. What this PC does ----------
$old = $null
$oldFile = Join-Path $DataDir "registered\$($env:COMPUTERNAME).json"
if (Test-Path $oldFile) { try { $old = Get-Content $oldFile -Raw | ConvertFrom-Json } catch { } }

$roles = @()
$label = ''; $fpId = ''
if (-not $RecordOnly) {
    Write-Host "`nWhat does this PC do? Type the numbers, separated by commas."
    Write-Host "  1  Operator terminal (the Form Platform in Edge)"
    Write-Host "  2  Rack logger (ERP floor PC: logs racks into the Goal Tracker)"
    Write-Host "  3  Scan PC export (planned - see docs/roadmap/scan-import.md)"
    Write-Host "  4  Outlook mail export (planned, opt-in - see docs/roadmap/terminal-setup.md)"
    $defRoles = if ($old) { ($old.roles -join ',') } else { '' }
    $map = @{ '1' = 'operator-terminal'; '2' = 'rack-logger'; '3' = 'scan-export'; '4' = 'mail-export' }
    while ($true) {
        $roles = @()
        $pick = Ask 'Roles (type the number, e.g. 2 for the rack logger; or "none")' $defRoles
        if ($pick -ieq 'none') { Write-Host "  No role chosen - only the share link and this PC's record will be set up." -ForegroundColor Yellow; break }
        foreach ($n in ($pick -split '[,\s]+')) { if ($map.ContainsKey($n)) { $roles += $map[$n] } elseif ($n -in $map.Values) { $roles += $n } }
        if ($roles.Count -gt 0) { Write-Host "  Roles: $($roles -join ', ')"; break }
        Write-Host "  '$pick' isn't one of the numbers above. Try again (or type none)." -ForegroundColor Yellow
    }
    $label = Ask 'A short name for this PC (e.g. "Line 3 terminal")' $(if ($old) { $old.label } else { '' })
    $fpId  = Ask 'Its Form Platform terminal ID, if it has one (e.g. T05)' $(if ($old) { $old.formPlatformId } else { '' })
} elseif ($old) { $roles = @($old.roles); $label = $old.label; $fpId = $old.formPlatformId }

# ---------- 6. Set up each role (the scripts stay on the share; they run from there) ----------
$results = [ordered]@{}
foreach ($r in $roles) {
    if ($RecordOnly) { break }
    switch ($r) {
        'rack-logger' {
            Write-Host "`n=== Rack logger ==="
            $rl = Join-Path $ToolsDir 'rack-logger\RackLogger.ps1'
            $bad = @()
            # First ask PowerShell whether the scripts are valid. A broken script would otherwise fail silently, step after step.
            $syntax = @()
            foreach ($f in $rl, (Join-Path $ToolsDir 'lib\Fp-Common.ps1'), (Join-Path $ToolsDir 'rack-logger\OpenGoalTracker.ps1')) { $syntax += Get-ParseErrors $f }
            if ($syntax.Count -gt 0) {
                Write-Host "A script on the share has a syntax error, so the rack logger can't be set up. Nothing was changed. Send this to whoever maintains the scripts:" -ForegroundColor Red
                $syntax | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
                $results[$r] = 'FAILED: script syntax error'
                continue
            }
            $docs = [Environment]::GetFolderPath('MyDocuments')
            if (Test-Path (Join-Path $docs 'RackLogger.ps1')) {
                Write-Host "An older rack logger (kept in Documents) is on this PC."
                if ((Ask 'Copy its files to the new places now? Nothing is deleted. (y/n)' 'n') -match '^y') { [void](Run-Child $rl @('-Migrate')) }
            }
            Write-Host "Step 1 of 3: the ERP login the logger uses to restart its hidden ERP copy (kept on THIS PC only)."
            if ((Run-Child $rl @('-SetErpLogin')) -ne 0) { $bad += 'ERP login' }
            Write-Host "Step 2 of 3: which warehouses. In the ERP open Warehouse Management, put the Warehouses tab in front and click once inside the list."
            Read-Host 'Press Enter when that list is showing'
            if ((Run-Child $rl @('-Setup')) -ne 0) { $bad += 'warehouses' }
            if ($bad.Count -eq 0) {
                Write-Host "Step 3 of 3: install (starts at Windows login and every 5 minutes if stopped, from the shared folder)."
                if ((Run-Child $rl @('-Install')) -ne 0) { $bad += 'install' }
            } else { Write-Host "Skipping the install because an earlier step didn't finish." -ForegroundColor Yellow }
            if ($bad.Count -gt 0) {
                Write-Host "`nNOT SET UP: $($bad -join ', ') did not finish. Read the messages above, fix the cause, and run Setup again (it is safe to repeat)." -ForegroundColor Red
                $results[$r] = "FAILED: $($bad -join ', ')"
            } else { $results[$r] = 'set up' }
        }
        'operator-terminal' { Write-Host "`nOperator terminal: open the Form Platform in Edge on this PC; it registers itself in the app (Admin lists it)."; $results[$r] = 'nothing to install' }
        default { Write-Host "`n$r is planned but not built yet - recorded only."; $results[$r] = 'planned' }
    }
}

# ---------- 7. Save the record (on the share) ----------
$record = [ordered]@{
    v = 1; pc = $env:COMPUTERNAME; label = $label; formPlatformId = $fpId; roles = $roles; roleSetup = $results
    setupAt = (Get-Date).ToString('o'); setupBy = $env:USERNAME; setupScript = $ScriptVersion; device = $device
}
$json = $record | ConvertTo-Json -Depth 6
$line = $record | ConvertTo-Json -Depth 6 -Compress
$script:FpTermCache = $null; Reset-ShareCheck
$ok = (Write-FpDataFile "registered\$($env:COMPUTERNAME).json" $json)
if ($ok) { Add-FpDataLines -Rel "registered\$($env:COMPUTERNAME).history.jsonl" -Lines @($line) }   # if this one can't be sent now it waits in the outbox
if ($ok) {
    Write-Host "`nSaved this PC's record to $(Join-Path $DataDir 'registered')."
} else {
    $alt = Join-Path (Get-FpLocalDir 'state') "terminal-record_$($env:COMPUTERNAME).json"
    Set-Content $alt $json -Encoding UTF8
    Write-Host "`nCouldn't write the record to the share just now. It was saved on this PC in $alt - copy it into the 'registered' folder inside $DataDir." -ForegroundColor Yellow
}
if (-not $RecordOnly -and $roles.Count -eq 0) { Write-Host "`nNOTE: no role was set up on this PC. Run Setup again and choose a role to set up the rack logger." -ForegroundColor Yellow }
Write-Host "`nDone. To see this PC's state later (changes nothing):  powershell -ExecutionPolicy Bypass -File `"$($ToolsDir)\Setup-Terminal.ps1`" -Check"
Pause-Exit 0
