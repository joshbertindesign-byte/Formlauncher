# Sync-Scanner.ps1 - runs on the HUB. Keeps a local folder that looks like the scanner PC's folder (pictures + the scans-/samples- CSVs),
# so ScanQC can open it with its folder picker and run without the scanner PC or the share.
#   powershell -ExecutionPolicy Bypass -File Sync-Scanner.ps1 -Dest C:\FpHub\Scanner -Loop -Seconds 60
# Asks the cloud only "what is new since my last number?" (a few bytes when nothing is), downloads each new file once, and never deletes anything.
# Uses this PC's device sign-in (config\device-config.js; the account needs the hub (admin) or host role).
param([string]$Dest = 'C:\FpHub\Scanner', [string]$Config = '', [switch]$Loop, [int]$Seconds = 60)
$ErrorActionPreference = 'Stop'
# Only one copy of the scanner sync may run per Windows user (a second start, by hand or from an old install folder, stops here instead of doubling the work).
if ($Loop) { $created = $false; $script:OneCopy = New-Object System.Threading.Mutex($true, 'Local\FormPlatform-Sync-Scanner', [ref]$created); if (-not $created) { Write-Host 'The scanner sync is already running for this Windows user.'; exit 3 } }
if (-not $Config) { $Config = Join-Path (Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)) 'config\device-config.js' }
$cfgDir = Split-Path -Parent $Config; $stateFile = Join-Path $cfgDir 'sync-scanner.json'; $logFile = Join-Path $cfgDir 'sync-scanner-log.txt'
New-Item -ItemType Directory -Force $Dest | Out-Null
function Log($t) { $l = '{0}  {1}' -f (Get-Date -Format 's'), $t; Write-Host $l; try { if ((Test-Path $logFile) -and (Get-Item $logFile).Length -gt 1MB) { Move-Item $logFile ($logFile + '.old') -Force }; Add-Content -LiteralPath $logFile -Value $l } catch { } }
Add-Type -AssemblyName System.Web.Extensions; $js = New-Object System.Web.Script.Serialization.JavaScriptSerializer; $js.MaxJsonLength = [int]::MaxValue
$t = [IO.File]::ReadAllText($Config); $cfg = ($t -replace '^\s*window\.FP_DEVICE\s*=\s*', '' -replace ';\s*$', '') | ConvertFrom-Json
$sess = @{ token = ''; exp = [DateTime]::MinValue }
function SignIn {
  $body = (@{ email = $cfg.email; password = $cfg.password } | ConvertTo-Json -Compress)
  $r = Invoke-WebRequest -Uri ($cfg.url + '/auth/v1/token?grant_type=password') -Method POST -Headers @{ apikey = $cfg.key } -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json' -UseBasicParsing -TimeoutSec 40
  $j = $r.Content | ConvertFrom-Json; $sess.token = $j.access_token; $sess.exp = (Get-Date).AddSeconds($j.expires_in - 120)
}
function Head { if ($sess.exp -lt (Get-Date)) { SignIn }; @{ apikey = $cfg.key; Authorization = "Bearer $($sess.token)" } }
# The download folder is also where the scanner programs of this install live, and the names come from the service. So a name is accepted only when it is
# a plain file name of a picture or a CSV: a row named like a program (.ps1, .exe, .cmd ...) or like a Windows device (nul, con ...) is never written.
function SafeName([string]$n) { ($n -notmatch '[\\/:*?"<>|\x00-\x1f]') -and ($n -match '^[^.\s][^\r\n]{0,180}\.(png|csv|bmp|tif|tiff|jpg|jpeg)$') -and ($n -notmatch '^(con|prn|aux|nul|com\d|lpt\d)(\.|$)') -and ($n -notmatch '[. ]$') }
function SyncPass {
  $cur = 0; if (Test-Path $stateFile) { try { $cur = [long]((Get-Content $stateFile -Raw | ConvertFrom-Json).seq) } catch { } }
  $got = 0; $bytes = 0; $start = $cur
  while ($true) {
    $r = Invoke-WebRequest -Uri ($cfg.url + '/rest/v1/scan_files?seq=gt.' + $cur + '&order=seq.asc&limit=100&select=name,path,size,seq') -Headers (Head) -UseBasicParsing -TimeoutSec 40
    $rows = @($js.DeserializeObject($r.Content)); if (-not $rows.Count) { break }
    foreach ($row in $rows) {
      $name = [string]$row['name']; if (-not (SafeName $name)) { Log ("skipped a file that is not a scan picture or data file: " + ($name -replace '[^A-Za-z0-9 ._,()-]', '?')); $cur = [long]$row['seq']; (@{ seq = $cur } | ConvertTo-Json -Compress) | Set-Content -LiteralPath $stateFile -Encoding UTF8; continue }
      $dst = Join-Path $Dest $name
      if (-not ((Test-Path -LiteralPath $dst) -and (Get-Item -LiteralPath $dst).Length -eq [long]$row['size'])) {
        $tmp = $dst + '.part'
        Invoke-WebRequest -Uri ($cfg.url + '/storage/v1/object/authenticated/scanner/' + [Uri]::EscapeDataString([string]$row['path'])) -Headers (Head) -OutFile $tmp -UseBasicParsing -TimeoutSec 120
        if ((Get-Item -LiteralPath $tmp).Length -ne [long]$row['size']) { Remove-Item -LiteralPath $tmp -Force; throw "download of $name came back the wrong size" }
        Move-Item -LiteralPath $tmp -Destination $dst -Force; $got++; $bytes += [long]$row['size']
      }
      $cur = [long]$row['seq']; (@{ seq = $cur } | ConvertTo-Json -Compress) | Set-Content -LiteralPath $stateFile -Encoding UTF8   # the number moves on only after the file is safely on disk
    }
    if ($rows.Count -lt 100) { break }
  }
  if ($got) { return "downloaded $got files ($([math]::Round($bytes / 1KB)) KB) into $Dest" } else { return 'nothing new' }
}
do {
  try { $m = SyncPass; if ($m -ne 'nothing new') { Log $m } } catch { Log ('problem: ' + $_.Exception.Message) }
  if ($Loop) { Start-Sleep -Seconds $Seconds }
} while ($Loop)