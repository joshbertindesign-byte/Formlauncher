# ERP feed + two trackers (proof of concept). Runs on the host PC; READ-ONLY on the ERP (one SELECT per cycle).
#   Tracker 1 "Goal Tracker"    : goals made vs. quantity, what was doomed, latest racks   (like the Goal Tracker workbook)
#   Tracker 2 "Weekly Schedule" : Lines 1-9 by weekday, racks made against the plan, which lines are running
# Each cycle it asks the ERP for racks first scanned into the production location, then writes (in the data folder):
#   erp-feed.json (the racks, for anything else to read), tracker-goals.html, tracker-schedule.html, feed-status.json
# The pages carry their numbers inside and reload themselves every 30 s; if this script stops, they warn that the data is old.
#   .\Update-Trackers.ps1                 one build, open both windows
#   .\Update-Trackers.ps1 -Watch          keep going every 30 s (one copy only), open both windows once
#   .\Update-Trackers.ps1 -Watch -Open None   same, no windows (for a start-up task)
# Needs: the saved ERP connection (ERP-Explorer.ps1 option 1, same Windows user on this PC), the profile snapshot (Export-Profiles.ps1),
# goals.json and schedule.json in the data folder. Plant data (goals, schedule, snapshot, pages) stays in the data folder, never the repo.
param(
  [string]$DataDir = 'C:\BavarianApps\GoalTracker',
  [string]$Snapshot = 'C:\BavarianApps\ErpSnapshot\erp-profiles.json',
  [string]$Location = 'Production Abilene',
  [ValidateSet('Both', 'Goals', 'Schedule', 'None')][string]$Open = 'Both',
  [switch]$Watch, [int]$EverySeconds = 30, [double]$ActiveHours = 4, [int]$LineCount = 9
)
Set-StrictMode -Off
$ErrorActionPreference = 'Stop'
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$utf8 = New-Object System.Text.UTF8Encoding($false)
$us = [Globalization.CultureInfo]'en-US'
$tz = [TimeZoneInfo]::FindSystemTimeZoneById('Central Standard Time')
$ConnFile = Join-Path $env:LOCALAPPDATA 'FpErp\connection.xml'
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
  $css = [IO.File]::ReadAllText((Join-Path $Here 'tracker.css'), $utf8)
  $common = [IO.File]::ReadAllText((Join-Path $Here 'tracker-common.js'), $utf8)
  $json = ($data | ConvertTo-Json -Depth 10 -Compress).Replace('<', '\u003c')
  [IO.File]::ReadAllText((Join-Path $Here $templateName), $utf8).Replace('/*CSS*/', $css).Replace('/*COMMON*/', $common).Replace('/*DATA*/null', $json)
}

function Build-All {
  $profiles = @{}
  foreach ($p in ([IO.File]::ReadAllText($Snapshot) | ConvertFrom-Json).profiles) { $profiles[(Norm $p.number)] = $p }
  $goalDoc = [IO.File]::ReadAllText($GoalsFile) | ConvertFrom-Json
  $sched = [IO.File]::ReadAllText($SchedFile) | ConvertFrom-Json

  $nowLocal = [TimeZoneInfo]::ConvertTimeFromUtc([DateTime]::UtcNow, $tz)
  $monday = if ($sched.weekStart) { [DateTime]::ParseExact([string]$sched.weekStart, 'yyyy-MM-dd', $us) } else { $nowLocal.Date.AddDays(-(([int]$nowLocal.DayOfWeek + 6) % 7)) }
  $startLocal = $monday
  foreach ($g in $goalDoc.goals) { if ($g.countFrom) { $d = [DateTime]::ParseExact([string]$g.countFrom, 'yyyy-MM-dd', $us); if ($d -lt $startLocal) { $startLocal = $d } } }
  $startUtc = [TimeZoneInfo]::ConvertTimeToUtc([DateTime]::SpecifyKind($startLocal, 'Unspecified'), $tz)

  $sql = @"
WITH first_in AS (
  SELECT c.Warehouse_ID, c.Article_ID, c.EntranceTime,
         ROW_NUMBER() OVER (PARTITION BY c.Warehouse_ID ORDER BY c.EntranceTime) AS rn
  FROM dbo.WarehouseChronicles c
  JOIN dbo.Warehouses loc ON loc.ID_Warehouse = c.StoredInWarehouse_ID
  WHERE loc.WarehouseName = @loc AND c.EntranceTime >= @start
)
SELECT w.SerialNr, a.Number, f.EntranceTime, w.doomed AS Doomed, w.DoomedReason, w.EntranceTime AS ChangedAt, ln.VarArtNo AS Len, cl.VarArtNo AS Col
FROM first_in f
JOIN dbo.Warehouses w ON w.ID_Warehouse = f.Warehouse_ID AND w.WarehouseName LIKE '%Virtu%'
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

  function FromUtc($v) { [TimeZoneInfo]::ConvertTimeFromUtc([DateTime]::SpecifyKind([DateTime]$v, 'Utc'), $tz) }
  $racks = @()
  foreach ($r in $t.Rows) {
    $num = [string]$r.Number; $len = [string]$r.Len; $col = [string]$r.Col
    $p = $profiles[(Norm $num)]
    $colName = $col
    if ($p) { $m = $p.colours | Where-Object { (Norm $_.code) -eq (Norm $col) } | Select-Object -First 1; if ($m -and $m.name) { $colName = [string]$m.name } }
    $pieces = if ($p -and $null -ne $p.piecesPerRack) { [double]$p.piecesPerRack } else { 0 }
    $doomed = ($r.Doomed -is [bool] -and $r.Doomed)
    $reason = if ($r.DoomedReason -is [DBNull]) { '' } else { ([string]$r.DoomedReason).Trim() }
    $racks += [PSCustomObject]@{
      Serial = ([string]$r.SerialNr).Trim(); Number = $num; Name = if ($p) { ([string]$p.labelName).Trim() } else { '' }
      Len = $len; Colour = $colName; Pieces = $pieces; Feet = $pieces * (LenInches $len) / 12; At = (FromUtc $r.EntranceTime)
      Doomed = $doomed; Reason = $reason; ChangedAt = (FromUtc $r.ChangedAt); Key = (Norm $num) + '|' + (Norm $len) + '|' + (Norm $colName); Line = ''
    }
  }
  $good = @($racks | Where-Object { -not $_.Doomed })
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
    if (-not $cand.Count) { $unmatched += $r; continue }
    $dow = $r.At.ToString('ddd', $us)
    $pick = $cand | Where-Object { $_.Days -contains $dow } | Select-Object -First 1
    if (-not $pick) { $pick = $cand[0] }
    $pick.Racks += $r; $r.Line = $pick.Line
  }

  # which weekday columns to show: Mon-Fri always, Sat/Sun only if used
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
  $last = $racks | Select-Object -First 1
  $lastText = $null
  if ($last) { $mins = [int]($nowLocal - $last.At).TotalMinutes; $lastText = if ($mins -lt 2) { 'just now' } elseif ($mins -lt 90) { "$mins min ago" } elseif ($mins -lt 2880) { '{0} h ago' -f [int]($mins / 60) } else { $last.At.ToString('MMM d', $us) } }
  $epoch = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  $genText = $nowLocal.ToString('MMM d, h:mm:ss tt', $us)

  $schedData = [ordered]@{
    title = if ($sched.title) { [string]$sched.title } else { 'Weekly Schedule' }; plant = $Location; sample = [bool]$sched.sample
    sub = ('{0}  {2}  week of {1}' -f $Location, $monday.ToString('MMM d', $us), [char]0x00B7); generated = $genText; generatedEpoch = $epoch; lastBooked = $lastText; activeHours = $ActiveHours
    days = $dayOut; lines = $lineOut; unscheduled = $unOut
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
      target = $target; made = $mine.Count; remaining = [Math]::Max(0, $target - $mine.Count); finished = $fin
      finishedAt = if ($fin) { (When $mine[[int]$target - 1].At) } else { '' }; countFrom = $from.ToString('ddd MMM d', $us); note = [string]$g.note
      pieces = [double](($mine | Measure-Object Pieces -Sum).Sum); feet = [double](($mine | Measure-Object Feet -Sum).Sum)
    }
  }
  $doomedRacks = @($racks | Where-Object { $_.Doomed } | Sort-Object ChangedAt -Descending)
  $reasons = @($doomedRacks | Group-Object { (([string]$_.Reason).ToLowerInvariant() -replace '[^a-z0-9 ]', '').Trim() } | Sort-Object Count -Descending | Select-Object -First 6 | ForEach-Object {
      $disp = ($_.Group[0].Reason); if (-not $disp) { $disp = 'no reason given' }; [ordered]@{ reason = $disp; n = $_.Count } })
  $goalData = [ordered]@{
    title = if ($goalDoc.title) { [string]$goalDoc.title } else { 'Goal Tracker' }; plant = $Location; sample = [bool]$goalDoc.sample
    sub = ('{0}  {2}  since {1}' -f $Location, $startLocal.ToString('ddd MMM d', $us), [char]0x00B7); generated = $genText; generatedEpoch = $epoch; lastBooked = $lastText
    totals = [ordered]@{ racks = $good.Count; pieces = [double](($good | Measure-Object Pieces -Sum).Sum); feet = [double](($good | Measure-Object Feet -Sum).Sum); doomed = $doomedRacks.Count }
    goals = $goalOut
    other = [ordered]@{ racks = @($good | Where-Object { -not $matched.ContainsKey($_.Serial) }).Count }
    doomed = @($doomedRacks | Select-Object -First 10 | ForEach-Object { [ordered]@{ serial = $_.Serial; number = $_.Number; length = $_.Len; colour = $_.Colour; reason = $(if ($_.Reason) { $_.Reason } else { '(no reason given)' }); time = (When $_.ChangedAt) } })
    reasons = $reasons
    recent = @($racks | Select-Object -First 12 | ForEach-Object { [ordered]@{ serial = $_.Serial; number = $_.Number; length = $_.Len; colour = $_.Colour; line = $_.Line; time = (When $_.At); doomed = $_.Doomed } })
  }

  # ---------- write ----------
  $feed = [ordered]@{ generated = $nowLocal.ToString('s'); generatedEpoch = $epoch; location = $Location; weekStart = $monday.ToString('yyyy-MM-dd')
    racks = @($racks | ForEach-Object { [ordered]@{ serial = $_.Serial; number = $_.Number; length = $_.Len; colour = $_.Colour; pieces = $_.Pieces; at = $_.At.ToString('s'); doomed = $_.Doomed; doomReason = $_.Reason; line = $_.Line } }) }
  Write-Atomic (Join-Path $DataDir 'erp-feed.json') ($feed | ConvertTo-Json -Depth 6 -Compress)
  Write-Atomic (Join-Path $DataDir 'tracker-goals.html') (Page 'tracker-goals.template.html' $goalData)
  Write-Atomic (Join-Path $DataDir 'tracker-schedule.html') (Page 'tracker-schedule.template.html' $schedData)
  Write-Atomic (Join-Path $DataDir 'feed-status.json') ((@{ ok = $true; at = $nowLocal.ToString('s'); racks = $racks.Count; error = $null }) | ConvertTo-Json -Compress)
  Write-Output ('{0}  racks {1} (doomed {2}); goals {3}; schedule needs {4}, off schedule {5}' -f $genText, $racks.Count, $doomedRacks.Count, $goalOut.Count, $needs.Count, $unmatched.Count)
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
  $created = $false; $mutex = New-Object System.Threading.Mutex($true, 'Local\FpErpTrackerFeed', [ref]$created)
  if (-not $created) { Write-Output 'The tracker feed is already running for this Windows user.'; exit 3 }
}
$first = $true
do {
  try { Write-Output (Build-All); if ($first) { Log 'started'; Open-Windows; $first = $false } }
  catch {
    $msg = $_.Exception.Message
    Log ('ERROR ' + $msg); Write-Warning $msg
    try { Write-Atomic (Join-Path $DataDir 'feed-status.json') ((@{ ok = $false; at = (Get-Date).ToString('s'); racks = $null; error = $msg }) | ConvertTo-Json -Compress) } catch { }
    if (-not $Watch) { throw }
  }
  if ($Watch) { Start-Sleep -Seconds $EverySeconds }
} while ($Watch)
