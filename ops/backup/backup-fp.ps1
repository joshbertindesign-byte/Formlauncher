# Form Platform backup (version 4): the platform and your data are backed up SEPARATELY.
#  1. Copies the shared folder into a dated folder on this PC's disk, split in two:
#       DATA\      everything people made: records, users, library (forms, structures), media, terminals, the scanner and rack
#                  logger files, settings. THIS is what to restore after the platform has been updated to a newer version.
#       PLATFORM\  the program: launch.html, runtime\ (the kernel), updates\, packs\, docs\, host-tools\, the setup and install
#                  files. An update replaces these, so an old PLATFORM copy is only wanted to go back to that exact version.
#     The two folders keep the shared folder's own layout, so each can be copied straight back over it.
#     Anything not listed as PLATFORM counts as DATA, so a new folder is never left out of the backup by mistake.
#  2. Checks that DATA and PLATFORM together hold every file the shared folder holds (the scanner images in scans\ are left
#     out, as before). A shortfall is reported as a warning.
#  3. If an upload folder is set AND can be reached (a folder OneDrive syncs up to SharePoint), puts TWO zips there:
#     FormPlatform_<date>_DATA.zip and FormPlatform_<date>_PLATFORM.zip. If it cannot be reached or a zip fails, the local copy
#     still stands, the run is marked WARNING (not failed), and the next night tries again.
#  4. Removes copies older than the keep time (this runs even when the upload was skipped).
#  5. Writes backup-status.json in the backup folder (status ok / warning / error) for Admin > Health and for you.
#
# Your settings do NOT live in this script. Put them in backup-settings.json next to it, so replacing this script with a
# newer one never loses them. Example (all lines optional; anything left out uses the default shown):
#   { "Source": "C:\\BavarianApps", "Destination": "C:\\FPBackups", "UploadFolder": "", "KeepDays": 30 }
# Optional: "PlatformPaths": [ ... ] replaces the list of program paths below (paths relative to Source, a * is allowed in the
# last part of a name); "DataInsidePlatform": [ ... ] is the list of folders that sit inside a platform folder but are data.
# Exit code: 0 = ok, 2 = local copy made but the upload or the check did not pass (warning), 1 = the backup failed.

param([string]$SettingsFile = '')

$Source       = 'C:\BavarianApps'   # the shared folder on the host
$Destination  = 'C:\FPBackups'      # where the dated copies go; a different disk is safer
$UploadFolder = ''                  # a folder that OneDrive syncs to SharePoint; '' = local copies only
$KeepDays     = 30            # days of zips kept in the upload folder (SharePoint)
$LocalKeepDays = 7           # days of dated copies kept on this PC (C:\FPBackups)
$ExtraSources = @()                 # other folders to back up (see backup-settings.json "ExtraSources")
# The program, not the data. Everything else is data. (From docs/share-manifest.json "program", plus the loose install files.)
$PlatformPaths = @(
  'DataForms\launch.html', 'DataForms\runtime', 'DataForms\updates', 'DataForms\packs', 'DataForms\docs', 'DataForms\host-tools',
  'DataForms\shell', 'DataForms\webview2', 'DataForms\terminal-setup', 'DataForms\FormPlatform.exe',
  'DataForms\READ ME FIRST.txt', 'DataForms\SHARE-VERSION.json', 'DataForms\share-manifest.json',
  'terminal-connect', 'terminal-setup', 'WebView2-Check', 'fp-install-test-files',
  'FormPlatform-Share-*.zip', 'FormPlatformSetup.zip', 'fp-install-test-files.zip', 'WebView2-Check.zip', 'check-output*.txt'
)
$DataInsidePlatform = @('DataForms\terminal-setup\registered')

$ErrorActionPreference = 'Stop'
if ($SettingsFile -eq '') { $SettingsFile = Join-Path $PSScriptRoot 'backup-settings.json' }
if (Test-Path -LiteralPath $SettingsFile) {
  $s = Get-Content -LiteralPath $SettingsFile -Raw | ConvertFrom-Json
  if ($s.Source)       { $Source       = [string]$s.Source }
  if ($s.Destination)  { $Destination  = [string]$s.Destination }
  if ($null -ne $s.UploadFolder) { $UploadFolder = [string]$s.UploadFolder }
  if ($s.KeepDays)     { $KeepDays     = [int]$s.KeepDays }
  if ($s.LocalKeepDays) { $LocalKeepDays = [int]$s.LocalKeepDays }
  if ($s.ExtraSources) { $ExtraSources = @($s.ExtraSources) }
  if ($s.PlatformPaths)      { $PlatformPaths      = @($s.PlatformPaths | ForEach-Object { [string]$_ }) }
  if ($null -ne $s.DataInsidePlatform) { $DataInsidePlatform = @($s.DataInsidePlatform | ForEach-Object { [string]$_ }) }
}
# Stray quote marks around a pasted path (from Copy as path) are removed, so the path works either way.
$Source = $Source.Trim().Trim('"').Trim("'"); $Destination = $Destination.Trim().Trim('"').Trim("'"); $UploadFolder = $UploadFolder.Trim().Trim('"').Trim("'")
$log = Join-Path $Destination 'backup-history.txt'
$statusFile = Join-Path $Destination 'backup-status.json'
function Note($m) { "$(Get-Date -Format 'yyyy-MM-dd HH:mm') $m" | Out-File -Append -Encoding utf8 $log }
function Status($state, $msg, $copy, $uploaded, $extra) {
  $o = [ordered]@{ time = (Get-Date).ToString('s'); status = $state; message = $msg; localCopy = $copy; uploaded = $uploaded }
  if ($extra) { foreach ($k in $extra.Keys) { $o[$k] = $extra[$k] } }
  ($o | ConvertTo-Json) | Out-File -Encoding utf8 $statusFile
}
# robocopy exit codes 0 to 7 are success; 8 and above are errors.
function Robo($from, $to, $extraArgs, $logMode) {
  $a = @($from, $to) + $extraArgs + @('/R:2', '/W:5', '/NFL', '/NDL', '/NP', "$logMode`:$Destination\last-backup.log")
  & robocopy @a | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "The copy had errors (robocopy exit $LASTEXITCODE) copying $from. See $Destination\last-backup.log" }
}
function CountFiles($dir) { if (-not (Test-Path -LiteralPath $dir)) { return 0 }; @(Get-ChildItem -LiteralPath $dir -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.FullName -notmatch '\\scans\\' }).Count }

$copyDir = ''; $uploaded = $false; $warning = ''; $extra = [ordered]@{}
try {
  if (-not (Test-Path -LiteralPath $Source)) { throw "Source not found: $Source" }
  New-Item -ItemType Directory -Force -Path $Destination | Out-Null

  $stamp  = Get-Date -Format 'yyyy-MM-dd_HHmm'
  $target = Join-Path $Destination $stamp
  $dataDir = Join-Path $target 'DATA'; $platDir = Join-Path $target 'PLATFORM'
  New-Item -ItemType Directory -Force -Path $dataDir, $platDir | Out-Null

  # Which real files and folders are platform (names with a * are looked up now).
  $platItems = @()
  foreach ($p in $PlatformPaths) {
    $full = Join-Path $Source $p
    $platItems += @(Get-Item -Path $full -Force -ErrorAction SilentlyContinue)   # Get-Item, not Get-ChildItem: a folder itself, not its contents
  }
  $platDirs  = @($platItems | Where-Object { $_.PSIsContainer } | ForEach-Object { $_.FullName })
  $platFiles = @($platItems | Where-Object { -not $_.PSIsContainer } | ForEach-Object { $_.FullName })

  # DATA: the whole shared folder except the platform paths. /XD scans: the scanner images (scans\) are large and have their
  # own retention, so they are left out of this copy and the zips.
  $dataArgs = @('/E', '/XD', 'scans') + $platDirs
  if ($platFiles.Count) { $dataArgs += @('/XF') + $platFiles }
  Robo $Source $dataDir $dataArgs '/LOG'
  # robocopy leaves an empty folder where it skipped a platform folder; take those out so DATA holds only data.
  foreach ($d in $platDirs) {
    $stub = Join-Path $dataDir ($d.Substring($Source.TrimEnd('\').Length).TrimStart('\'))
    if ((Test-Path -LiteralPath $stub) -and -not (Get-ChildItem -LiteralPath $stub -Recurse -File -Force -ErrorAction SilentlyContinue)) { Remove-Item -LiteralPath $stub -Recurse -Force }
  }
  # Data folders that sit inside a platform folder (for example the registered terminals).
  foreach ($d in $DataInsidePlatform) {
    $from = Join-Path $Source $d
    if (Test-Path -LiteralPath $from) { Robo $from (Join-Path $dataDir $d) @('/E') '/LOG+' }
  }
  # PLATFORM: each listed folder or file, in its own place (so the layout matches the shared folder).
  foreach ($d in $platDirs) {
    $rel = $d.Substring($Source.TrimEnd('\').Length).TrimStart('\')
    $skip = @(); foreach ($x in $DataInsidePlatform) { $xf = Join-Path $Source $x; if ($xf.StartsWith($d + '\', [StringComparison]::OrdinalIgnoreCase)) { $skip += $xf } }
    $args2 = @('/E'); if ($skip.Count) { $args2 += @('/XD') + $skip }
    Robo $d (Join-Path $platDir $rel) $args2 '/LOG+'
  }
  foreach ($f in $platFiles) {
    $rel = $f.Substring($Source.TrimEnd('\').Length).TrimStart('\')
    $relDir = Split-Path $rel -Parent
    Robo (Split-Path $f -Parent) (Join-Path $platDir $relDir) @((Split-Path $f -Leaf)) '/LOG+'
  }
  # EXTRA SOURCES (added 13 Dec 2026): folders outside the shared folder, each copied into its own folder of the dated copy and
  # zipped as FormPlatform_<date>_<Name>.zip. Set in backup-settings.json: "ExtraSources": [ { "Name": "...", "Path": "...", "ExcludeDirs": [...], "ExcludeFiles": [...] } ]
  # ExcludeFiles holds full paths. A missing folder or a failed copy is a WARNING for that source; the rest still runs.
  foreach ($x in $ExtraSources) {
    try {
      $xn = [string]$x.Name; $xp = ([string]$x.Path).Trim().Trim('"')
      if ($xn -notmatch '^[A-Za-z0-9_-]{1,40}$') { throw "extra source name not allowed: $xn" }
      if (-not (Test-Path -LiteralPath $xp)) { throw "extra source not found: $xp" }
      $xa = @('/E'); if ($x.ExcludeDirs) { $xa += @('/XD') + @($x.ExcludeDirs | ForEach-Object { [string]$_ }) }; if ($x.ExcludeFiles) { $xa += @('/XF') + @($x.ExcludeFiles | ForEach-Object { [string]$_ }) }
      Robo $xp (Join-Path $target $xn) $xa '/LOG+'
      $extra["files_$xn"] = CountFiles (Join-Path $target $xn)
      Note "Extra source OK: $xn ($($extra["files_$xn"]) files from $xp)"
    }
    catch {
      $w2 = "Extra source $([string]$x.Name) skipped: $($_.Exception.Message)"
      $warning = if ($warning) { "$warning $w2" } else { $w2 }
      Note "WARNING: $w2"
    }
  }
  $copyDir = $target
  $nData = CountFiles $dataDir; $nPlat = CountFiles $platDir; $nSrc = CountFiles $Source
  $extra['dataFiles'] = $nData; $extra['platformFiles'] = $nPlat; $extra['sourceFiles'] = $nSrc
  Note "Copy OK: $target (DATA $nData files, PLATFORM $nPlat files; the shared folder holds $nSrc)"
  # Files appear and go while this runs (heartbeats, logs), so a small difference is normal; a real gap is not.
  if (($nData + $nPlat) -lt ($nSrc - [Math]::Max(5, [int]($nSrc * 0.005)))) {
    $warning = "The backup holds fewer files than the shared folder ($($nData + $nPlat) of $nSrc). Check $Destination\last-backup.log."
    Note "WARNING: $warning"
  }

  if ($UploadFolder -ne '') {
    try {
      if (-not (Test-Path -LiteralPath $UploadFolder)) { throw "upload folder not reachable: $UploadFolder" }
      $zips = @()
      foreach ($part in (@('DATA', 'PLATFORM') + @($ExtraSources | Where-Object { Test-Path -LiteralPath (Join-Path $target ([string]$_.Name)) } | ForEach-Object { [string]$_.Name }))) {
        $zip = Join-Path $UploadFolder "FormPlatform_${stamp}_$part.zip"; $zips += $zip
        Compress-Archive -Path (Join-Path $target "$part\*") -DestinationPath $zip -CompressionLevel Optimal
        Note "Zip placed for upload: $zip"
      }
      $uploaded = $true
      Get-ChildItem -LiteralPath $UploadFolder -Filter 'FormPlatform_*.zip' | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$KeepDays) } | Remove-Item -Force
    }
    catch {
      $up = "Upload skipped, local copy is safe: $($_.Exception.Message)"
      $warning = if ($warning) { "$warning $up" } else { $up }
      foreach ($z in $zips) { if ($z -and (Test-Path -LiteralPath $z) -and -not $uploaded) { Remove-Item -LiteralPath $z -Force -ErrorAction SilentlyContinue } }
      Note "WARNING: $up"
    }
  }

  Get-ChildItem -LiteralPath $Destination -Directory | Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2}_\d{4}$' -and $_.LastWriteTime -lt (Get-Date).AddDays(-$LocalKeepDays) } | Remove-Item -Recurse -Force
  if ($warning -ne '') {
    Note 'Done with a warning.'
    Status 'warning' $warning $copyDir $uploaded $extra
    exit 2
  }
  Note 'Done.'
  Status 'ok' 'Backup completed.' $copyDir $uploaded $extra
  exit 0
}
catch {
  try { Note "FAILED: $($_.Exception.Message)" } catch {}
  try { Status 'error' $_.Exception.Message $copyDir $false $extra } catch {}
  exit 1
}
