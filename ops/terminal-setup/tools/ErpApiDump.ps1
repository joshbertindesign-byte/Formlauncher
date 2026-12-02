<#
  ErpApiDump.ps1 - what can the ERP's own libraries do?   (diagnostic; READ-ONLY: runs no ERP code, opens no database, needs no login)

  The ERP's folder holds its data layer as ordinary .NET libraries (one per kind of record: warehouses, stores, chronicles...). If one of them
  has a simple "get the racks of this warehouse" function, a script could one day ask for them directly, without clicking through screens.
  This tool only READS each library's table of contents (the "metadata": class names, function names and their inputs and outputs) with the .NET
  "reflection only" loader, which does not run any code in the library. It does not connect to the ERP database and does not start the ERP.

  It reports, per library:
    - ROW classes: the properties of a "...Row" class are normally the database columns (for example Serial, EntranceTime, DoomedReason);
    - DATA ACCESS classes: table adapters / managers and their Fill / Get / Load / Find functions (a "GetData()" is the "simple request");
    - other public classes with read-like functions;
    - how many write-like functions exist (Save, Update, Delete, Move, ...). They are only COUNTED here and are never called.

      powershell -ExecutionPolicy Bypass -File "C:\Users\Production1\ErpApiDump.ps1"
      powershell -ExecutionPolicy Bypass -File "...\ErpApiDump.ps1" -Match 'Warehouses_Warehouse','Connection'      (limit to libraries whose file name matches)

  Run it on the terminal where the ERP is installed (it finds the folder from the running ERP, or asks). A summary is printed and copied to the
  clipboard; the full list (every class, function and property) goes to the share's diagnostics folder, or this PC's FormPlatform\logs.
#>
param([string]$Dir = '', [string[]]$Match = @(), [int]$MaxSummaryLines = 500)

if (-not $Dir) { $p = (Get-Process ERP -ErrorAction SilentlyContinue | Select-Object -First 1).Path; if ($p) { $Dir = Split-Path $p } }
if (-not $Dir -or -not (Test-Path -LiteralPath $Dir)) { $Dir = (Read-Host 'ERP folder (for example C:\ERP\ERP)').Trim('"') }
if (-not (Test-Path -LiteralPath $Dir)) { Write-Host "No such folder: $Dir" -ForegroundColor Red; exit 1 }
$global:ErpApiDir = $Dir

if ($Match.Count -eq 0) {
    $Match = @(
        '^Provensys\.ERP\.BusinessLogic\.Warehouses\.(Warehouses|Warehouses_Warehouse|Warehouses2|WarehouseChronicles|WarehouseInOuts|WarehouseAmounts|StockReceipts|StockReceiptItems|LabelChronicles|Globals)\.dll$',
        '^Provensys\.ERP\.BusinessLogic\.Stores\.(Stores|Store_In_Out|Globals)\.dll$',
        '^Provensys\.ERP\.BusinessLogic\.(Connection|BaseBusinessLogic|Globals|Interfaces)\.dll$',
        '^Provensys\.ERP\.SoftwareConfiguration\.dll$'
    )
}

# Dependencies are looked up in the ERP folder first, then in Windows' own libraries (all in the "reflection only" context: nothing runs).
$handler = [System.ResolveEventHandler]{
    param($s, $e)
    try {
        $n = New-Object System.Reflection.AssemblyName($e.Name)
        $f = Join-Path $global:ErpApiDir ($n.Name + '.dll')
        if (Test-Path -LiteralPath $f) { return [System.Reflection.Assembly]::ReflectionOnlyLoadFrom($f) }
        return [System.Reflection.Assembly]::ReflectionOnlyLoad($e.Name)
    } catch { return $null }
}
[AppDomain]::CurrentDomain.add_ReflectionOnlyAssemblyResolve($handler)

$report = New-Object System.Collections.Generic.List[string]
$sum    = New-Object System.Collections.Generic.List[string]
function Rep([string]$s) { [void]$report.Add($s) }
function Sum([string]$s, [string]$colour = 'Gray') { [void]$report.Add($s); if ($sum.Count -lt $MaxSummaryLines) { [void]$sum.Add($s) }; Write-Host $s -ForegroundColor $colour }
function Short($t) { try { return ([string]$t -replace '(?<![\w.])(?:[A-Za-z_]\w*\.)+(?=[A-Za-z_])', '') } catch { return '?' } }
function Ret($m) { try { return (Short $m.ReturnType) } catch { return '?' } }
function Param-List($m) {
    try { return (($m.GetParameters() | ForEach-Object { '{0} {1}' -f (Short $_.ParameterType), $_.Name }) -join ', ') } catch { return '?' }
}
$readRx  = '^(Get|Load|Find|Read|Select|Fetch|Query|Search|List|Count|Exists|Fill|Open|Is|Has)'
$writeRx = '^(Save|Update|Insert|Delete|Remove|Create|Add|Set|Write|Post|Book|Move|Doom|Confirm|Execute|Process|Import|Clear|Reset|Store|Print|Send)'
$flags = [System.Reflection.BindingFlags]'Public,Instance,Static,DeclaredOnly'

Sum "ErpApiDump on $env:COMPUTERNAME at $((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))   folder: $Dir" 'Cyan'
Sum "Reads library metadata only. No ERP code is run, no database is opened, nothing is changed." 'DarkGray'
$dlls = @(Get-ChildItem -LiteralPath $Dir -Filter '*.dll' -File -ErrorAction SilentlyContinue | Sort-Object Name | Where-Object { $n = $_.Name; @($Match | Where-Object { $n -match $_ }).Count -gt 0 })
Sum "Libraries selected: $($dlls.Count)" 'Cyan'
if ($dlls.Count -eq 0) { Sum "No library file name matched. (Use -Match with part of a name, e.g. -Match 'Warehouses_Warehouse')." 'Yellow' }

foreach ($f in $dlls) {
    $asm = $null
    try { $asm = [System.Reflection.Assembly]::ReflectionOnlyLoadFrom($f.FullName) } catch { Sum "`n=== $($f.Name): could not be opened ($($_.Exception.Message))" 'Yellow'; continue }
    $types = @(); $loadErr = @()
    try { $types = @($asm.GetTypes()) }
    catch [System.Reflection.ReflectionTypeLoadException] { $types = @($_.Exception.Types | Where-Object { $_ }); $loadErr = @($_.Exception.LoaderExceptions | ForEach-Object { $_.Message } | Select-Object -Unique -First 3) }
    catch { $loadErr = @($_.Exception.Message) }
    $pub = @($types | Where-Object { $_.IsPublic -or $_.IsNestedPublic })
    Sum ("`n=== {0}  v{1}  ({2} public type(s))" -f $f.Name, $asm.GetName().Version, $pub.Count) 'Cyan'
    foreach ($le in $loadErr) { Sum "    (some types could not be read: $le)" 'Yellow' }
    Rep ""; Rep "##### $($f.Name)"

    $rowClasses = New-Object System.Collections.Generic.List[string]
    $access = New-Object System.Collections.Generic.List[string]
    $others = New-Object System.Collections.Generic.List[string]
    $nRead = 0; $nWrite = 0
    foreach ($t in $pub) {
        $kind = if ($t.IsEnum) { 'enum' } elseif ($t.IsInterface) { 'interface' } elseif ($t.IsValueType) { 'struct' } else { 'class' }
        $base = ''; try { if ($t.BaseType) { $base = Short $t.BaseType } } catch { }
        Rep ("{0} {1}   (base: {2})" -f $kind, (Short $t), $base)
        $mlines = New-Object System.Collections.Generic.List[string]
        $readM = New-Object System.Collections.Generic.List[string]
        try {
            foreach ($m in @($t.GetMethods($flags))) {
                try {
                    if ($m.IsSpecialName) { continue }
                    $isRead = ($m.Name -match $readRx); $isWrite = ($m.Name -match $writeRx)
                    if ($isRead) { $nRead++ } elseif ($isWrite) { $nWrite++ }
                    $sig = '{0}{1} {2}({3})' -f $(if ($m.IsStatic) { 'static ' } else { '' }), (Ret $m), $m.Name, (Param-List $m)
                    Rep ("    method{0}: {1}" -f $(if ($isRead) { ' [read]' } elseif ($isWrite) { ' [WRITE]' } else { '' }), $sig)
                    if ($isRead) { [void]$readM.Add($sig) }
                } catch { Rep "    (a function could not be read: $($_.Exception.Message))" }
            }
        } catch { Rep "    (methods could not be read: $($_.Exception.Message))" }
        $props = @()
        try { $props = @($t.GetProperties($flags) | ForEach-Object { '{0}: {1}' -f $_.Name, (Short $_.PropertyType) }) } catch { }
        foreach ($pr in $props) { Rep "    property: $pr" }
        $isRow = ($t.Name -match 'Row$') -or ($base -eq 'DataRow')
        if ($isRow -and $props.Count) { [void]$rowClasses.Add(("    {0}: {1}" -f $t.Name, (($props | ForEach-Object { ($_ -split ':')[0] } | Select-Object -First 45) -join ', '))) }
        elseif ($readM.Count -gt 0) {
            $line = "    {0}: {1}" -f $t.Name, (($readM | Select-Object -First 6) -join ';  ')
            if ($t.Name -match 'Adapter|Provider|Repository|Manager|Dao|Loader|Reader|Service|Logic|Helper|Factory|Collection') { [void]$access.Add($line) } else { [void]$others.Add($line) }
        }
    }
    Sum "  ROW classes (their properties are normally the database columns):" 'White'
    if ($rowClasses.Count) { foreach ($l in ($rowClasses | Select-Object -First 12)) { Sum $l } } else { Sum "    (none)" }
    Sum "  DATA ACCESS classes (Fill / Get / Load / Find functions):" 'White'
    if ($access.Count) { foreach ($l in ($access | Select-Object -First 15)) { Sum $l } } else { Sum "    (none)" }
    Sum "  Other public classes with read-like functions (first 15):" 'White'
    if ($others.Count) { foreach ($l in ($others | Select-Object -First 15)) { Sum $l } } else { Sum "    (none)" }
    Sum ("  Counts: {0} read-like and {1} write-like public functions. The write-like ones are never called by this tool." -f $nRead, $nWrite) 'DarkGray'
}

$dirOut = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'FormPlatform\logs'
try { . (Join-Path $PSScriptRoot '..\lib\Fp-Common.ps1'); if (Test-ShareUp) { $dirOut = Join-FpData "diagnostics\$($env:COMPUTERNAME)" } } catch { }
if (-not (Test-Path -LiteralPath $dirOut)) { New-Item -ItemType Directory -Path $dirOut -Force | Out-Null }
$path = Join-Path $dirOut ("ErpApiDump_{0}.txt" -f (Get-Date).ToString('yyyyMMdd-HHmmss'))
$report | Set-Content -LiteralPath $path -Encoding UTF8
try { ($sum -join "`r`n") | Set-Clipboard; $clip = 'The summary is copied to the clipboard: paste it into the chat with Ctrl+V.' } catch { $clip = 'Copy the summary from the screen.' }
Write-Host "`nFull list ($($report.Count) lines): $path" -ForegroundColor Green
Write-Host $clip -ForegroundColor Green
