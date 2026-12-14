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
# ===== WHOLE SCANS (tab "New scan", its "Scan history"): every saved scan goes to the service, and other PCs' saved scans come back ============
# Owner, 14 Dec 2026: "the scan history looks completely local" / "build it". This is NOT the readings switch above: nothing here feeds the
# "Drift and history" numbers. A saved scan is two files in multiscan\scans\saved (<id>.scan.json whole, <id>.meta.json its one-line description).
# SEND: both files into the private 'scanner' store as saved__<pc>-<id>.*, then one row per sample in scan_readings (what a line terminal lists),
#       then the contents row in scans, LAST (SQL 0018). Each scan once; noted in config\multiscan-scans-sent.json.
# FETCH: scans other PCs sent (last 60 days on first run) into this PC's saved folder, so its Scan history shows them. Only where scanning is set up.
function CleanId([string]$s) { $s -replace '[^A-Za-z0-9._-]', '_' }
function SavedKey([string]$sid, [string]$ext) { $p = ''; if ($cfg.site -and $cfg.site -ne 'main') { $p = $cfg.site + '__' }; $p + 'saved__' + $sid + $ext }
function TermName { $t = ([string]$cfg.term).ToLower(); if (-not $t) { $t = ([string]$env:COMPUTERNAME).ToLower() }; $t }
function FileSha([byte[]]$b) { ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($b)) -replace '-', '').ToLower() }
function Sent-Load { $h = @{}; $f = Join-Path $cfgDir 'multiscan-scans-sent.json'; if (Test-Path $f) { try { (Get-Content $f -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $h[$_.Name] = [string]$_.Value } } catch { } }; $h }
function Sent-Save($h) { if (-not $DryRun) { ($h | ConvertTo-Json -Compress) | Set-Content -LiteralPath (Join-Path $cfgDir 'multiscan-scans-sent.json') -Encoding UTF8 } }
function PostRows([string]$table, [string]$json) {
  $h = Hdr; $h['Prefer'] = 'resolution=ignore-duplicates,return=minimal'
  [void](Invoke-WebRequest -Uri ($cfg.url + '/rest/v1/' + $table + '?on_conflict=site,id') -Method POST -Headers $h -Body ([Text.Encoding]::UTF8.GetBytes($json)) -ContentType 'application/json' -UseBasicParsing -TimeoutSec 40)
}
$script:noScans = $false
function Pass-Scans {
  $dir = Join-Path $set.scans 'saved'; if ($script:noScans -or -not (Test-Path -LiteralPath $dir)) { return $null }
  $sent = Sent-Load; $cut = (Get-Date).AddSeconds(-20)
  $new = @(Get-ChildItem -LiteralPath $dir -Filter '*.meta.json' -File | Where-Object { $_.LastWriteTime -lt $cut -and -not $sent[$_.Name] } | Sort-Object LastWriteTime | Select-Object -First 5)
  if (-not $new.Count) { return $null }
  if ($DryRun) { return 'saved scans: would send ' + $new.Count }
  $term = TermName; $n = 0
  foreach ($mf in $new) {
    $local = $mf.Name.Substring(0, $mf.Name.Length - '.meta.json'.Length); $sf = Join-Path $dir ($local + '.scan.json')
    if (-not (Test-Path -LiteralPath $sf)) { continue }
    $mb = [IO.File]::ReadAllBytes($mf.FullName); $sb = [IO.File]::ReadAllBytes($sf); $meta = $utf8.GetString($mb) | ConvertFrom-Json
    if (-not $meta.when) { $sent[$mf.Name] = 'skipped: no time in it'; continue }
    $sid = CleanId ($term + '-' + $local); $files = @()
    foreach ($x in @(@{ b = $sb; ext = '.scan.json'; name = $local + '.scan.json' }, @{ b = $mb; ext = '.meta.json'; name = $mf.Name })) {
      $key = SavedKey $sid $x.ext; $h = Hdr; $h['x-upsert'] = 'true'
      try { [void](Invoke-WebRequest -Uri ($cfg.url + '/storage/v1/object/scanner/' + [Uri]::EscapeDataString($key)) -Method POST -Headers $h -Body $x.b -ContentType 'application/json' -UseBasicParsing -TimeoutSec 120) }
      catch { $c = Code $_; if ($c -eq 401) { $sess.exp = [DateTime]::MinValue }; if ($c -eq 403) { $script:noScans = $true; Sent-Save $sent; return 'saved scans: this PC''s account may not send scans (they stay on this PC)' }; throw "upload of a saved scan was refused (status $c)" }
      $files += [ordered]@{ name = $x.name; path = $key; kind = 'data'; size = $x.b.Length; sha256 = (FileSha $x.b) }
    }
    $rows = @(); $first = $null
    foreach ($sm in @($meta.samples)) {
      $part = [string]$sm.part; if ($part -and -not $first) { $first = $part }; if (-not $part) { $part = 'unknown' }
      $v = [string]$sm.verdict; if ($v -ne 'pass' -and $v -ne 'fail') { $v = 'not judged' }
      $rows += [ordered]@{ id = ($sid + ':' + $sm.n); scan_id = $sid; source = 'multiscan'; part = $part; sample = [int]$sm.n; at = [string]$meta.when; term = $term; line = [string]$meta.rec.line; operator_id = [string]$meta.rec.badge; verdict = $v; has_picture = $true }
    }
    try {
      if ($rows.Count) { PostRows 'scan_readings' (ConvertTo-Json -InputObject @($rows) -Depth 4 -Compress) }
      PostRows 'scans' (ConvertTo-Json -InputObject @([ordered]@{ id = $sid; source = 'multiscan'; part = $first; at = [string]$meta.when; term = $term; files = @($files) }) -Depth 5 -Compress)
    } catch { $c = Code $_; if ($c -eq 403) { $script:noScans = $true; Sent-Save $sent; return 'saved scans: this PC''s account may not send scans (they stay on this PC)' }; throw "the list entry for a saved scan was refused (status $c)" }
    $sent[$mf.Name] = $sid; $n++; Sent-Save $sent   # noted only after the service accepted everything
  }
  if ($n) { 'saved scans: sent ' + $n } else { $null }
}
# DELETED in the scan history (the helper moved the two files into saved\deleted): take the scan off the service too, so it leaves every PC's history.
# The service lets only the host and hub accounts delete; on another account nothing comes off and the log says so. Each one is tried once.
function Pass-Deleted {
  $bin = Join-Path (Join-Path $set.scans 'saved') 'deleted'; if (-not (Test-Path -LiteralPath $bin)) { return $null }
  $sent = Sent-Load; $out = @()
  foreach ($mf in @(Get-ChildItem -LiteralPath $bin -Filter '*.meta.json' -File)) {
    $v = [string]$sent[$mf.Name]; $sid = ''
    if ($v -match '^from (.+)$') { $sid = $matches[1] } elseif ($v -and $v -notmatch '^(skipped|gone|deleted|not deleted)') { $sid = $v }
    if (-not $sid) { if (-not $v) { $sent[$mf.Name] = 'deleted: was never sent'; Sent-Save $sent }; continue }
    if ($DryRun) { $out += 'would take ' + $sid + ' off the service'; continue }
    $h = Hdr; $h['Prefer'] = 'return=representation'; $e = [Uri]::EscapeDataString($sid)
    [void](Invoke-WebRequest -Uri ($cfg.url + '/rest/v1/scan_readings?scan_id=eq.' + $e) -Method DELETE -Headers $h -UseBasicParsing -TimeoutSec 40)
    $r = Invoke-WebRequest -Uri ($cfg.url + '/rest/v1/scans?id=eq.' + $e) -Method DELETE -Headers $h -UseBasicParsing -TimeoutSec 40
    $gone = @((Body $r) | ConvertFrom-Json); if ($gone.Count -eq 1 -and $gone[0] -is [array]) { $gone = @($gone[0]) }
    if (-not $gone.Count) {
      $left = @((Body (Invoke-WebRequest -Uri ($cfg.url + '/rest/v1/scans?select=id&id=eq.' + $e) -Headers (Hdr) -UseBasicParsing -TimeoutSec 40)) | ConvertFrom-Json); if ($left.Count -eq 1 -and $left[0] -is [array]) { $left = @($left[0]) }
      if ($left.Count) { $sent[$mf.Name] = 'not deleted on the service: this account may not (' + $sid + ')'; Sent-Save $sent; $out += 'a deleted scan is still on the service: this PC''s account may not delete there (' + $sid + ')'; continue }
    }
    foreach ($ext in '.scan.json', '.meta.json') { try { [void](Invoke-WebRequest -Uri ($cfg.url + '/storage/v1/object/scanner/' + [Uri]::EscapeDataString((SavedKey $sid $ext))) -Method DELETE -Headers (Hdr) -UseBasicParsing -TimeoutSec 40) } catch { } }
    $sent[$mf.Name] = 'deleted on the service (' + $sid + ')'; Sent-Save $sent; $out += 'deleted scan taken off the service (' + $sid + ')'
  }
  if ($out.Count) { $out -join '; ' } else { $null }
}
# A scan another PC deleted: this PC's fetched copy goes into saved\deleted too. Checked every 5 minutes, and only when the service's list could be read and is not empty.
function Pass-Gone($st) {
  if ($script:noPullScans -or -not (Test-Path -LiteralPath $ini)) { return $null }
  if ($st.goneAt -and ((Get-Date) - [datetime]$st.goneAt).TotalMinutes -lt 5) { return $null }
  $sent = Sent-Load; $mine = @($sent.Keys | Where-Object { [string]$sent[$_] -match '^from ' }); $st.goneAt = (Get-Date).ToString('o'); if (-not $mine.Count) { return $null }
  $rows = @((Body (Invoke-WebRequest -Uri ($cfg.url + '/rest/v1/scans?select=id&source=eq.multiscan&limit=5000') -Headers (Hdr) -UseBasicParsing -TimeoutSec 40)) | ConvertFrom-Json); if ($rows.Count -eq 1 -and $rows[0] -is [array]) { $rows = @($rows[0]) }
  if (-not $rows.Count) { return $null }
  $have = @{}; foreach ($r in $rows) { $have[[string]$r.id] = 1 }; $dir = Join-Path $set.scans 'saved'; $bin = Join-Path $dir 'deleted'; $n = 0
  foreach ($name in $mine) {
    $sid = ([string]$sent[$name]).Substring(5); if ($have[$sid]) { continue }
    $local = $name.Substring(0, $name.Length - '.meta.json'.Length)
    if ($DryRun) { $n++; continue }
    $sent[$name] = 'gone: deleted on another PC (' + $sid + ')'; Sent-Save $sent
    New-Item -ItemType Directory -Force $bin | Out-Null
    foreach ($k in '.meta.json', '.scan.json') { $f = Join-Path $dir ($local + $k); if (Test-Path -LiteralPath $f) { Move-Item -LiteralPath $f -Destination (Join-Path $bin ($local + $k)) -Force } }   # the description first: it is what makes the scan show
    $n++
  }
  if ($n) { 'saved scans: ' + $n + ' deleted on another PC, taken out of this PC''s history' } else { $null }
}
$script:noPullScans = $false
function Pass-PullScans($st) {
  if ($script:noPullScans -or -not (Test-Path -LiteralPath $ini)) { return $null }
  $since = [string]$st.scanPull; if (-not $since) { $since = (Get-Date).AddDays(-60).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ') }
  try { $r = Invoke-WebRequest -Uri ($cfg.url + '/rest/v1/scans?select=id,files,received_at&source=eq.multiscan&term=neq.' + [Uri]::EscapeDataString((TermName)) + '&received_at=gt.' + [Uri]::EscapeDataString($since) + '&order=received_at.asc&limit=5') -Headers (Hdr) -UseBasicParsing -TimeoutSec 40 }
  catch { if ((Code $_) -eq 403) { $script:noPullScans = $true; return 'saved scans: this PC''s account may not read other PCs'' scans' }; throw }
  $body = Body $r; $m = [regex]::Matches($body, '"received_at"\s*:\s*"([^"]+)"')   # the stamps exactly as the server wrote them (ConvertFrom-Json would re-format them)
  $rows = @($body | ConvertFrom-Json); if ($rows.Count -eq 1 -and $rows[0] -is [array]) { $rows = @($rows[0]) }; if (-not $rows.Count) { return $null }
  if ($DryRun) { return 'saved scans: would fetch ' + $rows.Count }
  $dir = Join-Path $set.scans 'saved'; New-Item -ItemType Directory -Force $dir | Out-Null; $sent = Sent-Load; $got = 0; $i = 0
  foreach ($row in $rows) {
    $fs = @($row.files | Sort-Object { if ([string]$_.name -like '*.meta.json') { 1 } else { 0 } })   # the whole scan first; its description last, because the description is what makes it show
    $ok = ($fs.Count -eq 2); foreach ($f in $fs) { if ([string]$f.name -notmatch '^[\w\-. ]{1,100}\.(meta|scan)\.json$') { $ok = $false } }
    if ($ok -and -not (Test-Path -LiteralPath (Join-Path $dir ([string]$fs[1].name)))) {
      foreach ($f in $fs) {
        $rr = Invoke-WebRequest -Uri ($cfg.url + '/storage/v1/object/authenticated/scanner/' + [Uri]::EscapeDataString([string]$f.path)) -Headers (Hdr) -UseBasicParsing -TimeoutSec 120
        $bytes = $rr.RawContentStream.ToArray(); if ($bytes.Length -ne [long]$f.size) { throw 'a saved scan came back the wrong size' }
        $dst = Join-Path $dir ([string]$f.name); $tmp = $dst + '.new'; [IO.File]::WriteAllBytes($tmp, $bytes); Move-Item -LiteralPath $tmp -Destination $dst -Force
      }
      $sent[[string]$fs[1].name] = 'from ' + [string]$row.id; Sent-Save $sent; $got++   # noted so this PC never sends it on as its own
    }
    if ($i -lt $m.Count) { $st.scanPull = $m[$i].Groups[1].Value }; $i++
  }
  if ($got) { 'saved scans: fetched ' + $got + ' from other PCs' } else { $null }
}
function Run-Pass {
  $st = Load-State; $did = $false
  foreach ($name in 'Pass-Library', 'Pass-People', 'Pass-Send', 'Pass-Pull', 'Pass-Scans', 'Pass-Deleted', 'Pass-PullScans', 'Pass-Gone') {
    try { $m = if ($name -eq 'Pass-Send') { Pass-Send } elseif ($name -eq 'Pass-Scans') { Pass-Scans } elseif ($name -eq 'Pass-Deleted') { Pass-Deleted } else { & $name $st }; if ($m) { Log $m; $did = $true } } catch { Log ('problem: ' + $name.Replace('Pass-', '') + ' - ' + $_.Exception.Message) }
  }
  Save-State $st
}
do { Run-Pass; if ($Loop) { Start-Sleep -Seconds $Seconds } } while ($Loop)
