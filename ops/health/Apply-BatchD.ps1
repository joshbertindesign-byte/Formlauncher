# Batch D: tidy the share root. MOVE (not delete) old test files into C:\BavarianApps\host\retired\share-root\.
# Moves only the named items below. Live folders (GoalTracker, FpScanCopy, DataForms, host, print-relay, ErpExplorerWork, ErpSnapshot,
# terminal-data, terminal-connect, terminal-setup), the platform zip, FormPlatformSetup.zip, _heartbeat_PRODUCTION.txt and 192.168.20.173.txt stay.
# Run in an ELEVATED PowerShell:
#   powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Users\btomme\src\Formlauncher\ops\health\Apply-BatchD.ps1"
# Undo (moves them back):  ... Apply-BatchD.ps1 -Undo
param([switch]$Undo)
$ErrorActionPreference = 'Stop'
$root = 'C:\BavarianApps'; $dst = Join-Path $root 'host\retired\share-root'
$items = 'check-output.txt', 'check-output-C.txt', 'fp-install-test-files', 'fp-install-test-files.zip', 'WebView2-Check', 'WebView2-Check.zip', 'New folder'
function Sig($p) { if (Test-Path -LiteralPath $p -PathType Container) { 'dir:' + @(Get-ChildItem -LiteralPath $p -Recurse -Force).Count } else { 'file:' + (Get-FileHash -LiteralPath $p).Hash } }
New-Item -ItemType Directory -Force -Path $dst | Out-Null
$bad = 0
foreach ($n in $items) {
  $from = if ($Undo) { Join-Path $dst $n } else { Join-Path $root $n }
  $to   = if ($Undo) { Join-Path $root $n } else { Join-Path $dst $n }
  if (-not (Test-Path -LiteralPath $from)) { Write-Host "skip     $n (not there)"; continue }
  if (Test-Path -LiteralPath $to) { Write-Host "SKIP     $n (already exists at destination, not overwritten)" -ForegroundColor Yellow; continue }
  $before = Sig $from
  Move-Item -LiteralPath $from -Destination $to
  $after = if (Test-Path -LiteralPath $to) { Sig $to } else { 'MISSING' }
  if ($before -eq $after -and -not (Test-Path -LiteralPath $from)) { Write-Host "moved    $n" -ForegroundColor Green } else { Write-Host "PROBLEM  $n ($before vs $after)" -ForegroundColor Red; $bad++ }
}
Write-Host ''; Write-Host 'Share root now:'; Get-ChildItem $root | ForEach-Object { '  ' + $_.Name }
if ($bad) { Write-Host "$bad problem(s): tell Claude what is printed above." -ForegroundColor Yellow } else { Write-Host 'Batch D verified.' -ForegroundColor Green }
Write-Host 'Undo: ... Apply-BatchD.ps1 -Undo'
