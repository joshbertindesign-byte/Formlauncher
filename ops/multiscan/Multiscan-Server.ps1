# Multiscan helper: serves the Multiscan page on this PC only and lets it use connected scanners.
# Started by ScanWatch.cmd. Close its window to stop it. Nothing is installed and nothing listens off this PC.
#   http://localhost:<port>/          the program (index.html beside this script)
#   /api/status  /api/library  /api/scanners  /api/scan  /api/result  /api/feed  /api/feed/write  /api/saved  /api/saved/get
# Settings (optional) in multiscan.ini beside this script:  outlines=, specs=, scans=, port=,
#   area=      how much of the glass to scan, in inches from the top-left corner, as WIDTHxHEIGHT (for example 6.5x9.01); empty = the whole glass
#   feed=      the scanner's data folder (samples-*.csv, scans-*.csv); read only, never written
#   ownfeed=   where Multiscan writes its own readings in the same file format (default: scans\feed)
#   alias=     library name:feed name pairs where they differ, e.g. 818:818B,V816:V816B
param([int]$Port = 0, [switch]$NoBrowser)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$cfg = @{ outlines = (Join-Path $root 'library\outlines.json'); specs = (Join-Path $root 'library\parts.json'); scans = (Join-Path $root 'scans'); port = '8791'; feed = ''; ownfeed = ''; alias = ''; people = ''; area = '' }
$ini = Join-Path $root 'multiscan.ini'
if (Test-Path $ini) { foreach ($line in Get-Content $ini) { if ($line -match '^\s*(\w+)\s*=\s*(.+?)\s*$') { $cfg[$matches[1].ToLower()] = $matches[2] } } }
if ($Port -le 0) { $Port = [int]$cfg.port }
if ($cfg.ownfeed -eq '') { $cfg.ownfeed = Join-Path $cfg.scans 'feed' }
$token = [guid]::NewGuid().ToString('N')
$url = "http://localhost:$Port/"

function Get-Scanners {
    $list = @()
    try {
        $dm = New-Object -ComObject WIA.DeviceManager
        # type 1 = scanner; some all-in-one and network scanners report another value, so only cameras (2) and video (3) are left out
        foreach ($d in $dm.DeviceInfos) { if ($d.Type -ne 2 -and $d.Type -ne 3) { $list += @{ id = [string]$d.DeviceID; name = [string]$d.Properties.Item('Name').Value } } }
    } catch { Write-Host "  scanner list failed: $($_.Exception.Message)" }
    return , $list
}
function Set-WiaProp($props, [string]$id, $value) { try { $props.Item($id).Value = $value; return $true } catch { return $false } }
function Invoke-Scan([string]$deviceId, [int]$dpi) {
    $dm = New-Object -ComObject WIA.DeviceManager
    $info = $null
    foreach ($d in $dm.DeviceInfos) { if ($d.Type -ne 2 -and $d.Type -ne 3 -and ($deviceId -eq '' -or [string]$d.DeviceID -eq $deviceId)) { $info = $d; break } }
    if ($null -eq $info) { throw 'No scanner found. Check that it is switched on and connected.' }
    $dev = $info.Connect()
    $item = $dev.Items.Item(1)
    $p = $item.Properties
    [void](Set-WiaProp $p '6146' 2)          # intent: greyscale
    $okX = Set-WiaProp $p '6147' $dpi        # horizontal resolution
    $okY = Set-WiaProp $p '6148' $dpi        # vertical resolution
    if (-not ($okX -and $okY)) { throw "The scanner did not accept $dpi dpi." }
    # whole glass (bed size is in thousandths of an inch on the device), or the part of it named by area= in multiscan.ini
    try {
        $bw = [int]$dev.Properties.Item('3074').Value; $bh = [int]$dev.Properties.Item('3075').Value
        if ([string]$cfg.area -match '^\s*(\d+(?:\.\d+)?)\s*x\s*(\d+(?:\.\d+)?)\s*$') { $bw = [math]::Min($bw, [int]([double]$matches[1] * 1000)); $bh = [math]::Min($bh, [int]([double]$matches[2] * 1000)) }
        [void](Set-WiaProp $p '6149' 0); [void](Set-WiaProp $p '6150' 0)
        [void](Set-WiaProp $p '6151' ([int][math]::Floor($bw * $dpi / 1000))); [void](Set-WiaProp $p '6152' ([int][math]::Floor($bh * $dpi / 1000)))
    } catch { }
    $img = $item.Transfer('{B96B3CAB-0728-11D3-9D7B-0000F81EF32E}')   # BMP
    $day = Join-Path $cfg.scans (Get-Date -Format 'yyyy-MM-dd')
    if (-not (Test-Path $day)) { New-Item -ItemType Directory -Force $day | Out-Null }
    $name = 'scan-' + (Get-Date -Format 'HHmmss')
    $bmp = Join-Path $day ($name + '.bmp'); $png = Join-Path $day ($name + '.png')
    if (Test-Path $bmp) { Remove-Item $bmp -Force }
    $img.SaveFile($bmp)
    Add-Type -AssemblyName System.Drawing
    $b = [System.Drawing.Image]::FromFile($bmp)
    try { $b.Save($png, [System.Drawing.Imaging.ImageFormat]::Png) } finally { $b.Dispose() }
    Remove-Item $bmp -Force
    return @{ path = $png; name = ((Get-Date -Format 'yyyy-MM-dd') + ' ' + $name + '.png'); dpi = $dpi; scanner = [string]$info.Properties.Item('Name').Value }
}
function Send-Bytes($ctx, [byte[]]$bytes, [string]$type, [int]$code = 200) {
    $r = $ctx.Response; $r.StatusCode = $code; $r.ContentType = $type; $r.Headers['Cache-Control'] = 'no-store'; $r.Headers['X-Content-Type-Options'] = 'nosniff'
    $r.ContentLength64 = $bytes.Length
    # one request is handled at a time, so a client that stops reading must not be able to hold the helper up
    $w = $r.OutputStream.WriteAsync($bytes, 0, $bytes.Length)
    if ($w.Wait(15000)) { $r.OutputStream.Close() } else { Write-Host '  a reply was not collected in 15 s; dropped'; $r.Abort() }
}
function Send-Text($ctx, [string]$text, [string]$type = 'application/json; charset=utf-8', [int]$code = 200) { Send-Bytes $ctx ([System.Text.Encoding]::UTF8.GetBytes($text)) $type $code }
function Send-Error($ctx, [int]$code, [string]$msg) { Send-Text $ctx (@{ error = $msg } | ConvertTo-Json -Compress) 'application/json; charset=utf-8' $code }
function Read-Raw([string]$path) { if (Test-Path $path) { $t = [System.IO.File]::ReadAllText($path).Trim(); if ($t.StartsWith('{') -and $t.EndsWith('}')) { return $t } }; return 'null' }
function Get-Feed([string]$dir, [string]$kind, [bool]$cache) {
    # every row of one kind from the feed folder, each row once. Read only: nothing is written to the feed folder.
    # The scanner's folder holds many overlapping exports and is slow to read, so the rows already seen are kept in
    # Multiscan's own cache folder and only files that are new since then are read.
    $enc = New-Object System.Text.UTF8Encoding($false); $n = 0
    $rows = New-Object 'System.Collections.Generic.HashSet[string]'
    $done = New-Object 'System.Collections.Generic.HashSet[string]'
    if ($dir -eq '' -or -not (Test-Path $dir)) { return @{ bytes = (New-Object byte[] 0); files = 0 } }
    $cdir = Join-Path $cfg.scans 'cache'; $rowsFile = Join-Path $cdir "$kind.rows.txt"; $doneFile = Join-Path $cdir "$kind.files.txt"
    if ($cache -and (Test-Path $rowsFile) -and (Test-Path $doneFile)) {
        try { $rows.UnionWith([string[]][System.IO.File]::ReadAllLines($rowsFile, $enc)); $done.UnionWith([string[]][System.IO.File]::ReadAllLines($doneFile, $enc)) } catch { $rows.Clear(); $done.Clear() }
    }
    $added = 0
    foreach ($f in [System.IO.Directory]::GetFiles($dir, "$kind-*.csv")) {
        $n++; $name = [System.IO.Path]::GetFileName($f)
        if ($done.Contains($name)) { continue }
        try { $rows.UnionWith([string[]][System.IO.File]::ReadAllLines($f, $enc)); [void]$done.Add($name); $added++ } catch { }
    }
    $all = New-Object string[] $rows.Count; $rows.CopyTo($all)
    if ($cache -and $added -gt 0) {
        try {
            if (-not (Test-Path $cdir)) { New-Item -ItemType Directory -Force $cdir | Out-Null }
            $names = New-Object string[] $done.Count; $done.CopyTo($names)
            [System.IO.File]::WriteAllLines($rowsFile, $all, $enc); [System.IO.File]::WriteAllLines($doneFile, $names, $enc)
        } catch { }
    }
    return @{ bytes = $enc.GetBytes(($all -join "`n")); files = $n }
}
function Get-Stamp([string]$path) { if (Test-Path $path) { return (Get-Item $path).LastWriteTime.ToString('yyyy-MM-dd HH:mm') }; return '' }

$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add($url)
try { $listener.Start() } catch {
    Write-Host "Multiscan could not start on $url ($($_.Exception.Message))."
    Write-Host 'If it is already running, its window is open elsewhere; opening the page.'
    if (-not $NoBrowser) { Start-Process $url }
    Start-Sleep -Seconds 6; exit 1
}
$Host.UI.RawUI.WindowTitle = 'Scan Watch helper - close this window to stop scanning'
Write-Host "The Scan Watch scan helper is running at $url"
Write-Host "  library : $($cfg.outlines)"
Write-Host "  scans   : $($cfg.scans)"
Write-Host "  area    : $(if ($cfg.area -eq '') { 'the whole glass' } else { $cfg.area + ' in' })"
Write-Host "  feed    : $(if ($cfg.feed -eq '') { '(not set)' } else { $cfg.feed })"
Write-Host 'Leave this window open while you use Scan Watch. Close it to stop scanning.'
if (-not $NoBrowser) {
    # its own window, without address bar or tabs, when Edge is present; otherwise the default browser
    try { Start-Process 'msedge.exe' "--app=$url" } catch { Start-Process $url }
}

while ($listener.IsListening) {
    $ctx = $listener.GetContext()
    try {
        $req = $ctx.Request; $path = $req.Url.AbsolutePath; $q = $req.QueryString
        $hostName = ([string]$req.Headers['Host']).ToLower()
        if (-not ($hostName -eq "localhost:$Port" -or $hostName -eq "127.0.0.1:$Port")) { Send-Error $ctx 403 'local use only'; continue }
        if ($path -eq '/' -or $path -eq '/index.html') {
            $html = [System.IO.File]::ReadAllText((Join-Path $root 'index.html'))
            Send-Text $ctx ($html.Replace('/*TOKEN*/""', '"' + $token + '"')) 'text/html; charset=utf-8'; continue
        }
        if (-not $path.StartsWith('/api/')) { Send-Error $ctx 404 'not found'; continue }
        Write-Host "  $(Get-Date -Format 'HH:mm:ss') $($req.HttpMethod) $path"
        if ([string]$req.Headers['X-Multiscan-Token'] -ne $token) { Send-Error $ctx 403 'open Multiscan from Multiscan.cmd'; continue }
        switch ($path) {
            '/api/status' { Send-Text $ctx (@{ version = '0.7'; outlines = $cfg.outlines; scans = $cfg.scans; feed = $cfg.feed; feedFound = ($cfg.feed -ne '' -and (Test-Path $cfg.feed)); ownfeed = $cfg.ownfeed; alias = $cfg.alias } | ConvertTo-Json -Compress) }
            '/api/library' {
                $body = '{"path":' + ($cfg.outlines | ConvertTo-Json) + ',"modified":"' + (Get-Stamp $cfg.outlines) + '","outlines":' + (Read-Raw $cfg.outlines) + ',"specs":' + (Read-Raw $cfg.specs) + '}'
                Send-Text $ctx $body
            }
            '/api/scanners' { $s = Get-Scanners; Send-Text $ctx (ConvertTo-Json -InputObject @{ scanners = @($s) } -Depth 4 -Compress) }
            '/api/scan' {
                if ($req.HttpMethod -ne 'POST') { Send-Error $ctx 405 'POST only'; break }
                $dpi = 300; if ($q['dpi'] -match '^\d{2,4}$') { $dpi = [int]$q['dpi'] }
                if ($dpi -lt 100 -or $dpi -gt 1200) { Send-Error $ctx 400 'dpi must be 100 to 1200'; break }
                Write-Host "  scanning at $dpi dpi ..."
                try { $s = Invoke-Scan ([string]$q['device']) $dpi } catch { Write-Host "  scan failed: $($_.Exception.Message)"; Send-Error $ctx 500 $_.Exception.Message; break }
                Write-Host "  saved $($s.path)"
                $ctx.Response.Headers['X-Dpi'] = [string]$s.dpi; $ctx.Response.Headers['X-File'] = [uri]::EscapeDataString($s.name); $ctx.Response.Headers['X-Scanner'] = [uri]::EscapeDataString($s.scanner)
                Send-Bytes $ctx ([System.IO.File]::ReadAllBytes($s.path)) 'image/png'
            }
            '/api/result' {
                if ($req.HttpMethod -ne 'POST') { Send-Error $ctx 405 'POST only'; break }
                $name = [string]$q['name']; if ($name -notmatch '^[\w\-. ]{1,80}$') { Send-Error $ctx 400 'bad name'; break }
                if ($req.ContentLength64 -gt 5MB) { Send-Error $ctx 413 'too large'; break }
                $rd = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8); $rt = $rd.ReadToEndAsync()
                if (-not $rt.Wait(15000)) { $ctx.Response.Abort(); break }
                $json = $rt.Result; $rd.Close()
                $dir = Join-Path $cfg.scans 'results'; if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
                [System.IO.File]::WriteAllText((Join-Path $dir ($name + '.json')), $json, (New-Object System.Text.UTF8Encoding($false)))
                Send-Text $ctx '{"saved":true}'
            }
            '/api/saved' {
                # saved scans (scans\saved): GET lists the small description files; POST stores a description or a whole scan
                $dir = Join-Path $cfg.scans 'saved'
                if ($req.HttpMethod -eq 'GET') {
                    $parts = @()
                    if (Test-Path $dir) { foreach ($f in ([System.IO.Directory]::GetFiles($dir, '*.meta.json') | Sort-Object -Descending)) { $t = Read-Raw $f; if ($t -ne 'null') { $parts += $t } } }
                    Send-Text $ctx ('[' + ($parts -join ',') + ']'); break
                }
                if ($req.HttpMethod -ne 'POST') { Send-Error $ctx 405 'GET or POST'; break }
                $name = [string]$q['name']; $kind = [string]$q['kind']
                if ($name -notmatch '^[\w\-. ]{1,100}$' -or ($kind -ne 'scan' -and $kind -ne 'meta')) { Send-Error $ctx 400 'bad name'; break }
                if ($req.ContentLength64 -gt 40MB) { Send-Error $ctx 413 'too large'; break }
                $rd = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8); $rt = $rd.ReadToEndAsync()
                if (-not $rt.Wait(30000)) { $ctx.Response.Abort(); break }
                $json = $rt.Result; $rd.Close()
                if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
                [System.IO.File]::WriteAllText((Join-Path $dir ($name + '.' + $kind + '.json')), $json, (New-Object System.Text.UTF8Encoding($false)))
                Send-Text $ctx '{"saved":true}'
            }
            '/api/saved/get' {
                $name = [string]$q['name']; if ($name -notmatch '^[\w\-. ]{1,100}$') { Send-Error $ctx 400 'bad name'; break }
                $f = Join-Path (Join-Path $cfg.scans 'saved') ($name + '.scan.json')
                if (-not (Test-Path $f)) { Send-Error $ctx 404 'that scan is no longer in the saved folder'; break }
                Send-Bytes $ctx ([System.IO.File]::ReadAllBytes($f)) 'application/json; charset=utf-8'
            }
            '/api/feed' {
                $kind = [string]$q['kind']; if ($kind -ne 'samples' -and $kind -ne 'scans') { Send-Error $ctx 400 'kind must be samples or scans'; break }
                $dir = $cfg.feed; if ([string]$q['src'] -eq 'multiscan') { $dir = $cfg.ownfeed }
                $f = Get-Feed $dir $kind ([string]$q['src'] -ne 'multiscan'); $ctx.Response.Headers['X-Files'] = [string]$f.files
                Send-Bytes $ctx $f.bytes 'text/plain; charset=utf-8'
            }
            '/api/feed/write' {
                # Multiscan's own readings, in the scanner's file format, in Multiscan's own folder only
                if ($req.HttpMethod -ne 'POST') { Send-Error $ctx 405 'POST only'; break }
                $name = [string]$q['name']; if ($name -notmatch '^(samples|scans)-\d{4}-\d{2}-\d{2}-\d{8}-\d{6}\.csv$') { Send-Error $ctx 400 'bad name'; break }
                if ($req.ContentLength64 -gt 2MB) { Send-Error $ctx 413 'too large'; break }
                $rd = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8); $rt = $rd.ReadToEndAsync()
                if (-not $rt.Wait(15000)) { $ctx.Response.Abort(); break }
                $csv = $rt.Result; $rd.Close()
                if (-not (Test-Path $cfg.ownfeed)) { New-Item -ItemType Directory -Force $cfg.ownfeed | Out-Null }
                $target = Join-Path $cfg.ownfeed $name
                if (Test-Path $target) { Send-Error $ctx 409 'that file already exists'; break }
                [System.IO.File]::WriteAllText($target, $csv, (New-Object System.Text.UTF8Encoding($false)))
                Send-Text $ctx '{"saved":true}'
            }
            '/api/people' {
                # operator names (badge id -> name), shifts and lines from the shift sheet's folder. Read only; PINs are never sent.
                $ops = @{}; $shifts = @(); $lines = @()
                try {
                    $of = Join-Path $cfg.people 'operators.json'
                    if ($cfg.people -ne '' -and (Test-Path $of)) { $o = [System.IO.File]::ReadAllText($of) | ConvertFrom-Json; foreach ($pr in $o.operators.PSObject.Properties) { $ops[[string]$pr.Name] = [string]$pr.Value.name } }
                    $cf = Join-Path $cfg.people 'config.json'
                    if ($cfg.people -ne '' -and (Test-Path $cf)) { $c = [System.IO.File]::ReadAllText($cf) | ConvertFrom-Json; foreach ($s in $c.shifts) { $shifts += @{ name = [string]$s.name; start = [string]$s.start; end = [string]$s.end } }; foreach ($l in $c.activeLines) { $lines += [string]$l } }
                } catch { Write-Host "  people list failed: $($_.Exception.Message)" }
                Send-Text $ctx (@{ operators = $ops; shifts = @($shifts); lines = @($lines) } | ConvertTo-Json -Compress -Depth 4)
            }
            '/api/refs' {
                # reference samples (one per part), kept in Multiscan's own scans folder
                $rf = Join-Path $cfg.scans 'references.json'
                if ($req.HttpMethod -eq 'GET') { $t = Read-Raw $rf; if ($t -eq 'null') { $t = '{}' }; Send-Text $ctx $t; break }
                if ($req.HttpMethod -ne 'POST') { Send-Error $ctx 405 'GET or POST'; break }
                if ($req.ContentLength64 -gt 40MB) { Send-Error $ctx 413 'too large'; break }
                $rd = New-Object System.IO.StreamReader($req.InputStream, [System.Text.Encoding]::UTF8); $rt = $rd.ReadToEndAsync()
                if (-not $rt.Wait(30000)) { $ctx.Response.Abort(); break }
                $json = $rt.Result.Trim(); $rd.Close()
                if (-not ($json.StartsWith('{') -and $json.EndsWith('}'))) { Send-Error $ctx 400 'not a JSON object'; break }
                if (-not (Test-Path $cfg.scans)) { New-Item -ItemType Directory -Force $cfg.scans | Out-Null }
                [System.IO.File]::WriteAllText($rf, $json, (New-Object System.Text.UTF8Encoding($false)))
                Send-Text $ctx '{"saved":true}'
            }
            '/api/quit' { Send-Text $ctx '{"ok":true}'; Write-Host 'Exit chosen in Multiscan. Stopping.'; $listener.Stop() }
            default { Send-Error $ctx 404 'not found' }
        }
    } catch {
        Write-Host "  request failed: $($_.Exception.Message)"
        try { Send-Error $ctx 500 'internal error' } catch { }
    }
}
