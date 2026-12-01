<#
  Connect-Share.ps1 - connects THIS PC to the shared folder, then offers to run Setup-Terminal.ps1 from it.

  Run it by double-clicking Connect-Share.cmd (next to this file), from a NORMAL window (not "Run as administrator"):
  the saved login and the drive letter belong to one Windows user.

  It reads connect.json (next to this file; made by Make-ConnectPack.ps1 on the host): the host's IP address, the share name and the share
  account name. THE PASSWORD IS NEVER IN THIS PACK. Windows asks for it here, once, hides what you type, and keeps it for this user.

  What it does: checks the host answers (port 445), saves the share login, maps a drive letter (optional), proves it can write to the share,
  checks the terminal-setup folder is there, and offers to run Setup-Terminal.ps1. Safe to run again: it skips what is already done.
  This is a one-time item run by a person. It is not a start-up item and does not belong in LOCAL-DRIVE-ONLY.
#>
$ErrorActionPreference = 'Stop'
function Say($m, $colour = 'Gray') { Write-Host $m -ForegroundColor $colour }
function Fail($m) { Say "`nSTOPPED: $m" 'Red'; exit 1 }
function Ask($q, $default = '') { $a = (Read-Host ($(if ($default) { "$q [Enter = $default]" } else { $q }))).Trim(); if ($a) { $a } else { $default } }

if ((New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole('Administrators')) {
    Fail "This window is 'Run as administrator'. Close it and double-click Connect-Share.cmd from a normal window: the saved login and drive belong to one Windows user, and an administrator window would save them for the wrong one."
}
$cfgFile = Join-Path $PSScriptRoot 'connect.json'
if (-not (Test-Path -LiteralPath $cfgFile)) { Fail "connect.json isn't next to this file. It is made by Make-ConnectPack.ps1 on the host. Copy the whole terminal-connect folder, not just this script." }
$c = Get-Content -LiteralPath $cfgFile -Raw | ConvertFrom-Json
$hostName = [string]$c.hostName; $ip = [string]$c.hostIp; $share = [string]$c.shareName; $acct = [string]$c.shareAccount; $toolsName = [string]$c.toolsFolder
if (-not $ip -or -not $share -or -not $acct) { Fail "connect.json is incomplete. Make the pack again on the host." }
$root  = "\\$ip\$share"
$tools = Join-Path $root $toolsName
$log   = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'FormPlatform\connect.log'
function Log($m) { try { $d = Split-Path $log; if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }; Add-Content $log ("{0:yyyy-MM-dd HH:mm:ss} {1}" -f (Get-Date), $m) } catch { } }
Log "Connect-Share started for $root as $env:USERNAME"

Say "Connecting this PC ($env:COMPUTERNAME) to $root" 'Cyan'

# 1. Does the host answer?
Say "`n1. Is the host there?"
$tcp = New-Object System.Net.Sockets.TcpClient
$up = $false
try { $iar = $tcp.BeginConnect($ip, 445, $null, $null); $up = ($iar.AsyncWaitHandle.WaitOne(4000, $false) -and $tcp.Connected) } catch { } finally { try { $tcp.Close() } catch { } }
if (-not $up) { Fail "Nothing answers file sharing (port 445) at $ip. Check the host is on and awake, this PC is on the same network (or one that is routed to it), and nothing is blocking port 445. Then run this again." }
Say "   OK - $ip answers." 'Green'

# 2. The saved login
Say "`n2. Saved login for the share"
# Opening the folder in Explorer and typing the password connects for now; it only SURVIVES a restart if Windows saved it. Check for that.
$saved = $false
try { $saved = [bool]((& cmdkey.exe /list 2>$null) -match [regex]::Escape($ip)) } catch { }
if ((Test-Path -LiteralPath $root) -and $saved) {
    Say "   Already connected, and the login is saved - nothing to do." 'Green'
} else {
    if (Test-Path -LiteralPath $root) { Say "   You are connected for now, but the login isn't saved, so it would be lost at the next restart. Saving it:" 'Yellow' }
    Say "   Windows will ask for the password of the share account ($hostName\$acct). Nothing shows while you type; press Enter when done."
    & cmdkey.exe "/add:$ip" "/user:$hostName\$acct" /pass
    if ($LASTEXITCODE -ne 0) { Fail "cmdkey couldn't save the login (exit code $LASTEXITCODE)." }
    Start-Sleep -Seconds 1
    $saved = $true
    if (-not (Test-Path -LiteralPath $root)) {
        Fail "The login was saved but $root still can't be opened. Most likely a mistyped password or the wrong account name. If Windows says 'multiple connections ... more than one user name' (1219), run  net use * /delete  and try again. Other causes: terminal-setup\SHARE-ACCESS.md, Troubleshooting."
    }
    Say "   OK - connected." 'Green'
}

# 3. A drive letter (optional: the scripts use the full path; the platform's browser folder picker likes a drive)
Say "`n3. Drive letter"
$mapped = Get-PSDrive -PSProvider FileSystem | Where-Object { $_.DisplayRoot -and $_.DisplayRoot.TrimEnd('\') -ieq $root } | Select-Object -First 1
if ($mapped) { Say "   Already mapped as $($mapped.Name): - nothing to do." 'Green' }
else {
    $used = @(Get-PSDrive -PSProvider FileSystem | ForEach-Object { $_.Name.ToUpper() })
    $free = 'Z','Y','X','W','V','U','T' | Where-Object { $used -notcontains $_ } | Select-Object -First 1
    $L = (Ask "Drive letter to use (a letter, or - for none)" $free).ToUpper().TrimEnd(':')
    if ($L -eq '-' -or -not $L) { Say "   Skipped. The scripts use the full path, so they don't need one." }
    elseif ($L -notmatch '^[A-Z]$' -or $used -contains $L) { Say "   '$L' isn't a free letter - skipped. Map one later with:  net use Z: $root /persistent:yes" 'Yellow' }
    else {
        & net.exe use "$($L):" $root /persistent:yes | Out-Null
        if ($LASTEXITCODE -eq 0) { Say "   OK - $($L): is the shared folder." 'Green'; Log "Mapped $($L): to $root" }
        else { Say "   Couldn't map $($L): (net use code $LASTEXITCODE). The connection itself works; map it by hand later." 'Yellow' }
    }
}

# 4. Can it WRITE? (A saved login that can only read would look fine until the first save.)
Say "`n4. Write test"
$probe = Join-Path $root "_writetest_$env:COMPUTERNAME.txt"
try {
    'test' | Out-File -LiteralPath $probe -ErrorAction Stop
    if ((Get-Content -LiteralPath $probe -ErrorAction Stop) -ne 'test') { throw 'it read back something different' }
    Remove-Item -LiteralPath $probe -Force
    Say "   OK - this PC can read and write the shared folder." 'Green'
} catch {
    Fail "Connected, but can't write to $root ($($_.Exception.Message)). Usually the share permission is still Read: on the host, give the share account Change on the share AND Modify on the folder (terminal-setup\SHARE-ACCESS.md, Part 1, step 5)."
}

# 5. Are the scripts there?
Say "`n5. The terminal scripts"
$setup = Join-Path $tools 'Setup-Terminal.ps1'
if (-not (Test-Path -LiteralPath $setup)) {
    Say "   The connection works, but $setup isn't there yet. Unzip terminal-setup-share.zip into the root of the shared folder, then run this again (or run Setup-Terminal.ps1 yourself)." 'Yellow'
    Log "Connected; scripts not found at $tools"; exit 0
}
Say "   OK - found $setup" 'Green'
Log "Connected OK; scripts at $tools"

# 6. Carry on
Say ""
if ((Ask "Run Setup-Terminal.ps1 now? (y/n)" 'y') -match '^y') {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $setup
} else {
    Say "To set this PC up later:  powershell -ExecutionPolicy Bypass -File `"$setup`""
}
