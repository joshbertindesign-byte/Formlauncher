# Publish-Docs.ps1 - runs on the HOST. Copies the shared files (schedule, rack feed, weights, customers, people ...) into Supabase
# as documents, sending a document only when its content really changed (the rack feed's own "generated" time is ignored).
# Uses this PC's device sign-in (config\device-config.js made by Set-DeviceConfig.ps1; the account must have the host role).
#   powershell -ExecutionPolicy Bypass -File Publish-Docs.ps1 -From <GoalTracker folder>            one pass
#   ... -Loop -Seconds 30                                                                            keep checking
#   ... -DryRun                                                                                      show what would be sent, sign in to nothing
param([Parameter(Mandatory)][string]$From, [string]$Config = '', [switch]$Loop, [int]$Seconds = 30, [switch]$DryRun)
$ErrorActionPreference = 'Stop'
if (-not $Config) { $Config = Join-Path (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)) 'config\device-config.js' }
$cfgDir = Split-Path -Parent $Config; if (-not (Test-Path $cfgDir)) { New-Item -ItemType Directory -Force $cfgDir | Out-Null }
$stateFile = Join-Path $cfgDir 'publish-state.json'; $rackFile = Join-Path $cfgDir 'publish-racks.json'; $logFile = Join-Path $cfgDir 'publish-log.txt'
# key in Supabase  =  file (relative to the GoalTracker folder). The rack feed and ledger are NOT documents: they go up as rows (see Racks below).
$docs = [ordered]@{
  'schedule' = 'schedule.json'; 'goals' = 'goals.json'
  'profile-weights' = 'profile-weights.json'; 'profile-customers' = 'profile-customers.json'; 'profile-settings' = 'profile-settings.json'
  'ws-catalogue' = 'ws-catalogue.json'; 'operators' = 'shift-data\operators.json'; 'config' = 'shift-data\config.json'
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
  $rows = @{}; $meta = $null
  $fp = Join-Path $From 'erp-feed.json'
  if (Test-Path -LiteralPath $fp) {
    $feed = $js.DeserializeObject([IO.File]::ReadAllText($fp))
    $meta = [ordered]@{ location = $feed['location']; weekStart = $feed['weekStart']; weekBegin = $feed['weekBegin']; weekEnd = $feed['weekEnd']; dataFrom = $feed['dataFrom']; generated = $feed['generated'] }
    foreach ($r in $feed['racks']) { $o = [ordered]@{}; foreach ($c in $rackCols.Keys) { $v = $r[$c]; if ($v -is [string] -and $v -eq '') { $v = $null }; $o[$rackCols[$c]] = $v }; $o['counted'] = [bool]$r['counted']; $o['doomed'] = [bool]$r['doomed']; $rows[[string]$r['serial']] = $o }
  }
  $lp = Join-Path $From 'rack-ledger.json'   # racks that left the feed but are kept for 21 days; they only fill serials the feed no longer has
  if (Test-Path -LiteralPath $lp) {
    $led = $js.DeserializeObject([IO.File]::ReadAllText($lp)); $lr = $led['racks']
    if ($lr) { foreach ($k in $lr.Keys) { if ($rows.ContainsKey([string]$k)) { continue }; $r = $lr[$k]; $o = [ordered]@{}; foreach ($c in $rackCols.Values) { $o[$c] = $null }; $o['serial'] = [string]$k; $o['number'] = $r['number']; $o['length'] = $r['len']; $o['colour'] = $r['colour']; $o['pieces'] = $r['pieces']; $o['at'] = $r['at']; $o['counted'] = $true; $o['doomed'] = $false; if ($r['reprintOf']) { $o['reprint_of'] = $r['reprintOf'] }; $rows[[string]$k] = $o } }
  }
  return @{ rows = $rows; meta = $meta }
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
  if (-not $changed.Count -and -not $metaMsg) { return 'racks: nothing changed' }
  if ($DryRun) { return "racks: would send $($changed.Count) changed of $($got.rows.Count)" + $(if ($metaMsg) { ' + the feed meta' }) }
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
  ($hashes | ConvertTo-Json -Compress) | Set-Content -LiteralPath $rackFile -Encoding UTF8
  # once a day: remove racks older than 21 days from the table (the page keeps its own history in the shift records)
  $day = (Get-Date).ToString('yyyy-MM-dd'); if ($st['_pruned'] -ne $day -and $sess.token) { $cut = (Get-Date).AddDays(-21).ToString('s'); [void](Api 'DELETE' ('/rest/v1/racks?at=lt.' + $cut) $null @{ Prefer = 'return=minimal' }); $hashes['_pruned'] = $day; ($hashes | ConvertTo-Json -Compress) | Set-Content -LiteralPath $rackFile -Encoding UTF8 } else { $hashes['_pruned'] = $st['_pruned'] }
  return "racks: sent $($changed.Count) changed of $($got.rows.Count)" + $(if ($metaMsg) { ' + feed meta' }) + "  [bytes sent so far this run: $sentBytes, received: $recvBytes]"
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
  if (-not $send.Count) { return 'nothing changed' }
  if ($DryRun) { return 'would send: ' + (($send | ForEach-Object { "$($_.key) ($($_.kb) KB)" }) -join ', ') }
  if ($sess.exp -lt (Get-Date)) { SignIn }
  $r = Api 'POST' '/rest/v1/documents' ('[' + ($parts -join ',') + ']') @{ Prefer = 'resolution=merge-duplicates,return=minimal' }
  if ($r.code -lt 200 -or $r.code -ge 300) { if ($r.code -eq 401) { $sess.exp = [DateTime]::MinValue }; throw "server refused the documents (status $($r.code)) $($r.body)" }
  $send | ForEach-Object { $state[$_.key] = $_.hash }; ($state | ConvertTo-Json -Compress) | Set-Content -LiteralPath $stateFile -Encoding UTF8
  $script:lastOk = (Get-Date).ToString('s'); return 'sent: ' + (($send | ForEach-Object { "$($_.key) ($($_.kb) KB)" }) -join ', ') + "  [bytes sent so far this run: $sentBytes, received: $recvBytes]"
}
$script:hbLast = [DateTime]::MinValue; $script:hbHash = ''; $script:lastOk = ''
function HeartbeatPass {
  $fs = $null; $sp = Join-Path $From 'feed-status.json'; if (Test-Path -LiteralPath $sp) { try { $fs = $js.DeserializeObject([IO.File]::ReadAllText($sp)) } catch { } }
  $st = [ordered]@{ program = 'publisher'; functions = $(if ($cfg.functions) { $cfg.functions -join ',' } else { '' }); publisher = 'ok'; feedOk = $(if ($fs) { $fs['ok'] } else { $null }); feedAt = $(if ($fs) { $fs['at'] } else { $null }); feedRacks = $(if ($fs) { $fs['racks'] } else { $null }); feedSqlMs = $(if ($fs) { $fs['sqlMs'] } else { $null }); feedError = $(if ($fs) { $fs['error'] } else { $null }); lastPublish = $script:lastOk }
  $h = Sha (($st.GetEnumerator() | Where-Object { $_.Key -notin 'feedAt', 'feedSqlMs', 'lastPublish' } | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ';')
  if ($DryRun -or (($h -eq $script:hbHash) -and (((Get-Date) - $script:hbLast).TotalMinutes -lt 10))) { return $null }
  if ($sess.exp -lt (Get-Date)) { SignIn }
  $body = '{"term":' + (ConvertTo-Json ([string]$cfg.term + '/publisher') -Compress) + ',"at":"' + (Get-Date).ToUniversalTime().ToString('o') + '","version":"publisher-0.1","status":' + $js.Serialize($st) + '}'
  $r = Api 'POST' '/rest/v1/heartbeats' $body @{ Prefer = 'resolution=merge-duplicates,return=minimal' }
  if ($r.code -lt 200 -or $r.code -ge 300) { throw "heartbeat refused (status $($r.code)) $($r.body)" }
  $script:hbHash = $h; $script:hbLast = Get-Date; return 'heartbeat sent'
}
if ($DryRun -and -not (Test-Path $Config)) { $cfg = [pscustomobject]@{ url = 'https://dry.run'; key = ''; email = 'dry-run' } } else { $cfg = ReadCfg }
do {
  try { $m = Quiet (Pass); if ($m) { Log $m } } catch { Log ('problem: ' + $_.Exception.Message) }
  try { $m = Quiet (RackPass); if ($m) { Log $m } } catch { Log ('problem: ' + $_.Exception.Message) }
  try { $m = HeartbeatPass; if ($m -and -not $Loop) { Log $m } } catch { Log ('problem: ' + $_.Exception.Message) }
  if ($Loop) { Start-Sleep -Seconds $Seconds }
} while ($Loop)
