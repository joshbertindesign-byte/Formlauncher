# W/S watcher: finds ERP parts whose NAME carries weatherstripping (W/S) and keeps the catalogue GoalTracker\ws-catalogue.json.
# Read-only on the ERP (saved connection of this Windows user). Run by the 5-minute watchdog (Check-TrackerFeed.ps1) at most once an hour; safe by hand:
#   .\Watch-WsParts.ps1 [-DataDir D] [-Force]
#   .\Watch-WsParts.ps1 -Decide "803-GRY W/S" -Type "Gray W/S" [-Past yes|no]     record the owner's decision (status confirmed; -Type None = explicitly no W/S)
#   .\Watch-WsParts.ps1 -Decide "RV01502-02-WS" -Reject                              owner says this is NOT a W/S designation
# Rules: the watcher only ever ADDS candidates and refreshes ERP facts (active, class). It never changes an owner decision.
# Output: ws-catalogue.json (parts + "bifurcate" families), ws-watch-status.json, ws-watch-log.txt. Plant data: never commit.
param([string]$DataDir = '', [switch]$Force, [string]$Decide, [string]$Type, [string]$Past, [switch]$Reject, [int]$EveryMinutes = 60)
Set-StrictMode -Off
$ErrorActionPreference = 'Stop'
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
# Plant settings come from plant.json next to this script on the host: never from the code, never in the public release.
$plant = $null; $pf = Join-Path $Here 'plant.json'; if (Test-Path -LiteralPath $pf) { $plant = Get-Content -LiteralPath $pf -Raw | ConvertFrom-Json }
if (-not $DataDir) { if ($plant -and $plant.dataDir) { $DataDir = [string]$plant.dataDir } else { throw 'Plant data folder is missing: pass -DataDir or put it in plant.json beside this script.' } }
$catFile = Join-Path $DataDir 'ws-catalogue.json'; $stFile = Join-Path $DataDir 'ws-watch-status.json'; $logFile = Join-Path $DataDir 'ws-watch-log.txt'
$TYPES = @('White W/S', 'Gray W/S', 'Black W/S', 'None')
function Say([string]$m) { Add-Content -LiteralPath $logFile -Value ('{0}  {1}' -f (Get-Date).ToString('s'), $m) -Encoding UTF8 }
function Save-Json($o, [string]$p) { $tmp = "$p.tmp"; [IO.File]::WriteAllText($tmp, ($o | ConvertTo-Json -Depth 8 -Compress), (New-Object Text.UTF8Encoding($false))); Move-Item -LiteralPath $tmp -Destination $p -Force }
function Read-Json([string]$p) { if (-not (Test-Path -LiteralPath $p)) { return $null }; try { Get-Content -LiteralPath $p -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $null } }

# --- what a part name says ---------------------------------------------------------------
# 'ws' = name says it has W/S, 'no-ws' = name says it has none, 'item' = the weatherstripping material itself (not a profile)
function Get-Kind([string]$n) {
  $u = $n.ToUpperInvariant()
  if ($u -match 'WEATHER\s*-?STRIP') { return 'item' }
  if ($u -match '(^|[-\s_/])NO[-\s_]?W/?S($|[-\s_])') { return 'no-ws' }
  if ($u -match '(^|[-\s_/])W/?S($|[-\s_])') { return 'ws' }
  $null
}
function Get-Suggest([string]$n) {
  $u = $n.ToUpperInvariant()
  if ($u -match '(GRY|GRAY|GREY)[-\s_]W/?S') { return 'Gray W/S' }
  if ($u -match '(BLK|BLACK)[-\s_]W/?S') { return 'Black W/S' }
  if ($u -match '(WHT|WHITE)[-\s_]W/?S') { return 'White W/S' }
  $null
}
# the part name with the W/S wording taken off: 803-GRY W/S -> 803 ; P012616-WH-NO WS -> P012616-WH
function Get-BaseName([string]$n) { ([regex]::Replace($n, '[-\s_]*((GRY|GRAY|GREY|BLK|BLACK|WHT|WHITE)[-\s_]*)?(NO[-\s_]*)?W/?S\s*$', '', 'IgnoreCase')).Trim() }

$cat = Read-Json $catFile
if (-not $cat) { $cat = [pscustomobject]@{ version = 1; checked = ''; parts = @(); bifurcate = @() } }
$byPart = @{}; foreach ($p in @($cat.parts)) { $byPart[[string]$p.part] = $p }

# --- the owner's decision (no ERP needed) --------------------------------------------------
if ($Decide) {
  $p = $byPart[$Decide]; if (-not $p) { throw "Part '$Decide' is not in the catalogue (run the watcher first)." }
  if ($Reject) { $p.status = 'rejected'; $p.type = $null }
  else {
    if ($TYPES -notcontains $Type) { throw "-Type must be one of: $($TYPES -join ', ')" }
    $p.status = 'confirmed'; $p.type = $Type
  }
  if ($Past) { $p.appliesToPast = ($Past -match '^(y|yes|true|1)$') }
  $p.decided = (Get-Date).ToString('s'); Say ("DECIDED {0}: {1} {2} past={3}" -f $Decide, $p.status, $p.type, $p.appliesToPast)
  $skipErp = $true
} else { $skipErp = $false }

if (-not $skipErp) {
  if (-not $Force) { $last = Read-Json $stFile; if ($last -and $last.checked -and ((Get-Date) - [datetime]::Parse($last.checked)).TotalMinutes -lt $EveryMinutes -and $last.ok) { exit 0 } }
  try {
    $erpFile = Join-Path (Split-Path -Parent $Here) 'config\erp-connection.xml'; if (-not (Test-Path -LiteralPath $erpFile)) { $erpFile = Join-Path $env:LOCALAPPDATA 'FpErp\connection.xml' }
    $c = Import-Clixml -LiteralPath $erpFile
    $b = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
    $b['Data Source'] = $c.Server; $b['Connect Timeout'] = 15; $b['Application Name'] = 'FP-WsWatcher'
    if ($c.Database) { $b['Initial Catalog'] = $c.Database }; if ($c.TrustCert) { $b['TrustServerCertificate'] = $true }
    if ($c.Windows) { $b['Integrated Security'] = $true } else { $b['User ID'] = $c.User; $b['Password'] = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($c.Password)) }
    $cn = New-Object System.Data.SqlClient.SqlConnection($b.ConnectionString); $cn.Open()
    $cmd = $cn.CreateCommand(); $cmd.CommandTimeout = 60
    $cmd.CommandText = 'SELECT a.Number, a.active, a.ArtClass_ID FROM Articles a'
    $t = New-Object System.Data.DataTable; (New-Object System.Data.SqlClient.SqlDataAdapter($cmd)).Fill($t) | Out-Null; $cn.Close()
  } catch {
    Save-Json ([pscustomobject]@{ checked = (Get-Date).ToString('s'); ok = $false; error = $_.Exception.Message; candidates = $null; newSinceLast = 0 }) $stFile
    Say ('ERP query failed: ' + $_.Exception.Message); exit 0
  }
  $now = (Get-Date).ToString('s'); $all = @{}; $new = 0
  foreach ($r in $t.Rows) { $all[[string]$r['Number']] = $r }
  foreach ($num in $all.Keys) {
    $kind = Get-Kind $num; if (-not $kind) { continue }
    $r = $all[$num]; $p = $byPart[$num]
    if (-not $p) {
      $p = [pscustomobject]@{ part = $num; kind = $kind; suggested = (Get-Suggest $num); plain = $null; status = 'candidate'; type = $null; decided = $null; appliesToPast = $null; erpActive = [bool]$r['active']; artClass = [int]$r['ArtClass_ID']; firstSeen = $now; lastSeen = $now }
      $byPart[$num] = $p; $new++; Say "NEW candidate: $num ($kind)"
    }
    $p.erpActive = [bool]$r['active']; $p.artClass = [int]$r['ArtClass_ID']; $p.lastSeen = $now
    $base = Get-BaseName $num; $p.plain = $(if ($base -and $base -ne $num -and $all.ContainsKey($base)) { $base } else { $null })
  }
  foreach ($p in $byPart.Values) { if (-not $all.ContainsKey([string]$p.part)) { $p.erpActive = $false; if (-not $p.PSObject.Properties['gone']) { $p | Add-Member gone $true } } }
}

# --- families to bifurcate: the plain part and every W/S-named variant of it ----------------
$fam = @{}
foreach ($p in $byPart.Values) {
  if ($p.status -eq 'rejected' -or $p.kind -eq 'item') { continue }
  $base = Get-BaseName ([string]$p.part); if (-not $base) { continue }
  if (-not $fam.ContainsKey($base)) { $fam[$base] = @() }
  $fam[$base] += [pscustomobject]@{ part = [string]$p.part; ws = $(if ($p.status -eq 'confirmed') { $p.type } else { 'unconfirmed' }) }
  if ($p.plain -and -not (@($fam[$base]) | Where-Object { $_.part -eq [string]$p.plain })) { $fam[$base] += [pscustomobject]@{ part = [string]$p.plain; ws = 'not stated' } }
}
$bif = @(); foreach ($k in ($fam.Keys | Sort-Object)) { $bif += [pscustomobject]@{ base = $k; variants = @($fam[$k] | Sort-Object part); note = 'the base part itself says nothing about W/S; treat it separately from the W/S-named variants' } }
$parts = @($byPart.Values | Sort-Object part)
$cat = [pscustomobject]@{ version = 1; checked = (Get-Date).ToString('s'); parts = $parts; bifurcate = $bif }
Save-Json $cat $catFile
$undecided = @($parts | Where-Object { $_.status -eq 'candidate' }).Count
if (-not $skipErp) { Save-Json ([pscustomobject]@{ checked = (Get-Date).ToString('s'); ok = $true; error = $null; candidates = $undecided; newSinceLast = $new; parts = $parts.Count }) $stFile }
"{0} W/S-named parts, {1} waiting for the owner, {2} new" -f $parts.Count, $undecided, $new
