# Test-Supabase.ps1 - harmless connection test. Touches no plant data and writes nothing.
# Needs only the project URL and the PUBLISHABLE (anon) key. Never use the secret / service_role key here.
#   powershell -ExecutionPolicy Bypass -File .\Test-Supabase.ps1 -Url https://xxxx.supabase.co -Key <publishable key>
# Checks: 1 the name resolves  2 https connects  3 the key is accepted  4 how long a round trip takes and how many bytes it moves.
param([Parameter(Mandatory)][string]$Url, [Parameter(Mandatory)][string]$Key)
$Url = $Url.TrimEnd('/'); $hostName = ([Uri]$Url).Host; $out = @()
function Note($ok, $t) { $s = if ($ok) { 'OK  ' } else { 'FAIL' }; $line = "$s $t"; Write-Host $line -ForegroundColor $(if ($ok) { 'Green' } else { 'Red' }); $script:out += $line }
try { $ip = [Net.Dns]::GetHostAddresses($hostName) | Select-Object -First 1; Note $true "name $hostName resolves to $ip" } catch { Note $false "name does not resolve: $($_.Exception.Message)" }
try { $tc = Test-NetConnection $hostName -Port 443 -WarningAction SilentlyContinue; Note $tc.TcpTestSucceeded "port 443 reachable: $($tc.TcpTestSucceeded)" } catch { Note $false "port test failed: $($_.Exception.Message)" }
# the service answers on its auth address; the table address (/rest/v1/) alone is closed to the publishable key by design
function Probe($label, $path) {
  try { $sw = [Diagnostics.Stopwatch]::StartNew(); $r = Invoke-WebRequest -Uri "$Url$path" -Headers @{ apikey = $Key } -UseBasicParsing -TimeoutSec 20; $sw.Stop(); return @{ ok = $true; code = [int]$r.StatusCode; ms = $sw.ElapsedMilliseconds; bytes = $r.RawContentLength; body = $r.Content } }
  catch { $resp = $_.Exception.Response; $body = ''; try { $body = (New-Object IO.StreamReader($resp.GetResponseStream())).ReadToEnd() } catch { }; return @{ ok = $false; code = $(if ($resp) { [int]$resp.StatusCode } else { 0 }); ms = 0; bytes = 0; body = $body; err = $_.Exception.Message } }
}
$h = Probe 'auth' '/auth/v1/health'; Note $h.ok "service answers: status $($h.code), $($h.ms) ms, $($h.bytes) bytes"
$s = Probe 'settings' '/auth/v1/settings'; Note $s.ok "key accepted by the auth service (status $($s.code))"
$t = Probe 'table' '/rest/v1/documents?select=key&limit=1'
if ($t.ok) { Note $true "table 'documents' exists and the key can read it (status $($t.code), $($t.bytes) bytes)" }
elseif ($t.body -match 'PGRST205') { Note $true "key accepted; the tables are not created yet (expected before the schema is applied)" }
elseif ($t.code -eq 401 -or $t.code -eq 403) { Note $false "key rejected by the database service (status $($t.code)) - check the key" }
else { Note $false "table probe failed (status $($t.code)): $($t.body)" }
$times = @(); 1..5 | ForEach-Object { $p = Probe 'auth' '/auth/v1/health'; if ($p.ok) { $times += $p.ms } }
if ($times.Count) { Note $true ("5 repeat requests: median {0} ms, slowest {1} ms" -f (($times | Sort-Object)[[int]($times.Count / 2)]), ($times | Measure-Object -Maximum).Maximum) }$out | Set-Content (Join-Path (Get-Location) 'supabase-test-result.txt')
