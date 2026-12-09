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
$stateFile = Join-Path $cfgDir 'publish-state.json'; $logFile = Join-Path $cfgDir 'publish-log.txt'
# key in Supabase  =  file (relative to the GoalTracker folder)
$docs = [ordered]@{
  'erp-feed' = 'erp-feed.json'; 'rack-ledger' = 'rack-ledger.json'; 'schedule' = 'schedule.json'; 'goals' = 'goals.json'
  'profile-weights' = 'profile-weights.json'; 'profile-customers' = 'profile-customers.json'; 'profile-settings' = 'profile-settings.json'
  'ws-catalogue' = 'ws-catalogue.json'; 'operators' = 'shift-data\operators.json'; 'config' = 'shift-data\config.json'
}
function Log($t) { $l = '{0}  {1}' -f (Get-Date -Format 's'), $t; Write-Host $l; if (-not $DryRun) { try { Add-Content -LiteralPath $logFile -Value $l } catch { } } }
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
  return 'sent: ' + (($send | ForEach-Object { "$($_.key) ($($_.kb) KB)" }) -join ', ') + "  [bytes sent so far this run: $sentBytes, received: $recvBytes]"
}
if ($DryRun -and -not (Test-Path $Config)) { $cfg = [pscustomobject]@{ url = 'https://dry.run'; key = ''; email = 'dry-run' } } else { $cfg = ReadCfg }
do {
  try { Log (Pass) } catch { Log ('problem: ' + $_.Exception.Message) }
  if ($Loop) { Start-Sleep -Seconds $Seconds }
} while ($Loop)
