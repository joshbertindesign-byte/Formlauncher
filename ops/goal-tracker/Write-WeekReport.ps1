# Writes the weekly report from the host, whether or not the feed window is open: GoalTracker\week-reports\week-YYYY-MM-DD.json
# Run by the 5-minute watchdog (Check-TrackerFeed.ps1); safe to run by hand: .\Write-WeekReport.ps1 [-DataDir D] [-TurnHour 18]
# A week runs from Sunday TurnHour (18:00) to the next Sunday TurnHour, so night shift to Saturday morning stays in the week.
# Reads erp-feed.json (racks the feed saved, kept from one week before the current week began) and schedule.json (needs, this week and next week).
# While the week runs the report is "final": false and is refreshed; once the week has ended and the saved racks cover all of it, it is written once more with "final": true and left alone.
# Counting rule (same as the feed): racks first booked into Production/Finished Goods, not doomed; a need matches a rack on part number + length + colour (ERP values).
param([string]$DataDir = '', [int]$TurnHour = 18)
Set-StrictMode -Off
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
# Plant settings come from plant.json next to this script on the host: never from the code, never in the public release.
$plant = $null; $pf = Join-Path $Here 'plant.json'; if (Test-Path -LiteralPath $pf) { $plant = Get-Content -LiteralPath $pf -Raw | ConvertFrom-Json }
if (-not $DataDir) { if ($plant -and $plant.dataDir) { $DataDir = [string]$plant.dataDir } else { throw 'Plant data folder is missing: pass -DataDir or put it in plant.json beside this script.' } }
$ErrorActionPreference = 'Stop'
$us = [Globalization.CultureInfo]::GetCultureInfo('en-US')
function N([object]$s) { if ($null -eq $s) { '' } else { ([string]$s).Trim().ToLowerInvariant() } }
function T([object]$s) { if ($null -eq $s) { '' } else { ([string]$s).Trim() } }
function ToDate([object]$v) { if ($v -is [datetime]) { return $v }; [datetime]::ParseExact(([string]$v).Substring(0, 19), 's', [Globalization.CultureInfo]::InvariantCulture) }
function Read-Json([string]$p) { if (-not (Test-Path -LiteralPath $p)) { return $null }; try { Get-Content -LiteralPath $p -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $null } }

$feed = Read-Json (Join-Path $DataDir 'erp-feed.json'); $sch = Read-Json (Join-Path $DataDir 'schedule.json')
# W/S catalogue (Watch-WsParts.ps1): an owner-confirmed W/S part gives its type when the need leaves Weatherstrip empty (None = a NO WS part = no W/S)
$wsCat = @{}; $cj = Read-Json (Join-Path $DataDir 'ws-catalogue.json')
if ($cj) { foreach ($q in @($cj.parts)) { if ($q.status -eq 'confirmed' -and $q.type -and $q.type -ne 'None') { $wsCat[(N $q.part)] = [string]$q.type } } }
function PartWs([object]$n) { $x = T $n.weatherstrip; if ($x) { return $x }; if ($wsCat.ContainsKey((N $n.number))) { return $wsCat[(N $n.number)] }; '' }
if (-not $feed -or -not $sch) { exit 0 }
$repDir = Join-Path $DataDir 'week-reports'; if (-not (Test-Path -LiteralPath $repDir)) { New-Item -ItemType Directory -Path $repDir | Out-Null }
$now = Get-Date
$dataFrom = if ($feed.dataFrom) { ToDate $feed.dataFrom } else { ToDate $feed.weekBegin }
$dataThrough = ToDate $feed.generated
$racks = @($feed.racks | Where-Object { $_.counted -and -not $_.doomed } | ForEach-Object { [pscustomobject]@{ key = (N $_.number) + '|' + (N $_.length) + '|' + (N $_.colour); number = T $_.number; length = T $_.length; colour = T $_.colour; at = ToDate $_.at } })

# the weeks we know needs for: this week, next week, and any week that already has an unfinished report (its saved needs)
$weeks = @{}
if ($sch.weekStart) { $weeks[[string]$sch.weekStart] = @($sch.needs) }
if ($sch.nextWeek -and $sch.nextWeek.weekStart) { $weeks[[string]$sch.nextWeek.weekStart] = @($sch.nextWeek.needs) }
foreach ($f in Get-ChildItem -LiteralPath $repDir -Filter 'week-*.json' -ErrorAction SilentlyContinue) {
  $r = Read-Json $f.FullName
  if ($r -and $r.weekStart -and -not $weeks.ContainsKey([string]$r.weekStart) -and -not $r.final -and $r.needs) { $weeks[[string]$r.weekStart] = @($r.needs) }
}

function Set-Up($needs, $n, [string]$k) {
  $cu = [Math]::Max(1, [int]($(if ($n.cuts) { $n.cuts } else { 1 }))); $in = [Math]::Max(1, [int]($(if ($n.into) { $n.into } else { 1 })))
  $with = @(); foreach ($o in $needs) { if ($o -eq $n -or (T $o.line) -ne (T $n.line) -or (T $o.priority) -ne (T $n.priority)) { continue }; if ((N $o.number) + '|' + (N $o.length) + '|' + (N $o.colour) -eq $k) { continue }; $nm = T $o.displayName; if (-not $nm) { $nm = T $o.number }; if ($with -notcontains $nm) { $with += $nm } }
  $p = T $n.line
  if ($cu -gt 1 -or $in -gt 1) { $p += $(if ($p) { ': ' } else { '' }) + "$cu " + $(if ($cu -eq 1) { 'cut' } else { 'cuts' }) + [string][char]0x2192 + " $in " + $(if ($in -eq 1) { 'rack' } else { 'racks' }) }
  if ($with.Count) { $p += $(if ($p) { ' ' } else { '' }) + '(with ' + ($with -join ', ') + ')' }
  $p
}

foreach ($ws in $weeks.Keys) {
  $needs = @($weeks[$ws] | Where-Object { $_ }); $mon = [datetime]::ParseExact($ws, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
  $begin = $mon.AddDays(-1).AddHours($TurnHour); $end = $mon.AddDays(6).AddHours($TurnHour)
  if ($now -lt $begin) { continue }
  $file = Join-Path $repDir "week-$ws.json"; $old = Read-Json $file; if ($old -and $old.final) { continue }
  $covered = ($dataFrom -le $begin); $through = if ($dataThrough -ge $end) { $end } else { $dataThrough }
  $isFinal = ($now -ge $end) -and $covered -and ($dataThrough -ge $end)
  $warn = ''
  if ($now -ge $end -and -not $covered) { $warn = 'The saved racks start at ' + $dataFrom.ToString('ddd MMM d h:mm tt', $us) + ', after this week began, so earlier racks are missing.' }
  elseif ($now -ge $end -and $dataThrough -lt $end) { $warn = 'The feed last saved racks at ' + $dataThrough.ToString('ddd MMM d h:mm tt', $us) + ', before the week ended; racks after that are missing.' }
  $wr = @($racks | Where-Object { $_.at -ge $begin -and $_.at -lt $end })
  $keys = [ordered]@{}
  foreach ($n in $needs) {
    $k = (N $n.number) + '|' + (N $n.length) + '|' + (N $n.colour)
    if (-not $keys.Contains($k)) { $keys[$k] = [pscustomobject]@{ number = T $n.number; alias = T $n.displayName; cut = T $n.cutTo; length = T $n.length; colour = T $n.colour; lines = @(); setup = @(); strip = (PartWs $n); target = 0.0; ongoing = $false; trial = [bool]$n.trial } }
    $g = $keys[$k]; if ((T $n.line) -and $g.lines -notcontains (T $n.line)) { $g.lines += (T $n.line) }
    if ($null -ne $n.racks -and (T $n.racks) -ne '') { $g.target += [double]$n.racks } else { $g.ongoing = $true }
    if (-not $g.strip) { $g.strip = (PartWs $n) }; if (-not $g.alias) { $g.alias = T $n.displayName }; if (-not $g.cut) { $g.cut = T $n.cutTo }
    $s = Set-Up $needs $n $k; if ($s -and $g.setup -notcontains $s) { $g.setup += $s }
  }
  $unfinished = @(); $ongoing = @()
  foreach ($k in $keys.Keys) {
    $g = $keys[$k]; $made = @($wr | Where-Object { $_.key -eq $k }).Count
    $row = [ordered]@{ number = $g.number; alias = $g.alias; cut = $g.cut; strip = $g.strip; length = $g.length; colour = $g.colour; lines = ($g.lines -join ', '); setup = ($g.setup -join '; '); target = $g.target; made = $made; remaining = [Math]::Max(0, $g.target - $made); trial = $g.trial }
    if ($g.ongoing) { $ongoing += [pscustomobject]$row } elseif ($made -lt $g.target) { $unfinished += [pscustomobject]$row }
  }
  $orph = @($wr | Where-Object { -not $keys.Contains($_.key) } | Group-Object key | ForEach-Object { $l = $_.Group | Sort-Object at | Select-Object -Last 1; [pscustomobject]@{ number = $l.number; name = ''; length = $l.length; colour = $l.colour; racks = $_.Count; last = $l.at.ToString('ddd h:mm tt', $us) } } | Sort-Object racks -Descending)
  $doc = [ordered]@{ weekStart = $ws; begin = $begin.ToString('s'); end = $end.ToString('s'); final = $isFinal; complete = ($covered -and ($dataThrough -ge $end -or $now -lt $end)); warning = $warn; sample = [bool]$sch.sample; generated = $now.ToString('s'); racksThrough = $through.ToString('s'); goals = $keys.Count; unfinished = $unfinished; ongoing = $ongoing; orphaned = $orph; needs = $needs }
  $json = $doc | ConvertTo-Json -Depth 8 -Compress
  $tmp = "$file.tmp"; [IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding($false))); Move-Item -LiteralPath $tmp -Destination $file -Force
}
