# Weekly goal tracker (proof of concept): reads the last days of racks booked into a production location from the ERP (SELECT only),
# counts them against goals from goals.json using the frozen profile snapshot, writes one self-contained web page and opens it in an app-style window.
#   .\Build-GoalTracker.ps1                      build once and open the window
#   .\Build-GoalTracker.ps1 -Watch               keep rebuilding every 5 minutes (the open page reloads itself)
#   .\Build-GoalTracker.ps1 -NoOpen              build the page only
# Needs: the saved ERP connection (ERP-Explorer.ps1 option 1, same Windows user on this PC), the snapshot made by Export-Profiles.ps1,
# and goals.json in the data folder. Plant data (goals, snapshot, output page) lives in the data folder, never in the repository.
param(
  [string]$DataDir = 'C:\BavarianApps\GoalTracker',
  [string]$Snapshot = 'C:\BavarianApps\ErpSnapshot\erp-profiles.json',
  [string]$Location = 'Production Abilene',
  [int]$Days = 7,
  [switch]$NoOpen, [switch]$Watch, [int]$EveryMinutes = 5
)
Set-StrictMode -Off
$ErrorActionPreference = 'Stop'
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Template = Join-Path $Here 'goal-tracker.template.html'
$GoalsFile = Join-Path $DataDir 'goals.json'
$OutFile = Join-Path $DataDir 'goal-tracker.html'
$ConnFile = Join-Path $env:LOCALAPPDATA 'FpErp\connection.xml'
$utf8 = New-Object System.Text.UTF8Encoding($false)
foreach ($f in $Template, $GoalsFile, $Snapshot, $ConnFile) { if (-not (Test-Path -LiteralPath $f)) { throw "Missing file: $f" } }
$tz = [TimeZoneInfo]::FindSystemTimeZoneById('Central Standard Time')

function Norm($s) { if ($null -eq $s) { '' } else { ([string]$s).Trim().ToLowerInvariant() } }
function LenInches($code) { if ($code -match '^\s*([\d.]+)\s*"') { [double]$Matches[1] } else { 0 } }
function Open-Erp {
  $c = Import-Clixml -LiteralPath $ConnFile
  $b = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
  $b['Data Source'] = $c.Server; $b['Connect Timeout'] = 10; $b['Application Name'] = 'FP-Goal-Tracker'
  if ($c.Database) { $b['Initial Catalog'] = $c.Database }
  if ($c.TrustCert) { $b['TrustServerCertificate'] = $true }
  if ($c.Windows) { $b['Integrated Security'] = $true }
  else { $b['User ID'] = $c.User; $b['Password'] = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($c.Password)) }
  $cn = New-Object System.Data.SqlClient.SqlConnection($b.ConnectionString); $cn.Open(); $cn
}

function Build-Page {
  $profiles = @{}
  foreach ($p in ([IO.File]::ReadAllText($Snapshot) | ConvertFrom-Json).profiles) { $profiles[(Norm $p.number)] = $p }
  $goalDoc = [IO.File]::ReadAllText($GoalsFile) | ConvertFrom-Json

  # window: midnight (plant local time) $Days-1 days ago until now
  $nowLocal = [TimeZoneInfo]::ConvertTimeFromUtc([DateTime]::UtcNow, $tz)
  $startLocal = $nowLocal.Date.AddDays(-($Days - 1))
  $startUtc = [TimeZoneInfo]::ConvertTimeToUtc([DateTime]::SpecifyKind($startLocal, 'Unspecified'), $tz)

  $sql = @"
WITH first_in AS (
  SELECT c.Warehouse_ID, c.Article_ID, c.EntranceTime,
         ROW_NUMBER() OVER (PARTITION BY c.Warehouse_ID ORDER BY c.EntranceTime) AS rn
  FROM dbo.WarehouseChronicles c
  JOIN dbo.Warehouses loc ON loc.ID_Warehouse = c.StoredInWarehouse_ID
  WHERE loc.WarehouseName = @loc AND c.doomed = 0 AND c.EntranceTime >= @start
)
SELECT w.SerialNr, a.Number, f.EntranceTime, ln.VarArtNo AS Len, cl.VarArtNo AS Col
FROM first_in f
JOIN dbo.Warehouses w ON w.ID_Warehouse = f.Warehouse_ID AND w.doomed = 0 AND w.WarehouseName LIKE '%Virtu%'
JOIN dbo.Articles a ON a.ID_Article = f.Article_ID
LEFT JOIN dbo.WarehouseVirtuShipsCharact ln ON ln.Warehouse_ID = w.ID_Warehouse AND ln.Characteristic_ID = 2
LEFT JOIN dbo.WarehouseVirtuShipsCharact cl ON cl.Warehouse_ID = w.ID_Warehouse AND cl.Characteristic_ID = 3
WHERE f.rn = 1
ORDER BY f.EntranceTime DESC
"@
  $cn = Open-Erp
  try {
    $cmd = $cn.CreateCommand(); $cmd.CommandText = $sql; $cmd.CommandTimeout = 60
    [void]$cmd.Parameters.AddWithValue('@loc', $Location); [void]$cmd.Parameters.AddWithValue('@start', $startUtc)
    $t = New-Object System.Data.DataTable
    [void](New-Object System.Data.SqlClient.SqlDataAdapter($cmd)).Fill($t)
  } finally { $cn.Close() }

  # one object per rack
  $racks = @()
  foreach ($r in $t.Rows) {
    $num = [string]$r.Number; $len = [string]$r.Len; $col = [string]$r.Col
    $p = $profiles[(Norm $num)]
    $colName = $col
    if ($p) { $m = $p.colours | Where-Object { (Norm $_.code) -eq (Norm $col) } | Select-Object -First 1; if ($m -and $m.name) { $colName = [string]$m.name } }
    $pieces = if ($p -and $null -ne $p.piecesPerRack) { [double]$p.piecesPerRack } else { 0 }
    $local = [TimeZoneInfo]::ConvertTimeFromUtc([DateTime]::SpecifyKind([DateTime]$r.EntranceTime, 'Utc'), $tz)
    $racks += [PSCustomObject]@{
      Rack = ([string]$r.SerialNr).Trim(); Number = $num; Name = if ($p) { ([string]$p.labelName).Trim() } else { '' }
      Len = $len; Colour = $colName; Pieces = $pieces; Feet = $pieces * (LenInches $len) / 12; Local = $local
      Key = (Norm $num) + '|' + (Norm $len) + '|' + (Norm $colName)
    }
  }

  # goals
  $goalOut = @(); $matched = @{}
  foreach ($g in $goalDoc.goals) {
    $key = (Norm $g.number) + '|' + (Norm $g.length) + '|' + (Norm $g.colour)
    $p = $profiles[(Norm $g.number)]
    if (-not $p) { Write-Warning "Goal profile not in snapshot: $($g.number)" }
    else {
      if (-not ($p.lengths | Where-Object { (Norm $_.code) -eq (Norm $g.length) })) { Write-Warning "Goal length not offered for $($g.number): $($g.length)" }
      if (-not ($p.colours | Where-Object { (Norm $_.name) -eq (Norm $g.colour) -or (Norm $_.code) -eq (Norm $g.colour) })) { Write-Warning "Goal colour not offered for $($g.number): $($g.colour)" }
    }
    $mine = @($racks | Where-Object { $_.Key -eq $key }); $matched[$key] = $true
    $goalOut += [ordered]@{
      number = [string]$g.number; labelName = if ($p) { ([string]$p.labelName).Trim() } else { '' }; length = [string]$g.length; colour = [string]$g.colour
      target = [double]$g.racksTarget; racks = $mine.Count
      pieces = [double](($mine | Measure-Object Pieces -Sum).Sum); feet = [double](($mine | Measure-Object Feet -Sum).Sum)
    }
  }
  $others = @($racks | Where-Object { -not $matched.ContainsKey($_.Key) })

  $dayList = @()
  for ($i = $Days - 1; $i -ge 0; $i--) {
    $d = $nowLocal.Date.AddDays(-$i)
    $dayList += [ordered]@{ dow = $d.ToString('ddd', [Globalization.CultureInfo]'en-US'); date = $d.ToString('MMM d', [Globalization.CultureInfo]'en-US'); racks = @($racks | Where-Object { $_.Local.Date -eq $d }).Count }
  }
  $us = [Globalization.CultureInfo]'en-US'
  $last = $racks | Select-Object -First 1
  $lastText = $null
  if ($last) { $mins = [int]($nowLocal - $last.Local).TotalMinutes; $lastText = if ($mins -lt 2) { 'just now' } elseif ($mins -lt 90) { "$mins min ago" } elseif ($mins -lt 2880) { '{0} h ago' -f [int]($mins / 60) } else { $last.Local.ToString('MMM d', $us) } }

  $data = [ordered]@{
    title = [string]$goalDoc.title; plant = $Location; sample = [bool]$goalDoc.sample; plantGoal = [double]$goalDoc.plantGoalRacks
    range = [ordered]@{ from = $startLocal.ToString('ddd MMM d', $us); to = $nowLocal.ToString('ddd MMM d', $us) }
    generated = $nowLocal.ToString('MMM d, h:mm tt', $us); lastBooked = $lastText
    totals = [ordered]@{ racks = $racks.Count; pieces = [double](($racks | Measure-Object Pieces -Sum).Sum); feet = [double](($racks | Measure-Object Feet -Sum).Sum) }
    goals = $goalOut
    other = [ordered]@{ racks = $others.Count; pieces = [double](($others | Measure-Object Pieces -Sum).Sum) }
    days = $dayList
    recent = @($racks | Select-Object -First 8 | ForEach-Object { [ordered]@{ rack = $_.Rack; number = $_.Number; length = $_.Len; colour = $_.Colour; time = $_.Local.ToString('ddd h:mm tt', $us) } })
  }
  $json = ($data | ConvertTo-Json -Depth 8 -Compress).Replace('<', '\u003c')
  $html = [IO.File]::ReadAllText($Template, $utf8).Replace('/*DATA*/null', $json)
  [IO.File]::WriteAllText($OutFile, $html, $utf8)
  Write-Output ("Built {0}: {1} racks, {2} goals, {3} racks with no goal." -f $OutFile, $racks.Count, $goalOut.Count, $others.Count)
}

Build-Page
if (-not $NoOpen) {
  $edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
  $url = ([Uri]$OutFile).AbsoluteUri
  if ($edge) { Start-Process -FilePath $edge -ArgumentList "--app=$url", '--window-size=1360,900' } else { Start-Process $OutFile }
}
if ($Watch) { while ($true) { Start-Sleep -Seconds ($EveryMinutes * 60); try { Build-Page } catch { Write-Warning $_.Exception.Message } } }
