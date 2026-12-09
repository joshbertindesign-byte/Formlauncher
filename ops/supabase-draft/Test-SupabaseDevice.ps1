# Test-SupabaseDevice.ps1 - signs in as ONE device account and checks what it may and may not do. Run it on the device itself.
# It asks for the device's email and password (the password is typed hidden and is never saved or printed).
# It writes only harmless rows with stream = 'test'. Result: supabase-device-test-result.txt in your temp folder (the path is printed at the end).
#   powershell -ExecutionPolicy Bypass -File .\Test-SupabaseDevice.ps1
param([string]$Url = 'https://zpiybfwgtxbnjwcmzpnu.supabase.co', [string]$Key = 'sb_publishable_AxAIzefgG3tzjqiGo-805g_mb4s8HbD', [string]$Email = '')
$ErrorActionPreference = 'Continue'; $Url = $Url.TrimEnd('/'); $out = @(); $sent = 0; $got = 0
function Note($ok, $t) { $s = if ($ok) { 'OK  ' } else { 'FAIL' }; $l = "$s $t"; Write-Host $l -ForegroundColor $(if ($ok) { 'Green' } else { 'Red' }); $script:out += $l }
function Info($t) { Write-Host "     $t"; $script:out += "     $t" }
function Call($method, $path, $headers, $body) {
  $h = @{ apikey = $Key }; if ($headers) { $headers.Keys | ForEach-Object { $h[$_] = $headers[$_] } }
  $args2 = @{ Uri = "$Url$path"; Method = $method; Headers = $h; UseBasicParsing = $true; TimeoutSec = 25 }
  if ($body) { $json = if ($body -is [string]) { $body } else { ConvertTo-Json $body -Depth 8 -Compress }; $args2.Body = [Text.Encoding]::UTF8.GetBytes($json); $args2.ContentType = 'application/json'; $script:sent += $args2.Body.Length }
  $sw = [Diagnostics.Stopwatch]::StartNew()
  try { $r = Invoke-WebRequest @args2; $sw.Stop(); $script:got += [int]$r.RawContentLength; return @{ code = [int]$r.StatusCode; body = $r.Content; ms = $sw.ElapsedMilliseconds } }
  catch { $sw.Stop(); $resp = $_.Exception.Response; $b = ''; try { $b = (New-Object IO.StreamReader($resp.GetResponseStream())).ReadToEnd() } catch { }; return @{ code = $(if ($resp) { [int]$resp.StatusCode } else { 0 }); body = $b; ms = $sw.ElapsedMilliseconds } }
}
if (-not $Email) { $Email = Read-Host 'Device email' }
$sec = Read-Host 'Device password (hidden)' -AsSecureString; $pw = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
$r = Call 'POST' '/auth/v1/token?grant_type=password' $null @{ email = $Email; password = $pw }; $pw = $null
if ($r.code -ne 200) { Note $false "sign-in failed (status $($r.code)): $($r.body)"; $res = Join-Path $env:TEMP 'supabase-device-test-result.txt'; $out | Set-Content $res; Write-Host "Result saved to $res"; return }
$tok = ($r.body | ConvertFrom-Json).access_token; Note $true "signed in as $Email ($($r.ms) ms)"
$p = $tok.Split('.')[1].Replace('-', '+').Replace('_', '/'); while ($p.Length % 4) { $p += '=' }
$claims = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($p)) | ConvertFrom-Json; $role = $claims.app_metadata.fp_role
Note ([bool]$role) "device role in the sign-in: '$role'"
$auth = @{ Authorization = "Bearer $tok" }
$id = 'test-' + ($Email.Split('@')[0]) + '-' + (Get-Date -Format 'yyyyMMddHHmmss'); $now = (Get-Date).ToUniversalTime().ToString('o')
$row = @{ id = $id; stream = 'test'; term = $Email.Split('@')[0]; kind = 'test'; at = $now; payload = @{ hello = 'from the device test'; at = $now } }
$h = $auth.Clone(); $h['Prefer'] = 'resolution=ignore-duplicates,return=minimal'
$w1 = Call 'POST' '/rest/v1/entries' $h @($row); Note ($w1.code -in 200, 201, 204) "add an entry (status $($w1.code), $($w1.ms) ms)"
$w2 = Call 'POST' '/rest/v1/entries' $h @($row); Note ($w2.code -in 200, 201, 204) "send the SAME entry again (status $($w2.code)) - must not make a second copy"
$rd = Call 'GET' "/rest/v1/entries?id=eq.$id&select=id" $auth $null; $n = @($rd.body | ConvertFrom-Json).Count; Note ($n -eq 1) "read it back: $n copy found (expected 1), $($rd.ms) ms"
$hb = $auth.Clone(); $hb['Prefer'] = 'resolution=merge-duplicates,return=minimal'
$b1 = Call 'POST' '/rest/v1/heartbeats' $hb @(@{ term = $Email.Split('@')[0]; at = $now; version = 'test'; status = @{ ok = $true } }); Note ($b1.code -in 200, 201, 204) "report a heartbeat (status $($b1.code))"
$dr = Call 'GET' '/rest/v1/documents?select=key&limit=5' $auth $null; Note ($dr.code -eq 200) "read documents (status $($dr.code)): $(@($dr.body | ConvertFrom-Json).Count) found"
$dw = Call 'POST' '/rest/v1/documents' $auth @{ key = '_device_test'; value = @{ t = $now }; updated_by = $Email }
$mayWrite = $role -in 'host', 'admin'
if ($mayWrite) { Note ($dw.code -in 200, 201, 204) "write a document, allowed for role '$role' (status $($dw.code))"; [void](Call 'DELETE' '/rest/v1/documents?key=eq._device_test' $auth $null) }
else { Note ($dw.code -in 401, 403) "write a document must be REFUSED for role '$role' (status $($dw.code))" }
$ow = Call 'POST' '/rest/v1/operators' $auth @{ id = '_test'; name = 'test'; role = 'operator' }
if ($role -eq 'admin') { Note ($ow.code -in 200, 201, 204) "change the operator list, allowed for admin (status $($ow.code))"; [void](Call 'DELETE' '/rest/v1/operators?id=eq._test' $auth $null) } else { Note ($ow.code -in 401, 403) "change the operator list must be REFUSED for role '$role' (status $($ow.code))" }
$rl = Call 'GET' '/rest/v1/operators?select=id&limit=1' $auth $null; Note ($rl.code -eq 200 -or $role -eq '') "read the operator list (status $($rl.code))"
Info ("data moved by this test: {0} bytes sent, {1} bytes received" -f $sent, $got)
$res = Join-Path $env:TEMP 'supabase-device-test-result.txt'; $out | Set-Content $res; Write-Host "Result saved to $res"
