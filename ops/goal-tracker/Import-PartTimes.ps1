# Makes part-times.json from a spreadsheet saved as CSV: how many minutes one rack of a part normally takes.
# The Goal Tracker then shows an ongoing goal as running while its last rack is newer than twice that time (at least 30 minutes).
# Parts not listed keep the default (6 hours).
#   CSV columns (first row = headers, any order):  part, minutes      and optionally:  length
#   .\Import-PartTimes.ps1 -Csv C:\path\part-times.csv            writes C:\BavarianApps\GoalTracker\part-times.json
#   .\Import-PartTimes.ps1 -Csv ... -WhatIf                        shows what it would write, writes nothing
param([Parameter(Mandatory)][string]$Csv, [string]$Out = 'C:\BavarianApps\GoalTracker', [switch]$WhatIf)
$ErrorActionPreference = 'Stop'
$rows = @(Import-Csv -LiteralPath $Csv)
if (-not $rows.Count) { throw 'The CSV has no rows.' }
$cols = $rows[0].PSObject.Properties.Name
$pc = $cols | ? { $_ -match '^(part|part ?number|number|profile)$' } | Select-Object -First 1
$mc = $cols | ? { $_ -match '^(minutes|min|mins|minutes ?per ?rack|time)$' } | Select-Object -First 1
$lc = $cols | ? { $_ -match '^(length|len)$' } | Select-Object -First 1
if (-not $pc -or -not $mc) { throw "Need columns named part and minutes. Found: $($cols -join ', ')" }
$parts = [ordered]@{}; $bad = @()
foreach ($r in $rows) {
  $p = "$($r.$pc)".Trim(); $m = 0.0
  if (-not $p) { continue }
  if (-not [double]::TryParse("$($r.$mc)".Trim(), [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$m) -or $m -le 0) { $bad += "$p ($($r.$mc))"; continue }
  $len = if ($lc) { "$($r.$lc)".Trim() } else { '' }
  $key = if ($len) { "$p|$len" } else { $p }
  $parts[$key] = [math]::Round($m, 1)
}
"Read $($parts.Count) part time(s)." ; if ($bad.Count) { "Skipped (minutes missing or not a positive number): $($bad -join '; ')" }
if ($WhatIf) { $parts.GetEnumerator() | Select-Object -First 15 | % { "  $($_.Key) = $($_.Value) min" }; return }
if (-not $parts.Count) { throw 'Nothing to write.' }
$doc = [ordered]@{ version = 1; saved = (Get-Date -Format s); parts = $parts }
$path = Join-Path $Out 'part-times.json'
if (Test-Path $path) { Copy-Item $path "$path.bak" -Force }
[IO.File]::WriteAllText($path, ($doc | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding($false)))
"Wrote $path (the tracker picks it up within about 10 seconds)."
