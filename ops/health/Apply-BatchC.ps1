# Batch C: MOVE (not delete) the old backup copies and the old update helpers from C:\Scripts into C:\BavarianApps\host\retired\.
# Leaves backup-fp.ps1, backup-settings.json and FormPlatformSetup.exe in C:\Scripts (setup exe waits for IT's answer).
# The live backup now runs from host\backup (batch B), so the old backup-fp.ps1 and backup-settings.json in C:\Scripts are left alone
# until the owner chooses to retire them too (they are copies; nothing uses them).
# Run in an ELEVATED PowerShell:
#   powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Users\btomme\src\Formlauncher\ops\health\Apply-BatchC.ps1"
# Undo (moves everything back, removes MOVED.txt):  ... Apply-BatchC.ps1 -Undo
param([switch]$Undo)
$ErrorActionPreference = 'Stop'
$src = 'C:\Scripts'; $dst = 'C:\BavarianApps\host\retired'
$files = 'backup-fp.ps1.bak', 'backup-fp.ps1.bak-20261203', 'backup-fp.v3.bak', 'Update-Share.cmd', 'Update-FromZip.ps1'
New-Item -ItemType Directory -Force -Path $dst | Out-Null
foreach ($f in $files) {
  $from = if ($Undo) { Join-Path $dst $f } else { Join-Path $src $f }
  $to   = if ($Undo) { Join-Path $src $f } else { Join-Path $dst $f }
  if (-not (Test-Path -LiteralPath $from)) { Write-Host "skip     $f (not at $(Split-Path $from))"; continue }
  if (Test-Path -LiteralPath $to) { Write-Host "SKIP     $f (already exists at destination, not overwritten)" -ForegroundColor Yellow; continue }
  Move-Item -LiteralPath $from -Destination $to
  Write-Host "moved    $from -> $to"
}
$note = Join-Path $src 'MOVED.txt'
if ($Undo) { if (Test-Path $note) { Remove-Item -LiteralPath $note } }
else {
  $t = "Old copies and helpers from this folder were moved to C:\BavarianApps\host\retired (7 Dec 2026).`r`nThe live backup script is C:\BavarianApps\host\backup\backup-fp.ps1 (task FormPlatformBackup).`r`nFormPlatformSetup.exe stays here until IT answers.`r`n"
  Set-Content -LiteralPath $note -Value $t -Encoding ASCII
}
Write-Host ''; Write-Host 'Now in C:\Scripts:'; Get-ChildItem $src | ForEach-Object { '  ' + $_.Name }
Write-Host 'Now in host\retired:'; Get-ChildItem $dst | ForEach-Object { '  ' + $_.Name }
Write-Host 'Undo: ... Apply-BatchC.ps1 -Undo'
