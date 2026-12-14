# Publish-Docs.ps1 - runs on the HOST. Copies the shared files (schedule, rack feed, weights, customers, people ...) into Supabase
# as documents, sending a document only when its content really changed (the rack feed's own "generated" time is ignored).
# Uses this PC's device sign-in (config\device-config.js made by Set-DeviceConfig.ps1; the account must have the host role).
#   powershell -ExecutionPolicy Bypass -File Publish-Docs.ps1 -From <GoalTracker folder>            one pass
#   ... -Loop -Seconds 30                                                                            keep checking
#   ... -DryRun                                                                                      show what would be sent, sign in to nothing
param([Parameter(Mandatory)][string]$From, [string]$Config = '', [switch]$Loop, [int]$Seconds = 10, [switch]$DryRun, [string]$DataForms = '', [string]$Scanner = '', [string]$Plant = '')
$ErrorActionPreference = 'Stop'
# Only one copy of the publisher may run per Windows user (a second start, by hand or from an old install folder, stops here instead of doubling the work).
if ($Loop -and -not $DryRun) { $created = $false; $script:OneCopy = New-Object System.Threading.Mutex($true, 'Local\FormPlatform-Publish-Docs', [ref]$created); if (-not $created) { Write-Host 'The publisher is already running for this Windows user.'; exit 3 } }
if (-not $Config) { $Config = Join-Path (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)) 'config\device-config.js' }
$cfgDir = Split-Path -Parent $Config; if (-not (Test-Path $cfgDir)) { New-Item -ItemType Directory -Force $cfgDir | Out-Null }
$inboundFile = Join-Path $cfgDir 'publish-inbound.json'; $scannerFile = Join-Path $cfgDir 'publish-scanner.json'; $screenFile = Join-Path $cfgDir 'publish-screens.json'; $claimFile = Join-Path $cfgDir 'publish-claims.json'; $stateFile = Join-Path $cfgDir 'publish-state.json'; $rackFile = Join-Path $cfgDir 'publish-racks.json'; $logFile = Join-Path $cfgDir 'publish-log.txt'
# key in Supabase  =  file (relative to the GoalTracker folder). The rack feed and ledger are NOT documents: they go up as rows (see Racks below).
$docs = [ordered]@{
  'schedule' = 'schedule.json'; 'goals' = 'goals.json'
  'profile-list' = 'profile-list.json'; 'profile-weights' = 'profile-weights.json'; 'profile-customers' = 'profile-customers.json'; 'profile-settings' = 'profile-settings.json'
  'ws-catalogue' = 'ws-catalogue.json'; 'operators' = 'shift-data\operators.json'; 'config' = 'shift-data\config.json'; 'scanqc-library' = 'scanqc-library.json'
  'multiscan-library' = 'multiscan-library.json'
}
function Log($t) { $l = '{0}  {1}' -f (Get-Date -Format 's'), $t; Write-Host $l; if (-not $DryRun) { try { if ((Test-Path $logFile) -and (Get-Item $logFile).Length -gt 1MB) { Move-Item $logFile ($logFile + '.old') -Force }; Add-Content -LiteralPath $logFile -Value $l } catch { } } }
function Quiet($s) { if ($Loop -and $s -match 'nothing changed') { return $null } return $s }
Add-Type -AssemblyName System.Web.Extensions; $js = New-Object System.Web.Script.Serialization.JavaScriptSerializer; $js.MaxJsonLength = [int]::MaxValue; $js.RecursionLimit = 100
function Sha($s) { $b = [Text.Encoding]::UTF8.GetBytes($s); ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($b)) -replace '-', '').ToLower() }
function ReadCfg { $t = [IO.File]::ReadAllText($Config); $t = $t -replace '^\s*window\.FP_DEVICE\s*=\s*', '' -replace ';\s*$', ''; $t | ConvertFrom-Json }
$sess = @{ token = ''; exp = [DateTime]::MinValue }; $sentBytes = 0; $recvBytes = 0
function Api($method, $path, $body, $extra) {
  $h = @{ apikey = $cfg.key; Authorization = "Bearer $($sess.token)" }; if ($extra) { $extra.Keys | ForEach-Object { $h[$_] = $extra[$_] } }
  $args2 = @{ Uri = $cfg.url + $path; Method = $method; Headers = $h; UseBasicParsing = $true; TimeoutSec = 40 }
  if ($null -ne $body) { $bytes = [Text.Encoding]::UTF8.GetBytes($body); $args2.Body = $bytes; $args2.ContentType = 'application/json'; $script:sentBytes += $bytes.Length }
  try { $r = Invoke-WebRequest @args2; $script:recvBytes += $r.RawContentLength; return @{ code = [int]$r.StatusCode; body = $r.Content } }
  catch { $resp = $_.Exception.Response; $b = ''; try { $b = (New-Object IO.StreamReader($resp.GetResponseStream())).ReadToEnd() } catch { }; return @{ code = $(if ($resp) { [int]$resp.StatusCode } else { 0 }); body = $b; err = $_.Exception.Message } }
}
function SignIn {
  $body = (@{ email = $cfg.email; password = $cfg.password } | ConvertTo-Json -Compress)
  $r = Invoke-WebRequest -Uri ($cfg.url + '/auth/v1/token?grant_type=password') -Method POST -Headers @{ apikey = $cfg.key } -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json' -UseBasicParsing -TimeoutSec 30
  $j = $r.Content | ConvertFrom-Json; $sess.token = $j.access_token; $sess.exp = (Get-Date).AddSeconds($j.expires_in - 120)
}
# ---- Racks: one row per rack; only new or changed racks are sent (the rack feed's own times are ignored) ----
$rackCols = [ordered]@{ serial = 'serial'; number = 'number'; length = 'length'; colour = 'colour'; pieces = 'pieces'; at = 'at'; location = 'location'; tab = 'tab'; counted = 'counted'; doomed = 'doomed'; doomReason = 'doom_reason'; line = 'line'; ws = 'ws'; wsStatus = 'ws_status'; reprintOf = 'reprint_of'; reprintState = 'reprint_state'; scanned = 'scanned' }
function RackRows {
  $rows = @{}; $meta = $null; $hold = $null
  $fp = Join-Path $From 'erp-feed.json'
  if (Test-Path -LiteralPath $fp) {
    $feed = $js.DeserializeObject([IO.File]::ReadAllText($fp))
    $meta = [ordered]@{ location = $feed['location']; weekStart = $feed['weekStart']; weekBegin = $feed['weekBegin']; weekEnd = $feed['weekEnd']; dataFrom = $feed['dataFrom']; generated = $feed['generated'] }
    if ($feed.ContainsKey('hold')) { $hold = @($feed['hold']) }   # racks in the QC hold bucket; absent = the feed could not read them, so the last list is left alone
    foreach ($r in $feed['racks']) { $o = [ordered]@{}; foreach ($c in $rackCols.Keys) { $v = $r[$c]; if ($v -is [string] -and $v -eq '') { $v = $null }; $o[$rackCols[$c]] = $v }; $o['counted'] = [bool]$r['counted']; $o['doomed'] = [bool]$r['doomed']; $rows[[string]$r['serial']] = $o }
  }
  $lp = Join-Path $From 'rack-ledger.json'   # racks that left the feed but are kept for 21 days; they only fill serials the feed no longer has
  if (Test-Path -LiteralPath $lp) {
    $led = $js.DeserializeObject([IO.File]::ReadAllText($lp)); $lr = $led['racks']
    if ($lr) { foreach ($k in $lr.Keys) { if ($rows.ContainsKey([string]$k)) { continue }; $r = $lr[$k]; $o = [ordered]@{}; foreach ($c in $rackCols.Values) { $o[$c] = $null }; $o['serial'] = [string]$k; $o['number'] = $r['number']; $o['length'] = $r['len']; $o['colour'] = $r['colour']; $o['pieces'] = $r['pieces']; $o['at'] = $r['at']; $o['counted'] = $true; $o['doomed'] = $false; if ($r['reprintOf']) { $o['reprint_of'] = $r['reprintOf'] }; $rows[[string]$k] = $o } }
  }
  return @{ rows = $rows; meta = $meta; hold = $hold }
}
function RackPass {
  $st = @{}; if (Test-Path $rackFile) { try { (Get-Content $rackFile -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $st[$_.Name] = $_.Value } } catch { } }
  $got = RackRows; $changed = @(); $hashes = @{}
  foreach ($k in $got.rows.Keys) { $j = $js.Serialize($got.rows[$k]); $h = Sha $j; $hashes[$k] = $h; if ($st[$k] -ne $h) { $changed += $j } }
  $metaMsg = ''
  if ($got.meta) {
    $mj = $js.Serialize($got.meta); $mh = Sha ($mj -replace '"generated"\s*:\s*"[^"]*"\s*,?', ''); $age = if ($st['_metaAt']) { ((Get-Date) - [DateTime]::Parse($st['_metaAt'])).TotalMinutes } else { 999 }
    if ($st['_meta'] -ne $mh -or $age -ge 5) { $metaMsg = 'meta' }
  }
  $holdJson = $null; $holdHash = $st['_hold']
  if ($null -ne $got.hold) { $hj = $js.Serialize($got.hold); if ($hj -eq 'null' -or $hj -eq '') { $hj = '[]' }; $hh = Sha $hj; if ($hh -ne $st['_hold']) { $holdJson = $hj; $holdHash = $hh } }
  if (-not $changed.Count -and -not $metaMsg -and -not $holdJson) { return 'racks: nothing changed' }
  if ($DryRun) { return "racks: would send $($changed.Count) changed of $($got.rows.Count)" + $(if ($metaMsg) { ' + the feed meta' }) + $(if ($holdJson) { " + the hold list ($($got.hold.Count) racks)" }) }
  if ($sess.exp -lt (Get-Date)) { SignIn }
  for ($i = 0; $i -lt $changed.Count; $i += 200) {
    $batch = $changed[$i..([Math]::Min($i + 199, $changed.Count - 1))]
    $r = Api 'POST' '/rest/v1/racks' ('[' + ($batch -join ',') + ']') @{ Prefer = 'resolution=merge-duplicates,return=minimal' }
    if ($r.code -lt 200 -or $r.code -ge 300) { if ($r.code -eq 401) { $sess.exp = [DateTime]::MinValue }; throw "server refused the racks (status $($r.code)) $($r.body)" }
  }
  if ($metaMsg) {
    $body = '[{"key":"erp-feed-meta","value":' + $mj + ',"updated_by":' + (ConvertTo-Json ([string]$cfg.email) -Compress) + '}]'
    $r = Api 'POST' '/rest/v1/documents' $body @{ Prefer = 'resolution=merge-duplicates,return=minimal' }
    if ($r.code -lt 200 -or $r.code -ge 300) { throw "server refused the feed meta (status $($r.code)) $($r.body)" }
    $hashes['_meta'] = $mh; $hashes['_metaAt'] = (Get-Date).ToString('s')
  } else { $hashes['_meta'] = $st['_meta']; $hashes['_metaAt'] = $st['_metaAt'] }
  if ($holdJson) {   # the whole list each time it changes, so a rack that left the bucket leaves the list
    $body = '[{"key":"qc-hold","value":{"racks":' + $holdJson + ',"at":' + (ConvertTo-Json ([string]$got.meta.generated) -Compress) + '},"updated_by":' + (ConvertTo-Json ([string]$cfg.email) -Compress) + '}]'
    $r = Api 'POST' '/rest/v1/documents' $body @{ Prefer = 'resolution=merge-duplicates,return=minimal' }
    if ($r.code -lt 200 -or $r.code -ge 300) { throw "server refused the hold list (status $($r.code)) $($r.body)" }
  }
  $hashes['_hold'] = $holdHash
  $hashes['_pruned'] = $st['_pruned']   # carried over BEFORE the file is written: written after, it was lost on every pass that did not prune, so the clean-up ran on every second pass instead of once a day
  ($hashes | ConvertTo-Json -Compress) | Set-Content -LiteralPath $rackFile -Encoding UTF8
  # once a day: remove racks older than 21 days from the table (the page keeps its own history in the shift records)
  $day = (Get-Date).ToString('yyyy-MM-dd'); if ($st['_pruned'] -ne $day -and $sess.token) { $cut = (Get-Date).AddDays(-21).ToString('s'); [void](Api 'DELETE' ('/rest/v1/racks?at=lt.' + $cut) $null @{ Prefer = 'return=minimal' }); $hashes['_pruned'] = $day; ($hashes | ConvertTo-Json -Compress) | Set-Content -LiteralPath $rackFile -Encoding UTF8 } else { $hashes['_pruned'] = $st['_pruned'] }
  return "racks: sent $($changed.Count) changed of $($got.rows.Count)" + $(if ($metaMsg) { ' + feed meta' }) + $(if ($holdJson) { " + hold list ($($got.hold.Count) racks)" }) + "  [bytes sent so far this run: $sentBytes, received: $recvBytes]"
}
# ---- Rack claims: "Mine" pressed on a terminal arrives as a rack-claim entry; write it as the same rack note the folder version wrote,
# so the feed (Update-Trackers.ps1) picks up the line and operator for that rack exactly as before. ----
if (-not $DataForms) { $c = Join-Path (Split-Path -Parent $From) 'DataForms'; if (Test-Path -LiteralPath $c) { $DataForms = $c } }
function LatestNote($serial) {
  $root = Join-Path $DataForms 'data\rack-notes'; $best = $null; if (-not (Test-Path -LiteralPath $root)) { return $null }
  $cut = (Get-Date).AddDays(-10).ToString('yyyy-MM-dd'); $pat = '"id":"' + [regex]::Escape($serial) + '"'
  foreach ($d in Get-ChildItem -LiteralPath $root -Directory | Where-Object { $_.Name -ge $cut }) { foreach ($f in Get-ChildItem -LiteralPath $d.FullName -Filter *.jsonl) { foreach ($ln in [IO.File]::ReadAllLines($f.FullName)) {
    if ($ln -notmatch $pat) { continue }; try { $e = $js.DeserializeObject($ln) } catch { continue }
    if ($e['entry'] -ne 'rack-notes.note' -or -not $e['commit']) { continue }; if (-not $best -or [string]$e['writtenAt'] -gt [string]$best['writtenAt']) { $best = $e } } } }
  return $best
}
function WriteClaim($c) {   # $c = the payload of one rack-claim entry; returns $true when a note was written
  $serial = [string]$c['serial']; $entryId = 'CLAIM-' + [string]$c['id']; if (-not $serial -or -not $c['line']) { return $false }
  # nothing from a terminal is trusted: it only becomes a rack number, a short line name, a short person name and a file name made of safe characters
  if ($serial -notmatch '^[0-9]{1,12}$' -or [string]$c['line'] -notmatch '^[A-Za-z0-9 ._-]{1,40}$' -or $entryId -notmatch '^CLAIM-[A-Za-z0-9._-]{1,80}$') { return $false }
  $at = [string]$c['at']; $day = if ($at.Length -ge 10) { $at.Substring(0, 10) } else { (Get-Date).ToString('yyyy-MM-dd') }; $term = ([string]$c['term']) -replace '[^A-Za-z0-9_-]', ''; if (-not $term) { $term = 'CLAIM' }; if ($day -notmatch '^[0-9]{4}-[0-9]{2}-[0-9]{2}$') { $day = (Get-Date).ToString('yyyy-MM-dd') }
  $dir = Join-Path $DataForms ('data\rack-notes\' + $day); New-Item -ItemType Directory -Force $dir | Out-Null; $file = Join-Path $dir ($term + '.jsonl')
  if ((Test-Path -LiteralPath $file) -and ([IO.File]::ReadAllText($file) -match [regex]::Escape($entryId))) { return $false }   # already written
  $prior = LatestNote $serial; $notes = ''; if ($prior -and $prior['values']) { $notes = [string]$prior['values']['notes'] }   # keep any note typed on the tracker
  $when = try { [DateTime]::Parse($at).ToUniversalTime() } catch { (Get-Date).ToUniversalTime() }
  $obj = [ordered]@{ v = 6; entryId = $entryId; entry = 'rack-notes.note'; item = [ordered]@{ structure = 'rack-notes'; id = $serial }; refs = [ordered]@{}; form = [ordered]@{ id = 'goal-tracker'; version = $null }; writtenAt = $when.ToString('yyyy-MM-ddTHH:mm:ss.fffZ'); terminalId = $term; userId = $null; corrects = $null; submissionId = 'S-' + $entryId; commit = $true; values = [ordered]@{ operator = ((([string]$c['operatorName']) -replace '[\x00-\x1f]', '') + ' ').Substring(0, [Math]::Min(60, ([string]$c['operatorName']).Length)); line = [string]$c['line']; notes = $notes } }
  [IO.File]::AppendAllText($file, $js.Serialize($obj) + "`n", (New-Object Text.UTF8Encoding $false)); return $true
}
function WriteNoteEntry($c, $kind) {   # Operator / Line / Notes, reprint links and "do not count" typed on the goals page: same note files the folder version wrote. Returns $true when written.
  $serial = [string]$c['serial']; $entryId = 'NOTE-' + [string]$c['id']
  # nothing from a terminal is trusted: only digits for a rack number, short printable text, a safe file name
  if ($serial -notmatch '^[0-9]{1,12}$' -or $entryId -notmatch '^NOTE-[A-Za-z0-9._-]{1,80}$') { return $false }
  $clean = { param($s, $n) $x = (([string]$s) -replace '[\x00-\x1f]', ' ').Trim(); if ($x.Length -gt $n) { $x = $x.Substring(0, $n) }; $x }
  $v = $c['values']; if (-not $v) { return $false }
  if ($kind -eq 'rack-note') {
    $line = [string]$v['line']; if ($line -and $line -notmatch '^[A-Za-z0-9 ._-]{1,40}$') { return $false }
    $entry = 'rack-notes.note'; $vals = [ordered]@{ operator = (& $clean $v['operator'] 60); line = $line; notes = (& $clean $v['notes'] 1000) }
  } elseif ($kind -eq 'rack-reprint') {
    $of = [string]$v['of']; if ($of -ne 'none' -and $of -notmatch '^[0-9]{1,12}$') { return $false }
    $entry = 'rack-notes.reprint'; $vals = [ordered]@{ of = $of }
  } elseif ($kind -eq 'rack-exclude') {
    $entry = 'rack-notes.exclude'; $vals = [ordered]@{ exclude = [bool]$v['exclude']; reason = (& $clean $v['reason'] 300) }
  } else { return $false }
  $at = [string]$c['at']; $term = ([string]$c['term']) -replace '[^A-Za-z0-9_-]', ''; if (-not $term) { $term = 'CLOUD' }
  $when = try { [DateTime]::Parse($at).ToUniversalTime() } catch { (Get-Date).ToUniversalTime() }; $day = $when.ToLocalTime().ToString('yyyy-MM-dd')
  $dir = Join-Path $DataForms ('data\rack-notes\' + $day); New-Item -ItemType Directory -Force $dir | Out-Null; $file = Join-Path $dir ($term + '.jsonl')
  if ((Test-Path -LiteralPath $file) -and ([IO.File]::ReadAllText($file) -match [regex]::Escape($entryId))) { return $false }   # already written
  $obj = [ordered]@{ v = 6; entryId = $entryId; entry = $entry; item = [ordered]@{ structure = 'rack-notes'; id = $serial }; refs = [ordered]@{}; form = [ordered]@{ id = 'goal-tracker'; version = $null }; writtenAt = $when.ToString('yyyy-MM-ddTHH:mm:ss.fffZ'); terminalId = $term; userId = $null; corrects = $null; submissionId = 'S-' + $entryId; commit = $true; values = $vals }
  [IO.File]::AppendAllText($file, $js.Serialize($obj) + "`n", (New-Object Text.UTF8Encoding $false)); return $true
}
$script:claimLast = [DateTime]::MinValue
function ClaimPass {
  if (-not $DataForms) { return 'claims: nothing changed (no DataForms folder found)' }
  if ($DryRun) { return 'claims: dry run, not checked' }
  if (((Get-Date) - $script:claimLast).TotalSeconds -lt 55) { return 'claims: nothing changed (checked a moment ago)' }; $script:claimLast = Get-Date
  $st = @{ cursor = ''; applied = @{} }; if (Test-Path $claimFile) { try { $j = Get-Content $claimFile -Raw | ConvertFrom-Json; $st.cursor = [string]$j.cursor; if ($j.applied) { $j.applied.PSObject.Properties | ForEach-Object { $st.applied[$_.Name] = [string]$_.Value } } } catch { } }
  $since = if ($st.cursor) { ([DateTime]::Parse($st.cursor).ToUniversalTime().AddMinutes(-5)).ToString('o') } else { (Get-Date).ToUniversalTime().AddDays(-2).ToString('o') }
  if ($sess.exp -lt (Get-Date)) { SignIn }
  $r = Api 'GET' ('/rest/v1/entries?stream=eq.shift&kind=in.(rack-claim,rack-note,rack-reprint,rack-exclude)&received_at=gte.' + [Uri]::EscapeDataString($since) + '&order=received_at.asc&limit=500&select=id,kind,payload,received_at') $null $null
  if ($r.code -ne 200) { if ($r.code -eq 401) { $sess.exp = [DateTime]::MinValue }; throw "claims not readable (status $($r.code)) $($r.body)" }
  $rows = $js.DeserializeObject($r.body); $n = 0; $max = $st.cursor
  foreach ($x in $rows) { $id = [string]$x['id']; if ($x['received_at'] -gt $max) { $max = [string]$x['received_at'] }; if ($st.applied.ContainsKey($id)) { continue }; $p = $x['payload']; $p['id'] = $id; $ok = if ([string]$x['kind'] -eq 'rack-claim') { WriteClaim $p } else { WriteNoteEntry $p ([string]$x['kind']) }; if ($ok) { $n++ }; $st.applied[$id] = (Get-Date).ToString('s') }
  $cut = (Get-Date).AddDays(-3).ToString('s'); foreach ($k in @($st.applied.Keys)) { if ($st.applied[$k] -lt $cut) { $st.applied.Remove($k) } }
  ([ordered]@{ cursor = $max; applied = $st.applied } | ConvertTo-Json -Compress) | Set-Content -LiteralPath $claimFile -Encoding UTF8
  if ($n) { return "claims: wrote $n rack note(s)" } else { return 'claims: nothing changed' }
}
# ---- Display screens (Goal Tracker, Weekly Schedule): three parts, so a screen downloads almost nothing while nothing changes ----
#   page-tracker-<kind>  the generated page with its data cut out (changes only when the template is deployed)
#   tracker-<kind>       the data without the clock-like fields (changes only when the numbers change); carries _dv = a short fingerprint
#   tracker-pulse        the clock-like fields (updated time, "last booked", ERP-down notice) plus each data fingerprint; tiny, changes every cycle
# The screens read the pulse every ~20 s and fetch the data only when its fingerprint changed. All three go up in ONE request (one transaction).
$screens = @(@{ kind = 'goals'; html = 'tracker-goals.html'; data = 'tracker-goals-data.js' }, @{ kind = 'schedule'; html = 'tracker-schedule.html'; data = 'tracker-schedule-data.js' })
$volatileKeys = @('generated', 'generatedEpoch', 'lastBooked', 'currentMinutes', 'erpDown')
function ScreenPass {
  $st = @{}; if (Test-Path $screenFile) { try { (Get-Content $screenFile -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $st[$_.Name] = [string]$_.Value } } catch { } }
  $parts = @(); $pulse = [ordered]@{}; $newSt = @{}; $what = @(); $mail = (ConvertTo-Json ([string]$cfg.email) -Compress)
  foreach ($s in $screens) {
    $hp = Join-Path $From $s.html; $dp = Join-Path $From $s.data; if (-not (Test-Path -LiteralPath $hp) -or -not (Test-Path -LiteralPath $dp)) { continue }
    try {
      $html = [IO.File]::ReadAllText($hp); $a = $html.IndexOf('let D = '); $b = $html.IndexOf('FPT.header(D);'); if ($a -lt 0 -or $b -lt $a) { Log "skip screen $($s.kind) (page not in the expected shape)"; continue }
      $semi = $html.LastIndexOf(';', $b); $shell = $html.Substring(0, $a + 8) + '/*DATA*/null' + $html.Substring($semi)
      $raw = [IO.File]::ReadAllText($dp).Trim() -replace '^window\.__FPT_NEXT\s*=\s*', '' -replace ';\s*$', ''; $d = $js.DeserializeObject($raw)
    } catch { Log "skip screen $($s.kind) (files not readable right now)"; continue }
    $pv = [ordered]@{}; foreach ($k in $volatileKeys) { if ($d.ContainsKey($k)) { $pv[$k] = $d[$k]; [void]$d.Remove($k) } }
    $dj = $js.Serialize($d); $dv = (Sha $dj).Substring(0, 12); $d['_dv'] = $dv; $dj = $js.Serialize($d); $pv['dv'] = $dv; $pulse[$s.kind] = $pv
    $sh = Sha $shell; $newSt['shell-' + $s.kind] = $sh; $newSt['dv-' + $s.kind] = $dv
    if ($st['shell-' + $s.kind] -ne $sh) { $parts += '{"key":"page-tracker-' + $s.kind + '","value":' + $js.Serialize(@{ html = $shell; tplVer = [string]$d['tplVer'] }) + ',"updated_by":' + $mail + '}'; $what += "page $($s.kind) ($([math]::Round($shell.Length / 1KB)) KB)" }
    if ($st['dv-' + $s.kind] -ne $dv) { $parts += '{"key":"tracker-' + $s.kind + '","value":' + $dj + ',"updated_by":' + $mail + '}'; $what += "data $($s.kind) ($([math]::Round($dj.Length / 1KB, 1)) KB)" }
  }
  if (-not $pulse.Count) { return 'screens: nothing changed' }
  $pj = $js.Serialize($pulse); $ph = Sha ($pj -replace '"generated":"[^"]*"', '' -replace '"generatedEpoch":[0-9]+', '')
  $pulseDue = ($st['pulse'] -ne (Sha $pj))
  if (-not $parts.Count -and -not $pulseDue) { return 'screens: nothing changed' }
  $parts += '{"key":"tracker-pulse","value":' + $pj + ',"updated_by":' + $mail + '}'
  if ($DryRun) { return 'screens: would send ' + ($what -join ', ') + $(if ($what) { ' + ' }) + 'pulse' }
  if ($sess.exp -lt (Get-Date)) { SignIn }
  $r = Api 'POST' '/rest/v1/documents' ('[' + ($parts -join ',') + ']') @{ Prefer = 'resolution=merge-duplicates,return=minimal' }
  if ($r.code -lt 200 -or $r.code -ge 300) { if ($r.code -eq 401) { $sess.exp = [DateTime]::MinValue }; throw "server refused the screen data (status $($r.code)) $($r.body)" }
  $newSt['pulse'] = Sha $pj; ($newSt | ConvertTo-Json -Compress) | Set-Content -LiteralPath $screenFile -Encoding UTF8
  if ($what.Count) { return 'screens: sent ' + ($what -join ', ') + ' + pulse' } else { return 'screens: nothing changed' }   # a pulse alone is routine and not logged
}
# ---- Scanner files for the hub: the pictures (.png) and CSVs ScanQC reads go to a private bucket; a row in scan_files says "this is new" ----
# Only finished files (not touched for 20 s) are sent, each once (again only if its size changes). The raw .tls files and the Samples folder are never sent.
$script:scanLast = [DateTime]::MinValue
function ScanKey($name) { $p = ''; if ($cfg.site -and $cfg.site -ne 'main') { $p = $cfg.site + '__' }; $safe = ($name -replace '[^A-Za-z0-9._-]', '_'); $p + $safe + '__' + (Sha $name).Substring(0, 8) }
function ScannerPass {
  if (-not $Scanner) { return 'scanner: nothing changed (no scanner folder set)' }
  if (-not (Test-Path -LiteralPath $Scanner)) { return 'scanner: folder not reachable right now' }
  if (((Get-Date) - $script:scanLast).TotalSeconds -lt 55) { return 'scanner: nothing changed (checked a moment ago)' }; $script:scanLast = Get-Date
  $st = @{}; if (Test-Path $scannerFile) { try { (Get-Content $scannerFile -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $st[$_.Name] = [long]$_.Value } } catch { } }
  $cut = (Get-Date).AddSeconds(-20)
  $new = @(Get-ChildItem -LiteralPath $Scanner -File -ErrorAction Stop | Where-Object { $_.Extension -in '.png', '.csv' -and $_.LastWriteTime -lt $cut -and $st[$_.Name] -ne $_.Length } | Sort-Object LastWriteTime | Select-Object -First 40)
  if (-not $new.Count) { return 'scanner: nothing changed' }
  if ($DryRun) { return 'scanner: would send ' + $new.Count + ' files (' + [math]::Round((($new | Measure-Object Length -Sum).Sum) / 1KB) + ' KB)' }
  if ($sess.exp -lt (Get-Date)) { SignIn }
  $rows = @(); $bytes = 0
  foreach ($fi in $new) {
    $key = ScanKey $fi.Name; $data = [IO.File]::ReadAllBytes($fi.FullName); if ($data.Length -ne $fi.Length) { continue }   # still being written
    $ct = if ($fi.Extension -eq '.png') { 'image/png' } else { 'text/csv' }
    $h = @{ apikey = $cfg.key; Authorization = "Bearer $($sess.token)"; 'x-upsert' = 'true' }
    try { $r = Invoke-WebRequest -Uri ($cfg.url + '/storage/v1/object/scanner/' + [Uri]::EscapeDataString($key)) -Method POST -Headers $h -Body $data -ContentType $ct -UseBasicParsing -TimeoutSec 60 }
    catch { $code = 0; try { $code = [int]$_.Exception.Response.StatusCode } catch { }; if ($code -eq 401) { $sess.exp = [DateTime]::MinValue }; throw "upload of $($fi.Name) refused (status $code)" }
    $script:sentBytes += $data.Length; $bytes += $data.Length
    $rows += '{"name":' + (ConvertTo-Json $fi.Name -Compress) + ',"path":' + (ConvertTo-Json $key -Compress) + ',"size":' + $fi.Length + '}'; $st[$fi.Name] = $fi.Length
  }
  if ($rows.Count) {
    $r = Api 'POST' '/rest/v1/scan_files' ('[' + ($rows -join ',') + ']') @{ Prefer = 'resolution=merge-duplicates,return=minimal' }
    if ($r.code -lt 200 -or $r.code -ge 300) { throw "server refused the scanner file list (status $($r.code)) $($r.body)" }
    ($st | ConvertTo-Json -Compress) | Set-Content -LiteralPath $scannerFile -Encoding UTF8   # saved only after the list is accepted
  }
  return 'scanner: sent ' + $rows.Count + ' files (' + [math]::Round($bytes / 1KB) + ' KB)'
}
# ---- Planner saves: a planner PC saves the schedule (or goals / profile settings) to the cloud; the feed reads these files from THIS PC's disk,
# so the host applies what someone else saved: old file kept in <name>-history, new file written whole, then the normal publishing carries on ----
# People ('operators') and Settings ('config') are saved from the People and Settings forms on a planner or hub PC. They are applied here too:
# before, the host kept its own older file and its next publish of that file replaced what the planner had saved.
$inboundKeys = [ordered]@{ 'schedule' = 'schedule.json'; 'goals' = 'goals.json'; 'profile-settings' = 'profile-settings.json'; 'operators' = 'shift-data\operators.json'; 'config' = 'shift-data\config.json' }
$script:inLast = [DateTime]::MinValue
function InboundPass {
  if (((Get-Date) - $script:inLast).TotalSeconds -lt 25) { return 'inbound: nothing changed (checked a moment ago)' }; $script:inLast = Get-Date
  if ($DryRun) { return 'inbound: dry run, not checked' }
  $st = @{ cursor = ''; keys = @() }; if (Test-Path $inboundFile) { try { $o = Get-Content $inboundFile -Raw | ConvertFrom-Json; $st['cursor'] = [string]$o.cursor; $st['keys'] = @($o.keys | Where-Object { $_ } | ForEach-Object { [string]$_ }) } catch { } }
  # a document this host has never watched before (added by an update) is read once whatever its age, so a save made before the update is not missed
  $newKeys = @(); if ($st.cursor) { $known = @($st['keys']); if (-not $known.Count) { $known = @('schedule', 'goals', 'profile-settings') }; $newKeys = @($inboundKeys.Keys | Where-Object { $known -notcontains $_ }) }
  if ($sess.exp -lt (Get-Date)) { SignIn }
  $q = '/rest/v1/documents?key=in.(' + ($inboundKeys.Keys -join ',') + ')&order=updated_at.asc&select=key,value,updated_at,updated_by' + $(if ($st.cursor) { '&updated_at=gt.' + [Uri]::EscapeDataString($st.cursor) } else { '' })
  $r = Api 'GET' $q $null $null
  if ($r.code -ne 200) { if ($r.code -eq 401) { $sess.exp = [DateTime]::MinValue }; throw "could not read planner saves (status $($r.code))" }
  $rows = @($js.DeserializeObject($r.body)); $cursorEnd = $st['cursor']; foreach ($row in $rows) { $cursorEnd = [string]$row['updated_at'] }
  if ($newKeys.Count) {
    $r2 = Api 'GET' ('/rest/v1/documents?key=in.(' + ($newKeys -join ',') + ')&order=updated_at.asc&select=key,value,updated_at,updated_by') $null $null
    if ($r2.code -ne 200) { throw "could not read planner saves (status $($r2.code))" }
    $have = @($rows | ForEach-Object { [string]$_['key'] }); $rows = @(@($js.DeserializeObject($r2.body)) | Where-Object { $have -notcontains [string]$_['key'] }) + $rows
  }
  if (-not $rows.Count) { if ($newKeys.Count) { (@{ cursor = $st['cursor']; keys = @($inboundKeys.Keys) } | ConvertTo-Json -Compress) | Set-Content -LiteralPath $inboundFile -Encoding UTF8 }; return 'inbound: nothing changed' }
  $msgs = @()
  foreach ($row in $rows) {
    $key = [string]$row['key']; $by = [string]$row['updated_by']
    if ($by -eq [string]$cfg.email) { continue }                       # this host wrote it itself
    $doc = $row['value']; $file = Join-Path $From $inboundKeys[$key]
    $okShape = ($doc -is [System.Collections.IDictionary]) -and ($key -ne 'schedule' -or ($doc.ContainsKey('needs') -and ($doc['needs'] -is [System.Collections.IEnumerable]) -and -not ($doc['needs'] -is [string])))
    $text = $js.Serialize($doc)
    if (-not $okShape -or $text.Length -gt 2MB) { $msgs += "refused $key from $by (not a valid $key document)"; continue }
    New-Item -ItemType Directory -Force (Split-Path $file) | Out-Null
    if (Test-Path -LiteralPath $file) { $hd = Join-Path $From ($key + '-history'); New-Item -ItemType Directory -Force $hd | Out-Null; Copy-Item -LiteralPath $file (Join-Path $hd ($key + '-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.json')) -Force }
    $tmp = $file + '.tmp'; [IO.File]::WriteAllText($tmp, $text + "`n", (New-Object Text.UTF8Encoding($false))); Move-Item -LiteralPath $tmp -Destination $file -Force
    $ps = @{}; if (Test-Path $stateFile) { try { (Get-Content $stateFile -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $ps[$_.Name] = $_.Value } } catch { } }
    $ps[$key] = Sha ([IO.File]::ReadAllText($file).Trim()); ($ps | ConvertTo-Json -Compress) | Set-Content -LiteralPath $stateFile -Encoding UTF8   # so the normal publishing does not send it back
    $msgs += "applied $key saved by $by"
  }
  (@{ cursor = $cursorEnd; keys = @($inboundKeys.Keys) } | ConvertTo-Json -Compress) | Set-Content -LiteralPath $inboundFile -Encoding UTF8
  if ($msgs.Count) { return 'inbound: ' + ($msgs -join '; ') } else { return 'inbound: nothing changed' }
}
function Pass {
  $state = @{}; if (Test-Path $stateFile) { try { (Get-Content $stateFile -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $state[$_.Name] = $_.Value } } catch { } }
  $send = @(); $parts = @()
  foreach ($k in $docs.Keys) {
    $p = Join-Path $From $docs[$k]; if (-not (Test-Path -LiteralPath $p)) { continue }
    try { $raw = [IO.File]::ReadAllText($p).Trim(); [void]$js.DeserializeObject($raw) } catch { Log "skip $k (file not readable or not valid JSON right now)"; continue }
    $forHash = $raw; if ($k -eq 'erp-feed') { $forHash = $raw -replace '"generated"\s*:\s*"[^"]*"\s*,?', '' -replace '"generatedEpoch"\s*:\s*[0-9.]+\s*,?', '' }
    $h = Sha $forHash; if ($state[$k] -eq $h) { continue }
    $send += [pscustomobject]@{ key = $k; hash = $h; kb = [math]::Round($raw.Length / 1KB, 1) }
    $parts += '{"key":' + (ConvertTo-Json $k -Compress) + ',"value":' + $raw + ',"updated_by":' + (ConvertTo-Json ([string]$cfg.email) -Compress) + '}'
  }
  # plant-wide settings (not folder paths) from this host's plant.json, for new hosts to fill themselves in from; only host and admin accounts can read this document
  if ($Plant -and (Test-Path -LiteralPath $Plant)) {
    try { $pj = $js.DeserializeObject([IO.File]::ReadAllText($Plant)); $pc = [ordered]@{}; foreach ($k in 'location', 'finishedGoods') { if ($pj.ContainsKey($k) -and $pj[$k]) { $pc[$k] = [string]$pj[$k] } }
      if ($pc.Count) { $raw = $js.Serialize($pc); $h = Sha $raw; if ($state['plant-config'] -ne $h) { $send += [pscustomobject]@{ key = 'plant-config'; hash = $h; kb = [math]::Round($raw.Length / 1KB, 1) }; $parts += '{"key":"plant-config","value":' + $raw + ',"updated_by":' + (ConvertTo-Json ([string]$cfg.email) -Compress) + '}' } }
    } catch { Log 'skip plant-config (plant.json not readable right now)' }
  }
  # the latest finished week's report (the feed writes week-reports\week-YYYY-MM-DD.json): the needs form shows its unfinished goals and orphaned racks
  try {
    $rd = Join-Path $From 'week-reports'
    if (Test-Path -LiteralPath $rd) {
      $t6 = (Get-Date).AddHours(6); $mon = $t6.Date.AddDays(-(([int]$t6.DayOfWeek + 6) % 7)).ToString('yyyy-MM-dd')
      $lw = Get-ChildItem -LiteralPath $rd -Filter 'week-*.json' -File | Where-Object { $_.Name -match '^week-(\d{4}-\d{2}-\d{2})\.json$' -and $Matches[1] -lt $mon } | Sort-Object Name | Select-Object -Last 1
      if ($lw) { $raw = [IO.File]::ReadAllText($lw.FullName).Trim(); [void]$js.DeserializeObject($raw); $h = Sha ($raw -replace '"generated"\s*:\s*"[^"]*"\s*,?', ''); if ($state['last-week-report'] -ne $h) { $send += [pscustomobject]@{ key = 'last-week-report'; hash = $h; kb = [math]::Round($raw.Length / 1KB, 1) }; $parts += '{"key":"last-week-report","value":' + $raw + ',"updated_by":' + (ConvertTo-Json ([string]$cfg.email) -Compress) + '}' } }
    }
  } catch { Log 'skip last-week-report (file not readable right now)' }
  if (-not $send.Count) { return 'nothing changed' }
  if ($DryRun) { return 'would send: ' + (($send | ForEach-Object { "$($_.key) ($($_.kb) KB)" }) -join ', ') }
  if ($sess.exp -lt (Get-Date)) { SignIn }
  $r = Api 'POST' '/rest/v1/documents' ('[' + ($parts -join ',') + ']') @{ Prefer = 'resolution=merge-duplicates,return=minimal' }
  if ($r.code -lt 200 -or $r.code -ge 300) { if ($r.code -eq 401) { $sess.exp = [DateTime]::MinValue }; throw "server refused the documents (status $($r.code)) $($r.body)" }
  $send | ForEach-Object { $state[$_.key] = $_.hash }; ($state | ConvertTo-Json -Compress) | Set-Content -LiteralPath $stateFile -Encoding UTF8
  $script:lastOk = (Get-Date).ToString('s'); return 'sent: ' + (($send | ForEach-Object { "$($_.key) ($($_.kb) KB)" }) -join ', ') + "  [bytes sent so far this run: $sentBytes, received: $recvBytes]"
}
$script:hbLast = [DateTime]::MinValue; $script:hbHash = ''; $script:lastOk = ''
$script:clk = @{ off = [int64]0; at = [DateTime]::MinValue }
function NowIso {   # the SERVICE's time (never this PC's clock); asked for again every 10 minutes. Call it after SignIn.
  if (((Get-Date) - $script:clk.at).TotalMinutes -gt 10) {
    try { $r = Api 'POST' '/rest/v1/rpc/fp_now' '{}' $null; $j = $null; if ($r.code -ge 200 -and $r.code -lt 300) { $j = $r.body | ConvertFrom-Json }; if ($j -and $j.ms) { $script:clk.off = [int64]$j.ms - [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds(); $script:clk.at = Get-Date } else { $script:clk.at = (Get-Date).AddMinutes(-9) } }
    catch { $script:clk.at = (Get-Date).AddMinutes(-9) }
  }
  [DateTimeOffset]::UtcNow.AddMilliseconds($script:clk.off).UtcDateTime.ToString('o')
}
function HeartbeatPass {
  $fs = $null; $sp = Join-Path $From 'feed-status.json'; if (Test-Path -LiteralPath $sp) { try { $fs = $js.DeserializeObject([IO.File]::ReadAllText($sp)) } catch { } }
  $st = [ordered]@{ program = 'publisher'; functions = $(if ($cfg.functions) { $cfg.functions -join ',' } else { '' }); publisher = 'ok'; feedOk = $(if ($fs) { $fs['ok'] } else { $null }); feedAt = $(if ($fs) { $fs['at'] } else { $null }); feedRacks = $(if ($fs) { $fs['racks'] } else { $null }); feedSqlMs = $(if ($fs) { $fs['sqlMs'] } else { $null }); feedError = $(if ($fs) { $fs['error'] } else { $null }); lastPublish = $script:lastOk }
  $h = Sha (($st.GetEnumerator() | Where-Object { $_.Key -notin 'feedAt', 'feedSqlMs', 'lastPublish' } | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ';')
  if ($DryRun -or (($h -eq $script:hbHash) -and (((Get-Date) - $script:hbLast).TotalMinutes -lt 10))) { return $null }
  if ($sess.exp -lt (Get-Date)) { SignIn }
  $tl = ([string]$cfg.term).ToLower(); $at = NowIso
  $body = '{"term":' + (ConvertTo-Json ($tl + '/publisher') -Compress) + ',"at":"' + $at + '","version":"publisher-0.1","status":' + $js.Serialize($st) + '}'
  $r = Api 'POST' '/rest/v1/heartbeats' $body @{ Prefer = 'resolution=merge-duplicates,return=minimal' }
  if ($r.code -lt 200 -or $r.code -ge 300) { throw "heartbeat refused (status $($r.code)) $($r.body)" }
  # the plain device row: a host or hub PC with no page open has no other 'I am alive' row, so the phone page showed it as dead all day
  $dev = [ordered]@{ program = 'host'; functions = $st['functions']; publisher = 'ok' }
  $b2 = '{"term":' + (ConvertTo-Json $tl -Compress) + ',"at":"' + $at + '","version":"publisher-0.1","status":' + $js.Serialize($dev) + '}'
  $r2 = Api 'POST' '/rest/v1/heartbeats' $b2 @{ Prefer = 'resolution=merge-duplicates,return=minimal' }
  if ($r2.code -lt 200 -or $r2.code -ge 300) { throw "device heartbeat refused (status $($r2.code)) $($r2.body)" }
  $script:hbHash = $h; $script:hbLast = Get-Date; return 'heartbeat sent'
}
if ($DryRun -and -not (Test-Path $Config)) { $cfg = [pscustomobject]@{ url = 'https://dry.run'; key = ''; email = 'dry-run' } } else { $cfg = ReadCfg }
$script:leaseLast = [DateTime]::MinValue; $script:leaseSaid = ''; $script:standDown = $false
function FeedHealthy {   # $true / $false from the ERP feed's own status file; $null when this PC has no such file (nothing to judge by). Not working = the feed says so, or it has written nothing for 3 minutes.
  $sp = Join-Path $From 'feed-status.json'; if (-not (Test-Path -LiteralPath $sp)) { return $null }
  try { $fs = $js.DeserializeObject([IO.File]::ReadAllText($sp)); if (-not $fs['ok']) { return $false }; return (((Get-Date) - [DateTime]::Parse([string]$fs['at'])).TotalSeconds -lt 180) } catch { return $null }
}
function LeasePass {   # the main host reports in every 30 s ("I am alive and doing the host work"); a backup host that took over reads "not-primary" and ignores it. Needs 0009_host_lease.sql on the service.
  if ($DryRun -or ((Get-Date) - $script:leaseLast).TotalSeconds -lt 30) { return $null }; $script:leaseLast = Get-Date
  if ($sess.exp -lt (Get-Date)) { SignIn }
  # A main host whose ERP feed is not working must not say 'I am alive': it goes quiet, so the backup host takes over after its 5 minutes. Once the backup holds the work this PC also stops publishing
  # (two PCs never publish at once). The moment the feed works again this PC reports in, which hands the work back to it.
  if ((FeedHealthy) -eq $false) {
    $q = Api 'GET' '/rest/v1/host_lease?select=primary_holder,active_holder' $null $null; $row = $null
    if ($q.code -ge 200 -and $q.code -lt 300) { try { $row = @($q.body | ConvertFrom-Json)[0] } catch { } }
    if ($row -and ([string]$row.primary_holder -eq [string]$env:COMPUTERNAME)) {
      $script:standDown = ([string]$row.active_holder -ne [string]$env:COMPUTERNAME)
      $say = $(if ($script:standDown) { 'lease: the ERP feed is not working on this PC and the backup host has taken over: this PC has stopped publishing until its feed works again' } else { 'lease: the ERP feed is not working on this PC, so it has stopped reporting in as the main host; a backup host takes over after 5 minutes of this' })
      if ($say -ne $script:leaseSaid) { $script:leaseSaid = $say; return $say }; return $null
    }
  }
  $script:standDown = $false
  $r = Api 'POST' '/rest/v1/rpc/fp_host_beat' ('{"p_holder":' + (ConvertTo-Json ([string]$env:COMPUTERNAME) -Compress) + '}') $null
  $say = $(if ($r.code -in 404, 400) { 'lease: the service has no host-lease functions yet (0009_host_lease.sql not run): skipped' } elseif ($r.code -lt 200 -or $r.code -ge 300) { if ($r.code -eq 401) { $sess.exp = [DateTime]::MinValue }; 'lease: report refused (status ' + $r.code + ')' } elseif ($r.body -match 'not-primary') { 'lease: this PC is not recorded as the main host (a backup host that took over does not report)' } else { 'lease: reported in as the main host' })
  if ($say -ne $script:leaseSaid) { $script:leaseSaid = $say; return $say }; return $null
}
$script:docsLast = [DateTime]::MinValue
do {
  if (-not $script:standDown -and ((Get-Date) - $script:docsLast).TotalSeconds -ge 25) {
    $script:docsLast = Get-Date
    try { $m = Quiet (InboundPass); if ($m) { Log $m } } catch { Log ('problem: ' + $_.Exception.Message) }
    try { $m = Quiet (Pass); if ($m) { Log $m } } catch { Log ('problem: ' + $_.Exception.Message) }
    try { $m = Quiet (RackPass); if ($m) { Log $m } } catch { Log ('problem: ' + $_.Exception.Message) }
  }
  if (-not $script:standDown) { try { $m = Quiet (ClaimPass); if ($m) { Log $m } } catch { Log ('problem: ' + $_.Exception.Message) } }
  try { $m = Quiet (ScannerPass); if ($m) { Log $m } } catch { Log ('problem: ' + $_.Exception.Message) }
  if (-not $script:standDown) { try { $m = Quiet (ScreenPass); if ($m) { Log $m } } catch { Log ('problem: ' + $_.Exception.Message) } }
  try { $m = HeartbeatPass; if ($m -and -not $Loop) { Log $m } } catch { Log ('problem: ' + $_.Exception.Message) }
  try { $m = LeasePass; if ($m) { Log $m } } catch { Log ('problem: ' + $_.Exception.Message) }
  if ($Loop) { Start-Sleep -Seconds $Seconds }
} while ($Loop)