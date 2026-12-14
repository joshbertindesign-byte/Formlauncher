# Publish-Library.ps1 - sends the plant library (packing and gauge sheets) to the service as documents, so pages\library.html can show them
# on any PC. Run by hand, once, on the PC that keeps the library, after the library's own floor build:
#   powershell -ExecutionPolicy Bypass -File Publish-Library.ps1 -From <folder with index.json and the PKG-*.html / GL-*.html sheets>
#   ... -DryRun     show what would be sent, sign in to nothing
# It makes one document per file:   index.json > 'library:index'      PKG-1234.html > 'library:PKG-1234' = { html }
# Only files whose content changed since the last run are sent (state in config\publish-library.json). It never deletes a document:
# a sheet that leaves the library stays on the service but is no longer listed by the index, so no page offers it.
# Uses this PC's device sign-in (config\device-config.js; the account must have the host or admin role). It does not report in as a host
# and does not touch the host lease, so it is safe to run on a PC whose host work is switched off.
# This file holds no plant data; the sheets it sends never enter this repository or the release zip.
param([Parameter(Mandatory)][string]$From, [string]$Config = '', [switch]$DryRun, [int]$BatchKB = 1500)
$ErrorActionPreference = 'Stop'
if (-not $Config) { $Config = Join-Path (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)) 'config\device-config.js' }
$cfgDir = Split-Path -Parent $Config; $stateFile = Join-Path $cfgDir 'publish-library.json'; $logFile = Join-Path $cfgDir 'publish-library-log.txt'
function Log($t) { $l = '{0}  {1}' -f (Get-Date -Format 's'), $t; Write-Host $l; if (-not $DryRun) { try { Add-Content -LiteralPath $logFile -Value $l } catch { } } }
Add-Type -AssemblyName System.Web.Extensions; $js = New-Object System.Web.Script.Serialization.JavaScriptSerializer; $js.MaxJsonLength = [int]::MaxValue
function Sha($s) { $b = [Text.Encoding]::UTF8.GetBytes($s); ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($b)) -replace '-', '').ToLower() }
function ReadCfg { $t = [IO.File]::ReadAllText($Config); $t = $t -replace '^\s*window\.FP_DEVICE\s*=\s*', '' -replace ';\s*$', ''; $t | ConvertFrom-Json }

if (-not (Test-Path -LiteralPath (Join-Path $From 'index.json'))) { throw "No index.json in $From. Run the library's floor build first." }
$state = @{}; if (Test-Path $stateFile) { try { (Get-Content $stateFile -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $state[$_.Name] = [string]$_.Value } } catch { } }
$items = @(); $skipped = @()
$raw = [IO.File]::ReadAllText((Join-Path $From 'index.json')).Trim(); $ix = $js.DeserializeObject($raw)
if ([string]$ix['schema'] -ne 'floor-library/1') { throw "index.json is not a floor-library/1 file (schema '$($ix['schema'])')." }
$items += [pscustomobject]@{ key = 'library:index'; hash = (Sha $raw); value = $raw; bytes = $raw.Length }
foreach ($f in (Get-ChildItem -LiteralPath $From -Filter '*.html' -File | Sort-Object Name)) {
  $id = $f.BaseName; if ($id -notmatch '^(PKG-|GL-|PL-)[A-Za-z0-9._() -]{1,60}$') { $skipped += $f.Name; continue }   # only record sheets, and only names the page will ask for
  $html = [IO.File]::ReadAllText($f.FullName)
  $items += [pscustomobject]@{ key = 'library:' + $id; hash = (Sha $html); value = '{"html":' + $js.Serialize($html) + '}'; bytes = $html.Length }
}
if ($skipped.Count) { Log ('skipped (not a record sheet name): ' + ($skipped -join ', ')) }
$send = @($items | Where-Object { $state[$_.key] -ne $_.hash })
$total = [math]::Round((($send | Measure-Object bytes -Sum).Sum) / 1MB, 1)
if (-not $send.Count) { Log "library: nothing changed ($($items.Count) documents already on the service)"; return }
if ($DryRun) { Log "library: would send $($send.Count) of $($items.Count) documents, $total MB (largest: $((($send | Sort-Object bytes -Descending | Select-Object -First 3 | ForEach-Object { $_.key + ' ' + [math]::Round($_.bytes / 1KB) + ' KB' }) -join ', ')))"; return }

$cfg = ReadCfg
$r = Invoke-WebRequest -Uri ($cfg.url + '/auth/v1/token?grant_type=password') -Method POST -Headers @{ apikey = $cfg.key } -Body ([Text.Encoding]::UTF8.GetBytes((@{ email = $cfg.email; password = $cfg.password } | ConvertTo-Json -Compress))) -ContentType 'application/json' -UseBasicParsing -TimeoutSec 30
$token = ($r.Content | ConvertFrom-Json).access_token; $mail = ConvertTo-Json ([string]$cfg.email) -Compress
function Post($parts) {
  $body = [Text.Encoding]::UTF8.GetBytes('[' + ($parts -join ',') + ']')
  try { $x = Invoke-WebRequest -Uri ($cfg.url + '/rest/v1/documents') -Method POST -Headers @{ apikey = $cfg.key; Authorization = "Bearer $token"; Prefer = 'resolution=merge-duplicates,return=minimal' } -Body $body -ContentType 'application/json' -UseBasicParsing -TimeoutSec 120; return [int]$x.StatusCode }
  catch { $resp = $_.Exception.Response; $b = ''; try { $b = (New-Object IO.StreamReader($resp.GetResponseStream())).ReadToEnd() } catch { }; throw ("the service refused the library documents (status " + $(if ($resp) { [int]$resp.StatusCode } else { 0 }) + ") " + $b + ' ' + $_.Exception.Message) }
}
# the index goes LAST: a page never lists a sheet that has not arrived yet
$sheets = @($send | Where-Object { $_.key -ne 'library:index' }); $index = @($send | Where-Object { $_.key -eq 'library:index' })
$done = 0; $batch = @(); $batchKeys = @(); $size = 0
function Flush { if (-not $script:batch.Count) { return }; [void](Post $script:batch); foreach ($k in $script:batchKeys) { $state[$k.key] = $k.hash }; ($state | ConvertTo-Json -Compress) | Set-Content -LiteralPath $stateFile -Encoding UTF8; $script:done += $script:batch.Count; $script:batch = @(); $script:batchKeys = @(); $script:size = 0 }
foreach ($it in ($sheets + $index)) {
  if ($it.key -eq 'library:index') { Flush }
  $part = '{"key":' + (ConvertTo-Json $it.key -Compress) + ',"value":' + $it.value + ',"updated_by":' + $mail + '}'
  if ($batch.Count -and ($size + $part.Length) -gt ($BatchKB * 1KB)) { Flush }
  $batch += $part; $batchKeys += $it; $size += $part.Length
}
Flush
Log "library: sent $done of $($items.Count) documents, $total MB"
