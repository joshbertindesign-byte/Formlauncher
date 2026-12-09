# Test-Supabase.ps1 - harmless connection test. Touches no plant data and writes nothing.
# Needs only the project URL and the PUBLISHABLE (anon) key. Never use the secret / service_role key here.
#   powershell -ExecutionPolicy Bypass -File .\Test-Supabase.ps1 -Url https://xxxx.supabase.co -Key <publishable key>
# Checks: 1 the name resolves  2 https connects  3 the key is accepted  4 how long a round trip takes and how many bytes it moves.
param([Parameter(Mandatory)][string]$Url, [Parameter(Mandatory)][string]$Key)
$Url = $Url.TrimEnd('/'); $hostName = ([Uri]$Url).Host; $out = @()
function Note($ok, $t) { $s = if ($ok) { 'OK  ' } else { 'FAIL' }; $line = "$s $t"; Write-Host $line -ForegroundColor $(if ($ok) { 'Green' } else { 'Red' }); $script:out += $line }
try { $ip = [Net.Dns]::GetHostAddresses($hostName) | Select-Object -First 1; Note $true "name $hostName resolves to $ip" } catch { Note $false "name does not resolve: $($_.Exception.Message)" }
try { $tc = Test-NetConnection $hostName -Port 443 -WarningAction SilentlyContinue; Note $tc.TcpTestSucceeded "port 443 reachable: $($tc.TcpTestSucceeded)" } catch { Note $false "port test failed: $($_.Exception.Message)" }
try {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $r = Invoke-WebRequest -Uri "$Url/rest/v1/" -Headers @{ apikey = $Key; Authorization = "Bearer $Key"; 'Accept-Encoding' = 'gzip' } -UseBasicParsing -TimeoutSec 20
  $sw.Stop(); Note ($r.StatusCode -eq 200) "key accepted, status $($r.StatusCode), $([int]$sw.ElapsedMilliseconds) ms, $($r.RawContentLength) bytes on the wire"
} catch { $code = try { [int]$_.Exception.Response.StatusCode } catch { 0 }; Note $false "request failed (status $code): $($_.Exception.Message)" }
$times = @(); 1..5 | ForEach-Object { try { $sw = [Diagnostics.Stopwatch]::StartNew(); [void](Invoke-WebRequest -Uri "$Url/rest/v1/" -Headers @{ apikey = $Key } -UseBasicParsing -TimeoutSec 20); $sw.Stop(); $times += $sw.ElapsedMilliseconds } catch { } }
if ($times.Count) { Note $true ("5 repeat requests: median {0} ms, slowest {1} ms" -f (($times | Sort-Object)[[int]($times.Count / 2)]), ($times | Measure-Object -Maximum).Maximum) }
$out | Set-Content (Join-Path (Get-Location) 'supabase-test-result.txt')
