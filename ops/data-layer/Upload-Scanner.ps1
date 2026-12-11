# Upload-Scanner.ps1 - runs on the SCANNER PC. Sends the scanner pictures (.png) and CSVs that fp-scan-copy.exe leaves in a local folder to the cloud,
# each file once, so the hub can show them in ScanQC without any shared folder. The raw .tls files are never sent.
#   powershell -ExecutionPolicy Bypass -File Upload-Scanner.ps1 -Source C:\FormPlatform\ScannerOutbox -Loop
# Uses this PC's sign-in (config\device-config.js next to the tools folder; a 'scanner' account). Only finished files (untouched for 20 s) are sent.
param([Parameter(Mandatory)][string]$Source, [string]$Config = '', [switch]$Loop, [int]$Seconds = 30, [switch]$DryRun)
$ErrorActionPreference = 'Stop'
# Only one copy of the scanner uploader may run per Windows user (a second start, by hand or from an old install folder, stops here instead of doubling the work).
if ($Loop -and -not $DryRun) { $created = $false; $script:OneCopy = New-Object System.Threading.Mutex($true, 'Local\FormPlatform-Upload-Scanner', [ref]$created); if (-not $created) { Write-Host 'The scanner uploader is already running for this Windows user.'; exit 3 } }
if (-not $Config) { $Config = Join-Path (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)) 'config\device-config.js' }
$cfgDir = Split-Path -Parent $Config; $stateFile = Join-Path $cfgDir 'upload-scanner.json'; $logFile = Join-Path $cfgDir 'upload-scanner-log.txt'
function Log($t) { $l = '{0}  {1}' -f (Get-Date -Format 's'), $t; Write-Host $l; if (-not $DryRun) { try { if ((Test-Path $logFile) -and (Get-Item $logFile).Length -gt 1MB) { Move-Item $logFile ($logFile + '.old') -Force }; Add-Content -LiteralPath $logFile -Value $l } catch { } } }
function Sha($s) { $b = [Text.Encoding]::UTF8.GetBytes($s); ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($b)) -replace '-', '').ToLower() }
function ScanKey($name) { $p = ''; if ($cfg.site -and $cfg.site -ne 'main') { $p = $cfg.site + '__' }; $p + ($name -replace '[^A-Za-z0-9._-]', '_') + '__' + (Sha $name).Substring(0, 8) }   # the same rule the host uploader uses, so a file is never stored twice; a site other than 'main' is named in front
$t = [IO.File]::ReadAllText($Config); $cfg = ($t -replace '^\s*window\.FP_DEVICE\s*=\s*', '' -replace ';\s*$', '') | ConvertFrom-Json
$sess = @{ token = ''; exp = [DateTime]::MinValue }; $script:hbHash = ''; $script:hbLast = [DateTime]::MinValue; $script:sentTotal = 0; $script:lastCheckLog = [DateTime]::MinValue
function SignIn {
  $body = (@{ email = $cfg.email; password = $cfg.password } | ConvertTo-Json -Compress)
  $r = Invoke-WebRequest -Uri ($cfg.url + '/auth/v1/token?grant_type=password') -Method POST -Headers @{ apikey = $cfg.key } -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json' -UseBasicParsing -TimeoutSec 40
  $j = $r.Content | ConvertFrom-Json; $sess.token = $j.access_token; $sess.exp = (Get-Date).AddSeconds($j.expires_in - 120)
}
function Hdr { if ($sess.exp -lt (Get-Date)) { SignIn }; @{ apikey = $cfg.key; Authorization = "Bearer $($sess.token)" } }
function Pass {
  if (-not (Test-Path -LiteralPath $Source)) { return 'folder not found: ' + $Source }
  $st = @{}; if (Test-Path $stateFile) { try { (Get-Content $stateFile -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $st[$_.Name] = [long]$_.Value } } catch { } }
  $cut = (Get-Date).AddSeconds(-20)
  $new = @(Get-ChildItem -LiteralPath $Source -File | Where-Object { $_.Extension -in '.png', '.csv' -and $_.LastWriteTime -lt $cut -and $st[$_.Name] -ne $_.Length } | Sort-Object LastWriteTime | Select-Object -First 40)
  if (-not $new.Count) { return $null }
  if ($DryRun) { return 'would send ' + $new.Count + ' files (' + [math]::Round((($new | Measure-Object Length -Sum).Sum) / 1KB) + ' KB)' }
  $rows = @(); $bytes = 0
  foreach ($fi in $new) {
    $key = ScanKey $fi.Name; $data = [IO.File]::ReadAllBytes($fi.FullName); if ($data.Length -ne $fi.Length) { continue }
    $h = Hdr; $h['x-upsert'] = 'true'; $ct = if ($fi.Extension -eq '.png') { 'image/png' } else { 'text/csv' }
    try { [void](Invoke-WebRequest -Uri ($cfg.url + '/storage/v1/object/scanner/' + [Uri]::EscapeDataString($key)) -Method POST -Headers $h -Body $data -ContentType $ct -UseBasicParsing -TimeoutSec 60) }
    catch { $c = 0; try { $c = [int]$_.Exception.Response.StatusCode } catch { }; if ($c -eq 401) { $sess.exp = [DateTime]::MinValue }; throw "upload of $($fi.Name) refused (status $c)" }
    $bytes += $data.Length; $rows += '{"name":' + (ConvertTo-Json $fi.Name -Compress) + ',"path":' + (ConvertTo-Json $key -Compress) + ',"size":' + $fi.Length + '}'; $st[$fi.Name] = $fi.Length
  }
  if ($rows.Count) {
    $h = Hdr; $h['Prefer'] = 'resolution=merge-duplicates,return=minimal'
    try { [void](Invoke-WebRequest -Uri ($cfg.url + '/rest/v1/scan_files') -Method POST -Headers $h -Body ([Text.Encoding]::UTF8.GetBytes('[' + ($rows -join ',') + ']')) -ContentType 'application/json' -UseBasicParsing -TimeoutSec 40) }
    catch { $c = 0; try { $c = [int]$_.Exception.Response.StatusCode } catch { }; throw "the file list was refused (status $c)" }
    ($st | ConvertTo-Json -Compress) | Set-Content -LiteralPath $stateFile -Encoding UTF8   # saved only after the list is accepted
    $script:sentTotal += $rows.Count
  }
  return 'sent ' + $rows.Count + ' files (' + [math]::Round($bytes / 1KB) + ' KB)'
}
$script:clk = @{ off = [int64]0; at = [DateTime]::MinValue }
function NowIso {   # the SERVICE's time (never this PC's clock); asked for again every 10 minutes
  if (((Get-Date) - $script:clk.at).TotalMinutes -gt 10) {
    try { $r = Invoke-RestMethod -Uri ($cfg.url + '/rest/v1/rpc/fp_now') -Method POST -Headers (Hdr) -Body '{}' -ContentType 'application/json' -TimeoutSec 20; if ($r.ms) { $script:clk.off = [int64]$r.ms - [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds(); $script:clk.at = Get-Date } else { $script:clk.at = (Get-Date).AddMinutes(-9) } }
    catch { $script:clk.at = (Get-Date).AddMinutes(-9) }
  }
  [DateTimeOffset]::UtcNow.AddMilliseconds($script:clk.off).UtcDateTime.ToString('o')
}
function Heartbeat {   # one small row, only when something changed or every 15 minutes
  $cs = $null; $p = Join-Path $Source '_state\scanner-copy.json'; if (Test-Path -LiteralPath $p) { try { $cs = Get-Content -LiteralPath $p -Raw | ConvertFrom-Json } catch { } }
  $pending = 0; try { $pending = @(Get-ChildItem -LiteralPath $Source -File | Where-Object { $_.Extension -in '.png', '.csv' }).Count } catch { }
  $status = [ordered]@{ program = 'scanner-upload'; copier = $(if ($cs) { [string]$cs.status } else { 'unknown' }); copierMessage = $(if ($cs) { [string]$cs.message } else { '' }); lastCopyAt = $(if ($cs) { [string]$cs.lastCopyAt } else { '' }); localFiles = $pending; sentThisRun = $script:sentTotal }
  $h = Sha ((($status.GetEnumerator() | Where-Object { $_.Key -ne 'sentThisRun' } | ForEach-Object { "$($_.Key)=$($_.Value)" })) -join ';')
  if ($DryRun -or (($h -eq $script:hbHash) -and (((Get-Date) - $script:hbLast).TotalMinutes -lt 15))) { return }
  $hh = Hdr; $hh['Prefer'] = 'resolution=merge-duplicates,return=minimal'
  $body = '{"term":' + (ConvertTo-Json (([string]$cfg.term).ToLower() + '/scanner-upload') -Compress) + ',"at":"' + (NowIso) + '","version":"scanner-upload-0.1","status":' + ($status | ConvertTo-Json -Compress) + '}'
  [void](Invoke-WebRequest -Uri ($cfg.url + '/rest/v1/heartbeats') -Method POST -Headers $hh -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json' -UseBasicParsing -TimeoutSec 40)
  $script:hbHash = $h; $script:hbLast = Get-Date
}
do {
  try { $m = Pass; if ($m) { Log $m } elseif (((Get-Date) - $script:lastCheckLog).TotalMinutes -ge 5) { $script:lastCheckLog = Get-Date; Log 'checked: nothing new to send' } } catch { Log ('problem: ' + $_.Exception.Message) }
  try { Heartbeat } catch { Log ('problem: heartbeat ' + $_.Exception.Message) }
  if ($Loop) { Start-Sleep -Seconds $Seconds }
} while ($Loop)