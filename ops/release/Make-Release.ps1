# Make-Release.ps1 - builds the public release zip from ops/release/manifest.txt and REFUSES to build it if any file
# mentions plant details. The list of forbidden words is kept OUTSIDE the repo (it names the plant), by default in
#   release-forbidden.txt (company OneDrive library, folder DataCollectionApps - Documents\OriginalDrawingSources; else %USERPROFILE%)      one term per line; a line starting with re: is a regular expression
# On top of that list it always checks for: private network addresses, UNC share paths, drive-letter plant paths
# and anything that looks like a password, key or token. Output: release-out\FormlauncherApps-<version>.zip (+ .sha256).
param([string]$ForbiddenFile = '', [string]$Out = '')
# The words file is plant data and is kept outside this repository: in the company OneDrive library when this PC has one, else in the user's own folder.
if (-not $ForbiddenFile) { $ForbiddenFile = Join-Path $env:USERPROFILE 'release-forbidden.txt'; if ($env:OneDriveCommercial) { $od = Join-Path $env:OneDriveCommercial 'DataCollectionApps - Documents\OriginalDrawingSources\release-forbidden.txt'; if (Test-Path -LiteralPath $od) { $ForbiddenFile = $od } } }
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path; $repo = Split-Path -Parent (Split-Path -Parent $here)
if (-not $Out) { $Out = Join-Path $repo 'release-out' }
$version = (Get-Content (Join-Path $here 'VERSION') -Raw).Trim()
# No release with a script that does not even parse (0.1.68 shipped a scan helper with a syntax error and it could not start).
Get-ChildItem (Join-Path $repo 'ops') -Recurse -Filter *.ps1 | ForEach-Object { $pe = $null; [void][System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$null, [ref]$pe); if ($pe.Count) { throw ('Syntax error in ' + $_.FullName + ' line ' + $pe[0].Extent.StartLineNumber + ': ' + $pe[0].Message) } }
if (-not (Test-Path $ForbiddenFile)) { throw "The forbidden-words file was not found: $ForbiddenFile. Create it (one plant word per line) before building a release." }
$terms = Get-Content $ForbiddenFile | Where-Object { $_.Trim() -and -not $_.StartsWith('#') } | ForEach-Object { if ($_.StartsWith('re:')) { [pscustomobject]@{ Name = $_.Substring(3); Rx = [regex]::new($_.Substring(3), 'IgnoreCase') } } else { [pscustomobject]@{ Name = $_.Trim(); Rx = [regex]::new('(?<![A-Za-z0-9])' + [regex]::Escape($_.Trim()) + '(?![A-Za-z0-9])', 'IgnoreCase') } } }
if (-not $terms -or $terms.Count -lt 5) { throw "The forbidden-words file looks empty or too short ($ForbiddenFile)." }
$generic = @(
  @{ Name = 'private network address'; Rx = [regex]'\b(192\.168|10\.\d{1,3}|172\.(1[6-9]|2\d|3[01]))\.\d{1,3}\.\d{1,3}\b' },
  @{ Name = 'share path (UNC)'; Rx = [regex]'\\\\[A-Za-z0-9._-]+\\[A-Za-z0-9$._-]+' },
  @{ Name = 'credential-looking value'; Rx = [regex]::new('(password|passwd|secret|token|api[_-]?key)["'']?\s*[:=]\s*["''][A-Za-z0-9/+_\-]{8,}["'']', 'IgnoreCase') },
  @{ Name = 'key-like string'; Rx = [regex]'eyJ[A-Za-z0-9_-]{20,}|sk-[A-Za-z0-9]{20,}|ghp_[A-Za-z0-9]{20,}|AKIA[A-Z0-9]{12,}' })
$rows = Get-Content (Join-Path $here 'manifest.txt') | Where-Object { $_.Trim() -and -not $_.StartsWith('#') } | ForEach-Object { $p = $_.Split('|'); [pscustomobject]@{ Src = $p[0].Trim(); Dest = $p[1].Trim() } }
# the public download address is the one thing the owner has approved to appear in the release (Setup uses it to look for updates); it is removed from each line before the check
$allowed = @('https://github.com/joshbertindesign-byte/Formlauncher-release/raw/main')
$bad = @(); $missing = @()
foreach ($r in $rows) {
  $full = Join-Path $repo $r.Src; if (-not (Test-Path $full)) { $missing += $r.Src; continue }
  $text = [IO.File]::ReadAllText($full); foreach ($ok in $allowed) { $text = $text.Replace($ok, '[approved-download-address]') }; $lines = $text -split "`n"
  foreach ($t in @($terms) + $generic) { for ($i = 0; $i -lt $lines.Count; $i++) { if ($t.Rx.IsMatch($lines[$i])) { $bad += ('{0}:{1}  [{2}]' -f $r.Src, ($i + 1), $t.Name) } } }
}
if ($missing) { Write-Host 'Missing from the repo:' -ForegroundColor Red; $missing | ForEach-Object { '  ' + $_ } }
if ($bad) { Write-Host "REFUSED: plant details found (file:line [what]). Nothing was built." -ForegroundColor Red; $bad | Select-Object -First 60 | ForEach-Object { '  ' + $_ }; if ($bad.Count -gt 60) { '  ... and ' + ($bad.Count - 60) + ' more' }; exit 1 }
if ($missing) { exit 1 }
New-Item -ItemType Directory -Force $Out | Out-Null
$zip = Join-Path $Out "FormlauncherApps-$version.zip"; if (Test-Path $zip) { Remove-Item $zip }
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$hashes = New-Object System.Collections.ArrayList
$za = [IO.Compression.ZipFile]::Open($zip, 'Create')
try {
  foreach ($r in $rows) {
    $full = Join-Path $repo $r.Src; $bytes = [IO.File]::ReadAllBytes($full)
    $e = $za.CreateEntry($r.Dest, 'Optimal'); $s = $e.Open(); $s.Write($bytes, 0, $bytes.Length); $s.Close()
    $h = ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($bytes))).Replace('-', '').ToLower(); [void]$hashes.Add("$h  $($r.Dest)")
  }
  $e = $za.CreateEntry('FILES.sha256'); $w = New-Object IO.StreamWriter($e.Open()); $w.Write((($hashes -join "`n") + "`nversion $version`n")); $w.Close()
} finally { $za.Dispose() }
$zh = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower(); "$zh  $(Split-Path $zip -Leaf)" | Set-Content ($zip + '.sha256') -Encoding ASCII
Write-Host "Built $zip ($([int]((Get-Item $zip).Length / 1KB)) KB, $($rows.Count) files, clean)" -ForegroundColor Green; "SHA256 $zh"
