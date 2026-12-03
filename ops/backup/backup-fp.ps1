# Form Platform backup (version 3).
#  1. Copies the whole data folder into a dated folder on this PC's disk. This is the backup and it always happens first.
#  2. If an upload folder is set AND can be reached (a folder OneDrive syncs up to SharePoint), also puts ONE zip of that
#     copy there. If it cannot be reached or the zip fails, the local copy still stands, the run is marked WARNING (not
#     failed), and the next night tries again.
#  3. Removes copies older than the keep time (this runs even when the upload was skipped).
#  4. Writes backup-status.json in the backup folder (status ok / warning / error) for Admin > Health and for you.
#
# Your settings do NOT live in this script. Put them in backup-settings.json next to it, so replacing this script with a
# newer one never loses them. Example (all lines optional; anything left out uses the default shown):
#   { "Source": "C:\\BavarianApps", "Destination": "C:\\FPBackups", "UploadFolder": "", "KeepDays": 30 }
# Exit code: 0 = ok, 2 = local copy made but the upload did not happen (warning), 1 = the backup failed.

param([string]$SettingsFile = '')

$Source       = 'C:\BavarianApps'   # the shared folder on the host
$Destination  = 'C:\FPBackups'      # where the dated copies go; a different disk is safer
$UploadFolder = ''                  # a folder that OneDrive syncs to SharePoint; '' = local copies only
$KeepDays     = 30

$ErrorActionPreference = 'Stop'
if ($SettingsFile -eq '') { $SettingsFile = Join-Path $PSScriptRoot 'backup-settings.json' }
if (Test-Path -LiteralPath $SettingsFile) {
  $s = Get-Content -LiteralPath $SettingsFile -Raw | ConvertFrom-Json
  if ($s.Source)       { $Source       = [string]$s.Source }
  if ($s.Destination)  { $Destination  = [string]$s.Destination }
  if ($null -ne $s.UploadFolder) { $UploadFolder = [string]$s.UploadFolder }
  if ($s.KeepDays)     { $KeepDays     = [int]$s.KeepDays }
}
# Stray quote marks around a pasted path (from Copy as path) are removed, so the path works either way.
$Source = $Source.Trim().Trim('"').Trim("'"); $Destination = $Destination.Trim().Trim('"').Trim("'"); $UploadFolder = $UploadFolder.Trim().Trim('"').Trim("'")
$log = Join-Path $Destination 'backup-history.txt'
$statusFile = Join-Path $Destination 'backup-status.json'
function Note($m) { "$(Get-Date -Format 'yyyy-MM-dd HH:mm') $m" | Out-File -Append -Encoding utf8 $log }
function Status($state, $msg, $copy, $uploaded) {
  $o = [ordered]@{ time = (Get-Date).ToString('s'); status = $state; message = $msg; localCopy = $copy; uploaded = $uploaded }
  ($o | ConvertTo-Json) | Out-File -Encoding utf8 $statusFile
}

$copyDir = ''; $uploaded = $false; $warning = ''
try {
  if (-not (Test-Path -LiteralPath $Source)) { throw "Source not found: $Source" }
  New-Item -ItemType Directory -Force -Path $Destination | Out-Null

  $stamp  = Get-Date -Format 'yyyy-MM-dd_HHmm'
  $target = Join-Path $Destination $stamp
  New-Item -ItemType Directory -Force -Path $target | Out-Null

  # /E all subfolders, retry a busy file twice. Exit codes 0 to 7 are success.
  # /XD scans: the scanner images (scans\) are large and have their own retention, so they are left out of this copy and zip.
  robocopy $Source $target /E /XD scans /R:2 /W:5 /NFL /NDL /NP /LOG:"$Destination\last-backup.log" | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "The copy had errors (robocopy exit $LASTEXITCODE). See $Destination\last-backup.log" }
  $copyDir = $target
  Note "Copy OK: $target"

  if ($UploadFolder -ne '') {
    try {
      if (-not (Test-Path -LiteralPath $UploadFolder)) { throw "upload folder not reachable: $UploadFolder" }
      $zip = Join-Path $UploadFolder "FormPlatform_$stamp.zip"
      Compress-Archive -Path "$target\*" -DestinationPath $zip -CompressionLevel Optimal
      Note "Zip placed for upload: $zip"
      $uploaded = $true
      Get-ChildItem -LiteralPath $UploadFolder -Filter 'FormPlatform_*.zip' | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$KeepDays) } | Remove-Item -Force
    }
    catch {
      $warning = "Upload skipped, local copy is safe: $($_.Exception.Message)"
      if ($zip -and (Test-Path -LiteralPath $zip) -and -not $uploaded) { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue }
      Note "WARNING: $warning"
    }
  }

  Get-ChildItem -LiteralPath $Destination -Directory | Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2}_\d{4}$' -and $_.LastWriteTime -lt (Get-Date).AddDays(-$KeepDays) } | Remove-Item -Recurse -Force
  if ($warning -ne '') {
    Note 'Done with a warning.'
    Status 'warning' $warning $copyDir $false
    exit 2
  }
  Note 'Done.'
  Status 'ok' 'Backup completed.' $copyDir $uploaded
  exit 0
}
catch {
  try { Note "FAILED: $($_.Exception.Message)" } catch {}
  try { Status 'error' $_.Exception.Message $copyDir $false } catch {}
  exit 1
}
