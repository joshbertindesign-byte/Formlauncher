<#
  Make-ConnectPack.ps1 - RUN ONCE ON THE HOST PC (the always-on PC that holds the shared folder).

  It makes the "connect pack": a small folder a terminal runs with one double-click to connect itself to the shared folder and start
  Setup-Terminal.ps1. The pack holds the host's IP address, the share name and the share ACCOUNT NAME. It never holds the password:
  each terminal asks for that once, hidden, and Windows keeps it.

  The pack is written into the shared folder itself, as  <share>\terminal-connect\  - OUTSIDE terminal-setup\, so unzipping new scripts
  never touches it. Because the host already backs the shared folder up to OneDrive, the pack goes there with it, and a terminal can run
  it from its own OneDrive copy (or from a USB stick). The pack's values are made here, on the host, and are never in the repository.

  Run it from a normal PowerShell window on the host:
      powershell -ExecutionPolicy Bypass -File "<terminal-setup folder>\Make-ConnectPack.ps1"
  Safe to run again (it asks before replacing an existing pack). Changes nothing else on the host.
#>
param([string]$OutDir = '')
function Ask($q, $default = '') { $a = (Read-Host ($(if ($default) { "$q [Enter = $default]" } else { $q }))).Trim(); if ($a) { $a } else { $default } }

$src = Join-Path $PSScriptRoot 'connect-pack'
foreach ($f in 'Connect-Share.ps1', 'Connect-Share.cmd', 'READ-ME-FIRST.txt') { if (-not (Test-Path -LiteralPath (Join-Path $src $f))) { Write-Host "Missing $f in $src - re-unzip terminal-setup-share.zip." -ForegroundColor Red; exit 1 } }
$toolsFolder = Split-Path $PSScriptRoot -Leaf       # normally "terminal-setup"

# ---- 1. The host's IP address ----
Write-Host "1. The host's IP address (the one terminals will use)" -ForegroundColor Cyan
$ips = @(Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' })
if ($ips.Count -gt 0) { $ips | ForEach-Object { Write-Host ("   {0,-16} {1}" -f $_.IPAddress, $_.InterfaceAlias) } }
$ipDef = if ($ips.Count -eq 1) { $ips[0].IPAddress } else { '' }
$ip = Ask 'Host IP address' $ipDef
if ($ip -notmatch '^\d{1,3}(\.\d{1,3}){3}$') { Write-Host "That isn't an IPv4 address like 192.168.1.50. Terminals must use the IP, not the host's name (SHARE-ACCESS.md)." -ForegroundColor Red; exit 1 }
Write-Host "   If this address is set by hand or by a reservation, check it is fixed: if it changes, every terminal's saved login stops working." -ForegroundColor Yellow

# ---- 2. The share ----
Write-Host "`n2. The shared folder" -ForegroundColor Cyan
$shares = @(Get-CimInstance Win32_Share -ErrorAction SilentlyContinue | Where-Object { $_.Type -eq 0 -and $_.Name -notlike '*$' })
if ($shares.Count -gt 0) { $shares | ForEach-Object { Write-Host ("   {0,-20} {1}" -f $_.Name, $_.Path) } } else { Write-Host "   (couldn't list the shares - type the name and folder yourself)" }
$shareName = Ask 'Share name (the left-hand name above)' $(if ($shares.Count -eq 1) { $shares[0].Name } else { '' })
if (-not $shareName) { Write-Host "No share name." -ForegroundColor Red; exit 1 }
$hit = $shares | Where-Object { $_.Name -ieq $shareName } | Select-Object -First 1
$localPath = if ($hit) { $hit.Path } else { Ask "That share wasn't in the list. The folder on this PC that it shares (full path, e.g. C:\Folder)" }
if (-not $localPath -or -not (Test-Path -LiteralPath $localPath)) { Write-Host "Can't find the shared folder on this PC ($localPath)." -ForegroundColor Red; exit 1 }

# Where terminal-setup sits INSIDE the share (normally right at the top: "terminal-setup"). Worked out from where this script is.
$here = $PSScriptRoot.TrimEnd('\')
$lp = $localPath.TrimEnd('\')
if ($here -like "$lp\*") { $toolsFolder = $here.Substring($lp.Length + 1) }
else { Write-Host "   Note: this script isn't inside the shared folder ($here), so terminal-setup is assumed to be at the top of the share." -ForegroundColor Yellow }
if ($toolsFolder -ne 'terminal-setup') { Write-Host "   Note: terminal-setup is inside '$toolsFolder', not at the top of the share. That works, but the terminal-data folder will be created next to it, there. If that is the platform's own data folder, move terminal-setup up to the share's top level first (it keeps platform data and script data apart) and run this again." -ForegroundColor Yellow }

# ---- 3. The share account ----
Write-Host "`n3. The share account (the standard-user account terminals log in as; NOT an administrator)" -ForegroundColor Cyan
$hostName = Ask 'This host computer name' $env:COMPUTERNAME
$acct = Ask 'Share account name (the user name only)'
if (-not $acct) { Write-Host "No account name." -ForegroundColor Red; exit 1 }
try {
    $u = Get-LocalUser -Name $acct -ErrorAction Stop
    if (-not $u.Enabled) { Write-Host "   Warning: that account is disabled." -ForegroundColor Yellow }
    if ($u.PasswordExpires) { Write-Host "   Warning: its password expires. When it does, every terminal's saved login breaks silently. Set it to never expire (SHARE-ACCESS.md, Part 1, step 4)." -ForegroundColor Yellow }
    if (@(Get-LocalGroupMember -Group 'Administrators' -ErrorAction SilentlyContinue | Where-Object { $_.Name -like "*\$acct" }).Count -gt 0) { Write-Host "   WARNING: that account is an ADMINISTRATOR. A terminal logged in as it could control this host. Use a standard user." -ForegroundColor Red }
} catch { Write-Host "   (couldn't check the account here - make sure it exists and is a standard user)" -ForegroundColor Yellow }

# ---- 4. Where to put the pack ----
if (-not $OutDir) { $OutDir = Join-Path $localPath 'terminal-connect' }
Write-Host "`n4. The pack goes in:  $OutDir" -ForegroundColor Cyan
if (Test-Path -LiteralPath $OutDir) {
    if ((Ask 'It already exists. Replace the files in it? (y/n)' 'n') -notmatch '^y') { Write-Host "Nothing changed."; exit 0 }
} else { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
Copy-Item -LiteralPath (Join-Path $src 'Connect-Share.ps1'), (Join-Path $src 'Connect-Share.cmd'), (Join-Path $src 'READ-ME-FIRST.txt') -Destination $OutDir -Force
[ordered]@{ v = 1; hostName = $hostName; hostIp = $ip; shareName = $shareName; shareAccount = $acct; toolsFolder = $toolsFolder; madeAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); madeOn = $env:COMPUTERNAME } |
    ConvertTo-Json | Set-Content -LiteralPath (Join-Path $OutDir 'connect.json') -Encoding UTF8

Write-Host "`nDone. The pack is in $OutDir" -ForegroundColor Green
Write-Host "  - It holds: $hostName / $ip / share '$shareName' / account '$acct'. It does NOT hold the password."
Write-Host "  - On each terminal: get this folder (from the shared folder, the OneDrive backup of it, or a USB stick) and double-click Connect-Share.cmd."
Write-Host "  - Because the host backs this folder up to OneDrive, the pack will be there too. Anyone who can open that OneDrive can read the IP, share and account names, so keep its sharing as private as the rest of the backup."
Write-Host "  - Also on the host, do not forget: the share account needs Change on the share AND Modify on $localPath (SHARE-ACCESS.md, Part 1, step 5)."
