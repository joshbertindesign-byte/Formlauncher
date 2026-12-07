# Sync-Host: copy the repo's host-side scripts into C:\BavarianApps\host (the live copy). Visible, asks before each file, never deletes.
# Run in an ELEVATED PowerShell (the share is write-denied for normal accounts):
#   powershell -NoProfile -ExecutionPolicy Bypass -File ops\tools\Sync-Host.ps1            (asks per file)
#   ... -WhatIfOnly   shows what would be copied and changes nothing
param([switch]$WhatIfOnly, [string]$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path, [string]$Share = 'C:\BavarianApps')
$map = @(
  @{ From = 'ops\backup\backup-fp.ps1';   To = 'host\backup\backup-fp.ps1' },
  @{ From = 'ops\tools\drift-check.ps1';  To = 'host\tools\drift-check.ps1' },
  @{ From = 'ops\tools\Sync-Host.ps1';    To = 'host\tools\Sync-Host.ps1' }
)
# NOT synced on purpose: host\backup\backup-settings.json (host-only settings), host\retired\ (old files), any exe (waits for IT's answer).
function Get-Sha($p) { if (Test-Path -LiteralPath $p) { (Get-FileHash -LiteralPath $p).Hash } else { $null } }
foreach ($m in $map) {
  $a = Join-Path $Repo $m.From; $b = Join-Path $Share $m.To
  if (-not (Test-Path -LiteralPath $a)) { Write-Host "skip   $($m.From) (not in the repo)"; continue }
  if ((Get-Sha $a) -eq (Get-Sha $b)) { Write-Host "same   $($m.To)"; continue }
  Write-Host "differs: $($m.From) -> $($m.To)" -ForegroundColor Yellow
  if ($WhatIfOnly) { continue }
  $ans = Read-Host '  copy it? (y/n)'
  if ($ans -eq 'y') {
    New-Item -ItemType Directory -Force -Path (Split-Path $b) | Out-Null
    if (Test-Path -LiteralPath $b) { Copy-Item -LiteralPath $b -Destination ($b + '.bak-' + (Get-Date -Format yyyyMMdd-HHmm)) }
    Copy-Item -LiteralPath $a -Destination $b -Force
    Write-Host ('  copied, hash ' + $(if ((Get-Sha $a) -eq (Get-Sha $b)) { 'matches' } else { 'DIFFERENT' }))
  }
}
