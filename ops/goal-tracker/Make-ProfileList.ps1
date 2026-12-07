# Writes a small lookup list for the needs entry form (enter-needs.html) from the frozen ERP profile snapshot.
# Read-only on the snapshot. Output: <DataDir>\profile-list.json  (plant data: never commit it).
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\Make-ProfileList.ps1
param([string]$Snapshot = 'C:\BavarianApps\ErpSnapshot\erp-profiles.json', [string]$DataDir = 'C:\BavarianApps\GoalTracker')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Web.Extensions
$ser = New-Object System.Web.Script.Serialization.JavaScriptSerializer; $ser.MaxJsonLength = [int]::MaxValue
$snap = $ser.DeserializeObject([IO.File]::ReadAllText($Snapshot))
$list = @()
foreach ($p in $snap['profiles']) {
  $lens = @(); foreach ($l in $p['lengths']) { $lens += [string]$l['code'] }
  $cols = @(); foreach ($c in $p['colours']) { $n = [string]$c['name']; if ($n -eq '') { $n = [string]$c['code'] }; $cols += $n }
  $pc = $null; if ($null -ne $p['piecesPerRack']) { $pc = [int]$p['piecesPerRack'] }
  $list += [pscustomobject]@{ number = [string]$p['number']; name = ([string]$p['labelName']).Trim(); active = [bool]$p['active']; pieces = $pc; lengths = @($lens); colours = @($cols) }
}
$out = [pscustomobject]@{ made = (Get-Date).ToString('s'); from = (Split-Path -Leaf $Snapshot); profiles = @($list) }
$path = Join-Path $DataDir 'profile-list.json'
[IO.File]::WriteAllText($path, ($out | ConvertTo-Json -Depth 5 -Compress), (New-Object Text.UTF8Encoding($false)))
"Wrote $path ($($list.Count) profiles)"