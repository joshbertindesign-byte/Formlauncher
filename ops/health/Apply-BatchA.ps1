# Batch A: create C:\BavarianApps\host\ and COPY three files into it. Originals are not touched, no task is changed.
# Run in an ELEVATED PowerShell (the share is write-denied for normal accounts):
#   powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Users\btomme\src\Formlauncher\ops\health\Apply-BatchA.ps1"
# Add -VerifyOnly to only re-check later (for example a minute after, in case SentinelOne removed a .ps1).
param([switch]$VerifyOnly, [string]$Share = 'C:\BavarianApps', [string]$Repo = 'C:\Users\btomme\src\Formlauncher')
$ErrorActionPreference = 'Stop'
$host_ = Join-Path $Share 'host'
$items = @(
  @{ From = 'C:\Scripts\backup-fp.ps1';       To = 'host\backup\backup-fp.ps1' },
  @{ From = 'C:\Scripts\backup-settings.json'; To = 'host\backup\backup-settings.json' },
  @{ From = (Join-Path $Repo 'ops\tools\drift-check.ps1'); To = 'host\tools\drift-check.ps1' }
)
function Check {
  $bad = 0
  foreach ($i in $items) {
    $dst = Join-Path $Share $i.To
    if (-not (Test-Path -LiteralPath $dst)) { Write-Host "MISSING  $($i.To)" -ForegroundColor Red; $bad++; continue }
    $a = (Get-FileHash -LiteralPath $i.From).Hash; $b = (Get-FileHash -LiteralPath $dst).Hash
    if ($a -eq $b) { Write-Host "OK       $($i.To) matches $($i.From)" -ForegroundColor Green } else { Write-Host "DIFFERENT $($i.To)" -ForegroundColor Red; $bad++ }
  }
  return $bad
}
if (-not $VerifyOnly) {
  foreach ($d in 'backup', 'health', 'tools', 'retired') { New-Item -ItemType Directory -Force -Path (Join-Path $host_ $d) | Out-Null }
  foreach ($i in $items) { Copy-Item -LiteralPath $i.From -Destination (Join-Path $Share $i.To) -Force; Write-Host "copied   $($i.From) -> $($i.To)" }
  $readme = "Admin-only folder for the host PC's own scripts and tools (health checker, backup, helpers).`r`nbackup\  nightly backup script and settings (copy; the live task still uses C:\Scripts until batch B)`r`nhealth\  systems health checker (later)`r`ntools\   admin helpers such as drift-check.ps1`r`nretired\ old files kept but not used`r`nThe repo (ops\health, ops\backup, ops\tools) is the source; keep this folder in step with it.`r`n"
  Set-Content -LiteralPath (Join-Path $host_ 'README.txt') -Value $readme -Encoding ASCII
  Write-Host 'Waiting 60 s to see whether endpoint security removes anything...'
  Start-Sleep 60
}
$bad = Check
if ($bad) { Write-Host "$bad problem(s). Tell Claude exactly what is printed above." -ForegroundColor Yellow } else { Write-Host 'Batch A verified: all copies present and identical.' -ForegroundColor Green }
Write-Host 'Undo: Remove-Item -Recurse -Force C:\BavarianApps\host   (originals were never touched)'
exit $bad
