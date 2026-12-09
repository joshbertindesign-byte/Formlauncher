# ERP feed + two trackers (proof of concept). Runs on the host PC; READ-ONLY on the ERP (one SELECT per cycle, every 10 s by default).
#   Tracker 1 "Goal Tracker"    : current rack + racks in Production with goal progress; tabs Doomed / Unassigned / Finished Goods
#   Tracker 2 "Weekly Schedule" : Lines 1-9 by weekday, racks made against the plan, which lines are running
# Each cycle it asks the ERP for this plant's racks since the start of the week, then writes (in the data folder):
#   erp-feed.json (the racks, for anything else to read), tracker-goals.html, tracker-schedule.html, feed-status.json
# The pages carry their numbers inside and reload themselves; if this script stops, they warn that the data is old.
#   .\Update-Trackers.ps1                 one build, open both windows
#   .\Update-Trackers.ps1 -Watch          keep going every 10 s (one copy only), open both windows once
#   .\Update-Trackers.ps1 -Watch -Open None   same, no windows (for the host's start-up task: the windows run on the terminals)
# Needs: the saved ERP connection (ERP-Explorer.ps1 option 1, same Windows user on this PC), the profile snapshot (Export-Profiles.ps1),
# goals.json and schedule.json in the data folder. Plant data (goals, schedule, snapshot, pages) stays in the data folder, never the repo.
param(
  [string]$DataDir = '',
  [string]$Snapshot = '',
  [string]$DataForms = '',
  [string]$Location = '',
  [string]$FinishedGoods = '',
  [ValidateSet('Both', 'Goals', 'Schedule', 'None')][string]$Open = 'Both',
  [switch]$Watch, [int]$EverySeconds = 10, [double]$ActiveHours = 4, [int]$LineCount = 9, [int]$CurrentMinutes = 20
)
Set-StrictMode -Off
$ErrorActionPreference = 'Stop'
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
# Plant settings (folders, warehouse names) come from plant.json next to this script on the host: never from the code, never in the public release.
$plant = $null; $pf = Join-Path $Here 'plant.json'; if (Test-Path -LiteralPath $pf) { $plant = Get-Content -LiteralPath $pf -Raw | ConvertFrom-Json }
function Plant($name, $given) { if ($given) { return $given }; if ($plant -and $plant.$name) { return [string]$plant.$name }; throw "Setting '$name' is missing: pass it as an option or put it in plant.json next to this script (see plant.example.json)." }
$DataDir = Plant 'dataDir' $DataDir; $Snapshot = Plant 'snapshot' $Snapshot; $DataForms = Plant 'dataForms' $DataForms; $Location = Plant 'location' $Location; $FinishedGoods = Plant 'finishedGoods' $FinishedGoods
$utf8 = New-Object System.Text.UTF8Encoding($false)
$us = [Globalization.CultureInfo]'en-US'
$tz = [TimeZoneInfo]::FindSystemTimeZoneById('Central Standard Time')
$ConnFile = Join-Path (Split-Path -Parent $Here) 'config\erp-connection.xml'; if (-not (Test-Path -LiteralPath $ConnFile)) { $legacy = Join-Path $env:LOCALAPPDATA 'FpErp\connection.xml'; if (Test-Path -LiteralPath $legacy) { $ConnFile = $legacy } }   # one install root: config\ next to feed\; the old per-user spot still works until Setup moves it
$GoalsFile = Join-Path $DataDir 'goals.json'; $SchedFile = Join-Path $DataDir 'schedule.json'
foreach ($f in $Snapshot, $GoalsFile, $SchedFile, $ConnFile, (Join-Path $Here 'tracker.css'), (Join-Path $Here 'tracker-common.js'), (Join-Path $Here 'tracker-goals.template.html'), (Join-Path $Here 'tracker-schedule.template.html')) {
  if (-not (Test-Path -LiteralPath $f)) { throw "Missing file: $f" }
}

function Norm($s) { if ($null -eq $s) { '' } else { ([string]$s).Trim().ToLowerInvariant() } }
function LenInches($code) { if ($code -match '^\s*([\d.]+)\s*"') { [double]$Matches[1] } else { 0 } }
function Write-Atomic($path, $text) { $tmp = $path + '.tmp'; [IO.File]::WriteAllText($tmp, $text, $utf8); Move-Item -LiteralPath $tmp -Destination $path -Force }
function Log($m) {
  $f = Join-Path $DataDir 'feed-log.txt'
  Add-Content -LiteralPath $f -Value ('{0}  {1}' -f (Get-Date).ToString('s'), $m) -Encoding UTF8
  if ((Get-Item -LiteralPath $f).Length -gt 200KB) { Get-Content -LiteralPath $f -Tail 300 | Set-Content -LiteralPath ($f + '.tmp') -Encoding UTF8; Move-Item ($f + '.tmp') $f -Force }
}
# files that rarely change are read once, and again only when their timestamp moves (a 10 s cycle must stay cheap)
$script:cache = @{}
function Cached($path, [scriptblock]$load) {
  $t = (Get-Item -LiteralPath $path).LastWriteTimeUtc.Ticks
  $c = $script:cache[$path]
  if (-not $c -or $c.t -ne $t) { $c = @{ t = $t; v = (& $load $path) }; $script:cache[$path] = $c }
  $c.v
}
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
function Page($templateName, $data) {
  $css = Cached (Join-Path $Here 'tracker.css') { param($p) [IO.File]::ReadAllText($p, $utf8) }
  $common = Cached (Join-Path $Here 'tracker-common.js') { param($p) [IO.File]::ReadAllText($p, $utf8) }
  $tpl = Cached (Join-Path $Here $templateName) { param($p) [IO.File]::ReadAllText($p, $utf8) }
  $json = ($data | ConvertTo-Json -Depth 10 -Compress).Replace('<', '\u003c')
  $tpl.Replace('/*CSS*/', $css).Replace('/*COMMON*/', $common).Replace('/*DATA*/null', $json)
}

# Operator / Line / Notes typed on the trackers: platform-format entries in <DataForms>\data\rack-notes\<date>\<terminal>.jsonl.
# The newest committed entry per rack wins. Returns serial -> @{ operator; line; notes; at; by }. Files already read are not read again.
$script:noteFiles = @{}
function Read-RackNotes {
  $root = Join-Path $DataForms 'data\rack-notes'
  if (-not (Test-Path -LiteralPath $root)) { return @{} }
  foreach ($f in Get-ChildItem -LiteralPath $root -Recurse -Filter *.jsonl -ErrorAction SilentlyContinue) {
    $stamp = $f.LastWriteTimeUtc.Ticks.ToString() + ':' + $f.Length
    if ($script:noteFiles[$f.FullName] -and $script:noteFiles[$f.FullName].stamp -eq $stamp) { continue }
    try { $lines = [IO.File]::ReadAllLines($f.FullName, $utf8) } catch { continue }
    $rows = @()
    foreach ($ln in $lines) {
      if (-not $ln.Trim()) { continue }
      try { $e = $ln | ConvertFrom-Json } catch { continue }
      if (-not $e.commit -or $e.entry -ne 'rack-notes.note' -or -not $e.item.id) { continue }
      $rows += @{ k = [string]$e.item.id; operator = [string]$e.values.operator; line = [string]$e.values.line; notes = [string]$e.values.notes; at = [string]$e.writtenAt; by = [string]$e.terminalId }
    }
    $script:noteFiles[$f.FullName] = @{ stamp = $stamp; rows = $rows }
  }
  $map = @{}
  foreach ($f in $script:noteFiles.Values) { foreach ($r in $f.rows) { if (-not $map.ContainsKey($r.k) -or $r.at -gt $map[$r.k].at) { $map[$r.k] = $r } } }
  $map
}

# One query: every rack first booked into Production or Finished Goods since the start, plus racks still unassigned (label printed, not scanned in)
# that were made by an ERP user who scanned into Production lately (the ERP does not say which plant a pending rack belongs to).
$SQL = @"
SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
WITH abil AS (SELECT ID_Warehouse FROM dbo.Warehouses WHERE WarehouseName IN (@loc, @fg)),
mine AS (
  SELECT c.Warehouse_ID, MIN(c.EntranceTime) AS FirstIn
  FROM dbo.WarehouseChronicles c
  WHERE c.StoredInWarehouse_ID IN (SELECT ID_Warehouse FROM abil) AND c.EntranceTime >= @start
  GROUP BY c.Warehouse_ID),
users AS (
  SELECT DISTINCT c.WarehouseUser_ID
  FROM dbo.WarehouseChronicles c JOIN dbo.Warehouses l ON l.ID_Warehouse = c.StoredInWarehouse_ID
  WHERE l.WarehouseName = @loc AND c.EntranceTime >= @userStart),
pend AS (
  SELECT w.ID_Warehouse AS Warehouse_ID, w.EntranceTime AS FirstIn
  FROM dbo.Warehouses w
  WHERE w.WarehouseName LIKE '%Virtu%' AND w.StoredInWarehouse_ID IS NULL AND w.EntranceTime >= @start
    AND w.WarehouseUser_ID IN (SELECT WarehouseUser_ID FROM users)),
allr AS (
  SELECT Warehouse_ID, FirstIn, 1 AS Made FROM mine
  UNION ALL
  SELECT p.Warehouse_ID, p.FirstIn, 0 FROM pend p WHERE p.Warehouse_ID NOT IN (SELECT Warehouse_ID FROM mine))
SELECT w.SerialNr, a.Number, r.FirstIn, r.Made, cur.WarehouseName AS CurLoc, w.doomed AS Doomed, w.DoomedReason, w.EntranceTime AS ChangedAt,
       ln.VarArtNo AS Len, cl.VarArtNo AS Col
FROM allr r
JOIN dbo.Warehouses w ON w.ID_Warehouse = r.Warehouse_ID AND w.WarehouseName LIKE '%Virtu%'
LEFT JOIN dbo.Warehouses cur ON cur.ID_Warehouse = w.StoredInWarehouse_ID
OUTER APPLY (SELECT TOP 1 c2.Article_ID FROM dbo.WarehouseChronicles c2 WHERE c2.Warehouse_ID = w.ID_Warehouse ORDER BY c2.EntranceTime) fa
LEFT JOIN dbo.Articles a ON a.ID_Article = fa.Article_ID
LEFT JOIN dbo.WarehouseVirtuShipsCharact ln ON ln.Warehouse_ID = w.ID_Warehouse AND ln.Characteristic_ID = 2
LEFT JOIN dbo.WarehouseVirtuShipsCharact cl ON cl.Warehouse_ID = w.ID_Warehouse AND cl.Characteristic_ID = 3
ORDER BY r.FirstIn DESC
"@

function Build-All {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  # the 1 MB snapshot is parsed with the .NET serializer (ConvertFrom-Json takes minutes for it in a scheduled task) and only when the file changes
  $profiles = Cached $Snapshot { param($p)
    Add-Type -AssemblyName System.Web.Extensions
    $ser = New-Object System.Web.Script.Serialization.JavaScriptSerializer; $ser.MaxJsonLength = [int]::MaxValue
    $h = @{}; foreach ($x in $ser.DeserializeObject([IO.File]::ReadAllText($p, $utf8))['profiles']) { $h[(Norm $x['number'])] = $x }; $h }
  $goalDoc = Cached $GoalsFile { param($p) [IO.File]::ReadAllText($p) | ConvertFrom-Json }
  $sched = Cached $SchedFile { param($p) [IO.File]::ReadAllText($p) | ConvertFrom-Json }
  $curMin = if ($goalDoc.currentMinutes) { [int]$goalDoc.currentMinutes } else { $CurrentMinutes }

  $nowLocal = [TimeZoneInfo]::ConvertTimeFromUtc([DateTime]::UtcNow, $tz)
  $monday = if ($sched.weekStart) { [DateTime]::ParseExact([string]$sched.weekStart, 'yyyy-MM-dd', $us) } else { $nowLocal.Date.AddDays(-(([int]$nowLocal.DayOfWeek + 6) % 7)) }
  $startLocal = $monday
  foreach ($g in $goalDoc.goals) { if ($g.countFrom) { $d = [DateTime]::ParseExact([string]$g.countFrom, 'yyyy-MM-dd', $us); if ($d -lt $startLocal) { $startLocal = $d } } }
  $startUtc = [TimeZoneInfo]::ConvertTimeToUtc([DateTime]::SpecifyKind($startLocal, 'Unspecified'), $tz)

  $cn = Open-Erp
  try {
    $cmd = $cn.CreateCommand(); $cmd.CommandText = $SQL; $cmd.CommandTimeout = 30
    [void]$cmd.Parameters.AddWithValue('@loc', $Location); [void]$cmd.Parameters.AddWithValue('@fg', $FinishedGoods)
    [void]$cmd.Parameters.AddWithValue('@start', $startUtc); [void]$cmd.Parameters.AddWithValue('@userStart', [DateTime]::UtcNow.AddDays(-30))
    $t = New-Object System.Data.DataTable
    [void](New-Object System.Data.SqlClient.SqlDataAdapter($cmd)).Fill($t)
  } finally { $cn.Close() }
  $sqlMs = $sw.ElapsedMilliseconds

  function FromUtc($v) { [TimeZoneInfo]::ConvertTimeFromUtc([DateTime]::SpecifyKind([DateTime]$v, 'Utc'), $tz) }
  function EpochOf($v) { ([DateTimeOffset][DateTime]::SpecifyKind([DateTime]$v, 'Utc')).ToUnixTimeMilliseconds() }
  $notes = Read-RackNotes
  $racks = @()
  foreach ($r in $t.Rows) {
    $num = [string]$r.Number; $len = [string]$r.Len; $col = [string]$r.Col
    $p = $profiles[(Norm $num)]
    $colName = $col
    if ($p) { $m = $p.colours | Where-Object { (Norm $_.code) -eq (Norm $col) } | Select-Object -First 1; if ($m -and $m.name) { $colName = [string]$m.name } }
    $pieces = if ($p -and $null -ne $p.piecesPerRack) { [double]$p.piecesPerRack } else { 0 }
    $doomed = ($r.Doomed -is [bool] -and $r.Doomed)
    $reason = if ($r.DoomedReason -is [DBNull]) { '' } else { ([string]$r.DoomedReason).Trim() }
    $loc = if ($r.CurLoc -is [DBNull]) { '' } else { [string]$r.CurLoc }
    $made = ([int]$r.Made -eq 1)
    $tab = if ($doomed) { 'doomed' } elseif ($loc -eq $Location) { 'production' } elseif ($loc -eq $FinishedGoods) { 'fg' } elseif (-not $loc) { 'unassigned' } else { 'other' }
    $serial = ([string]$r.SerialNr).Trim()
    $n = $notes[$serial]
    $racks += [PSCustomObject]@{
      Serial = $serial; Number = $num; Name = if ($p) { ([string]$p.labelName).Trim() } else { '' }
      Len = $len; Colour = $colName; Pieces = $pieces; Feet = $pieces * (LenInches $len) / 12
      At = (FromUtc $r.FirstIn); AtEpoch = (EpochOf $r.FirstIn); Doomed = $doomed; Reason = $reason; ChangedAt = (FromUtc $r.ChangedAt)
      Loc = $loc; Tab = $tab; Counted = ($made -and -not $doomed)
      Key = (Norm $num) + '|' + (Norm $len) + '|' + (Norm $colName); Line = ''
      Operator = if ($n) { $n.operator } else { '' }; NoteText = if ($n) { $n.notes } else { '' }; NotesAt = if ($n) { $n.at } else { '' }; LineTyped = if ($n) { $n.line } else { '' }
    }
  }
  $good = @($racks | Where-Object { $_.Counted })     # made racks: first booked into Production or Finished Goods, not doomed (a rack that moved on still counts)
  function When($d) { $d.ToString('ddd h:mm tt', $us) }

  # ---------- schedule: needs, rack-to-line assignment ----------
  $dayNames = 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'
  $needs = @(); $ni = 0
  foreach ($n in $sched.needs) {
    $ni++; $p = $profiles[(Norm $n.number)]
    $needs += [PSCustomObject]@{
      Id = $ni; Line = if ($n.line) { [string]$n.line } else { 'No line yet' }; Number = [string]$n.number; Length = [string]$n.length; Colour = [string]$n.colour
      Name = if ($p) { ([string]$p.labelName).Trim() } else { '' }; Planned = if ($null -ne $n.racks) { [double]$n.racks } else { $null }; Days = @($n.days)
      Priority = $n.priority; Trial = [bool]$n.trial; Note = [string]$n.note; Key = (Norm $n.number) + '|' + (Norm $n.length) + '|' + (Norm $n.colour); Racks = @()
    }
  }
  $weekEnd = $monday.AddDays(7)
  $unmatched = @()
  foreach ($r in ($good | Where-Object { $_.At -ge $monday -and $_.At -lt $weekEnd } | Sort-Object At)) {
    $cand = @($needs | Where-Object { $_.Key -eq $r.Key })
    if (-not $cand.Count) { $r.Line = $r.LineTyped; $unmatched += $r; continue }
    if ($r.LineTyped) { $onLine = @($cand | Where-Object { $_.Line -eq $r.LineTyped }); if ($onLine.Count) { $cand = $onLine } }
    $dow = $r.At.ToString('ddd', $us)
    $pick = $cand | Where-Object { $_.Days -contains $dow } | Select-Object -First 1
    if (-not $pick) { $pick = $cand[0] }
    $pick.Racks += $r; $r.Line = $pick.Line
  }

  $used = @{}
  foreach ($n in $needs) { foreach ($d in $n.Days) { $used[$d] = $true }; foreach ($r in $n.Racks) { $used[$r.At.ToString('ddd', $us)] = $true } }
  foreach ($r in $unmatched) { $used[$r.At.ToString('ddd', $us)] = $true }
  $cols = @(); for ($i = 0; $i -lt 7; $i++) { if ($i -lt 5 -or $used[$dayNames[$i]]) { $cols += $i } }
  $dayOut = @($cols | ForEach-Object { $d = $monday.AddDays($_); [ordered]@{ dow = $dayNames[$_]; date = $d.ToString('MMM d', $us); today = ($d -eq $nowLocal.Date); past = ($d -lt $nowLocal.Date) } })

  $lineNames = @(1..$LineCount | ForEach-Object { "Line $_" })
  if (@($needs | Where-Object { $_.Line -eq 'No line yet' }).Count) { $lineNames += 'No line yet' }
  $lineOut = @(); $running = 0; $needsDone = 0
  foreach ($ln in $lineNames) {
    $mine = @($needs | Where-Object { $_.Line -eq $ln } | Sort-Object { [int]$_.Priority }, Id)
    $needOut = @(); $plannedSum = 0; $madeSum = 0; $lastAt = $null
    foreach ($n in $mine) {
      $cells = @()
      foreach ($c in $cols) {
        $d = $monday.AddDays($c); $dn = $dayNames[$c]
        $made = @($n.Racks | Where-Object { $_.At.Date -eq $d }).Count
        $planned = ($n.Days -contains $dn)
        if ($planned -or $made -gt 0) { $cells += [ordered]@{ planned = $planned; made = $made } } else { $cells += $null }
      }
      $lastRack = $n.Racks | Sort-Object At | Select-Object -Last 1
      if ($lastRack -and (-not $lastAt -or $lastRack.At -gt $lastAt)) { $lastAt = $lastRack.At }
      if ($null -ne $n.Planned) { $plannedSum += $n.Planned; if ($n.Racks.Count -ge $n.Planned) { $needsDone++ } }
      $madeSum += $n.Racks.Count
      $needOut += [ordered]@{ number = $n.Number; name = $n.Name; length = $n.Length; colour = $n.Colour; planned = $n.Planned; made = $n.Racks.Count; trial = $n.Trial; cells = $cells }
    }
    $state = 'idle'; $stateText = 'Idle'
    if ($lastAt -and ($nowLocal - $lastAt).TotalHours -le $ActiveHours) { $state = 'run'; $stateText = 'Running'; $running++ }
    elseif (@($mine | Where-Object { $_.Days -contains $nowLocal.ToString('ddd', $us) }).Count) { $state = 'today'; $stateText = 'Scheduled today' }
    elseif (-not $mine.Count) { $stateText = 'Nothing scheduled' }
    $lineOut += [ordered]@{ name = $ln; state = $state; stateText = $stateText; planned = $plannedSum; made = $madeSum; needs = $needOut }
  }
  $unOut = @($unmatched | Group-Object Key | ForEach-Object { $f = $_.Group[0]; $l = $_.Group | Sort-Object At | Select-Object -Last 1
      [ordered]@{ number = $f.Number; name = $f.Name; length = $f.Len; colour = $f.Colour; racks = $_.Count; last = (When $l.At) } } | Sort-Object { -$_.racks })
  # ---------- today: what each line is actually running, against its needs, and what is next ----------
  function NeedOut($n, $extra) {
    $o = [ordered]@{ number = $n.Number; name = $n.Name; length = $n.Length; colour = $n.Colour; planned = $n.Planned; made = @($n.Racks).Count; days = (@($n.Days) -join ' ') ; trial = $n.Trial }
    foreach ($k in $extra.Keys) { $o[$k] = $extra[$k] }; $o
  }
  $todayIdx = ([int]$nowLocal.DayOfWeek + 6) % 7
  $nextNeeds = @(); $nj = 0
  foreach ($n in @($sched.nextWeek.needs)) {
    if (-not $n) { continue }
    $nj++; $p = $profiles[(Norm $n.number)]
    $nextNeeds += [PSCustomObject]@{ Id = $nj; Line = if ($n.line) { [string]$n.line } else { 'No line yet' }; Number = [string]$n.number; Length = [string]$n.length; Colour = [string]$n.colour
      Name = if ($p) { ([string]$p.labelName).Trim() } else { '' }; Planned = if ($null -ne $n.racks) { [double]$n.racks } else { $null }; Days = @($n.days); Priority = $n.priority; Trial = [bool]$n.trial; Racks = @() }
  }
  $nextWeekLabel = if ($sched.nextWeek.weekStart) { ([DateTime]::ParseExact([string]$sched.nextWeek.weekStart, 'yyyy-MM-dd', $us)).ToString('MMM d', $us) } else { '' }
  $todayRacks = @($good | Where-Object { $_.At.Date -eq $nowLocal.Date })
  $todayOut = @()
  foreach ($ln in ($lineNames | Where-Object { $_ -ne 'No line yet' })) {
    $groups = @($todayRacks | Where-Object { $_.Line -eq $ln } | Group-Object Key | ForEach-Object { [PSCustomObject]@{ Key = $_.Name; Racks = $_.Group; Last = ($_.Group | Sort-Object At | Select-Object -Last 1) } } | Sort-Object { $_.Last.At } -Descending)
    $runKeys = @(); $running = @()
    foreach ($g in $groups) {
      $f = $g.Last; $need = $needs | Where-Object { $_.Line -eq $ln -and $_.Key -eq $g.Key } | Select-Object -First 1
      if ($need) { $runKeys += $g.Key }
      $running += [ordered]@{ number = $f.Number; name = $f.Name; length = $f.Len; colour = $f.Colour; today = $g.Racks.Count; last = (When $f.At)
        matched = [bool]$need; planned = $(if ($need) { $need.Planned } else { $null }); week = $(if ($need) { @($need.Racks).Count } else { $null }) }
    }
    $open = @($needs | Where-Object { $_.Line -eq $ln -and ($null -eq $_.Planned -or @($_.Racks).Count -lt $_.Planned) -and ($runKeys -notcontains $_.Key) } | Sort-Object { [int]$_.Priority }, Id)
    $ahead = @($open | Where-Object { @($_.Days | Where-Object { [Array]::IndexOf($dayNames, $_) -ge $todayIdx }).Count -gt 0 })
    $pick = if ($ahead.Count) { $ahead[0] } elseif ($open.Count) { $open[0] } else { $null }
    $nw = @($nextNeeds | Where-Object { $_.Line -eq $ln } | Sort-Object { [int]$_.Priority }, Id)
    $next = $null
    if ($pick) { $next = NeedOut $pick @{ nextWeek = $false } } elseif ($nw.Count) { $next = NeedOut $nw[0] @{ nextWeek = $true } }
    $nwOut = if ($nw.Count -and $pick) { NeedOut $nw[0] @{ more = $nw.Count - 1 } } else { $null }
    $lo = $lineOut | Where-Object { $_.name -eq $ln } | Select-Object -First 1
    $todayOut += [ordered]@{ line = $ln; state = $lo.state; stateText = $lo.stateText; running = $running; next = $next; nextWeekFirst = $nwOut; scheduled = @($needs | Where-Object { $_.Line -eq $ln }).Count }
  }
  $noLine = @($todayRacks | Where-Object { -not $_.Line } | Group-Object Key | ForEach-Object { $f = ($_.Group | Sort-Object At | Select-Object -Last 1); [ordered]@{ number = $f.Number; name = $f.Name; length = $f.Len; colour = $f.Colour; today = $_.Count; last = (When $f.At) } })
  $last = $good | Select-Object -First 1
  $lastText = $null
  if ($last) { $mins = [int]($nowLocal - $last.At).TotalMinutes; $lastText = if ($mins -lt 2) { 'just now' } elseif ($mins -lt 90) { "$mins min ago" } elseif ($mins -lt 2880) { '{0} h ago' -f [int]($mins / 60) } else { $last.At.ToString('MMM d', $us) } }
  $epoch = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  $genText = $nowLocal.ToString('MMM d, h:mm:ss tt', $us)

  $schedData = [ordered]@{
    title = if ($sched.title) { [string]$sched.title } else { 'Weekly Schedule' }; plant = $Location; sample = [bool]$sched.sample
    sub = ('{0}  {2}  week of {1}' -f $Location, $monday.ToString('MMM d', $us), [char]0x00B7); generated = $genText; generatedEpoch = $epoch; lastBooked = $lastText; activeHours = $ActiveHours
    days = $dayOut; lines = $lineOut; unscheduled = $unOut
    today = $todayOut; todayNoLine = $noLine; todayText = $nowLocal.ToString('dddd MMM d', $us); nextWeekLabel = $nextWeekLabel
    totals = [ordered]@{ planned = [double](($needs | Where-Object { $null -ne $_.Planned } | Measure-Object Planned -Sum).Sum); made = [double](($needs | ForEach-Object { $_.Racks.Count } | Measure-Object -Sum).Sum)
      lines = $LineCount; running = $running; needs = @($needs | Where-Object { $null -ne $_.Planned }).Count; needsDone = $needsDone; offSchedule = $unmatched.Count }
  }
  if ($note = [string]$sched.note) { $schedData.note = $note }

  # ---------- goals ----------
  $goalOut = @(); $matched = @{}
  foreach ($g in $goalDoc.goals) {
    $p = $profiles[(Norm $g.number)]
    if (-not $p) { Write-Warning "Goal profile not in snapshot: $($g.number)" }
    $from = if ($g.countFrom) { [DateTime]::ParseExact([string]$g.countFrom, 'yyyy-MM-dd', $us) } else { $monday }
    $mine = @($good | Where-Object { (Norm $_.Number) -eq (Norm $g.number) -and (-not $g.length -or (Norm $_.Len) -eq (Norm $g.length)) -and (Norm $_.Colour) -eq (Norm $g.colour) -and $_.At -ge $from } | Sort-Object At)
    foreach ($m in $mine) { $matched[$m.Serial] = $true }
    $target = [double]$g.racksTarget
    $fin = $mine.Count -ge $target -and $target -gt 0
    $goalOut += [ordered]@{
      number = [string]$g.number; name = if ($p) { ([string]$p.labelName).Trim() } else { '' }; length = [string]$g.length; colour = [string]$g.colour
      target = $target; ongoing = ($target -le 0); trial = ($g.trial -eq $true); made = $mine.Count; remaining = [Math]::Max(0, $target - $mine.Count); finished = $fin
      finishedAt = if ($fin) { (When $mine[[int]$target - 1].At) } else { '' }; countFrom = $from.ToString('ddd MMM d', $us); note = [string]$g.note
      pieces = [double](($mine | Measure-Object Pieces -Sum).Sum); feet = [double](($mine | Measure-Object Feet -Sum).Sum)
    }
  }
  $doomedRacks = @($racks | Where-Object { $_.Doomed } | Sort-Object ChangedAt -Descending)
  $reasons = @($doomedRacks | Group-Object { (([string]$_.Reason).ToLowerInvariant() -replace '[^a-z0-9 ]', '').Trim() } | Sort-Object Count -Descending | Select-Object -First 6 | ForEach-Object {
      $disp = ($_.Group[0].Reason); if (-not $disp) { $disp = 'no reason given' }; [ordered]@{ reason = $disp; n = $_.Count } })

  # per rack: the goal it counts toward (matched by part, length and colour) so each row can show its own progress bar
  function RackOut($x) {
    $gi = -1
    for ($i = 0; $i -lt $goalOut.Count; $i++) { $gg = $goalOut[$i]; if ((Norm $gg.number) -eq (Norm $x.Number) -and (-not $gg.length -or (Norm $gg.length) -eq (Norm $x.Len)) -and (Norm $gg.colour) -eq (Norm $x.Colour)) { $gi = $i; break } }
    [ordered]@{
      serial = $x.Serial; number = $x.Number; name = $x.Name; length = $x.Len; colour = $x.Colour; atEpoch = $x.AtEpoch; time = (When $x.At)
      loc = $x.Loc; doomed = $x.Doomed; reason = $x.Reason; changed = (When $x.ChangedAt); goal = $gi
      line = $(if ($x.LineTyped) { $x.LineTyped } else { $x.Line }); lineTyped = [bool]$x.LineTyped; operator = $x.Operator; notes = $x.NoteText; notesAt = $x.NotesAt
    }
  }
  $byTab = @{}
  foreach ($k in 'production', 'fg', 'unassigned', 'doomed') { $byTab[$k] = @($racks | Where-Object { $_.Tab -eq $k }) }   # newest first (the query is ordered)
  $goalData = [ordered]@{
    title = if ($goalDoc.title) { [string]$goalDoc.title } else { 'Goal Tracker' }; plant = $Location; sample = [bool]$goalDoc.sample
    sub = ('{0}  {2}  since {1}' -f $Location, $startLocal.ToString('ddd MMM d', $us), [char]0x00B7); generated = $genText; generatedEpoch = $epoch; lastBooked = $lastText
    site = $(if ($goalDoc.site) { [string]$goalDoc.site } else { $null }); currentMinutes = $curMin
    totals = [ordered]@{ racks = $good.Count; pieces = [double](($good | Measure-Object Pieces -Sum).Sum); feet = [double](($good | Measure-Object Feet -Sum).Sum); doomed = $doomedRacks.Count }
    goals = $goalOut
    other = [ordered]@{ racks = @($good | Where-Object { -not $matched.ContainsKey($_.Serial) }).Count }
    reasons = $reasons
    lineNames = @(1..$LineCount | ForEach-Object { "Line $_" })
    operators = @($notes.Values | ForEach-Object { $_.operator } | Where-Object { $_ } | Sort-Object -Unique | Select-Object -First 40)
    counts = [ordered]@{ production = $byTab.production.Count; fg = $byTab.fg.Count; unassigned = $byTab.unassigned.Count; doomed = $byTab.doomed.Count }
    racks = [ordered]@{
      production = @($byTab.production | ForEach-Object { RackOut $_ })
      fg = @($byTab.fg | Select-Object -First 60 | ForEach-Object { RackOut $_ })
      unassigned = @($byTab.unassigned | Select-Object -First 60 | ForEach-Object { RackOut $_ })
      doomed = @($byTab.doomed | Select-Object -First 60 | ForEach-Object { RackOut $_ })
    }
  }

  # ---------- write ----------
  $feed = [ordered]@{ generated = $nowLocal.ToString('s'); generatedEpoch = $epoch; location = $Location; weekStart = $monday.ToString('yyyy-MM-dd')
    racks = @($racks | ForEach-Object { [ordered]@{ serial = $_.Serial; number = $_.Number; length = $_.Len; colour = $_.Colour; pieces = $_.Pieces; at = $_.At.ToString('s'); location = $_.Loc; tab = $_.Tab; counted = $_.Counted; doomed = $_.Doomed; doomReason = $_.Reason; line = $_.Line } }) }
  Write-Atomic (Join-Path $DataDir 'erp-feed.json') ($feed | ConvertTo-Json -Depth 6 -Compress)
  Write-Atomic (Join-Path $DataDir 'tracker-goals.html') (Page 'tracker-goals.template.html' $goalData)
  Write-Atomic (Join-Path $DataDir 'tracker-schedule.html') (Page 'tracker-schedule.template.html' $schedData)
  Write-Atomic (Join-Path $DataDir 'feed-status.json') ((@{ ok = $true; at = $nowLocal.ToString('s'); racks = $racks.Count; sqlMs = $sqlMs; totalMs = $sw.ElapsedMilliseconds; error = $null }) | ConvertTo-Json -Compress)
  Write-Output ('{0}  racks {1} (counted {2}, doomed {3}); sql {4} ms, total {5} ms' -f $genText, $racks.Count, $good.Count, $doomedRacks.Count, $sqlMs, $sw.ElapsedMilliseconds)
}

function Open-Windows {
  if ($Open -eq 'None') { return }
  $edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
  foreach ($w in @(@('Goals', 'tracker-goals.html', 0), @('Schedule', 'tracker-schedule.html', 60))) {
    if ($Open -ne 'Both' -and $Open -ne $w[0]) { continue }
    $file = Join-Path $DataDir $w[1]
    if ($edge) { Start-Process -FilePath $edge -ArgumentList ('--app=' + ([Uri]$file).AbsoluteUri), '--window-size=1400,900', ('--window-position={0},{0}' -f $w[2]) } else { Start-Process $file }
  }
}

if ($Watch) {
  try { (Get-Process -Id $PID).PriorityClass = 'Normal' } catch { }   # scheduled tasks start at below-normal priority, which made each cycle ~15x slower
  $created = $false; $mutex = New-Object System.Threading.Mutex($true, ('Local\FpErpTrackerFeed-' + ($DataDir.ToLowerInvariant() -replace '[^a-z0-9]', '_')), [ref]$created)
  if (-not $created) { Write-Output 'The tracker feed is already running for this Windows user.'; exit 3 }
}
Register-EngineEvent -SourceIdentifier PowerShell.Exiting -Action { Add-Content -LiteralPath (Join-Path $DataDir 'feed-log.txt') -Value ('{0}  feed process exiting normally (console closed, sign-out or shutdown)' -f (Get-Date).ToString('s')) } | Out-Null
$first = $true
do {
  $began = Get-Date
  try { $out = Build-All; Write-Output $out; if ($out -match 'total (\d+) ms' -and [int]$Matches[1] -gt 30000) { Log ('slow cycle: ' + $out + '; free MB ' + [int]((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1024)) }; if ($first) { Log 'started'; Open-Windows; $first = $false } }
  catch {
    $msg = $_.Exception.Message
    Log ('ERROR ' + $msg); Write-Warning $msg
    try { Write-Atomic (Join-Path $DataDir 'feed-status.json') ((@{ ok = $false; at = (Get-Date).ToString('s'); racks = $null; error = $msg }) | ConvertTo-Json -Compress) } catch { }
    if (-not $Watch) { throw }
  }
  if ($Watch) { $left = $EverySeconds - ((Get-Date) - $began).TotalSeconds; if ($left -gt 0) { Start-Sleep -Milliseconds ([int]($left * 1000)) } }
} while ($Watch)
