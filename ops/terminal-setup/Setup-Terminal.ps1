<#
  Setup-Terminal.ps1 - DRAFT (version 0.1, not yet run on a real terminal).

  One script an admin runs on each floor PC to set it up for its job and record what the PC is.
  It never needs Administrator rights, and it changes nothing in the ERP.

  What it does:
    1. Records the PC's details: name, Windows user, Windows version, screens and their sizes, memory,
       network addresses, printers, and whether the ERP, Excel and Edge are on it.
    2. Asks which jobs ("roles") this PC does - one or several.
    3. For each role, copies that role's files from this folder onto the PC and starts its own setup
       (for the rack logger: save the ERP login, pick the warehouses, install).
    4. Writes the record to  registered\<PC name>.json  next to this script, and adds a line to
       registered\<PC name>.history.jsonl  so every re-setup is kept. If that folder can't be reached
       (for example the ERP floor PC, which is on a different network), the record goes to Documents
       and the admin copies it across.

  Run it from a NORMAL (not Administrator) PowerShell window:
      powershell -ExecutionPolicy Bypass -File "<this folder>\Setup-Terminal.ps1"
#>
param([switch]$RecordOnly)    # -RecordOnly: just refresh the PC's record, change nothing else

$ScriptVersion = '0.1-draft'
$Here      = $PSScriptRoot
$RegDir    = Join-Path $Here 'registered'
$Docs      = [Environment]::GetFolderPath('MyDocuments')
Add-Type -AssemblyName System.Windows.Forms

function Ask($q, $default = '') {
    $a = (Read-Host ($(if ($default) { "$q [Enter = $default]" } else { $q }))).Trim()
    if ($a) { $a } else { $default }
}

if ((New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole('Administrators')) {
    Write-Host "This window is 'Run as administrator'. Close it and use a normal PowerShell window: the rack logger can't reach Excel from an administrator window." -ForegroundColor Yellow
    exit 1
}

# ---------- 1. What this PC is ----------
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
}
Write-Host ("  {0}: {1} screen(s), {2} printer(s), ERP {3}, Excel {4}" -f $device.pc, $screens.Count, $device.printers.Count,
    $(if ($device.erpProgram) { 'running' } else { 'not running' }), $(if ($device.excel) { 'yes' } else { 'no' }))

# ---------- 2. What this PC does ----------
$old = $null
$oldFile = Join-Path $RegDir "$($env:COMPUTERNAME).json"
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
    $pick = Ask 'Roles' $defRoles
    $map = @{ '1' = 'operator-terminal'; '2' = 'rack-logger'; '3' = 'scan-export'; '4' = 'mail-export' }
    foreach ($n in ($pick -split '[,\s]+')) { if ($map.ContainsKey($n)) { $roles += $map[$n] } elseif ($n -in $map.Values) { $roles += $n } }
    $label = Ask 'A short name for this PC (e.g. "Line 3 terminal")' $(if ($old) { $old.label } else { '' })
    $fpId  = Ask 'Its Form Platform terminal ID, if it has one (e.g. T05)' $(if ($old) { $old.formPlatformId } else { '' })
} elseif ($old) { $roles = @($old.roles); $label = $old.label; $fpId = $old.formPlatformId }

# ---------- 3. Set up each role ----------
$results = [ordered]@{}
foreach ($r in $roles) {
    if ($RecordOnly) { break }
    switch ($r) {
        'rack-logger' {
            Write-Host "`n=== Rack logger ==="
            $src = Join-Path $Here 'rack-logger'
            foreach ($f in 'RackLogger.ps1', 'OpenGoalTracker.ps1', 'OpenGoalTracker.vbs') {
                Copy-Item (Join-Path $src $f) (Join-Path $Docs $f) -Force
                Unblock-File (Join-Path $Docs $f) -ErrorAction SilentlyContinue
            }
            Write-Host "Copied the rack logger into $Docs."
            $rl = Join-Path $Docs 'RackLogger.ps1'
            Write-Host "Step 1 of 3: the ERP login the logger uses to restart its hidden ERP copy."
            & $rl -SetErpLogin
            Write-Host "Step 2 of 3: which warehouses. In the ERP open Warehouse Management, put the Warehouses tab in front and click once inside the list."
            Read-Host 'Press Enter when that list is showing'
            & $rl -Setup
            Write-Host "Step 3 of 3: install (starts at Windows login, watchdog every 5 minutes)."
            & $rl -Install
            $results[$r] = 'set up'
        }
        'operator-terminal' { Write-Host "`nOperator terminal: open the Form Platform in Edge on this PC; it registers itself in the app (Admin lists it)."; $results[$r] = 'nothing to install' }
        default { Write-Host "`n$r is planned but not built yet - recorded only."; $results[$r] = 'planned' }
    }
}

# ---------- 4. Save the record ----------
$record = [ordered]@{
    v = 1; pc = $env:COMPUTERNAME; label = $label; formPlatformId = $fpId; roles = $roles; roleSetup = $results
    setupAt = (Get-Date).ToString('o'); setupBy = $env:USERNAME; setupScript = $ScriptVersion; device = $device
}
$json = $record | ConvertTo-Json -Depth 6
$line = $record | ConvertTo-Json -Depth 6 -Compress
try {
    if (-not (Test-Path $RegDir)) { New-Item -ItemType Directory -Path $RegDir -ErrorAction Stop | Out-Null }
    Set-Content (Join-Path $RegDir "$($env:COMPUTERNAME).json") $json -Encoding UTF8 -ErrorAction Stop
    Add-Content (Join-Path $RegDir "$($env:COMPUTERNAME).history.jsonl") $line -Encoding UTF8 -ErrorAction Stop
    Write-Host "`nSaved this PC's record to $RegDir."
} catch {
    $alt = Join-Path $Docs "terminal-record_$($env:COMPUTERNAME).json"
    Set-Content $alt $json -Encoding UTF8
    Write-Host "`nCouldn't write to $RegDir ($($_.Exception.Message)). The record was saved to $alt - copy it into the 'registered' folder on the shared drive." -ForegroundColor Yellow
}
