# Multiscan helper: serves the Multiscan page on this PC only and lets it use connected scanners.
# Started by ScanWatch.cmd. Close its window to stop it. Nothing is installed and nothing listens off this PC.
#   http://localhost:<port>/          the program (index.html beside this script)
#   /api/status  /api/library  /api/scanners  /api/scan  /api/scanprogram  /api/result  /api/feed  /api/feed/write  /api/saved  /api/saved/get
# Settings (optional) in multiscan.ini beside this script:  outlines=, specs=, scans=, port=,
#   area=      how much of the glass to scan, in inches from the top-left corner, as WIDTHxHEIGHT (for example 6.5x9.01); empty = the whole glass
#   scanprogram= the scanner's own program that Scan starts (a Start menu shortcut or an .exe), or the word direct to scan without one; set from the page
#   scanfolder=  the folder that program saves its pictures into (default: scans\inbox); the newest picture saved after Scan is handed to the page
#   feed=      the scanner's data folder (samples-*.csv, scans-*.csv); read only, never written
#   ownfeed=   where Multiscan writes its own readings in the same file format (default: scans\feed)
#   alias=     library name:feed name pairs where they differ, e.g. 818:818B,V816:V816B
param([int]$Port = 0, [switch]$NoBrowser, [int]$IdleSeconds = 150)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$cfg = @{ outlines = (Join-Path $root 'library\outlines.json'); specs = (Join-Path $root 'library\parts.json'); scans = (Join-Path $root 'scans'); port = '8791'; feed = ''; ownfeed = ''; alias = ''; people = ''; area = ''; scanprogram = ''; scanfolder = '' }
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
# ---- scanning through the scanner's own program: Scan starts that program, the picture it saves is picked up from a folder ----
function Get-ScanFolder { $f = [string]$cfg.scanfolder; if ($f -eq '') { $f = Join-Path $cfg.scans 'inbox' }; if (-not (Test-Path -LiteralPath $f)) { New-Item -ItemType Directory -Force $f | Out-Null }; return $f }
function Set-IniValue([string]$key, [string]$value) {
    $keep = @(); if (Test-Path $ini) { $keep = @(Get-Content $ini | Where-Object { $_ -notmatch ('^\s*' + $key + '\s*=') }) }
    if ($value -ne '') { $keep += ($key + '=' + $value) }
    [System.IO.File]::WriteAllLines($ini, [string[]]$keep, (New-Object System.Text.UTF8Encoding($false))); $cfg[$key] = $value
}
function Get-ScanPrograms {   # a best guess from the Start menu: entries that mention scanning or a scanner maker; the user picks
    $out = @(); $seen = @{}
    $makers = @(); try { $dm = New-Object -ComObject WIA.DeviceManager; foreach ($d in $dm.DeviceInfos) { $w = ([string]$d.Properties.Item('Name').Value -split '\s+')[0]; if ($w.Length -ge 3) { $makers += [regex]::Escape($w) } } } catch { }
    $want = 'scan|twain' + $(if ($makers.Count) { '|' + ($makers -join '|') } else { '' })
    foreach ($dir in @((Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs'), (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'))) {
        if (-not (Test-Path $dir)) { continue }
        foreach ($l in Get-ChildItem $dir -Recurse -Filter *.lnk -ErrorAction SilentlyContinue) {
            $n = $l.BaseName
            if ($n -notmatch $want -or $n -match 'Scan Watch|ScanQC|Multiscan|uninstall|manual|guide|help|readme|regist|update|selector|setting') { continue }
            if (-not $seen.ContainsKey($n)) { $seen[$n] = 1; $out += @{ name = $n; path = $l.FullName } }
        }
    }
    return , @($out | Sort-Object { $_.name })
}
function Get-NewPicture([datetime]$since) {   # the newest picture saved into the scan folder after $since, once it has stopped growing
    $f = Get-ChildItem -LiteralPath (Get-ScanFolder) -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^\.(png|bmp|tif|tiff|jpg|jpeg)$' -and $_.LastWriteTime -gt $since } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $f) { return $null }
    $len = $f.Length; Start-Sleep -Milliseconds 700; $f.Refresh(); if ($f.Length -ne $len -or $len -eq 0) { return $null }
    try { $fs = [System.IO.File]::Open($f.FullName, 'Open', 'Read', 'None'); $fs.Close() } catch { return $null }   # still being written
    Add-Type -AssemblyName System.Drawing
    $day = Join-Path $cfg.scans (Get-Date -Format 'yyyy-MM-dd'); if (-not (Test-Path $day)) { New-Item -ItemType Directory -Force $day | Out-Null }
    $name = 'scan-' + (Get-Date -Format 'HHmmss'); $png = Join-Path $day ($name + '.png')
    $b = [System.Drawing.Image]::FromFile($f.FullName)
    try { $dpi = [int][math]::Round($b.HorizontalResolution); $w = $b.Width; $h = $b.Height; $b.Save($png, [System.Drawing.Imaging.ImageFormat]::Png) } finally { $b.Dispose() }
    if ($dpi -eq 96 -or $dpi -eq 72 -or $dpi -lt 50) { $dpi = 0 }   # 96 and 72 are what a picture without a resolution reports
    Add-Content -LiteralPath (Join-Path $cfg.scans 'scan-log.txt') -Value ('{0}  from {1}  {2} x {3} px  {4}  kept as {5}' -f (Get-Date -Format 's'), $f.Name, $w, $h, $(if ($dpi) { "$dpi dpi" } else { 'no resolution in the file' }), $png)
    return @{ path = $png; name = ((Get-Date -Format 'yyyy-MM-dd') + ' ' + $name + '.png'); dpi = $dpi; stamp = $f.LastWriteTime.Ticks; from = $f.Name }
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
    $why = $_.Exception.Message; $taken = $true
    # a helper left running from before (an update, or a changed setting) would keep answering with its old program and settings: ask it to stop and take over
    try {
        $oldPage = (Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 4).Content
        if ($oldPage -match 'TOKEN="([0-9a-f]{32})"') {
            try { [void](Invoke-WebRequest -Uri ($url + 'api/quit') -Method Post -Body 'x' -Headers @{ 'X-Multiscan-Token' = $matches[1] } -UseBasicParsing -TimeoutSec 4) } catch { }
            foreach ($try in 1..6) { Start-Sleep -Milliseconds 700; try { $listener = New-Object System.Net.HttpListener; $listener.Prefixes.Add($url); $listener.Start(); $taken = $false; break } catch { } }
            if (-not $taken) { Write-Host 'A helper from before was still running; it was closed and this one took over.' }
        }
    } catch { }
    if ($taken) {
        Write-Host "Multiscan could not start on $url ($why)."
        Write-Host 'If it is already running, its window is open elsewhere; opening the page.'
        if (-not $NoBrowser) { Start-Process $url }
        Start-Sleep -Seconds 6; exit 1
    }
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

# The helper closes itself when Scan Watch is closed: the Scan Watch window says "still here" every 20 seconds (/ping), and when nothing has been
# heard for $IdleSeconds the helper stops. A helper whose window was never opened waits twice as long before giving up.
# The page also says "closing" (/bye) as its window goes; the helper then stops 3 seconds later unless anything else is heard (a reload asks again at once).
$script:lastSeen = Get-Date; $script:everSeen = $false; $script:scanProc = $null; $script:byeAt = $null
while ($listener.IsListening) {
    $wait = $listener.GetContextAsync(); $gone = $false
    while (-not $wait.Wait(1000)) { $quiet = ((Get-Date) - $script:lastSeen).TotalSeconds; if ($quiet -gt $(if ($script:everSeen) { $IdleSeconds } else { 2 * $IdleSeconds })) { $gone = $true; break }; if ($script:byeAt -and ((Get-Date) - $script:byeAt).TotalSeconds -ge 3) { $gone = $true; break } }
    if ($gone) { Write-Host $(if ($script:byeAt) { 'Scan Watch was closed. Stopping.' } else { 'Scan Watch is closed (nothing heard from it). Stopping.' }); $listener.Stop(); break }
    $ctx = $wait.Result; $script:lastSeen = Get-Date; $script:everSeen = $true; $script:byeAt = $null
    try {
        $req = $ctx.Request; $path = $req.Url.AbsolutePath; $q = $req.QueryString
        $hostName = ([string]$req.Headers['Host']).ToLower()
        if (-not ($hostName -eq "localhost:$Port" -or $hostName -eq "127.0.0.1:$Port")) { Send-Error $ctx 403 'local use only'; continue }
        if ($path -eq '/' -or $path -eq '/index.html') {
            $html = [System.IO.File]::ReadAllText((Join-Path $root 'index.html'))
            Send-Text $ctx ($html.Replace('/*TOKEN*/""', '"' + $token + '"')) 'text/html; charset=utf-8'; continue
        }
        if ($path -eq '/ping') { Send-Text $ctx 'ok' 'text/plain'; continue }   # "Scan Watch is still open"; needs no token because it does nothing else
        # "closing" is believed from the page itself (its token) or from the Scan Watch window, which is a local file (origin "null"; a web site never has that)
        if ($path -eq '/bye') { if ([string]$q['t'] -eq $token -or [string]$req.Headers['Origin'] -eq 'null') { $script:byeAt = Get-Date; Write-Host "  $(Get-Date -Format 'HH:mm:ss') the Scan Watch window is closing" }; Send-Text $ctx 'ok' 'text/plain'; continue }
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
            '/api/saved/delete' {
                # "Delete" in the scan history: the scan's two files are MOVED into scans\saved\deleted (nothing is destroyed on this PC);
                # the background sync then takes it off the service, so it leaves the history on the other PCs too.
                if ($req.HttpMethod -ne 'POST') { Send-Error $ctx 405 'POST only'; break }
                $name = [string]$q['name']; if ($name -notmatch '^[\w\-. ]{1,100}$') { Send-Error $ctx 400 'bad name'; break }
                $dir = Join-Path $cfg.scans 'saved'; $bin = Join-Path $dir 'deleted'
                if (-not (Test-Path (Join-Path $dir ($name + '.meta.json')))) { Send-Error $ctx 404 'that scan is no longer in the saved folder'; break }
                if (-not (Test-Path $bin)) { New-Item -ItemType Directory -Force $bin | Out-Null }
                foreach ($k in 'scan', 'meta') { $f = Join-Path $dir ($name + '.' + $k + '.json'); if (Test-Path $f) { Move-Item -LiteralPath $f -Destination (Join-Path $bin ($name + '.' + $k + '.json')) -Force } }   # the whole scan first, its description last
                Write-Host "  moved to deleted: $name"; Send-Text $ctx '{"deleted":true}'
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
            '/api/scanprogram' {
                if ($req.HttpMethod -eq 'POST') {
                    $prog = [string]$q['program']; $fold = [string]$q['folder']
                    if ($prog -ne '' -and $prog -ne 'direct' -and -not ((Test-Path -LiteralPath $prog) -and $prog -match '\.(lnk|exe)$')) { Send-Error $ctx 400 'That program was not found on this PC.'; break }
                    if ($fold -ne '' -and -not (Test-Path -LiteralPath $fold)) { Send-Error $ctx 400 'That folder was not found on this PC.'; break }
                    Set-IniValue 'scanprogram' $prog; Set-IniValue 'scanfolder' $fold
                }
                $pn = ''; if ($cfg.scanprogram -and $cfg.scanprogram -ne 'direct') { $pn = [System.IO.Path]::GetFileNameWithoutExtension([string]$cfg.scanprogram) }
                $cand = Get-ScanPrograms
                Send-Text $ctx (ConvertTo-Json -InputObject @{ program = [string]$cfg.scanprogram; programName = $pn; folder = (Get-ScanFolder); candidates = [object[]]$cand } -Depth 4 -Compress)
            }
            '/api/scanprogram/start' {
                if ($req.HttpMethod -ne 'POST') { Send-Error $ctx 405 'POST only'; break }
                if (-not $cfg.scanprogram -or $cfg.scanprogram -eq 'direct' -or -not (Test-Path -LiteralPath $cfg.scanprogram)) { Send-Error $ctx 400 'No scanner program is chosen on this PC, or it is gone.'; break }
                $since = (Get-Date).Ticks
                try { $script:scanProc = Start-Process -FilePath ([string]$cfg.scanprogram) -PassThru } catch { Send-Error $ctx 500 ('The scanner program could not be started: ' + $_.Exception.Message); break }
                Write-Host "  started $($cfg.scanprogram)"
                Send-Text $ctx ('{"since":"' + $since + '"}')
            }
            '/api/scanprogram/next' {
                $since = [datetime]::MinValue; if ([string]$q['since'] -match '^\d{15,20}$') { $since = New-Object datetime ([long]$q['since']) }
                $s = $null; try { $s = Get-NewPicture $since } catch { Write-Host "  picture not usable: $($_.Exception.Message)"; Send-Error $ctx 500 ('The saved picture could not be read: ' + $_.Exception.Message); break }
                if (-not $s) {
                    # nothing saved yet. If the scanner program this helper started has been closed (it ran at least 5 s, so it was not a launcher handing over
                    # to another window, and 3 s have passed for a last picture to land), say so: the page stops waiting, as after a cancelled scan.
                    $closed = $false
                    try { $pr = $script:scanProc; if ($pr -and $pr.HasExited -and ($pr.ExitTime - $pr.StartTime).TotalSeconds -ge 5 -and ((Get-Date) - $pr.ExitTime).TotalSeconds -ge 3) { $closed = $true; $script:scanProc = $null; Write-Host '  the scanner program was closed without a picture' } } catch { }
                    Send-Text $ctx ($(if ($closed) { '{"waiting":false,"closed":true}' } else { '{"waiting":true}' })); break
                }
                Write-Host "  picked up $($s.from) -> $($s.path)"
                # the scan has arrived: close the scanner program this helper started (its window, or one it opened in turn), as the old software did. Never a program someone else started.
                if ($script:scanProc) {
                    try { $mine = @($script:scanProc.Id) + @(Get-CimInstance Win32_Process -Filter ("ParentProcessId=" + $script:scanProc.Id) -ErrorAction SilentlyContinue | ForEach-Object { $_.ProcessId })
                        foreach ($id in $mine) { $pr = Get-Process -Id $id -ErrorAction SilentlyContinue; if ($pr -and -not $pr.HasExited -and $pr.StartTime -ge $script:scanProc.StartTime.AddSeconds(-2) -and $pr.MainWindowHandle -ne 0) { [void]$pr.CloseMainWindow(); Write-Host "  closed $($pr.ProcessName)" } } } catch { }
                    $script:scanProc = $null
                }
                $ctx.Response.Headers['X-Dpi'] = [string]$s.dpi; $ctx.Response.Headers['X-File'] = [uri]::EscapeDataString($s.name); $ctx.Response.Headers['X-Since'] = [string]$s.stamp
                Send-Bytes $ctx ([System.IO.File]::ReadAllBytes($s.path)) 'image/png'
            }
            '/api/quit' { Send-Text $ctx '{"ok":true}'; Write-Host 'Exit chosen in Multiscan. Stopping.'; $listener.Stop() }
            default { Send-Error $ctx 404 'not found' }
        }
    } catch {
        Write-Host "  request failed: $($_.Exception.Message)"
        try { Send-Error $ctx 500 'internal error' } catch { }
    }
}
