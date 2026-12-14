# Sync-Multiscan.ps1 - keeps Multiscan in step with the server. Runs quietly in the background on a PC that has the Multiscan step.
#   powershell -ExecutionPolicy Bypass -File Sync-Multiscan.ps1 -Loop          (what the scheduled task runs)
#   powershell -ExecutionPolicy Bypass -File Sync-Multiscan.ps1 -Once          (one pass, used by Setup)
# READS  the profile library (cloud document 'multiscan-library') into multiscan\library, and the people list (names only, never PINs) into
#        multiscan\people. Both are written only when they changed on the server, and only when the downloaded copy is whole, so a bad
#        download never replaces a working library. If the server cannot be reached the copies already here keep working.
# WRITES Multiscan's own reading files (samples-*.csv, scans-*.csv in multiscan\scans\feed) to the cloud, each once, the same way the scanner
#        uploader sends the scanner's files, so ScanQC sees them. Only accounts that may send scanner files do this; others just skip it.
# READS BACK the reading files other PCs sent into multiscan\scans\remote (only on a PC with no scan copier; Setup points Multiscan at that folder there).
# Uses this PC's sign-in (config\device-config.js beside the tools folder). ASCII only; PowerShell 5.1.
param([string]$Root = '', [switch]$Loop, [switch]$Once, [int]$Seconds = 60, [switch]$DryRun)
$ErrorActionPreference = 'Stop'
if ($Loop -and -not $DryRun) { $created = $false; $script:OneCopy = New-Object System.Threading.Mutex($true, 'Local\FormPlatform-Sync-Multiscan', [ref]$created); if (-not $created) { Write-Host 'The Multiscan sync is already running for this Windows user.'; exit 3 } }
if (-not $Root) { $Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path) }
$ms = Join-Path $Root 'multiscan'; $cfgDir = Join-Path $Root 'config'; $Config = Join-Path $cfgDir 'device-config.js'
$stateFile = Join-Path $cfgDir 'multiscan-sync.json'; $logFile = Join-Path $cfgDir 'multiscan-sync-log.txt'
function Log($t) { $l = '{0}  {1}' -f (Get-Date -Format 's'), $t; Write-Host $l; if (-not $DryRun) { try { if ((Test-Path $logFile) -and (Get-Item $logFile).Length -gt 1MB) { Move-Item $logFile ($logFile + '.old') -Force }; Add-Content -LiteralPath $logFile -Value $l } catch { } } }
function Sha($s) { $b = [Text.Encoding]::UTF8.GetBytes($s); ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($b)) -replace '-', '').ToLower() }
$utf8 = New-Object System.Text.UTF8Encoding($false)
# settings from multiscan.ini (same file the helper reads): scans= and ownfeed=
$set = @{ scans = (Join-Path $ms 'scans'); ownfeed = '' }
$ini = Join-Path $ms 'multiscan.ini'; if (Test-Path -LiteralPath $ini) { foreach ($l in Get-Content -LiteralPath $ini) { if ($l -match '^\s*(\w+)\s*=\s*(.+?)\s*$') { $set[$matches[1].ToLower()] = $matches[2] } } }
if (-not $set.ownfeed) { $set.ownfeed = Join-Path $set.scans 'feed' }
$t = [IO.File]::ReadAllText($Config); $cfg = ($t -replace '^\s*window\.FP_DEVICE\s*=\s*', '' -replace ';\s*$', '') | ConvertFrom-Json
$sess = @{ token = ''; exp = [DateTime]::MinValue }
function SignIn {
  $body = (@{ email = $cfg.email; password = $cfg.password } | ConvertTo-Json -Compress)
  $r = Invoke-WebRequest -Uri ($cfg.url + '/auth/v1/token?grant_type=password') -Method POST -Headers @{ apikey = $cfg.key } -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json' -UseBasicParsing -TimeoutSec 40
  $j = $r.Content | ConvertFrom-Json; $sess.token = $j.access_token; $sess.exp = (Get-Date).AddSeconds($j.expires_in - 120)
}
function Hdr { if ($sess.exp -lt (Get-Date)) { SignIn }; @{ apikey = $cfg.key; Authorization = "Bearer $($sess.token)" } }
function Body($r) { $utf8.GetString($r.RawContentStream.ToArray()) }   # the real UTF-8 text (Content can be mis-decoded on 5.1)
function Code($e) { $c = 0; try { $c = [int]$e.Exception.Response.StatusCode } catch { }; $c }
function SiteQ { if ($cfg.site -and $cfg.site -ne 'main') { '&site=eq.' + [Uri]::EscapeDataString([string]$cfg.site) } else { '' } }
function Load-State { $s = @{}; if (Test-Path $stateFile) { try { (Get-Content $stateFile -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $s[$_.Name] = $_.Value } } catch { } }; $s }
function Save-State($s) { if (-not $DryRun) { ($s | ConvertTo-Json -Compress) | Set-Content -LiteralPath $stateFile -Encoding UTF8 } }
function Atomic-Write([string]$path, [string]$text) { $tmp = $path + '.new'; [IO.File]::WriteAllText($tmp, $text, $utf8); if (Test-Path -LiteralPath $path) { Move-Item -LiteralPath $tmp -Destination $path -Force } else { Move-Item -LiteralPath $tmp -Destination $path } }
function Whole-Json([string]$s) { $s = $s.Trim(); ($s.Length -gt 2) -and $s.StartsWith('{') -and $s.EndsWith('}') }
function Part([string]$field) {   # one field of the library document, as the server's own JSON text (never re-written here)
  $h = Hdr; $h['Accept'] = 'application/vnd.pgrst.object+json'
  $r = Invoke-WebRequest -Uri ($cfg.url + '/rest/v1/documents?key=eq.multiscan-library' + (SiteQ) + '&select=' + $field + ':value->' + $field) -Headers $h -UseBasicParsing -TimeoutSec 120
  $b = (Body $r).Trim(); $m = [regex]::Match($b, '^\{\s*"' + $field + '"\s*:\s*(.*)\}$', 'Singleline')
  if (-not $m.Success) { throw "the library's $field part came back in an unexpected form" }
  $v = $m.Groups[1].Value.Trim(); if (-not (Whole-Json $v)) { throw "the library's $field part is missing or not whole" }; $v
}
function Pass-Library($st) {
  $r = Invoke-WebRequest -Uri ($cfg.url + '/rest/v1/documents?key=eq.multiscan-library' + (SiteQ) + '&select=updated_at') -Headers (Hdr) -UseBasicParsing -TimeoutSec 40
  $rows = @((Body $r) | ConvertFrom-Json); if ($rows.Count -eq 1 -and $rows[0] -is [array]) { $rows = @($rows[0]) }; if (-not $rows.Count) { return 'library: not on the server yet (the host publishes it)' }
  $stamp = [string]$rows[0].updated_at; $have = (Test-Path (Join-Path $ms 'library\outlines.json')) -and (Test-Path (Join-Path $ms 'library\parts.json'))
  if ($have -and $st.libStamp -eq $stamp) { return $null }
  if ($DryRun) { return 'library: would download (server copy dated ' + $stamp + ')' }
  $o = Part 'outlines'; $p = Part 'specs'   # both downloaded and checked before either file is replaced
  $lib = Join-Path $ms 'library'; New-Item -ItemType Directory -Force $lib | Out-Null
  Atomic-Write (Join-Path $lib 'outlines.json') $o; Atomic-Write (Join-Path $lib 'parts.json') $p
  $st.libStamp = $stamp; return 'library: updated from the server (' + [math]::Round(($o.Length + $p.Length) / 1KB) + ' KB, dated ' + $stamp + ')'
}
function Pass-People($st) {
  if ($st.peopleAt -and ((Get-Date) - [datetime]$st.peopleAt).TotalMinutes -lt 10) { return $null }
  if ($DryRun) { return 'people: would refresh' }
  $h = Hdr; $r = Invoke-WebRequest -Uri ($cfg.url + '/rest/v1/rpc/fp_multiscan_people') -Method POST -Headers $h -Body '{}' -ContentType 'application/json' -UseBasicParsing -TimeoutSec 40
  $j = (Body $r) | ConvertFrom-Json; $dir = Join-Path $ms 'people'; New-Item -ItemType Directory -Force $dir | Out-Null
  $ops = [ordered]@{}; if ($j.operators) { foreach ($pr in $j.operators.PSObject.Properties) { $ops[[string]$pr.Name] = @{ name = [string]$pr.Value } } }
  $cfgOut = @{ shifts = @($j.shifts); activeLines = @($j.lines) }
  Atomic-Write (Join-Path $dir 'operators.json') (ConvertTo-Json -InputObject @{ operators = $ops } -Depth 5 -Compress)
  Atomic-Write (Join-Path $dir 'config.json') (ConvertTo-Json -InputObject $cfgOut -Depth 5 -Compress)
  $st.peopleAt = (Get-Date).ToString('o'); return 'people: refreshed (' + $ops.Count + ' people)'
}
function ScanKey($name) { $p = ''; if ($cfg.site -and $cfg.site -ne 'main') { $p = $cfg.site + '__' }; $p + ($name -replace '[^A-Za-z0-9._-]', '_') + '__' + (Sha $name).Substring(0, 8) }   # same rule as the scanner uploader
# ===== THE SWITCH for sending Scan Watch's own readings (tab "New scan") to the service ======================================================
# $false: readings stay on the PC that made them and are never sent, not even later. Owner, 13 Dec 2026: New scan is not approved for use yet.
# $true : readings made from then on are sent. To switch on: change the next line to $true, release, update the PCs. Nothing else.
# (A day's reading file that was started while this was off and is added to on the day it is switched on goes up whole.)
$SendReadings = $false
$script:noSend = $false
function Pass-Send {
  $dir = $set.ownfeed; if ($script:noSend -or -not (Test-Path -LiteralPath $dir)) { return $null }
  $upState = Join-Path $cfgDir 'multiscan-upload.json'; $st = @{}; if (Test-Path $upState) { try { (Get-Content $upState -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $st[$_.Name] = [long]$_.Value } } catch { } }
  if (-not $SendReadings) {   # switched off: note each reading file as dealt with, so it is not sent when the switch is turned on later
    $held = @(Get-ChildItem -LiteralPath $dir -File | Where-Object { $_.Name -match '^(samples|scans)-.+\.csv$' -and $st[$_.Name] -ne $_.Length }); if (-not $held.Count) { return $null }
    if ($DryRun) { return 'readings: would keep ' + $held.Count + ' file(s) on this PC (sending is switched off)' }
    foreach ($fi in $held) { $st[$fi.Name] = $fi.Length }; ($st | ConvertTo-Json -Compress) | Set-Content -LiteralPath $upState -Encoding UTF8
    return 'readings: ' + $held.Count + ' file(s) kept on this PC, not sent (sending is switched off until New scan is approved)'
  }
  $cut = (Get-Date).AddSeconds(-20)
  $new = @(Get-ChildItem -LiteralPath $dir -File | Where-Object { $_.Name -match '^(samples|scans)-.+\.csv$' -and $_.LastWriteTime -lt $cut -and $st[$_.Name] -ne $_.Length } | Sort-Object LastWriteTime | Select-Object -First 40)
  if (-not $new.Count) { return $null }
  if ($DryRun) { return 'readings: would send ' + $new.Count + ' files' }
  $rows = @()
  foreach ($fi in $new) {
    $key = ScanKey $fi.Name; $data = [IO.File]::ReadAllBytes($fi.FullName); if ($data.Length -ne $fi.Length) { continue }
    $h = Hdr; $h['x-upsert'] = 'true'
    try { [void](Invoke-WebRequest -Uri ($cfg.url + '/storage/v1/object/scanner/' + [Uri]::EscapeDataString($key)) -Method POST -Headers $h -Body $data -ContentType 'text/csv' -UseBasicParsing -TimeoutSec 60) }
    catch { $c = Code $_; if ($c -eq 401) { $sess.exp = [DateTime]::MinValue }; if ($c -eq 403) { $script:noSend = $true; return 'readings: this PC''s account may not send readings (they stay on this PC)' }; throw "upload of $($fi.Name) refused (status $c)" }
    $rows += '{"name":' + (ConvertTo-Json $fi.Name -Compress) + ',"path":' + (ConvertTo-Json $key -Compress) + ',"size":' + $fi.Length + '}'; $st[$fi.Name] = $fi.Length
  }
  if ($rows.Count) {
    $h = Hdr; $h['Prefer'] = 'resolution=merge-duplicates,return=minimal'
    try { [void](Invoke-WebRequest -Uri ($cfg.url + '/rest/v1/scan_files') -Method POST -Headers $h -Body ([Text.Encoding]::UTF8.GetBytes('[' + ($rows -join ',') + ']')) -ContentType 'application/json' -UseBasicParsing -TimeoutSec 40) }
    catch { throw "the reading list was refused (status $(Code $_))" }
    ($st | ConvertTo-Json -Compress) | Set-Content -LiteralPath $upState -Encoding UTF8   # saved only after the list is accepted
  }
  'readings: sent ' + $rows.Count + ' file(s)'
}
$script:noPull = $false
function Pass-Pull($st) {   # READ BACK: reading files other PCs sent (scanner copier exports and Multiscan readings) -> multiscan\scans\remote, for PCs that have no scan copier of their own
  # not needed where the files are already on this PC: the scan copier is set up here (its settings file exists; the program file alone is in every install), or the scanner sync keeps a copy
  if ($script:noPull -or (Test-Path (Join-Path $Root 'scanner\fp-scan-copy.ini')) -or (Test-Path (Join-Path $cfgDir 'sync-scanner.json'))) { return $null }
  $dest = Join-Path $set.scans 'remote'; $own = $set.ownfeed
  $cur = [long]0; if ($st.pullSeq) { $cur = [long]$st.pullSeq }
  $since = ''; if (-not $st.pullSeq) { $since = '&received_at=gt.' + [Uri]::EscapeDataString((Get-Date).AddDays(-60).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')) }
  try { $r = Invoke-WebRequest -Uri ($cfg.url + '/rest/v1/scan_files?select=name,path,seq&name=like.*.csv&seq=gt.' + $cur + $since + '&order=seq.asc&limit=40') -Headers (Hdr) -UseBasicParsing -TimeoutSec 40 }
  catch { if ((Code $_) -eq 403) { $script:noPull = $true; return 'history: this PC''s account may not read other PCs'' readings (it shows its own)' }; throw }
  $rows = @((Body $r) | ConvertFrom-Json); if ($rows.Count -eq 1 -and $rows[0] -is [array]) { $rows = @($rows[0]) }; if (-not $rows.Count) { return $null }
  if ($DryRun) { return 'history: would fetch ' + $rows.Count + ' file(s)' }
  New-Item -ItemType Directory -Force $dest | Out-Null; $got = 0; $max = $cur
  foreach ($row in $rows) {
    $n = [string]$row.name; if ($n -notmatch '^(samples|scans)-[\w.\-]+\.csv$') { $max = [math]::Max($max, [long]$row.seq); continue }
    if (-not (Test-Path -LiteralPath (Join-Path $own $n))) {   # a file this PC wrote itself is already read from its own folder
      $f = Join-Path $dest $n
      if (-not (Test-Path -LiteralPath $f)) {
        $rr = Invoke-WebRequest -Uri ($cfg.url + '/storage/v1/object/authenticated/scanner/' + [Uri]::EscapeDataString([string]$row.path)) -Headers (Hdr) -UseBasicParsing -TimeoutSec 60
        $tmp = $f + '.new'; [IO.File]::WriteAllBytes($tmp, $rr.RawContentStream.ToArray()); Move-Item -LiteralPath $tmp -Destination $f; $got++
      }
    }
    $max = [math]::Max($max, [long]$row.seq)
  }
  $st.pullSeq = [string]$max; 'history: fetched ' + $got + ' reading file(s) from other PCs'
}
function Run-Pass {
  $st = Load-State; $did = $false
  foreach ($name in 'Pass-Library', 'Pass-People', 'Pass-Send', 'Pass-Pull') {
    try { $m = if ($name -eq 'Pass-Send') { Pass-Send } else { & $name $st }; if ($m) { Log $m; $did = $true } } catch { Log ('problem: ' + $name.Replace('Pass-', '') + ' - ' + $_.Exception.Message) }
  }
  Save-State $st
}
do { Run-Pass; if ($Loop) { Start-Sleep -Seconds $Seconds } } while ($Loop)
