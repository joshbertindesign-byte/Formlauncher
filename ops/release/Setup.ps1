# Setup.ps1 - the ONE tool that sets up any PC from the public download. Right-click > Run with PowerShell, or:
#   powershell -ExecutionPolicy Bypass -File Setup.ps1
# Pick what this PC is; a tree of the steps it needs appears. Each step checks itself, runs when you press the button, and ticks off.
# Safe to run again at any time: finished steps show as done, and pressing a step again redoes it.
# Needs no administrator rights. Contains no plant data: the plant's settings come from this PC's own sign-in (the cloud service),
# or are typed in at the step that needs them.
#   -Plan -Kind host    print the steps and their state in this window instead of opening it (for checking)
#   -SelfTest           build the window without showing it (for checking)
#   -NoUpdate           do not look for a newer version when started from the install folder
#   -AutoUpdate         no window: install a newer release if there is one, then restart the background programs (the nightly task 'FP Auto Update' runs this)
#   -PolicyOnly         with -AutoUpdate: only act on the service's rollout policy (task 'FP Update Policy', every 10 minutes); never "just install the newest"
param([string]$Root = 'C:\FormPlatform', [string]$Url = 'https://zpiybfwgtxbnjwcmzpnu.supabase.co', [string]$Key = 'sb_publishable_AxAIzefgG3tzjqiGo-805g_mb4s8HbD',
  [string]$Kind = '', [switch]$Plan, [switch]$SelfTest, [switch]$NoUpdate, [string]$Do = '', [string]$ValuesJson = '{}', [switch]$AutoUpdate, [switch]$PolicyOnly)
$ErrorActionPreference = 'Stop'
$Zip = Split-Path -Parent $MyInvocation.MyCommand.Path          # where this file and the downloaded folders are
$Url = $Url.TrimEnd('/')
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$script:Root = $Root
function MyVersion { $f = Join-Path $Zip 'VERSION'; if (Test-Path $f) { (Get-Content $f -Raw).Trim() } else { '?' } }
# When started from the installed copy (the install folder) look once for a newer public release; if there is one, download it (checked against the published SHA-256),
# unpack it to a temp folder and return the Setup.ps1 there: the caller opens that one instead, so a stale installed copy never runs.
$RelBase = 'https://github.com/joshbertindesign-byte/Formlauncher-release/raw/main'; try { $uf = Join-Path $script:Root 'config\update-url.txt'; if (Test-Path $uf) { $RelBase = (Get-Content $uf -Raw).Trim().TrimEnd('/') } } catch { }   # the public download; config\update-url.txt on this PC overrides it (empty file = never look for updates)
function InstalledVersion { $f = Join-Path $script:Root 'VERSION'; if (Test-Path $f) { (Get-Content $f -Raw).Trim() } else { '0.0.0' } }
function Find-Newer([switch]$Force) {
  try {
    if (-not $RelBase) { return $null }
    if (-not $Force) { if (-not (Test-Path (Join-Path $Zip 'VERSION'))) { return $null }; if ((Resolve-Path $Zip).Path -ne (Resolve-Path $script:Root).Path) { return $null } }
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $txt = (Invoke-WebRequest -Uri ($RelBase + '/LATEST.txt') -UseBasicParsing -TimeoutSec 8).Content; if ($txt -is [byte[]]) { $txt = [Text.Encoding]::UTF8.GetString($txt) }
    $ver = [regex]::Match($txt, 'version\s+(\d+\.\d+\.\d+)').Groups[1].Value; $sha = [regex]::Match($txt, 'sha256\s+([0-9a-fA-F]{64})').Groups[1].Value
    if (-not $ver -or -not $sha -or [version]$ver -le [version](InstalledVersion)) { return $null }
    $tmp = Join-Path $env:TEMP ('FormPlatformUpdate-' + $ver); if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }; New-Item -ItemType Directory -Force $tmp | Out-Null
    $zf = Join-Path $tmp 'update.zip'; Invoke-WebRequest -Uri ($RelBase + '/FormlauncherApps-' + $ver + '.zip') -OutFile $zf -UseBasicParsing -TimeoutSec 180
    if ((Get-FileHash $zf -Algorithm SHA256).Hash -ne $sha.ToUpper()) { return $null }
    Expand-Archive -LiteralPath $zf -DestinationPath (Join-Path $tmp 'apps') -Force
    $new = Join-Path $tmp 'apps\Setup.ps1'; if (Test-Path $new) { return $new } else { return $null }
  } catch { return $null }
}

# ---------------- what each kind of PC needs (add new kinds / steps here and nowhere else) ----------------
# A PC has one or more ROLES (tick them in the window). Its steps are the roles' steps together, in this order; its account must suit every role.
$Roles = [ordered]@{
  line    = @{ short = 'Line terminal';   name = 'Line terminal  (shift sheet)';                       acct = @('terminal'); fn = @('terminal'); steps = @('folder', 'signin', 'verify', 'power', 'shortcut', 'libraryicon', 'scanwatchicon', 'autoupdate') }
  goals   = @{ short = 'Goal Tracker display'; name = 'Goal Tracker display  (view only: supervisors)'; acct = @('terminal'); fn = @('terminal'); steps = @('folder', 'signin', 'verify', 'power', 'shortcut', 'autoupdate') }
  schedule = @{ short = 'Schedule display'; name = 'Schedule display  (Weekly Schedule, view only)'; acct = @('terminal'); fn = @('terminal'); steps = @('folder', 'signin', 'verify', 'power', 'shortcut', 'autoupdate') }
  planner = @{ short = 'Planner';         name = 'Planner PC';                                          acct = @('planner');  fn = @('planner');  steps = @('folder', 'signin', 'verify', 'power', 'multiscan', 'shortcut', 'libraryicon', 'scanwatchicon', 'autoupdate') }
  scanner = @{ short = 'Scanner PC';      name = 'Scanner PC  (sends scanner pictures to the cloud)';   acct = @('scanner');  fn = @('scanner');  steps = @('folder', 'signin', 'verify', 'power', 'scansource', 'scannercopier', 'scannerupload', 'multiscan', 'scanwatchicon', 'autoupdate') }
  hub     = @{ short = 'Hub';             name = 'Hub  (reports and set-up pages)';         acct = @('admin');    fn = @('hub');      steps = @('folder', 'signin', 'verify', 'power', 'multiscan', 'scannersync', 'shortcut', 'libraryicon', 'scanwatchicon', 'autoupdate') }
  host    = @{ short = 'Host';            name = 'Host  (ERP feed + publisher)';                        acct = @('host', 'admin'); fn = @('host'); steps = @('folder', 'signin', 'verify', 'power', 'plant', 'restore', 'siteadmin', 'erp', 'snapshot', 'feed', 'publisher', 'multiscan', 'libraryicon', 'scanwatchicon', 'autoupdate') }
  backup  = @{ short = 'Backup host';     name = 'Backup host  (waits; takes over if the host goes quiet)'; acct = @('host', 'admin'); fn = @('host'); steps = @('folder', 'signin', 'verify', 'power', 'plant', 'restore', 'siteadmin', 'erp', 'snapshot', 'feed', 'publisher', 'standby', 'multiscan', 'libraryicon', 'scanwatchicon', 'autoupdate') }
}
$StepOrder = @('folder', 'signin', 'verify', 'power', 'plant', 'restore', 'siteadmin', 'erp', 'snapshot', 'feed', 'publisher', 'standby', 'scansource', 'scannercopier', 'scannerupload', 'multiscan', 'scannersync', 'shortcut', 'libraryicon', 'scanwatchicon', 'autoupdate')
function Get-Kind($spec) {   # 'hub+host', an older name such as 'hosthub', or an array of role keys  ->  what this PC is (null when nothing is ticked)
  $want = @(); foreach ($s in @($spec)) { foreach ($p in ([string]$s -split '[+,]')) { $p = $p.Trim().ToLower(); if (-not $p) { continue }; if ($p -eq 'hosthub') { $want += 'hub', 'host' } elseif ($p -eq 'screen') { $want += 'goals', 'schedule' } elseif ($Roles.Contains($p)) { $want += $p } else { throw "Unknown role '$p'. Roles: $($Roles.Keys -join ', ')." } } }
  $keys = @(); foreach ($k in $Roles.Keys) { if ($want -contains $k) { $keys += $k } }
  if (-not $keys.Count) { return $null }
  $acct = $null; $fn = @(); foreach ($k in $keys) { $a = @($Roles[$k].acct); if ($null -eq $acct) { $acct = $a } else { $acct = @($acct | Where-Object { $a -contains $_ }) }; foreach ($x in $Roles[$k].fn) { if ($fn -notcontains $x) { $fn += $x } } }
  $steps = @(); foreach ($id in $StepOrder) { foreach ($k in $keys) { if ($Roles[$k].steps -contains $id) { $steps += $id; break } } }
  if (($keys -contains 'host') -and ($keys -contains 'backup')) { $acct = @() }   # a PC is the main host or a backup host, not both
  [pscustomobject]@{ Key = ($keys -join '+'); Keys = $keys; name = (($keys | ForEach-Object { $Roles[$_].short }) -join ' + '); acct = @($acct); fn = $fn; steps = $steps }
}

# ---------------- helpers ----------------
function CfgPath { Join-Path $script:Root 'config\device-config.js' }
function Log($t) { $l = '{0}  {1}' -f (Get-Date -Format 's'), $t; try { $d = Join-Path $script:Root 'config'; if (Test-Path $d) { Add-Content -LiteralPath (Join-Path $d 'setup-log.txt') -Value $l } } catch { }; if ($script:logBox) { $script:logBox.AppendText($l + "`r`n") } elseif ($Plan) { Write-Host $l } }
function ReadCfg { $t = [IO.File]::ReadAllText((CfgPath)); ($t -replace '^\s*window\.FP_DEVICE\s*=\s*', '' -replace ';\s*$', '') | ConvertFrom-Json }
function JwtRole($tok) { $p = $tok.Split('.')[1].Replace('-', '+').Replace('_', '/'); switch ($p.Length % 4) { 2 { $p += '==' } 3 { $p += '=' } }; $j = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($p)) | ConvertFrom-Json; [string]$j.app_metadata.fp_role }
function JwtSite($tok) { $p = $tok.Split('.')[1].Replace('-', '+').Replace('_', '/'); switch ($p.Length % 4) { 2 { $p += '==' } 3 { $p += '=' } }; $j = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($p)) | ConvertFrom-Json; $s = [string]$j.app_metadata.fp_site; if ($s) { $s } else { 'main' } }
function SiteCheck($tok, $site, $isHost) {   # returns a note; throws when this PC may not be set up yet. A service without the sites table (older setup) is left alone.
  $row = $null
  try { $row = @(Get-Api ('/rest/v1/sites?id=eq.' + [Uri]::EscapeDataString($site) + '&select=id,name') $tok | ForEach-Object { $_ }) }
  catch { $c = 0; try { $c = [int]$_.Exception.Response.StatusCode } catch { }; if ($c -in 404, 400) { return "Site: $site (this service has no site list yet)." }; throw "Could not check the site ($($_.Exception.Message))." }
  if (-not $row.Count) { throw "This account belongs to site '$site', which is not in the site list. Ask the person who manages the service to add the site." }
  if ($isHost) { return "Site: $($row[0].name) ('$site') is registered. This PC will be its host." }
  $hb = @(Get-Api '/rest/v1/heartbeats?term=like.*%2Fpublisher&select=term&limit=1' $tok | ForEach-Object { $_ })
  if (-not $hb.Count) { throw "The host PC for site '$site' has not been set up yet. Set up the host first (it has to run once), then come back to this PC." }
  "Site: $($row[0].name) ('$site'). Its host is set up."
}
function SignIn($email, $pw) {
  $body = (@{ email = $email; password = $pw } | ConvertTo-Json -Compress)
  try { $r = Invoke-RestMethod -Uri ($Url + '/auth/v1/token?grant_type=password') -Method POST -Headers @{ apikey = $Key } -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json' -TimeoutSec 30 }
  catch { $code = 0; try { $code = [int]$_.Exception.Response.StatusCode } catch { }; $why = ''; try { $why = [string]$_.ErrorDetails.Message } catch { }; if (-not $why) { try { $sr = New-Object IO.StreamReader($_.Exception.Response.GetResponseStream()); $why = $sr.ReadToEnd(); $sr.Close() } catch { } }; if ($why -match 'email_not_confirmed|not confirmed') { throw 'This account exists, but its email is not confirmed yet. In the service dashboard open the user and confirm the email (or recreate it with Auto Confirm User ticked), then try again.' }; if ($why -match 'user_banned|banned') { throw 'This account has been blocked (banned) in the service. Ask the person who manages the service to unblock it.' }; if ($code -eq 429 -or $why -match 'rate_limit') { throw 'The service says too many sign-in tries just now. Wait a few minutes and try again.' }; if ($why -match 'signup_disabled|user_not_found') { throw 'The service does not know that email. Check the spelling, or ask the person who manages the service to create the account.' }; if ($code -in 400, 401, 422) { throw 'The service did not accept that email and password. Check them and try again. (If they are right, the account may be missing in the service, or its email may not be confirmed yet.)' }; if ($code -gt 0) { throw "The service refused the sign-in (status $code). $($why.Substring(0, [Math]::Min(120, $why.Length)))" }; throw "Could not reach the service ($($_.Exception.Message)). Check this PC's internet connection." }
  return $r.access_token
}
function Get-Api($path, $tok) { Invoke-RestMethod -Uri ($Url + $path) -Headers @{ apikey = $Key; Authorization = "Bearer $tok" } -TimeoutSec 30 }
function TaskExists($n) { [bool](Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue) }
$HostTasks = @('FP Tracker Feed - at sign-in', 'FP Tracker Feed - watchdog', 'FP Publisher')   # the host work: the ERP feed and the publisher
function BackupOnly { [bool]($script:KindInfo -and ($script:KindInfo.Keys -contains 'backup') -and ($script:KindInfo.Keys -notcontains 'host')) }   # this PC waits; the lease decides when it works
function LeaseMine { try { [bool]((Get-Content (Join-Path $script:Root 'config\host-lease.json') -Raw | ConvertFrom-Json).mine) } catch { $false } }
function Hold-HostTasks {   # host work OFF (a backup host keeps these installed but switched off until the lease is handed to it)
  foreach ($n in $HostTasks) { if (TaskExists $n) { try { Disable-ScheduledTask -TaskName $n -ErrorAction Stop | Out-Null; Stop-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue } catch { } } }
  for ($i = 0; $i -lt 3; $i++) { foreach ($p in @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessId -ne $PID -and ($_.Name -eq 'FpTrackerFeed.exe' -or (($_.Name -eq 'powershell.exe' -or $_.Name -eq 'conhost.exe') -and $_.CommandLine -match '(Update-Trackers|Publish-Docs)\.ps1')) })) { try { Stop-Process -Id $p.ProcessId -Force -ErrorAction Stop } catch { } }; Start-Sleep -Milliseconds 300 }
}
function Post-Rpc($name, $json, $tok) { Invoke-RestMethod -Uri ($Url + '/rest/v1/rpc/' + $name) -Method POST -Headers @{ apikey = $Key; Authorization = "Bearer $tok" } -Body ([Text.Encoding]::UTF8.GetBytes($json)) -ContentType 'application/json' -TimeoutSec 30 }
function HostRegister($tok) {   # a site has ONE main host: the first PC to register is it; a newer PC is refused and must be a backup host
  try { $r = Post-Rpc 'fp_host_register' ('{"p_holder":' + (ConvertTo-Json ([string]$env:COMPUTERNAME) -Compress) + '}') $tok }
  catch { $c = 0; try { $c = [int]$_.Exception.Response.StatusCode } catch { }; if ($c -in 404, 400) { return ' (The service has no host-lease functions yet, so no main host was recorded.)' }; throw "Could not record this PC as the host ($($_.Exception.Message))." }
  switch ([string]$r.result) {
    'primary' { return ' This PC is recorded as the MAIN host.' }
    'taken' { throw ("This site already has a main host: $($r.primary) (since $($r.since)). A site has ONE main host, and the newer PC cannot take its place. Untick Host and tick Backup host instead: this PC will wait and take over if $($r.primary) goes quiet for 5 minutes.") }
    default { throw 'The service did not allow this account to be a host.' }
  }
}
# a task counts as THIS install's only when it starts something inside this install folder (a task left over from a deleted or older folder must not make a step look done)
function TaskHere($n) { $t = Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue; if (-not $t) { return $false }; foreach ($a in @($t.Actions)) { if (($a.Execute + ' ' + $a.Arguments) -like ('*' + $script:Root + '*')) { return $true } }; return $false }
function ErpFile { Join-Path $script:Root 'config\erp-connection.xml' }   # everything lives under the one install folder
function PlantFile { Join-Path $script:Root 'feed\plant.json' }
function ReadPlant { $f = PlantFile; if (Test-Path $f) { try { return (Get-Content $f -Raw | ConvertFrom-Json) } catch { } }; return $null }
function RunScript($file, $argList) {   # run one of the packaged scripts in its own window-less process and show what it said
  $al = @($argList)   # a one-item list given as $(if ...) collapses to plain text, and splatting that text garbled the options: always make it a real list
  if ($file -match '\.ps1$') { $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $file @al 2>&1 | ForEach-Object { "$_" } } else { $out = & $file @al 2>&1 | ForEach-Object { "$_" } }   # a .ps1 script runs in its own PowerShell; a program such as cmd.exe runs as it is
  foreach ($o in $out) { if ($o.Trim()) { Log $o } }
  if ($LASTEXITCODE -ne 0) { throw "That step reported a problem (see the log below)." }
}
function EdgePath { foreach ($p in "$env:ProgramFiles (x86)\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") { if (Test-Path $p) { return $p } }; throw 'Microsoft Edge was not found on this PC.' }

# ---------------- the steps: title, help, fields (asked for), check (true/false/null = cannot tell), run ----------------
$Steps = @{}
$Steps['folder'] = @{
  title = 'Put the programs on this PC'
  help = "The programs live in one folder on this PC's own disk, never a network folder. This copies what you downloaded into it, so every other step finds its files in the same place."
  fields = { @(@{ name = 'root'; label = 'Install folder'; value = $script:Root; browse = 'folder' }) }
  check = { (Test-Path (Join-Path $script:Root 'pages\fp-data.js')) -and (Test-Path (Join-Path $script:Root 'config')) -and (Test-Path (Join-Path $script:Root 'VERSION')) -and ((Get-Content (Join-Path $script:Root 'VERSION') -Raw).Trim() -eq (MyVersion)) }
  run = { param($v)
    $r = $v.root.Trim().TrimEnd('\'); if ($r -match '^\\\\') { throw 'That is a network folder. Use a folder on this PC''s own disk, for example C:\FormPlatform.' }
    New-Item -ItemType Directory -Force $r, (Join-Path $r 'config') | Out-Null
    if ((Resolve-Path $r).Path -ne (Resolve-Path $Zip).Path) { foreach ($d in 'pages', 'tools', 'feed', 'hub', 'scanner', 'multiscan') { if (Test-Path (Join-Path $Zip $d)) { Copy-Item (Join-Path $Zip $d) $r -Recurse -Force } }; foreach ($f in 'Setup.ps1', 'Config.cmd', 'Get-FormPlatform.cmd', 'README.txt', 'VERSION', 'FILES.sha256') { if (Test-Path (Join-Path $Zip $f)) { Copy-Item (Join-Path $Zip $f) $r -Force } }; foreach ($old in 'hub\Hub-Test.ps1', 'hub\Check-Child.ps1', 'hub\Launch-HubTest.cmd', 'multiscan\Multiscan.cmd') { Remove-Item (Join-Path $r $old) -Force -ErrorAction SilentlyContinue }; if (Test-Path (Join-Path $r 'Config.cmd')) { Remove-Item (Join-Path $r 'Setup.cmd') -Force -ErrorAction SilentlyContinue } }   # the launcher is now Config.cmd: drop the old name
    # the Library and Scan Watch icons got their own pictures in 0.1.64: an icon made earlier from this folder is switched over. Form Platform: its picture changed in 0.1.64 under the SAME file name, and Windows kept showing the old one it remembered, so from 0.1.79 it has its own file name too
    try { $shx = New-Object -ComObject WScript.Shell; foreach ($pair in @(@('Scan Watch.lnk', 'scanwatch-icon.ico'), @('Library.lnk', 'library-icon.ico'), @('Form Platform.lnk', 'formplatform-icon.ico'))) { $l = Join-Path (DeskDir) $pair[0]; $ic = Join-Path $r ('pages\assets\' + $pair[1]); if ((Test-Path $l) -and (Test-Path $ic)) { $sx = $shx.CreateShortcut($l); if ([string]$sx.IconLocation -like ($r + '\*') -and [string]$sx.IconLocation -notlike ('*' + $pair[1] + '*')) { $sx.IconLocation = $ic + ',0'; $sx.Save() } } } } catch { }
    $script:Root = $r; 'Programs are in ' + $r }
}
$Steps['signin'] = @{
  title = 'Sign this PC in to the service'
  help = "Each PC has its own account (email and password the plant manager made for it). It is checked with the service first, then saved in this PC's config folder, readable only by this Windows user. Nothing else is stored."
  fields = { $c = $null; if (Test-Path (CfgPath)) { try { $c = ReadCfg } catch { } }
    @(@{ name = 'email'; label = 'Device email'; value = $(if ($c) { $c.email } else { '' }) }, @{ name = 'password'; label = 'Device password (leave empty to keep the saved one)'; secret = $true; value = '' }, @{ name = 'term'; label = 'Name of this PC (shown on pages)'; value = $(if ($c) { $c.term } else { '' }) }) }
  check = { if (-not (Test-Path (CfgPath))) { return $false }; try { $c = ReadCfg; $have = @($c.functions | ForEach-Object { [string]$_ }); $need = @($script:KindInfo.fn); (@($need | Where-Object { $have -notcontains $_ }).Count -eq 0) -and (@($have | Where-Object { $need -notcontains $_ }).Count -eq 0) } catch { $false } }
  run = { param($v)
    $pw = $v.password; if (-not $pw -and (Test-Path (CfgPath))) { try { $c0 = ReadCfg; if ($c0.email -eq $v.email.Trim()) { $pw = $c0.password } } catch { } }   # blank password = keep the saved one (used when roles are added or removed)
    if (-not $v.email -or -not $pw) { throw 'Type the email and the password.' }
    $tok = SignIn $v.email.Trim() $pw; $role = JwtRole $tok; $want = @($script:KindInfo.acct); $site = JwtSite $tok
    if (-not $want.Count) { throw 'The roles ticked for this PC need different kinds of account, and a PC signs in with only one. Untick a role (or set this PC up as two separate PCs).' }; $ok = $role -in $want
    if (-not $role) { throw 'That account signed in, but it has no account type (role) yet. In the service dashboard open the user and set its app_metadata fp_role to one of: host, admin, terminal, planner, scanner, viewer. Then sign in again.' }
    if (-not $ok) { throw "That account is a '$role' account, but this PC needs a '$($want -join "' or '")' account. Check you typed the right email." }
    $siteNote = SiteCheck $tok $site ($script:KindInfo.Keys -contains 'host')
    if ($script:KindInfo.Keys -contains 'host') { $siteNote += (HostRegister $tok) }
    $term = $v.term.Trim(); if (-not $term) { $term = ($v.email -split '@')[0] }
    $o = [ordered]@{ url = $Url; key = $Key; email = $v.email.Trim(); password = $pw; term = $term; site = $site; functions = @($script:KindInfo.fn) }
    if (Test-Path (CfgPath)) { try { $c1 = ReadCfg; foreach ($pn in 'profile', 'start') { if ($c1.PSObject.Properties[$pn]) { $o[$pn] = $c1.$pn } } } catch { } }
    $f = CfgPath; New-Item -ItemType Directory -Force (Split-Path $f) | Out-Null
    [IO.File]::WriteAllText($f, 'window.FP_DEVICE = ' + ($o | ConvertTo-Json -Compress) + ';' + "`r`n", (New-Object Text.UTF8Encoding($false)))
    & icacls $f /inheritance:r /grant:r "$($env:USERDOMAIN)\$($env:USERNAME):(F)" 'SYSTEM:(F)' | Out-Null
    "Signed in as $term (account type: $role). $siteNote Saved."; }
}
$Steps['verify'] = @{
  title = 'Check the connection'
  help = 'Signs in with the saved account and reads one setting from the service, to prove this PC can reach it and is allowed to.'
  fields = { @() }
  check = { $null }
  run = { param($v)
    if (-not (Test-Path (CfgPath))) { throw 'Do the sign-in step first.' }
    $c = ReadCfg; $tok = SignIn $c.email $c.password; $role = JwtRole $tok
    if ($role -eq 'scanner') { $r = Get-Api '/rest/v1/scan_files?limit=1&select=name' $tok; return "Connected. Account type: $role. Scanner file list reachable: True" }
    $r = Get-Api '/rest/v1/documents?key=eq.config&select=key' $tok
    "Connected. Account type: $role. Plant settings readable: " + [bool]$r }
}
function HostKind { [bool]($script:KindInfo -and (($script:KindInfo.Keys -contains 'host') -or ($script:KindInfo.Keys -contains 'backup'))) }
function PowerIdx($sub, $setting) { $h = @(& powercfg.exe /q SCHEME_CURRENT $sub $setting 2>$null | ForEach-Object { if ($_ -match '(0x[0-9a-fA-F]{8})\s*$') { [Convert]::ToInt64($Matches[1], 16) } }); if ($h.Count -lt 2) { return $null }; @($h[-2], $h[-1]) }   # the last two values Windows prints are the ones in force: plugged in, on battery (works in any Windows language)
function AlwaysOnNow {   # true only when Windows really is set to never sleep, never hibernate and to keep running with the lid closed, plugged in and on battery
  if ($env:FP_TEST_ALWAYSON) { return ($env:FP_TEST_ALWAYSON -eq '1') }   # for the throwaway-folder tests only
  foreach ($q in @(@('SUB_SLEEP', 'STANDBYIDLE'), @('SUB_SLEEP', 'HIBERNATEIDLE'), @('SUB_BUTTONS', 'LIDACTION'))) { $x = PowerIdx $q[0] $q[1]; if ($null -eq $x) { if ($q[1] -eq 'STANDBYIDLE') { return $false } else { continue } }; if ($x[0] -ne 0 -or $x[1] -ne 0) { return $false } }   # a PC without a lid or without hibernate does not list that setting
  $true }
function Need-AlwaysOn { if ((HostKind) -and -not (AlwaysOnNow)) { throw 'This PC cannot be a host or backup host until it is set to never sleep. Do the step "Keep the screen and PC awake" first and agree to it. If that step was done and this still appears, a company power policy is overriding it: tell the owner.' } }
$Steps['power'] = @{
  title = 'Keep the screen and PC awake'
  help = 'REQUIRED on a host or backup host: it must agree to never sleep, never hibernate and keep running with the lid closed, on mains and battery, or the host steps refuse to run; Config checks the real Windows settings each time. Optional on other PCs. Choose what to do with this PC''s power settings. Keep awake: a terminal or screen stays on while someone is working and sleeps after 2.5 hours untouched; a host, backup host, hub or scanner PC never sleeps (the background work would stop); the screen saver and hibernate are turned off. Leave alone: nothing is changed. Restore: puts back the Windows defaults (screen off after 10 minutes, sleep after 30). Needs no administrator rights and installs nothing.'
  fields = { if (HostKind) { @(@{ name = 'awake'; label = 'A host PC must never sleep'; choices = @('I agree: this PC never sleeps, never hibernates and keeps running with the lid closed', 'I do not agree (this PC cannot be a host)'); value = 'I do not agree (this PC cannot be a host)' }) } else { @(@{ name = 'awake'; label = 'Power settings for this PC'; choices = @('Keep this PC awake', 'Leave the power settings alone', 'Restore the Windows defaults'); value = 'Keep this PC awake' }) } }
  check = { if (HostKind) { AlwaysOnNow } else { $null } }
  run = { param($v)
    $c = [string]$v.awake
    if (HostKind) { if ($c -notlike 'I agree*') { throw 'Not agreed, so nothing was changed. This PC cannot be a host or backup host: untick those roles, or come back and agree.' }; $c = 'Keep this PC awake' }
    if ($c -like 'Leave*') { return 'Left as it is: no power settings were changed.' }
    $f = Join-Path $script:Root 'tools\Set-AlwaysOn.cmd'; if (-not (Test-Path $f)) { throw 'tools\Set-AlwaysOn.cmd was not found. Do the first step again.' }
    $never = [bool]($script:KindInfo -and ((@('host', 'backup', 'hub', 'scanner') | Where-Object { $script:KindInfo.Keys -contains $_ }).Count))   # a PC that does the background work must never sleep; terminals and screens may after 2.5 h untouched
    $mode = $(if ($c -like 'Restore*') { 'undo' } elseif ($never) { 'server' } else { 'set' })
    RunScript 'cmd.exe' @('/c', $f, $mode, 'nopause')
    if ((HostKind) -and -not (AlwaysOnNow)) { throw 'The settings were sent, but Windows did not keep them: this PC can still sleep. A company power policy is probably overriding them. This PC cannot be a host until that is lifted: tell the owner.' }
    $(if ($mode -eq 'undo') { 'Windows defaults are back.' } elseif ($mode -eq 'server') { 'This PC will never sleep while plugged in or on battery (the screen may turn off after 2.5 hours).' } else { 'This PC now stays awake while in use (sleeps after 2.5 hours untouched).' }) }
}
function DeskDir { if ($env:FP_DESKTOP) { $env:FP_DESKTOP } else { [Environment]::GetFolderPath('Desktop') } }
function RootUrl { 'file:///' + ($script:Root -replace '\\', '/').Replace(' ', '%20') }
$Steps['shortcut'] = @{
  title = 'Put the shortcut on the desktop'
  help = 'Makes ONE desktop icon, "Form Platform". It opens a home page that offers only the pages this kind of PC should have (the list is in pages\app-layouts.js and can be changed without touching the PC). A PC with a single page opens straight into it. A PC that is both a Goal Tracker display and a Schedule display asks which page to start on. Old separate icons made by earlier versions are removed.'
  fields = { $o = @(); if (($script:KindInfo.Keys -contains 'goals') -and ($script:KindInfo.Keys -contains 'schedule')) { $sv = 'goals'; try { $sc = ReadCfg; if ($sc.start -in 'goals', 'schedule') { $sv = [string]$sc.start } } catch { }; $o += @{ name = 'screenpage'; label = 'Which screen to start on (goals or schedule)'; value = $sv } }; $o }
  check = { $lnk = Join-Path (DeskDir) 'Form Platform.lnk'; if (-not (Test-Path $lnk)) { return $false }; try { $a = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk).Arguments; if ($a -notlike ('*--app*' + (RootUrl) + '*')) { return $false }; $c = ReadCfg; ([string]$c.profile -eq $script:KindKey) } catch { $false } }   # present, pointing into this install folder, and made for the roles ticked now
  run = { param($v)
    $lf = Join-Path $script:Root 'pages\app-layouts.js'; if (-not (Test-Path $lf)) { throw "$lf was not found. Do the first step again." }
    $lj = ([IO.File]::ReadAllText($lf) -replace '(?s)^.*?window\.FP_LAYOUTS\s*=\s*', '' -replace '(?m)^\s*//.*$', '' -replace ';\s*$', '')
    $lay = $null; try { $lay = $lj | ConvertFrom-Json } catch { throw 'pages\app-layouts.js could not be read.' }
    $pg = @(); foreach ($rk in $script:KindInfo.Keys) { $pr = $lay.profiles.$rk; if ($pr) { foreach ($x in @($pr.pages)) { if ($pg -notcontains $x) { $pg += $x } } } }; $prof = [pscustomobject]@{ pages = $pg }; if (-not $pg.Count) { return 'This kind of PC has no pages to open, so it needs no desktop icon.' }
    $start = ''; if (($script:KindInfo.Keys -contains 'goals') -and ($script:KindInfo.Keys -contains 'schedule')) { $start = ([string]$v.screenpage).Trim().ToLower(); if ($start -notin 'goals', 'schedule') { throw 'Type goals or schedule.' } }
    # remember the profile (and the start page) in this PC's config, next to the sign-in
    if (Test-Path (CfgPath)) { $c = ReadCfg; $o = [ordered]@{}; foreach ($p in $c.PSObject.Properties) { if ($p.Name -notin 'profile', 'start') { $o[$p.Name] = $p.Value } }; $o['profile'] = $script:KindKey; if ($start) { $o['start'] = $start }
      [IO.File]::WriteAllText((CfgPath), 'window.FP_DEVICE = ' + ($o | ConvertTo-Json -Compress) + ';' + "`r`n", (New-Object Text.UTF8Encoding($false))) }
    else { throw 'Sign this PC in first.' }
    $t = Join-Path $script:Root 'pages\app.html'; if (-not (Test-Path $t)) { throw "$t was not found. Do the first step again." }
    $rootUrl = RootUrl; $desk = DeskDir; $sh = New-Object -ComObject WScript.Shell; $gone = @()
    foreach ($old in 'Shift sheet', 'Needs form', 'Production report', 'ScanQC', 'Screen - goals', 'Screen - schedule') {   # only icons that point into THIS install folder
      $lnk = Join-Path $desk ($old + '.lnk'); if (Test-Path $lnk) { try { if ($sh.CreateShortcut($lnk).Arguments -like ('*' + $rootUrl + '*')) { Remove-Item $lnk -Force; $gone += $old } } catch { } } }
    $u = $rootUrl + '/pages/app.html'
    $s = $sh.CreateShortcut((Join-Path $desk 'Form Platform.lnk')); $s.TargetPath = EdgePath; $s.Arguments = '--app="' + $u + '"'; $s.Description = 'Form Platform'   # --app: its own window with no address bar or tabs
    $ico = Join-Path $script:Root 'pages\assets\formplatform-icon.ico'; if (Test-Path $ico) { $s.IconLocation = $ico + ',0' }; $s.Save()
    $script:LinkNames = @('Form Platform'); 'Desktop icon: Form Platform (' + (@($prof.pages) -join ', ') + ')' + $(if ($gone.Count) { '. Removed old icons: ' + ($gone -join ', ') } else { '' }) + '.' }
}
# ---- a scanner PC says how it scans: with the scanner's own (legacy) software, with Scan Watch, or both. The scan steps follow that choice. ----
$ScanChoices = [ordered]@{ legacy = 'The scanner''s own software (its files are copied and sent)'; scanwatch = 'Scan Watch (scan in its "New scan" tab)'; both = 'Both' }
function ScanSrcFile { Join-Path $script:Root 'config\scan-source.txt' }
function ScanChoice { if (-not ($script:KindInfo -and $script:KindInfo.Keys -contains 'scanner')) { return 'both' }; $c = ''; try { $c = ([IO.File]::ReadAllText((ScanSrcFile))).Trim().ToLower() } catch { }; if ($ScanChoices.Contains($c)) { $c } else { 'both' } }   # no choice made yet = both, which is what every scanner PC had before this step existed
function ScanSkip($id) { $c = ScanChoice; (($c -eq 'legacy') -and ($id -eq 'multiscan')) -or (($c -eq 'scanwatch') -and ($id -in 'scannercopier', 'scannerupload')) }
$Steps['scansource'] = @{
  title = 'Choose how this PC scans'
  help = 'Say which scanning this PC does. The scanner''s own software: the two steps that copy its files and send them are needed, the Scan Watch scanning step is not. Scan Watch: the other way round. Both: all three. Steps that are not needed turn grey. The choice can be changed later; Config then offers to remove the parts that are no longer needed. Until a choice is made, this PC counts as Both.'
  fields = { @(@{ name = 'source'; label = 'This PC scans with'; choices = @($ScanChoices.Values); value = $ScanChoices[(ScanChoice)] }) }
  check = { Test-Path (ScanSrcFile) }
  run = { param($v)
    $k = ''; foreach ($x in $ScanChoices.Keys) { if ($ScanChoices[$x] -eq [string]$v.source -or $x -eq ([string]$v.source).Trim().ToLower()) { $k = $x } }; if (-not $k) { throw 'Pick one of the three choices.' }
    New-Item -ItemType Directory -Force (Split-Path -Parent (ScanSrcFile)) | Out-Null; [IO.File]::WriteAllText((ScanSrcFile), $k, (New-Object Text.UTF8Encoding($false)))
    'Saved: this PC scans with ' + $ScanChoices[$k] + '. ' + $(if ($k -eq 'legacy') { 'Do the steps for the scan copier and the scanner uploader; the Scan Watch scanning step is not needed.' } elseif ($k -eq 'scanwatch') { 'Do the step "Set up scanning for Scan Watch"; the scan copier and the scanner uploader are not needed.' } else { 'Do all three scan steps.' }) }
}
function SwLnk { Join-Path (DeskDir) 'Scan Watch.lnk' }
function SwCmd { Join-Path (Join-Path $script:Root 'multiscan') 'ScanWatch.cmd' }
function SwLnkHere { $l = SwLnk; if (-not (Test-Path $l)) { return $false }; try { [string](New-Object -ComObject WScript.Shell).CreateShortcut($l).TargetPath -eq (SwCmd) } catch { $false } }
function Make-SwLnk {   # ONE icon for both scan programs; the old separate "Multiscan" icon of this install folder goes
  if (-not (Test-Path (SwCmd))) { throw ((SwCmd) + ' was not found. Do the first step again (from the newest download).') }
  $sh = New-Object -ComObject WScript.Shell; $d = Split-Path -Parent (SwCmd)
  $old = Join-Path (DeskDir) 'Multiscan.lnk'; if (Test-Path $old) { try { if ([string]$sh.CreateShortcut($old).TargetPath -like ($d + '\*')) { Remove-Item $old -Force } } catch { } }
  $s = $sh.CreateShortcut((SwLnk)); $s.TargetPath = SwCmd; $s.WorkingDirectory = $d; $s.WindowStyle = 7; $s.Description = 'Scan Watch'
  $ico = Join-Path $script:Root 'pages\assets\scanwatch-icon.ico'; if (Test-Path $ico) { $s.IconLocation = $ico + ',0' }; $s.Save()
}
$Steps['scanwatchicon'] = @{
  title = 'Put the Scan Watch icon on the desktop'
  help = 'Makes a desktop icon, "Scan Watch": one window with two tabs. "Drift and history" shows trends, reports and drift from the data service with this PC''s sign-in and needs nothing else. "New scan" works on a PC where the step "Set up scanning for Scan Watch" was done. An old "Multiscan" icon is removed.'
  fields = { @() }
  check = { SwLnkHere }
  run = { param($v) Make-SwLnk; 'Desktop icon: Scan Watch.' }
}
function LibLnk { Join-Path (DeskDir) 'Library.lnk' }
function LibLnkHere { $l = LibLnk; if (-not (Test-Path $l)) { return $false }; try { (New-Object -ComObject WScript.Shell).CreateShortcut($l).Arguments -like ('*--app*' + (RootUrl) + '/pages/library.html*') } catch { $false } }
$Steps['libraryicon'] = @{
  title = 'Put the Library icon on the desktop'
  help = 'Makes a desktop icon, "Library". The Library is its own app, not a page inside Form Platform: packing sheets, gauge sheets and profile outlines, read from the data service with this PC''s sign-in. Nothing else is installed for it.'
  fields = { @() }
  check = { LibLnkHere }
  run = { param($v)
    $t = Join-Path $script:Root 'pages\library.html'; if (-not (Test-Path $t)) { throw "$t was not found. Do the first step again." }
    $s = (New-Object -ComObject WScript.Shell).CreateShortcut((LibLnk)); $s.TargetPath = EdgePath; $s.Arguments = '--app="' + (RootUrl) + '/pages/library.html"'; $s.Description = 'Library'
    $ico = Join-Path $script:Root 'pages\assets\library-icon.ico'; if (Test-Path $ico) { $s.IconLocation = $ico + ',0' }; $s.Save()
    'Desktop icon: Library.' }
}
$Steps['plant'] = @{
  title = "Plant settings"
  help = "The host's ERP feed needs the plant's folders and warehouse names. They are kept only on this PC (feed\plant.json), never in the download. The folders are created inside the install folder, so everything stays together. If the service holds the settings, they are filled in for you."
  fields = { $p = ReadPlant; $cloud = $null
    if (-not $p -and (Test-Path (CfgPath))) { try { $c = ReadCfg; $r = Get-Api '/rest/v1/documents?key=eq.plant-config&select=value' (SignIn $c.email $c.password); if ($r) { $cloud = $r[0].value } } catch { } }
    $g = { param($n) if ($p -and $p.$n) { [string]$p.$n } elseif ($cloud -and $cloud.$n) { [string]$cloud.$n } else { '' } }
    $dd = Join-Path $script:Root 'data'; $d1 = & $g 'dataDir'; $d2 = & $g 'snapshot'; $d3 = & $g 'dataForms'
    @(@{ name = 'dataDir'; label = 'Plant data folder (schedule, goals, settings)'; value = $(if ($d1) { $d1 } else { Join-Path $dd 'GoalTracker' }) }, @{ name = 'snapshot'; label = 'Profile snapshot file'; value = $(if ($d2) { $d2 } else { Join-Path $dd 'ErpSnapshot\erp-profiles.json' }) }, @{ name = 'dataForms'; label = 'Rack notes folder (DataForms)'; value = $(if ($d3) { $d3 } else { Join-Path $dd 'DataForms' }) },
      @{ name = 'location'; label = 'Production warehouse name (ERP)'; value = (& $g 'location') }, @{ name = 'finishedGoods'; label = 'Finished-goods warehouse name (ERP)'; value = (& $g 'finishedGoods') }) }
  check = { $p = ReadPlant; [bool]($p -and $p.dataDir -and $p.location) }
  run = { param($v)
    foreach ($k in 'dataDir', 'snapshot', 'dataForms', 'location', 'finishedGoods') { if (-not $v[$k].Trim()) { throw "Fill in every box ($k is empty)." } }
    foreach ($k in 'dataDir', 'dataForms') { New-Item -ItemType Directory -Force $v[$k].Trim() | Out-Null }; New-Item -ItemType Directory -Force (Split-Path $v.snapshot.Trim()) | Out-Null
    $o = [ordered]@{}; foreach ($k in 'dataDir', 'snapshot', 'dataForms', 'location', 'finishedGoods') { $o[$k] = $v[$k].Trim() }
    $f = PlantFile; New-Item -ItemType Directory -Force (Split-Path $f) | Out-Null; [IO.File]::WriteAllText($f, ($o | ConvertTo-Json), (New-Object Text.UTF8Encoding($false))); 'Saved ' + $f }
}
$Steps['restore'] = @{
  title = 'Restore the plant data'
  help = "Fills the plant data folder from the service (schedule, goals, settings, people, W/S list). That is all it does unless you ask for more. Old leftovers are opt-in: type an old install folder ON THIS PC to copy its rack-note history, ledger and profile snapshot, and choose Yes to also copy the saved ERP login from the old per-user folder. Files that already exist are never overwritten. Nothing is read over the network."
  fields = { @(@{ name = 'old'; label = 'Old install folder to copy leftovers from (empty = none)'; value = '' }, @{ name = 'erplogin'; label = 'Copy the saved ERP login from the old per-user folder'; choices = @('No', 'Yes'); value = 'No' }) }
  check = { $p = ReadPlant; if (-not $p) { return $null }; [bool](Test-Path (Join-Path $p.dataDir 'schedule.json')) }
  run = { param($v)
    $p = ReadPlant; if (-not $p) { throw 'Do the plant settings step first.' }; $dd = $p.dataDir; $got = 0; $kept = 0
    if (-not (Test-Path (CfgPath))) { throw 'Sign this PC in first.' }; $c = ReadCfg; $tok = SignIn $c.email $c.password
    $docs = [ordered]@{ 'schedule' = 'schedule.json'; 'goals' = 'goals.json'; 'profile-settings' = 'profile-settings.json'; 'profile-customers' = 'profile-customers.json'; 'profile-weights' = 'profile-weights.json'; 'ws-catalogue' = 'ws-catalogue.json'; 'operators' = 'shift-data\operators.json'; 'config' = 'shift-data\config.json' }
    $need = @($docs.Keys | Where-Object { -not (Test-Path -LiteralPath (Join-Path $dd $docs[$_])) }); $kept = $docs.Count - $need.Count
    if ($need.Count) {   # one request for everything that is missing
      $rows = Get-Api ('/rest/v1/documents?key=in.(' + ($need -join ',') + ')&select=key,value') $tok
      foreach ($r in @($rows)) { if (-not $r -or -not $docs.Contains([string]$r.key)) { continue }; $f = Join-Path $dd $docs[[string]$r.key]; New-Item -ItemType Directory -Force (Split-Path $f) | Out-Null; [IO.File]::WriteAllText($f, ($r.value | ConvertTo-Json -Depth 30), (New-Object Text.UTF8Encoding($false))); $got++ }
    }    $o = $v.old.Trim(); $copied = 0
    if ($o) {
      if (-not (Test-Path -LiteralPath $o)) { throw "That folder does not exist on this PC: $o" }
      $pairs = @(@((Join-Path $o 'GoalTracker'), $dd), @((Join-Path $o 'DataForms'), $p.dataForms))
      foreach ($pr in $pairs) { if (Test-Path -LiteralPath $pr[0]) { $n = (& robocopy $pr[0] $pr[1] /E /XC /XN /XO /XF *.html *.cmd *.ps1 feed-log.txt /NFL /NDL /NJH /NJS /NP | Out-Null); $copied++ } }
      $snap = Join-Path $o 'ErpSnapshot\erp-profiles.json'; if ((Test-Path -LiteralPath $snap) -and -not (Test-Path -LiteralPath $p.snapshot)) { New-Item -ItemType Directory -Force (Split-Path $p.snapshot) | Out-Null; Copy-Item -LiteralPath $snap -Destination $p.snapshot; $copied++ }
    }
    if ([string]$v.erplogin -eq 'Yes') {
      $erp = Join-Path $env:LOCALAPPDATA 'FpErp\connection.xml'
      if (-not (Test-Path $erp)) { throw "There is no saved ERP login to copy at $erp" }
      if (-not (Test-Path (ErpFile))) { New-Item -ItemType Directory -Force (Split-Path (ErpFile)) | Out-Null; Copy-Item $erp (ErpFile); $copied++ }
    }
    "Restored $got file(s) from the service, kept $kept that were already here" + $(if ($o -or $copied) { ", copied $copied leftover part(s)" + $(if ($o) { " from $o" } else { '' }) } else { '' }) + '.' }
}
function OpsFile { $p = ReadPlant; if (-not $p) { return $null }; Join-Path $p.dataDir 'shift-data\operators.json' }
function ReadOps { $f = OpsFile; if ($f -and (Test-Path -LiteralPath $f)) { try { return (Get-Content -LiteralPath $f -Raw | ConvertFrom-Json) } catch { } }; return $null }
function HasAdmin { $o = ReadOps; if (-not $o -or -not $o.operators) { return $false }; foreach ($k in $o.operators.PSObject.Properties.Name) { $x = $o.operators.$k; if ($x.role -eq 'supervisor' -and $x.pin) { return $true } }; $false }
$Steps['siteadmin'] = @{
  title = 'Add the first site administrator'
  help = "Every site starts with nobody on its people list. This adds the first supervisor: a badge number, a name and a PIN (4 to 8 digits). With a supervisor and PIN in place, the shift sheet's People tab asks for that PIN, and this person adds everyone else there. The PIN is saved only as a scrambled value, never as typed. Safe to repeat: it adds or replaces this one person and keeps everyone else."
  fields = { @(@{ name = 'id'; label = 'Badge number (digits you will scan or type)'; value = '' }, @{ name = 'name'; label = 'Name'; value = '' }, @{ name = 'pin'; label = 'PIN (4 to 8 digits)'; secret = $true; value = '' }) }
  confirmIf = { HasAdmin }
  confirmText = 'This site already has a supervisor with a PIN. Add another one?'
  check = { if (-not (ReadPlant)) { return $null }; HasAdmin }
  run = { param($v)
    if (-not (ReadPlant)) { throw 'Do the plant settings step first.' }
    $id = ([string]$v.id).Trim() -replace '^FP', ''; $nm = ([string]$v.name).Trim(); $pin = ([string]$v.pin).Trim()
    if (-not $id -or $id -notmatch '^[A-Za-z0-9._-]+$') { throw 'Type a badge number (letters, digits, dot, dash only).' }
    if (-not $nm) { throw 'Type the name.' }
    if ($pin -notmatch '^\d{4,8}$') { throw 'The PIN must be 4 to 8 digits.' }
    $salt = -join ((1..8) | ForEach-Object { 'abcdefghijklmnopqrstuvwxyz0123456789'[(Get-Random -Maximum 36)] })
    $hash = ([BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($salt + ':' + $pin))) -replace '-', '').ToLower()
    $ops = [ordered]@{}; $cur = ReadOps; if ($cur -and $cur.operators) { foreach ($k in $cur.operators.PSObject.Properties.Name) { $ops[$k] = $cur.operators.$k } }
    $ops[$id] = [ordered]@{ name = $nm; role = 'supervisor'; pin = [ordered]@{ s = $salt; h = $hash } }
    $f = OpsFile; New-Item -ItemType Directory -Force (Split-Path $f) | Out-Null
    $doc = [ordered]@{ version = 1; saved = (Get-Date -Format 's'); operators = $ops }
    [IO.File]::WriteAllText($f, ($doc | ConvertTo-Json -Depth 8), (New-Object Text.UTF8Encoding($false)))
    "Saved $nm (badge $id) as supervisor. The people list now has $($ops.Count) person(s); the publisher sends it to the service." }
}
$Steps['erp'] = @{
  title = 'Save the ERP login (read-only)'
  help = "Type the SQL Server address EXACTLY as the host PC uses it, including a comma and port number if there is one (on the host PC: Import-Clixml the saved file, or ask whoever manages the ERP). A short name may only work on the PC it was typed on. The feed reads the ERP with a read-only login. It is tested first, then saved encrypted for this Windows user on this PC only (it cannot be read on another PC or by another user). Leave 'Login name' empty to sign in as this Windows account. Trust the certificate only if the test fails with a certificate error."
  fields = { @(@{ name = 'server'; label = 'SQL Server address (name or IP; add ,port if it has one)'; value = '' }, @{ name = 'database'; label = 'Database name'; value = '' }, @{ name = 'login'; label = 'Login name (empty = Windows account)'; value = '' }, @{ name = 'password'; label = 'Password'; secret = $true; value = '' }, @{ name = 'trust'; label = 'Trust the certificate? (y or n)'; value = 'n' }) }
  confirmIf = { Test-Path (ErpFile) }
  confirmText = 'An ERP login is already saved on this PC. Replace it?'
  check = { Test-Path (ErpFile) }
  run = { param($v)
    $server = $v.server.Trim(); if (-not $server) { throw 'Type the SQL Server name.' }
    $win = -not $v.login.Trim(); if (-not $win -and -not $v.password) { throw 'Type the password, or empty the login name to use this Windows account.' }
    $c = [ordered]@{ Server = $server; Database = $v.database.Trim(); Windows = $win; User = $v.login.Trim(); Password = $null; TrustCert = ($v.trust.Trim() -match '^(y|yes)$') }
    if (-not $win) { $c.Password = ConvertTo-SecureString $v.password -AsPlainText -Force }
    if ($v.skiptest -ne '1') {   # prove it works before saving: one tiny read, nothing is written to the ERP
      $b = New-Object System.Data.SqlClient.SqlConnectionStringBuilder; $b['Data Source'] = $server; $b['Connect Timeout'] = 10; $b['Application Name'] = 'FP-Setup'
      if ($c.Database) { $b['Initial Catalog'] = $c.Database }; if ($c.TrustCert) { $b['TrustServerCertificate'] = $true }
      if ($win) { $b['Integrated Security'] = $true } else { $b['User ID'] = $c.User; $b['Password'] = $v.password }
      $cn = New-Object System.Data.SqlClient.SqlConnection($b.ConnectionString)
      try { $cn.Open(); $cm = $cn.CreateCommand(); $cm.CommandText = 'SELECT 1'; [void]$cm.ExecuteScalar() }
      catch { throw ('The ERP did not accept that connection: ' + (($_.Exception.Message -split "`n")[0])) }
      finally { $cn.Dispose() }
    }
    $f = ErpFile; New-Item -ItemType Directory -Force (Split-Path $f) | Out-Null; [PSCustomObject]$c | Export-Clixml -LiteralPath $f
    'Tested and saved for this Windows user: ' + $f }
}
$Steps['snapshot'] = @{
  title = 'Read the profile list from the ERP'
  help = "The feed needs the ERP's profile list (profile numbers, lengths, colours, pieces per rack). This reads it once with the saved read-only ERP login and keeps it in the plant data folder. It only reads; nothing is written to the ERP. If the list is already here (restored from an old folder), this step is done."
  confirmIf = { $p = ReadPlant; $p -and (Test-Path -LiteralPath $p.snapshot) }
  confirmText = 'A profile list is already saved on this PC. Read it again from the ERP and replace it? (The old one is kept as .bak.)'
  fields = { @() }
  check = { $p = ReadPlant; if (-not $p) { return $null }; [bool](Test-Path -LiteralPath $p.snapshot) }
  run = { param($v)
    $p = ReadPlant; if (-not $p) { throw 'Do the plant settings step first.' }
    if (-not (Test-Path (ErpFile))) { throw 'Save the ERP login first.' }
    if ((Split-Path -Leaf $p.snapshot) -ne 'erp-profiles.json') { throw 'The profile list file must be called erp-profiles.json (plant settings step).' }
    $a = @('-OutDir', (Split-Path -Parent $p.snapshot)); if (Test-Path -LiteralPath $p.snapshot) { $a += '-Force' }
    RunScript (Join-Path $script:Root 'tools\Export-Profiles.ps1') $a; 'Profile list saved: ' + $p.snapshot }
}
$Steps['feed'] = @{
  title = 'Start the ERP feed'
  help = 'Builds the small feed program on this PC with the C# compiler that already ships with Windows (nothing is downloaded), then installs the background tasks that run it every 10 seconds and restart it if it stops. If the program cannot be built, the slower PowerShell feed is used instead. Windows-user only; no administrator rights. Replaces an existing feed task on this PC.'
  confirm = $true
  fields = { @() }
  check = { (TaskHere 'FP Tracker Feed - at sign-in') -and (Test-Path (Join-Path $script:Root 'feed\FpTrackerFeed.exe')) }
  run = { param($v)
    Need-AlwaysOn; $f = Join-Path $script:Root 'feed\Install-TrackerFeed.ps1'; if (-not (Test-Path (PlantFile))) { throw 'Do the plant settings step first.' }
    Get-CimInstance Win32_Process | Where-Object { $_.Name -eq 'FpTrackerFeed.exe' -or ($_.Name -eq 'powershell.exe' -and $_.CommandLine -match 'Update-Trackers\.ps1' -and $_.CommandLine -match '-Watch') } | ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force } catch { } }   # never two feeds at once
    $exe = Join-Path $script:Root 'feed\FpTrackerFeed.exe'; $useExe = $false
    try { RunScript (Join-Path $script:Root 'feed\csharp\build.ps1') @(); $useExe = Test-Path $exe } catch { Log ('The feed program could not be built (' + $_.Exception.Message + '): using the PowerShell feed instead.') }
    RunScript $f $(if ($useExe) { @('-UseExe') } else { @() })
    if (BackupOnly) { Hold-HostTasks; return 'Feed installed and left OFF: this is a backup host. It starts only if the main host goes quiet.' }
    Start-ScheduledTask -TaskName 'FP Tracker Feed - at sign-in'
    $(if ($useExe) { 'Feed program built and started.' } else { 'PowerShell feed started (the program could not be built).' }) }
}
$Steps['publisher'] = @{
  title = 'Start the publisher'
  help = 'Installs the quiet background task that copies the plant data to the service (and scanner pictures if they are on this PC). Replaces an existing publisher task on this PC.'
  confirm = $true
  fields = { @() }
  check = { TaskHere 'FP Publisher' }
  run = { param($v) Need-AlwaysOn; $p = ReadPlant; if (-not $p) { throw 'Do the plant settings step first.' }; RunScript (Join-Path $script:Root 'tools\Install-Publisher.ps1') @('-From', $p.dataDir, '-To', $script:Root); if (BackupOnly) { Hold-HostTasks; return 'Publisher installed and left OFF: this is a backup host. It starts only if the main host goes quiet.' }; 'Publisher installed.' }
}
function OutboxDir { Join-Path $script:Root 'ScannerOutbox' }
function ScanDir { Join-Path $script:Root 'scanner' }
$Steps['scannercopier'] = @{
  title = 'Install the scan copier on this PC'
  help = "Installs the scan copier (fp-scan-copy.exe) in the scanner folder inside the install folder and sets it up from scratch: it watches the scanner software's picture folder, copies each finished picture (.png, .tls) and the measurement CSVs to a local outbox folder, ignores everything that was already there (no backlog), and starts by itself at sign-in and restarts itself if it stops. It only ever copies; it never changes or deletes the scanner software's files. Replaces any older copier set up on this PC. No administrator rights."
  confirm = $true
  fields = { @(@{ name = 'source'; label = "Scanner software's picture folder"; value = 'C:\Users\Public\DOC\Samples'; browse = 'folder' }, @{ name = 'mdb'; label = "Scanner software's database file"; value = 'C:\Users\Public\DOC\DOC.mdb'; browse = 'file'; filter = 'Access database (*.mdb;*.accdb)|*.mdb;*.accdb|All files|*.*' }, @{ name = 'start'; label = 'Export measurements from (date)'; value = (Get-Date).AddDays(-3).ToString('yyyy-MM-dd') }) }
  check = { if (ScanSkip 'scannercopier') { return $null }; $ini = Join-Path (ScanDir) 'fp-scan-copy.ini'; (Test-Path (Join-Path (ScanDir) 'fp-scan-copy.exe')) -and (Test-Path $ini) -and ((Get-Content -LiteralPath $ini -Raw) -match [regex]::Escape('dest=' + (OutboxDir))) -and (Test-Path (Join-Path (ScanDir) 'state\baseline.txt')) -and (TaskExists 'FP Scan Copier - at sign-in') }
  run = { param($v) if (ScanSkip 'scannercopier') { return 'Not needed on this PC: the step "Choose how this PC scans" says it scans with Scan Watch only. Nothing was changed.' };
    $d = ScanDir; $exe = Join-Path $d 'fp-scan-copy.exe'; if (-not (Test-Path $exe)) { throw 'The scanner folder is not in the install folder yet. Do the first step again (from the newest download).' }
    $src = $v.source.Trim().TrimEnd('\'); $mdb = $v.mdb.Trim(); $from = $v.start.Trim()
    if (-not (Test-Path -LiteralPath $src)) { throw "The scanner software's picture folder was not found: $src. Press Browse and pick the folder the scanner software saves its pictures in." }
    if (-not (Test-Path -LiteralPath $mdb)) { throw "The scanner software's database file was not found: $mdb. Press Browse and pick the scanner software's database file." }
    if ($from -notmatch '^\d{4}-\d{2}-\d{2}$') { throw 'Type the export date as year-month-day, for example 2026-12-09.' }
    Get-Process -Name 'fp-scan-copy', 'fp-scan-copy-BACKGROUND-TEST' -ErrorAction SilentlyContinue | ForEach-Object { try { Stop-Process -Id $_.Id -Force } catch { } }   # never two copiers at once
    $out = OutboxDir; $state = Join-Path $d 'state'; New-Item -ItemType Directory -Force $out, $state | Out-Null
    $ini = @('; written by Setup: scan copier settings', ('source=' + $src), ('dest=' + $out), 'extensions=png,tls', 'stable_seconds=60', 'interval_seconds=60', ('mdb=' + $mdb), ('export_start=' + $from), 'export_interval_minutes=15', ('csv_dest=' + $out), ('state=' + $state))
    Set-Content -LiteralPath (Join-Path $d 'fp-scan-copy.ini') -Value $ini -Encoding ASCII
    $p = Start-Process -FilePath $exe -ArgumentList '--init' -WorkingDirectory $d -WindowStyle Hidden -Wait -PassThru
    if (-not (Test-Path (Join-Path $state 'baseline.txt'))) { throw ('The copier could not set its starting point (exit code ' + $p.ExitCode + '). Look in ' + (Join-Path $state 'log.txt') + '.') }
    RunScript (Join-Path $d 'Install-Autostart.ps1') @()
    Start-ScheduledTask -TaskName 'FP Scan Copier - at sign-in'
    'Scan copier installed and started. Files already in ' + $src + ' are ignored; new ones are copied to ' + $out + '. Its notes are in ' + $state + '.' }
}
$Steps['scannerupload'] = @{
  title = 'Send scanner files to the cloud'
  help = 'Installs the quiet background task that sends each finished picture and CSV from the local folder to the cloud (the raw .tls files stay here), and reports whether the copier is healthy. Starts at sign-in; no administrator rights.'
  confirm = $true
  fields = { @() }
  check = { if (ScanSkip 'scannerupload') { return $null }; TaskHere 'FP Scanner Upload' }
  run = { param($v) if (ScanSkip 'scannerupload') { return 'Not needed on this PC: the step "Choose how this PC scans" says it scans with Scan Watch only. Nothing was changed.' };
    $tools = Join-Path $script:Root 'tools'; $f = Join-Path $tools 'Upload-Scanner.ps1'; if (-not (Test-Path $f)) { throw 'tools\Upload-Scanner.ps1 was not found. Do the first step again.' }
    New-Item -ItemType Directory -Force (OutboxDir) | Out-Null
    $arg = '--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' + $f + '" -Source "' + (OutboxDir) + '" -Loop -Seconds 30'
    $action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument $arg
    $t1 = New-ScheduledTaskTrigger -AtLogOn -User "$($env:USERDOMAIN)\$($env:USERNAME)"
    $t2 = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration (New-TimeSpan -Days 3650)
    $set = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    $prin = New-ScheduledTaskPrincipal -UserId "$($env:USERDOMAIN)\$($env:USERNAME)" -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName 'FP Scanner Upload' -Action $action -Trigger @($t1, $t2) -Settings $set -Principal $prin -Force | Out-Null
    Start-ScheduledTask -TaskName 'FP Scanner Upload'; 'Uploader installed and started. Log: ' + (Join-Path $script:Root 'config\upload-scanner-log.txt') }
}
function MsDir { Join-Path $script:Root 'multiscan' }
function MsIniValue($key) { $f = Join-Path (MsDir) 'multiscan.ini'; if (Test-Path -LiteralPath $f) { foreach ($l in Get-Content -LiteralPath $f) { if ($l -match ('^\s*' + $key + '\s*=\s*(.+?)\s*$')) { return $matches[1] } } }; '' }
function MsLooksLikeJson($f) { try { $t = [IO.File]::ReadAllText($f).Trim(); ($t.Length -gt 2) -and $t.StartsWith('{') -and $t.EndsWith('}') } catch { $false } }
$Steps['multiscan'] = @{
  title = 'Set up scanning for Scan Watch'
  help = "The scanning half of Scan Watch (the tab 'New scan'). It separates the samples on one scan, names each from the profile library and compares it with its drawing. A page plus a small helper that only listens on this PC. This step starts a quiet background task that fetches the profile library and the people list from the server and sends Multiscan's readings to it (the release never carries part drawings), points Multiscan at the scan copier's outbox for the history, and puts a ""Multiscan"" icon on the desktop. Safe to repeat."
  fields = { @(@{ name = 'library'; label = 'Optional start library: folder with outlines.json and parts.json (empty = get it from the server)'; value = ''; browse = 'folder' }, @{ name = 'alias'; label = 'Names that differ between the library and the scanner software (library:scanner, comma separated; empty = none)'; value = (MsIniValue 'alias') }) }
  check = { if (ScanSkip 'multiscan') { return $null }; $d = MsDir; (Test-Path (Join-Path $d 'index.html')) -and (Test-Path (Join-Path $d 'library\outlines.json')) -and (Test-Path (Join-Path $d 'library\parts.json')) -and (Test-Path (Join-Path $d 'multiscan.ini')) -and (SwLnkHere) -and (TaskHere 'FP Multiscan Sync') }
  run = { param($v) if (ScanSkip 'multiscan') { return 'Not needed on this PC: the step "Choose how this PC scans" says it uses the scanner''s own software only. Nothing was changed.' };
    $d = MsDir; if (-not (Test-Path (Join-Path $d 'Multiscan-Server.ps1'))) { throw 'The Multiscan folder is not in the install folder yet. Do the first step again (from the newest download).' }
    $sync = Join-Path (Join-Path $script:Root 'tools') 'Sync-Multiscan.ps1'; if (-not (Test-Path $sync)) { throw 'tools\Sync-Multiscan.ps1 was not found. Do the first step again (from the newest download).' }
    $lib = Join-Path $d 'library'; $from = ([string]$v.library).Trim().TrimEnd('\'); $alias = ([string]$v.alias).Trim()
    if ($alias) { foreach ($pair in ($alias -split ',')) { if ($pair.Trim() -notmatch '^[^:,]+:[^:,]+$') { throw "Each name pair must look like library:scanner (for example 818:818B). Check: $pair" } } }   # before anything is copied
    if ($from) {   # a start library by hand: check both files first, copy only when both are fine (the server's copy replaces it when it is newer)
      foreach ($n in 'outlines.json', 'parts.json') { $f = Join-Path $from $n; if (-not (Test-Path -LiteralPath $f)) { throw "$n was not found in $from." }; if (-not (MsLooksLikeJson $f)) { throw "$n in $from does not look like a library file." } }
      New-Item -ItemType Directory -Force $lib | Out-Null; foreach ($n in 'outlines.json', 'parts.json') { Copy-Item -LiteralPath (Join-Path $from $n) -Destination (Join-Path $lib $n) -Force }
    }
    $ini = Join-Path $d 'multiscan.ini'; $keep = @(); if (Test-Path -LiteralPath $ini) { foreach ($l in Get-Content -LiteralPath $ini) { if ($l -match '^\s*(\w+)\s*=' -and $matches[1].ToLower() -notin 'feed', 'alias', 'people') { $keep += $l } } }
    # where the scanner's own reading files are on this PC: the scan copier's outbox when the copier is set up here (its settings file exists; the program file alone is in every install),
    # else the folder the scanner sync keeps (hub), else the reading files other PCs sent, fetched by the Scan Watch sync
    $hasCopier = Test-Path (Join-Path (ScanDir) 'fp-scan-copy.ini'); $feedDir = if ($hasCopier) { OutboxDir } elseif (TaskHere 'FP Scanner Sync') { Join-Path $script:Root 'Scanner' } else { Join-Path $d 'scans\remote' }
    $out = @('; written by Setup: Multiscan settings (other lines you added are kept)', ('feed=' + $feedDir), ('people=' + (Join-Path $d 'people'))); if ($alias) { $out += ('alias=' + $alias) }; $out += $keep
    Set-Content -LiteralPath $ini -Value $out -Encoding ASCII
    $arg = '--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' + $sync + '" -Root "' + $script:Root + '" -Loop -Seconds 60'
    $action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument $arg
    $t1 = New-ScheduledTaskTrigger -AtLogOn -User "$($env:USERDOMAIN)\$($env:USERNAME)"
    $t2 = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration (New-TimeSpan -Days 3650)
    $set = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    $prin = New-ScheduledTaskPrincipal -UserId "$($env:USERDOMAIN)\$($env:USERNAME)" -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName 'FP Multiscan Sync' -Action $action -Trigger @($t1, $t2) -Settings $set -Principal $prin -Force | Out-Null
    Make-SwLnk
    try { Start-Process -FilePath 'powershell.exe' -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "' + $sync + '" -Root "' + $script:Root + '" -Once') -WindowStyle Hidden -Wait } catch { }   # one pass now, so the library arrives before the first use
    $log = Join-Path $script:Root 'config\multiscan-sync-log.txt'; $last = ''; if (Test-Path $log) { $last = (Get-Content -LiteralPath $log -Tail 3) -join ' | ' }
    Start-ScheduledTask -TaskName 'FP Multiscan Sync'
    if (-not ((Test-Path (Join-Path $lib 'outlines.json')) -and (Test-Path (Join-Path $lib 'parts.json')))) { throw ('Scanning is set up, but there is no library yet: it is not on the server (publish it from the host, see multiscan\README.md) and none was given here. The background task keeps asking and fetches it by itself. Last notes: ' + $last) }
    'Scanning for Scan Watch is set up: the library and people list come from the server (kept fresh by the background task "FP Multiscan Sync"), readings go back to it, history is read from ' + $feedDir + ', desktop icon "Scan Watch" made. Open it from the icon and pick the tab "New scan". Notes: ' + (Join-Path $script:Root 'config\multiscan-sync-log.txt') }
}
$Steps['scannersync'] = @{
  title = 'Copy the scanner pictures here'
  help = 'Keeps a local folder of the scanner pictures and CSVs, up to date in the background, so ScanQC can open it without the scanner PC. Open the Scanner folder inside the install folder in ScanQC.'
  confirm = $true
  fields = { @() }
  check = { TaskHere 'FP Scanner Sync' }
  run = { param($v) RunScript (Join-Path $script:Root 'tools\Install-ScannerSync.ps1') @('-To', $script:Root, '-Dest', (Join-Path $script:Root 'Scanner')); 'Scanner sync installed.' }
}

$Steps['standby'] = @{
  title = 'Watch the host (backup)'
  help = "Installs a quiet background watcher. Every 20 seconds it asks the service whether the main host is alive. While it is, this PC does nothing: the ERP feed and the publisher stay installed but switched off. If the main host is silent for 5 minutes, the service hands this PC the host work and the watcher switches the feed and publisher on; the second the main host reports in again, the watcher switches them off. This PC needs the same ERP and plant settings as the host (the steps above). Needs the service to have 0009_host_lease.sql; until then the watcher just waits."
  confirm = $true
  fields = { @() }
  check = { TaskHere 'FP Host Lease' }
  run = { param($v)
    Need-AlwaysOn; $f = Join-Path $script:Root 'tools\Host-Lease.ps1'; if (-not (Test-Path $f)) { throw 'tools\Host-Lease.ps1 was not found. Do the first step again (from the newest download).' }
    Hold-HostTasks
    $arg = '--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' + $f + '" -Root "' + $script:Root + '"'
    $action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument $arg
    $t1 = New-ScheduledTaskTrigger -AtLogOn -User "$($env:USERDOMAIN)\$($env:USERNAME)"
    $t2 = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 5) -RepetitionDuration (New-TimeSpan -Days 3650)
    $set = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    $prin = New-ScheduledTaskPrincipal -UserId "$($env:USERDOMAIN)\$($env:USERNAME)" -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName 'FP Host Lease' -Action $action -Trigger @($t1, $t2) -Settings $set -Principal $prin -Force | Out-Null
    Start-ScheduledTask -TaskName 'FP Host Lease'; 'Backup watcher installed and started. Its notes: ' + (Join-Path $script:Root 'config\host-lease-log.txt') }
}
$Steps['autoupdate'] = @{
  title = 'Update this PC by itself at night'
  help = "Once an update is approved for all PCs (Manage > Roll out on the host), this PC installs exactly that version by itself. Otherwise, every day at the time you choose this PC looks for a newer release. If there is one it is downloaded, checked, installed over this PC's programs and the background programs are restarted (a few seconds). Sign-in, settings and data are never touched. If the PC is off at that time it runs the next time it is on. Choose 'Do not update by itself' to switch it off again. Needs no administrator rights."
  confirm = $true
  fields = { @(@{ name = 'when'; label = 'Time of day'; choices = @('03:30', '02:00', '04:30', '23:30', 'Do not update by itself'); value = '03:30' }) }
  check = { TaskHere 'FP Auto Update' }
  run = { param($v)
    $c = [string]$v.when
    if ($c -like 'Do not*') { foreach ($un in 'FP Auto Update', 'FP Update Policy') { if (TaskExists $un) { Unregister-ScheduledTask -TaskName $un -Confirm:$false } }; return 'Automatic update is off. Use the Manage tab (Update now) when you want a newer version.' }
    $f = Join-Path $script:Root 'Setup.ps1'; if (-not (Test-Path $f)) { throw 'Setup.ps1 was not found in the install folder. Do the first step again.' }
    $at = [datetime]::ParseExact($c, 'HH:mm', [Globalization.CultureInfo]::InvariantCulture)
    $arg = '--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' + $f + '" -Root "' + $script:Root + '" -AutoUpdate'
    $action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument $arg
    $trg = New-ScheduledTaskTrigger -Daily -At $at
    $set = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 1) -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    $prin = New-ScheduledTaskPrincipal -UserId "$($env:USERDOMAIN)\$($env:USERNAME)" -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName 'FP Auto Update' -Action $action -Trigger $trg -Settings $set -Principal $prin -Force | Out-Null
    Ensure-PolicyTask
    "Every day at $c this PC checks for a newer release and installs it; every 10 minutes it also asks the service whether an update was approved for all PCs (and installs only that version, or nothing while updates are on hold). What it does is written to " + (Join-Path $script:Root 'config\setup-log.txt') + '.' }
}
# ---------------- rollout: the service holds ONE shared setting ("release-policy"); every PC pulls it and updates itself when told ----------------
# The setting is written from the Config window of a host or hub PC (Manage > Roll out). A PC installs ONLY the version named in it (never a newer one),
# after checking the file's SHA-256 against the setting. 'hold' stops everyone. 'only' limits it to named PCs (a first group). With no setting at all,
# a PC behaves as before (the nightly task installs the newest published release).
function DevLogin { try { $c = ReadCfg; if (-not $c.email) { return $null }; $tk = SignIn $c.email $c.password; return [pscustomobject]@{ cfg = $c; tok = $tk } } catch { return $null } }
function Get-ReleasePolicy($tok) {   # $null = the service holds no policy; throws when the service cannot be reached
  $r = $null
  try { $r = @(Get-Api '/rest/v1/documents?key=eq.release-policy&select=value' $tok | ForEach-Object { $_ }) }
  catch { $c = 0; try { $c = [int]$_.Exception.Response.StatusCode } catch { }; if ($c -in 400, 403, 404) { return $null }; throw }
  if ($r.Count) { return $r[0].value }
  $null
}
function ServerNowUtc($tok) { try { $r = Post-Rpc 'fp_now' '{}' $tok; if ($r.ms) { return [DateTimeOffset]::FromUnixTimeMilliseconds([int64]$r.ms).UtcDateTime } } catch { }; (Get-Date).ToUniversalTime() }
function InWindow($win, [datetime]$local) {   # a window "22:00" to "05:00" (may cross midnight); null/empty = any time
  if (-not $win -or -not $win.from -or -not $win.to) { return $true }
  try { $a = [timespan]::Parse([string]$win.from); $b = [timespan]::Parse([string]$win.to) } catch { return $true }
  $t = $local.TimeOfDay; if ($a -le $b) { return ($t -ge $a -and $t -lt $b) } else { return ($t -ge $a -or $t -lt $b) }
}
function Policy-Decision($pol, [string]$term, [string]$installed, [datetime]$nowUtc, [string]$role, [bool]$leaseMine, [datetime]$nowLocal) {
  $nowUtc = $nowUtc.ToUniversalTime()   # a time of either kind is read correctly
  # Answers what THIS PC should do about the policy. action: none | hold | current | wait | update. role: 'backup' | 'host' | ''
  if (-not $pol) { return @{ action = 'none'; why = 'no rollout policy on the service' } }
  if ($pol.hold) { return @{ action = 'hold'; why = 'updates are on hold' } }
  $ver = [string]$pol.version; $sha = [string]$pol.sha256
  if (-not $ver -or $sha -notmatch '^[0-9a-fA-F]{64}$') { return @{ action = 'hold'; why = 'the rollout policy is incomplete, so nothing is installed' } }
  $v = $null; try { $v = [version]$ver } catch { return @{ action = 'hold'; why = 'the approved version is not understood' } }
  if ($v -le [version]$installed) { return @{ action = 'current'; why = "on the approved version ($ver) or newer" } }
  $only = @($pol.only | Where-Object { $_ })
  if ($only.Count -and -not ($only | Where-Object { ([string]$_).Trim().ToLower() -eq $term.Trim().ToLower() })) { return @{ action = 'wait'; why = "approved $ver for a first group; this PC is not in it yet" } }
  $nb = 0; try { $nb = [int64]$pol.notBeforeMs } catch { }
  if ($nb -gt 0 -and $nowUtc -lt [DateTimeOffset]::FromUnixTimeMilliseconds($nb).UtcDateTime) { return @{ action = 'wait'; why = "approved $ver, waiting for its start time" } }
  if (-not (InWindow $pol.window $nowLocal)) { return @{ action = 'wait'; why = "approved $ver, waiting for the update window ($($pol.window.from) to $($pol.window.to))" } }
  $at = 0; try { $at = [int64]$pol.atMs } catch { }
  $delay = 0; if ($role -eq 'backup') { $delay = 10 } elseif ($role -eq 'host') { $delay = 25 }   # the main host and its backup never update at the same moment
  if ($delay -gt 0 -and $at -gt 0) { $mins = ($nowUtc - [DateTimeOffset]::FromUnixTimeMilliseconds($at).UtcDateTime).TotalMinutes; if ($mins -lt $delay) { return @{ action = 'wait'; why = "approved $ver; a $role PC waits $delay minutes so the plant is never without a host" } } }
  if ($role -eq 'backup' -and $leaseMine) { return @{ action = 'wait'; why = "approved $ver; this backup is doing the host work right now" } }
  return @{ action = 'update'; why = "approved $ver, installed $installed" }
}
function Fetch-Release($ver, $sha) {   # downloads the named release, checks it against the SHA-256 from the policy, unpacks it; returns the new Setup.ps1 (throws with the reason when anything is wrong)
  if (-not $RelBase) { throw 'This PC has no release address (config\update-url.txt is empty).' }
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $tmp = Join-Path $env:TEMP ('FormPlatformUpdate-' + $ver); if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }; New-Item -ItemType Directory -Force $tmp | Out-Null
  $zf = Join-Path $tmp 'update.zip'; Invoke-WebRequest -Uri ($RelBase + '/FormlauncherApps-' + $ver + '.zip') -OutFile $zf -UseBasicParsing -TimeoutSec 180
  if ((Get-FileHash $zf -Algorithm SHA256).Hash -ne ([string]$sha).ToUpper()) { throw "The downloaded file for $ver does not match the approved checksum, so it was NOT installed." }
  Expand-Archive -LiteralPath $zf -DestinationPath (Join-Path $tmp 'apps') -Force
  $new = Join-Path $tmp 'apps\Setup.ps1'; if (-not (Test-Path $new)) { throw "The release $ver has no Setup.ps1." }
  $got = (Get-Content (Join-Path (Split-Path -Parent $new) 'VERSION') -Raw).Trim(); if ($got -ne $ver) { throw "The file says it is version $got, not the approved $ver, so it was NOT installed." }
  $new
}
function Report-Update($dev, [string]$state, [string]$note, [string]$approved) {   # tells the service this PC's version and update state (a heartbeat row "<pc>/config"); only when it changed or every 30 minutes
  try {
    if (-not $dev) { return }
    $sf = Join-Path $script:Root 'config\update-state.json'; $prev = $null; try { $prev = Get-Content $sf -Raw | ConvertFrom-Json } catch { }
    $inst = InstalledVersion; $sig = "$inst|$state|$approved"
    if ($prev -and $prev.sig -eq $sig -and ((Get-Date) - [datetime]$prev.at).TotalMinutes -lt 30) { return }
    $term = ([string]$dev.cfg.term).ToLower(); if (-not $term) { $term = ([string]$env:COMPUTERNAME).ToLower() }
    $st = [ordered]@{ program = 'config'; version = $inst; approved = $approved; state = $state; note = $note; roles = [string]$script:KindKey; pc = [string]$env:COMPUTERNAME }
    $body = @{ term = ($term + '/config'); at = (ServerNowUtc $dev.tok).ToString('o'); version = $inst; status = $st } | ConvertTo-Json -Depth 5 -Compress
    [void](Invoke-RestMethod -Uri ($Url + '/rest/v1/heartbeats') -Method POST -Headers @{ apikey = $Key; Authorization = "Bearer $($dev.tok)"; Prefer = 'resolution=merge-duplicates,return=minimal' } -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json' -TimeoutSec 30)
    (@{ sig = $sig; at = (Get-Date).ToString('s') } | ConvertTo-Json -Compress) | Set-Content -LiteralPath $sf -Encoding ASCII
  } catch { }
}
function Ensure-PolicyTask {   # the second update task: every 10 minutes it asks the service whether an update has been approved (a few hundred bytes); exists only when this PC updates itself
  try {
    if (-not (TaskExists 'FP Auto Update')) { return }
    $f = Join-Path $script:Root 'Setup.ps1'; if (-not (Test-Path $f)) { return }
    if (TaskExists 'FP Update Policy') {   # already there: leave it, unless it points at some other folder (then it is re-made to point here)
      $cur = ''; try { $cur = (@((Get-ScheduledTask -TaskName 'FP Update Policy' -ErrorAction Stop).Actions) | ForEach-Object { [string]$_.Arguments }) -join ' ' } catch { }
      if ($cur -like ('*"' + $f + '"*')) { return }
    }
    $arg = '--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File "' + $f + '" -Root "' + $script:Root + '" -AutoUpdate -PolicyOnly'
    $action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument $arg
    $trg = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(2) -RepetitionInterval (New-TimeSpan -Minutes 10) -RepetitionDuration (New-TimeSpan -Days 3650)
    $set = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 1) -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    $prin = New-ScheduledTaskPrincipal -UserId "$($env:USERDOMAIN)\$($env:USERNAME)" -LogonType Interactive -RunLevel Limited
    Register-ScheduledTask -TaskName 'FP Update Policy' -Action $action -Trigger $trg -Settings $set -Principal $prin -Force | Out-Null
  } catch { }
}
function RoleNote { if (BackupOnly) { 'backup' } elseif ($script:KindInfo -and ($script:KindInfo.Keys -contains 'host')) { 'host' } else { '' } }

# ---------------- plan mode (no window) ----------------
function StateOf($id) { try { $r = & $Steps[$id].check; if ($null -eq $r) { 'n/a' } elseif ($r) { 'done' } else { 'todo' } } catch { 'todo' } }
if ($Plan) {
  $ki = $null; try { $ki = Get-Kind $Kind } catch { }; if (-not $ki) { Write-Host ('Roles (join with +, for example hub+host): ' + ($Roles.Keys -join ', ')); return }
  $script:KindInfo = $ki; $script:KindKey = $ki.Key; $script:LinkNames = @()
  Write-Host $ki.name; foreach ($id in $ki.steps) { Write-Host ('  [{0}] {1}' -f (StateOf $id), $Steps[$id].title) }; return
}

if ($Do) {   # run one step without the window (for checking and automation): -Kind host -Do plant -ValuesJson '{"dataDir":"..."}'
  $script:KindInfo = Get-Kind $Kind; $script:KindKey = $(if ($script:KindInfo) { $script:KindInfo.Key } else { '' }); $script:LinkNames = @(); $vals = @{}; ($(if (Test-Path -LiteralPath $ValuesJson) { Get-Content -LiteralPath $ValuesJson -Raw } else { $ValuesJson }) | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $vals[$_.Name] = [string]$_.Value }
  $res = & $Steps[$Do].run $vals; Write-Host $res; Write-Host ('state now: ' + (StateOf $Do)); return}

# ---------------- the window ----------------
# One copy of this window per Windows user: a second start says so and stops.
$script:Once = $null
if (-not $SelfTest -and -not $AutoUpdate) {
  $made = $false; $script:Once = New-Object System.Threading.Mutex($true, 'Local\FormPlatformConfig', [ref]$made)
  if (-not $made) { [void][Windows.Forms.MessageBox]::Show('The Config window is already open on this PC. Look for it in the taskbar.', 'Form Platform Config'); return }
}
if (-not $SelfTest -and -not $NoUpdate -and -not $AutoUpdate) { $newer = Find-Newer; if ($newer) { if ($script:Once) { try { $script:Once.ReleaseMutex() } catch { } }; Start-Process powershell.exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $newer + '"'), '-Root', ('"' + $script:Root + '"')) | Out-Null; return } }

# ---- what Form Platform runs on a PC (used by the Manage tab) ----
$FpTasks = @('FP Publisher', 'FP Scanner Sync', 'FP Scanner Upload', 'FP Tracker Feed - at sign-in', 'FP Tracker Feed - watchdog', 'FP Scan Copier - at sign-in', 'FP Scan Copier - watchdog', 'FP Host Lease', 'FP Multiscan Sync')
$ProgPat = '-File\s+"?([^"]*\\(Publish-Docs|Sync-Scanner|Sync-Multiscan|Upload-Scanner|Update-Trackers|Watch-WsParts|Host-Lease|FP-Scan-Copier-Guard|FP-Scan-Copier-Window))\.ps1'
function ProgLabel($key) { switch ($key) { 'Publish-Docs' { 'Publisher' } 'Sync-Scanner' { 'Scanner sync' } 'Sync-Multiscan' { 'Multiscan sync' } 'Upload-Scanner' { 'Scanner uploader' } 'Host-Lease' { 'Backup-host watcher' } 'Update-Trackers' { 'ERP feed (PowerShell version)' } 'Watch-WsParts' { 'W/S watcher' } 'FP-Scan-Copier-Guard' { 'Scan copier watchdog' } 'FP-Scan-Copier-Window' { 'Scan copier window' } 'FpTrackerFeed.exe' { 'ERP feed' } 'fp-scan-copy.exe' { 'Scan copier' } default { $key } } }
function Get-FpProgs {   # every Form Platform program running now, from any install folder
  $out = @()
  foreach ($p in (Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)) {
    if ($p.ProcessId -eq $PID) { continue }; $cl = [string]$p.CommandLine; $nm = [string]$p.Name; $key = $null; $path = ''
    if ($nm -eq 'FpTrackerFeed.exe' -or $nm -eq 'fp-scan-copy.exe') { $key = $nm; $path = [string]$p.ExecutablePath }
    elseif (($nm -eq 'powershell.exe' -or $nm -eq 'conhost.exe') -and $cl) { $m = [regex]::Match($cl, $ProgPat); if ($m.Success) { $key = $m.Groups[2].Value; $path = $m.Groups[1].Value + '.ps1' } }
    if ($key) { $out += [pscustomobject]@{ Key = $key; Label = (ProgLabel $key); Id = $p.ProcessId; Name = $nm; Path = $path } }
  }
  $out
}
function Stop-FpProgs { for ($i = 0; $i -lt 3; $i++) { foreach ($p in (Get-FpProgs)) { try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { } }; Start-Sleep -Milliseconds 300 }; @(Get-FpProgs).Count }
function Stop-FpAll {   # switch the background tasks off (so watchdogs cannot restart anything), then stop every program
  $bad = @()
  foreach ($n in $FpTasks) { if (TaskExists $n) { try { Disable-ScheduledTask -TaskName $n -ErrorAction Stop | Out-Null; Stop-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue } catch { $bad += $n } } }
  $left = Stop-FpProgs
  [pscustomobject]@{ Left = $left; Bad = $bad }
}
function Start-FpAll($Only) { $bad = @(); foreach ($n in $FpTasks) { if ($null -ne $Only -and $Only -notcontains $n) { continue }; if (TaskExists $n) { if ((BackupOnly) -and ($HostTasks -contains $n) -and -not (LeaseMine)) { continue }; try { Enable-ScheduledTask -TaskName $n -ErrorAction Stop | Out-Null; Start-ScheduledTask -TaskName $n -ErrorAction Stop } catch { $bad += $n } } }; $bad }
function Restart-List($root, $nowEnabled) {
  # Which background tasks to switch on again after an update. The list is written to config\update-restart.txt BEFORE anything is stopped and removed after the restart.
  # If the note is already there, an earlier update stopped the tasks and never restarted them (it was ended, or two updates overlapped): its list wins,
  # because the tasks' state now ("Disabled") is that update's doing, not anyone's choice. Found 14 Dec 2026 on a scanner PC: uploader left switched off after an update.
  $f = Join-Path $root 'config\update-restart.txt'
  if (Test-Path -LiteralPath $f) { return @(Get-Content -LiteralPath $f | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
  try { Set-Content -LiteralPath $f -Value (@($nowEnabled) -join "`r`n") -Encoding ASCII } catch { }
  @($nowEnabled)
}
function Apply-Update($newSetup) {
  # Installs the release that $newSetup belongs to over this PC's install folder, restarts the background programs and returns a message.
  # Order: stop the programs (so no file is locked and no watchdog restarts anything) > copy the new files > rebuild the feed program only if its source changed > start everything.
  $src = Split-Path -Parent $newSetup; $root = $script:Root; $from = InstalledVersion; $new = (Get-Content (Join-Path $src 'VERSION') -Raw).Trim()
  $feedCs = Join-Path $root 'feed\csharp\FpTrackerFeed.cs'; $csBefore = $(if (Test-Path $feedCs) { (Get-FileHash $feedCs).Hash } else { '' })
  $feedHad = Test-Path (Join-Path $root 'feed\FpTrackerFeed.exe')
  $wasOn = @($FpTasks | Where-Object { TaskExists $_ })
  $wasEnabled = @($wasOn | Where-Object { try { (Get-ScheduledTask -TaskName $_ -ErrorAction Stop).State -ne 'Disabled' } catch { $true } })   # a task someone switched off on purpose stays off after the update
  if (-not $env:FP_TEST_NOSTOP) { $wasEnabled = @(Restart-List $root $wasEnabled); [void](Stop-FpAll) }
  $err = $null; $note = ''
  try {
    $vj = Join-Path $env:TEMP 'fp-update-values.json'; [IO.File]::WriteAllText($vj, (@{ root = $root } | ConvertTo-Json -Compress), (New-Object Text.UTF8Encoding($false)))
    $o = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $newSetup -Root $root -Do folder -ValuesJson $vj 2>&1 | ForEach-Object { "$_" }
    if ($LASTEXITCODE -ne 0) { throw ('The new files could not be copied: ' + (($o | Where-Object { $_.Trim() } | Select-Object -Last 2) -join ' ')) }
    if ((InstalledVersion) -ne $new) { throw 'The copy did not finish (the version file was not updated).' }
    $csAfter = $(if (Test-Path $feedCs) { (Get-FileHash $feedCs).Hash } else { '' })
    if ($feedHad -and $csAfter -ne $csBefore) { try { RunScript (Join-Path $root 'feed\csharp\build.ps1') @(); $note = ' The feed program was rebuilt.' } catch { $note = ' The feed program could not be rebuilt (' + $_.Exception.Message + '): it keeps its old version.' } }
    # make the desktop icon again for the roles this PC has (new icon, new window style, new pages), using the freshly copied Setup
    $kt = ''; try { $kt = [string]((Get-Content (Join-Path $root 'config\setup.json') -Raw | ConvertFrom-Json).kind) } catch { }
    if ($kt) { try { $kk = Get-Kind $kt; if ($kk -and $kk.steps -contains 'shortcut') { $sv = @{}; if (($kk.Keys -contains 'goals') -and ($kk.Keys -contains 'schedule')) { $sv.screenpage = 'goals'; try { $cc = ReadCfg; if ($cc.start -in 'goals', 'schedule') { $sv.screenpage = [string]$cc.start } } catch { } }
        $vj2 = Join-Path $env:TEMP 'fp-update-shortcut.json'; [IO.File]::WriteAllText($vj2, ($sv | ConvertTo-Json -Compress), (New-Object Text.UTF8Encoding($false)))
        $o2 = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Setup.ps1') -Root $root -Kind $kt -Do shortcut -ValuesJson $vj2 2>&1 | ForEach-Object { "$_" }
        if ($LASTEXITCODE -ne 0) { throw (($o2 | Where-Object { $_.Trim() } | Select-Object -Last 1) -join ' ') }; $note += ' Desktop shortcut refreshed.' } } catch { $note += ' The desktop shortcut could not be refreshed (' + $_.Exception.Message + ').' } }
    if ($kt) { foreach ($ic in 'libraryicon', 'scanwatchicon') { try { $kl = Get-Kind $kt; if ($kl -and $kl.steps -contains $ic) { $o3 = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'Setup.ps1') -Root $root -Kind $kt -Do $ic 2>&1 | ForEach-Object { "$_" }; if ($LASTEXITCODE -ne 0) { throw (($o3 | Where-Object { $_.Trim() } | Select-Object -Last 1) -join ' ') } } } catch { $note += ' A desktop icon could not be made (' + $ic + ': ' + $_.Exception.Message + ').' } } }
  } catch { $err = $_.Exception.Message }
  $bad = @(); if (-not $env:FP_TEST_NOSTOP) { $bad = @(Start-FpAll $wasEnabled); Remove-Item -LiteralPath (Join-Path $root 'config\update-restart.txt') -Force -ErrorAction SilentlyContinue }
  if ($err) { Log ('Update failed: ' + $err); throw $err }
  $m = "Updated from $from to $new." + $note + $(if ($wasOn.Count) { ' Background programs restarted.' } else { '' }) + $(if ($bad.Count) { ' Could not restart: ' + ($bad -join ', ') + '.' } else { '' })
  Log $m; $m
}
function Remove-FpTasks { $bad = @(); [void](Stop-FpAll); foreach ($n in $FpTasks) { if (TaskExists $n) { try { Unregister-ScheduledTask -TaskName $n -Confirm:$false -ErrorAction Stop } catch { $bad += $n } } }; $bad }
if ($AutoUpdate) {   # started by the tasks 'FP Auto Update' (nightly) and 'FP Update Policy' (every 10 minutes): no window
  $am = New-Object System.Threading.Mutex($false, 'Local\FormPlatformAutoUpdate'); if (-not $am.WaitOne(0)) { return }
  try {
    # an update that was ended before it restarted the background programs left its note behind: finish its job (15 minutes' grace, in case an update from the Config window is still copying)
    $rf = Join-Path $script:Root 'config\update-restart.txt'
    if ((Test-Path -LiteralPath $rf) -and ((Get-Date) - (Get-Item -LiteralPath $rf).LastWriteTime).TotalMinutes -gt 15) { $rl = @(Restart-List $script:Root @()); $rb = @(Start-FpAll $rl); Remove-Item -LiteralPath $rf -Force -ErrorAction SilentlyContinue; Log ('An earlier update never restarted the background programs; started now: ' + ($rl -join ', ') + $(if ($rb.Count) { '. Could not start: ' + ($rb -join ', ') } else { '' }) + '.') }
    $kt = ''; try { $kt = [string]((Get-Content (Join-Path $script:Root 'config\setup.json') -Raw | ConvertFrom-Json).kind) } catch { }
    if ($kt) { try { $script:KindInfo = Get-Kind $kt; $script:KindKey = $script:KindInfo.Key } catch { } }
    $inst = InstalledVersion; $dev = DevLogin; $pol = $null; $reach = $true
    if (-not $dev) { if (-not $PolicyOnly) { Log 'Automatic update: this PC could not sign in to the service, so the approved version is not known and no update was attempted. (Config, Update now, still works.)' }; return }   # the hold must hold: a PC that cannot read the rollout never installs on its own
    if ($dev) { try { $pol = Get-ReleasePolicy $dev.tok } catch { $reach = $false } }
    if ($dev -and -not $reach) { if (-not $PolicyOnly) { Log 'Automatic update: the service could not be reached, so no update was attempted.' }; return }
    if (-not $pol) {
      if ($PolicyOnly) { Report-Update $dev 'current' 'no rollout approved yet' ''; return }   # no policy on the service: the nightly run installs the newest release as before (this PC still reports its version)
      $newer = Find-Newer -Force
      if (-not $newer) { Log ('Automatic update: version ' + $inst + ' is the newest (or the release site could not be reached).'); Report-Update $dev 'current' 'newest published' '' }
      else { Log 'Automatic update: a newer release was found; installing it.'; [void](Apply-Update $newer); Report-Update $dev 'updated' ('from ' + $inst) '' }
    } else {
      $d = Policy-Decision $pol ([string]$dev.cfg.term) $inst (ServerNowUtc $dev.tok) (RoleNote) (LeaseMine) (Get-Date)
      $ap = [string]$pol.version
      switch ($d.action) {
        'update' {
          Log ('Rollout: ' + $d.why + '; installing.')
          try { $new = Fetch-Release $ap ([string]$pol.sha256); [void](Apply-Update $new); Report-Update $dev 'updated' ('from ' + $inst) $ap }
          catch { Log ('Rollout: update to ' + $ap + ' failed: ' + $_.Exception.Message); Report-Update $dev 'failed' ([string]$_.Exception.Message).Substring(0, [Math]::Min(120, ([string]$_.Exception.Message).Length)) $ap }
        }
        'wait' { Report-Update $dev 'waiting' $d.why $ap }
        'hold' { Report-Update $dev 'held' $d.why $ap }
        default { Report-Update $dev 'current' $d.why $ap }
      }
    }
    if (-not $PolicyOnly) { Ensure-PolicyTask }
  } catch { Log ('Automatic update failed: ' + $_.Exception.Message) } finally { try { $am.ReleaseMutex() } catch { } }
  return
}# ---- roles added or removed later: what is installed here that the ticked roles no longer need ----
$Owned = [ordered]@{
  feed          = @{ label = 'ERP feed';         tasks = @('FP Tracker Feed - at sign-in', 'FP Tracker Feed - watchdog'); progs = @('FpTrackerFeed.exe', 'Update-Trackers', 'Watch-WsParts') }
  publisher     = @{ label = 'publisher';        tasks = @('FP Publisher');                                              progs = @('Publish-Docs') }
  scannersync   = @{ label = 'scanner sync';     tasks = @('FP Scanner Sync');                                           progs = @('Sync-Scanner') }
  scannerupload = @{ label = 'scanner uploader'; tasks = @('FP Scanner Upload');                                         progs = @('Upload-Scanner') }
  standby       = @{ label = 'backup-host watcher'; tasks = @('FP Host Lease');                                       progs = @('Host-Lease') }
  autoupdate    = @{ label = 'nightly update';   tasks = @('FP Auto Update', 'FP Update Policy');                                          progs = @() }
  multiscan     = @{ label = 'Multiscan sync';   tasks = @('FP Multiscan Sync');                                         progs = @('Sync-Multiscan') }
  scannercopier = @{ label = 'scan copier';      tasks = @('FP Scan Copier - at sign-in', 'FP Scan Copier - watchdog');  progs = @('fp-scan-copy.exe', 'FP-Scan-Copier-Guard', 'FP-Scan-Copier-Window') }
}
function Get-Orphans {
  $o = @(); if (-not $script:KindInfo -or -not $script:KindInfo.acct.Count) { return $o }
  foreach ($id in $Owned.Keys) {
    if (($script:KindInfo.steps -contains $id) -and -not (ScanSkip $id)) { continue }
    $has = $false; foreach ($tn in $Owned[$id].tasks) { if (TaskExists $tn) { $has = $true } }
    if (-not $has) { foreach ($p in @(Get-FpProgs)) { if ($Owned[$id].progs -contains $p.Key) { $has = $true } } }
    if ($has) { $o += $id }
  }
  if ($script:KindInfo.steps -notcontains 'shortcut') { $l = Join-Path (DeskDir) 'Form Platform.lnk'; if (Test-Path $l) { try { if ((New-Object -ComObject WScript.Shell).CreateShortcut($l).Arguments -like ('*' + (RootUrl) + '*')) { $o += 'shortcut' } } catch { } } }
  if ($script:KindInfo.steps -notcontains 'libraryicon' -and (LibLnkHere)) { $o += 'libraryicon' }
  if ($script:KindInfo.steps -notcontains 'scanwatchicon' -and (SwLnkHere)) { $o += 'scanwatchicon' }
  $o
}
function Orphan-Label($id) { if ($id -eq 'shortcut') { 'desktop icon' } elseif ($id -eq 'libraryicon') { 'Library desktop icon' } elseif ($id -eq 'scanwatchicon') { 'Scan Watch desktop icon' } else { $Owned[$id].label } }
function Remove-Orphans($ids) {   # stops and removes only those pieces; programs, data and the sign-in stay
  $bad = @()
  foreach ($id in $ids) {
    if ($id -eq 'shortcut') { Remove-Item (Join-Path (DeskDir) 'Form Platform.lnk') -Force -ErrorAction SilentlyContinue; continue }
    if ($id -eq 'libraryicon') { Remove-Item (LibLnk) -Force -ErrorAction SilentlyContinue; continue }
    if ($id -eq 'scanwatchicon') { Remove-Item (SwLnk) -Force -ErrorAction SilentlyContinue; continue }
    foreach ($tn in $Owned[$id].tasks) { if (TaskExists $tn) { try { Disable-ScheduledTask -TaskName $tn -ErrorAction Stop | Out-Null; Stop-ScheduledTask -TaskName $tn -ErrorAction SilentlyContinue; Unregister-ScheduledTask -TaskName $tn -Confirm:$false -ErrorAction Stop } catch { $bad += $tn } } }
    for ($i = 0; $i -lt 3; $i++) { foreach ($p in @(Get-FpProgs)) { if ($Owned[$id].progs -contains $p.Key) { try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { } } }; Start-Sleep -Milliseconds 300 }
  }
  $bad
}

# ---- the window: top bar (what is this PC), then two tabs ----
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$wa = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$form = New-Object Windows.Forms.Form; $form.Text = $($iv = InstalledVersion; $mv = MyVersion; if ($iv -eq '0.0.0') { 'Form Platform Config  -  version ' + $mv + ' (not installed on this PC yet)' } elseif ($mv -ne '?' -and [version]$mv -gt [version]$iv) { 'Form Platform Config  -  installed version ' + $iv + ' (version ' + $mv + ' is ready: Manage > Update now)' } else { 'Form Platform Config  -  version ' + $iv }); $form.StartPosition = 'CenterScreen'; $form.Font = New-Object Drawing.Font('Segoe UI', 10)
try { $icoFile = Join-Path $script:Root 'pages\assets\bavarian-icon.ico'; if (Test-Path $icoFile) { $form.Icon = New-Object Drawing.Icon($icoFile) } } catch { }
$form.Size = New-Object Drawing.Size([Math]::Min(1120, $wa.Width - 20), [Math]::Min(780, $wa.Height - 20)); $form.MinimumSize = New-Object Drawing.Size([Math]::Min(900, $wa.Width - 20), [Math]::Min(560, $wa.Height - 20))
$top = New-Object Windows.Forms.FlowLayoutPanel; $top.Dock = 'Top'; $top.AutoSize = $true; $top.AutoSizeMode = 'GrowAndShrink'; $top.Padding = New-Object Windows.Forms.Padding(8, 8, 8, 4); $top.WrapContents = $true; $form.Controls.Add($top)
$lb = New-Object Windows.Forms.Label; $lb.Text = 'What does this PC do? Tick every role:'; $lb.AutoSize = $true; $lb.Margin = New-Object Windows.Forms.Padding(0, 6, 8, 0); $top.Controls.Add($lb)
$script:roleBoxes = [ordered]@{}; $script:loadingRoles = $true
foreach ($rk in $Roles.Keys) { $c = New-Object Windows.Forms.CheckBox; $c.Text = $Roles[$rk].short; $c.AutoSize = $true; $c.Margin = New-Object Windows.Forms.Padding(0, 4, 14, 0); $c.Tag = $rk; $top.Controls.Add($c); $script:roleBoxes[$rk] = $c; $tip = New-Object Windows.Forms.ToolTip; $tip.SetToolTip($c, $Roles[$rk].name) }

$btnAll = New-Object Windows.Forms.Button; $btnAll.Text = 'Re-check all'; $btnAll.AutoSize = $true; $btnAll.AutoSizeMode = 'GrowAndShrink'; $top.Controls.Add($btnAll)
$tabs = New-Object Windows.Forms.TabControl; $tabs.Dock = 'Fill'; $form.Controls.Add($tabs); $tabs.BringToFront()
$tpSetup = New-Object Windows.Forms.TabPage; $tpSetup.Text = 'Setup'; $tabs.TabPages.Add($tpSetup)
$tpManage = New-Object Windows.Forms.TabPage; $tpManage.Text = 'Manage'; $tabs.TabPages.Add($tpManage)

# ---- Setup tab: the steps on the left, the chosen step on the right ----
$split = New-Object Windows.Forms.SplitContainer; $split.Dock = 'Fill'; $tpSetup.Controls.Add($split)
$tree = New-Object Windows.Forms.TreeView; $tree.Dock = 'Fill'; $tree.HideSelection = $false; $tree.FullRowSelect = $true; $tree.ItemHeight = 28; $tree.ShowLines = $true; $tree.ShowNodeToolTips = $true; $split.Panel1.Controls.Add($tree)
$tlp = New-Object Windows.Forms.TableLayoutPanel; $tlp.Dock = 'Fill'; $tlp.ColumnCount = 1; $tlp.RowCount = 6; $tlp.Padding = New-Object Windows.Forms.Padding(12, 8, 12, 8); [void]$tlp.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 100)))
foreach ($rs in @(@('AutoSize', 0), @('AutoSize', 0), @('Percent', 100), @('AutoSize', 0), @('AutoSize', 0), @('Absolute', 130))) { [void]$tlp.RowStyles.Add((New-Object Windows.Forms.RowStyle($rs[0], $rs[1]))) }
$split.Panel2.Controls.Add($tlp)
$title = New-Object Windows.Forms.Label; $title.Font = New-Object Drawing.Font('Segoe UI Semibold', 14); $title.AutoSize = $true; $title.Margin = New-Object Windows.Forms.Padding(0, 0, 0, 6); $tlp.Controls.Add($title, 0, 0)
$help = New-Object Windows.Forms.Label; $help.AutoSize = $true; $help.Margin = New-Object Windows.Forms.Padding(0, 0, 0, 8); $tlp.Controls.Add($help, 0, 1)
$fp = New-Object Windows.Forms.Panel; $fp.Dock = 'Fill'; $fp.AutoScroll = $true; $tlp.Controls.Add($fp, 0, 2)
$btn = New-Object Windows.Forms.Button; $btn.Text = 'Do this step'; $btn.AutoSize = $true; $btn.AutoSizeMode = 'GrowAndShrink'; $btn.Padding = New-Object Windows.Forms.Padding(14, 4, 14, 4); $btn.Margin = New-Object Windows.Forms.Padding(0, 6, 0, 6); $tlp.Controls.Add($btn, 0, 3)
$msg = New-Object Windows.Forms.Label; $msg.AutoSize = $true; $msg.Margin = New-Object Windows.Forms.Padding(0, 0, 0, 6); $tlp.Controls.Add($msg, 0, 4)
$log = New-Object Windows.Forms.TextBox; $log.Multiline = $true; $log.ReadOnly = $true; $log.ScrollBars = 'Vertical'; $log.Dock = 'Fill'; $log.BackColor = [Drawing.Color]::White; $tlp.Controls.Add($log, 0, 5); $script:logBox = $log
$script:inputs = @{}; $script:cur = $null; $script:ids = @()
function Fit-Text { $w = [Math]::Max(240, $tlp.ClientSize.Width - $tlp.Padding.Horizontal - 8); foreach ($l in $title, $help, $msg) { $l.MaximumSize = New-Object Drawing.Size($w, 0) } }
$tlp.Add_Resize({ Fit-Text })
$split.Add_SizeChanged({ try { $want = [Math]::Min(480, [Math]::Max(300, [int]($split.Width * 0.38))); if ($split.SplitterDistance -ne $want -and $split.Width -gt ($want + $split.Panel2MinSize + 10)) { $split.SplitterDistance = $want } } catch { } })

function Mark($id) { switch (StateOf $id) { 'done' { '[x] ' } 'todo' { '[ ] ' } default { '[-] ' } } }
function Refresh {
  foreach ($n in $tree.Nodes) { $n.Text = (Mark $n.Tag) + $Steps[$n.Tag].title; $n.ToolTipText = $Steps[$n.Tag].title; $s = StateOf $n.Tag; $n.ForeColor = switch ($s) { 'done' { [Drawing.Color]::SeaGreen } 'todo' { [Drawing.Color]::Black } default { [Drawing.Color]::Gray } } }
}
function Show-Step($id) {
  $script:cur = $id; $st = $Steps[$id]; $title.Text = $st.title; $help.Text = $st.help; $msg.Text = ''; $fp.Controls.Clear(); $script:inputs = @{}; Fit-Text
  $g = New-Object Windows.Forms.TableLayoutPanel; $g.Dock = 'Top'; $g.AutoSize = $true; $g.AutoSizeMode = 'GrowAndShrink'; $g.ColumnCount = 3
  [void]$g.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('AutoSize'))); [void]$g.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 100))); [void]$g.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('AutoSize')))
  $r = 0
  foreach ($f in @(& $st.fields)) {
    $l = New-Object Windows.Forms.Label; $l.Text = $f.label; $l.AutoSize = $true; $l.MaximumSize = New-Object Drawing.Size(300, 0); $l.Anchor = 'Left'; $l.Margin = New-Object Windows.Forms.Padding(0, 6, 12, 6); $g.Controls.Add($l, 0, $r)
    if ($f.choices) { $t = New-Object Windows.Forms.ComboBox; $t.DropDownStyle = 'DropDownList'; foreach ($ch in $f.choices) { [void]$t.Items.Add($ch) }; $t.SelectedItem = [string]$f.value } else { $t = New-Object Windows.Forms.TextBox; $t.Text = [string]$f.value }
    if ($f.secret) { $t.UseSystemPasswordChar = $true }; $t.Anchor = 'Left,Right'; $t.Margin = New-Object Windows.Forms.Padding(0, 4, 0, 4); $g.Controls.Add($t, 1, $r)
    if ($f.browse) {   # a Browse... button next to the box: pick a folder or a file instead of typing the path
      $b = New-Object Windows.Forms.Button; $b.Text = 'Browse...'; $b.AutoSize = $true; $b.AutoSizeMode = 'GrowAndShrink'; $b.Margin = New-Object Windows.Forms.Padding(6, 2, 0, 2)
      $kind = $f.browse; $filter = $(if ($f.filter) { $f.filter } else { 'All files|*.*' }); $tb = $t
      $b.Add_Click({
        if ($kind -eq 'folder') { $dlg = New-Object Windows.Forms.FolderBrowserDialog; if ($tb.Text -and (Test-Path -LiteralPath $tb.Text)) { $dlg.SelectedPath = $tb.Text }; if ($dlg.ShowDialog() -eq 'OK') { $tb.Text = $dlg.SelectedPath } }
        else { $dlg = New-Object Windows.Forms.OpenFileDialog; $dlg.Filter = $filter; if ($tb.Text -and (Test-Path -LiteralPath $tb.Text)) { $dlg.FileName = $tb.Text }; if ($dlg.ShowDialog() -eq 'OK') { $tb.Text = $dlg.FileName } }
      }.GetNewClosure()); $g.Controls.Add($b, 2, $r)
    }
    $script:inputs[$f.name] = $t; $r++
  }
  $fp.Controls.Add($g)
  $btn.Text = if ((StateOf $id) -eq 'done') { 'Do this step again' } else { 'Do this step' }
}
function Rebuild {
  $ticked = @($script:roleBoxes.Keys | Where-Object { $script:roleBoxes[$_].Checked }); $ki = Get-Kind $ticked; $script:KindInfo = $ki; $script:KindKey = $(if ($ki) { $ki.Key } else { '' }); $script:LinkNames = @()
  $script:cur = $null; $tree.Nodes.Clear(); $fp.Controls.Clear(); $btn.Visible = [bool]$ki; $msg.Text = ''
  if (-not $ki) { $title.Text = 'Tick what this PC does'; $help.Text = 'Tick every role this PC has (above). The steps for all of them appear here, with no step repeated. For example a PC that is the host and the hub: tick both.'; return }
  if (-not $ki.acct.Count -and ($ki.Keys -contains 'host') -and ($ki.Keys -contains 'backup')) { $title.Text = 'Host or backup host, not both'; $help.Text = 'A site has one main host. Every other PC that should be able to take over is a backup host. Untick one of the two.'; return }
  if (-not $ki.acct.Count) { $title.Text = 'These roles cannot share a PC'; $help.Text = 'A PC signs in with ONE account, and these roles need different kinds of account (for example a line terminal and a hub). Untick one of them.'; return }
  $key = $ki.Key
  try { New-Item -ItemType Directory -Force (Join-Path $script:Root 'config') | Out-Null; Set-Content -LiteralPath (Join-Path $script:Root 'config\setup.json') -Value (@{ kind = $key } | ConvertTo-Json -Compress) } catch { }
  foreach ($id in $ki.steps) { $n = $tree.Nodes.Add($Steps[$id].title); $n.Tag = $id }
  Refresh; if ($tree.Nodes.Count) { $tree.SelectedNode = $tree.Nodes[0] }
}
foreach ($c in $script:roleBoxes.Values) { $c.Add_CheckedChanged({ if (-not $script:loadingRoles) { Rebuild; try { if ($tabs.SelectedTab -eq $tpManage) { Fill-Running } } catch { } } }) }
$tree.Add_AfterSelect({ if ($tree.SelectedNode) { try { Show-Step $tree.SelectedNode.Tag } catch { $msg.ForeColor = [Drawing.Color]::Firebrick; $msg.Text = 'This step could not be shown: ' + $_.Exception.Message } } })
$btnAll.Add_Click({ Refresh; if ($script:cur) { Show-Step $script:cur }; if ($tabs.SelectedTab -eq $tpManage) { Fill-Running } })
$btn.Add_Click({
  $id = $script:cur; if (-not $id) { return }; $st = $Steps[$id]
  if ($st.confirmIf -and (& $st.confirmIf) -and ([Windows.Forms.MessageBox]::Show($st.confirmText, $st.title, 'YesNo', 'Question') -ne 'Yes')) { return }
  if ($st.confirm -and ([Windows.Forms.MessageBox]::Show($st.help + "`r`n`r`nGo ahead?", $st.title, 'YesNo', 'Question') -ne 'Yes')) { return }
  $v = @{}; foreach ($k in $script:inputs.Keys) { $v[$k] = $script:inputs[$k].Text }
  $script:busy = $true; $form.Cursor = 'WaitCursor'; $btn.Enabled = $false; $msg.ForeColor = [Drawing.Color]::Black; $msg.Text = 'Working...'; [Windows.Forms.Application]::DoEvents()
  try {
    $res = & $st.run $v; $msg.ForeColor = [Drawing.Color]::SeaGreen; $msg.Text = [string]$res; Log ($st.title + ': ' + $res)
    Refresh
    $next = $tree.Nodes | Where-Object { (StateOf $_.Tag) -eq 'todo' } | Select-Object -First 1; if ($next) { $tree.SelectedNode = $next } else { Show-Step $id }; $msg.ForeColor = [Drawing.Color]::SeaGreen; $msg.Text = [string]$res
  } catch { $msg.ForeColor = [Drawing.Color]::Firebrick; $msg.Text = $_.Exception.Message; Log ($st.title + ' - problem: ' + $_.Exception.Message) }
  finally { $script:busy = $false; $form.Cursor = 'Default'; $btn.Enabled = $true }
})

# ---- Manage tab: what is running, what is healthy, and the stop / start / remove controls ----
$mt = New-Object Windows.Forms.TableLayoutPanel; $mt.Dock = 'Fill'; $mt.ColumnCount = 1; $mt.RowCount = 6; $mt.Padding = New-Object Windows.Forms.Padding(10, 8, 10, 8); [void]$mt.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 100)))
foreach ($rs in @(@('AutoSize', 0), @('AutoSize', 0), @('Percent', 55), @('AutoSize', 0), @('Percent', 45), @('AutoSize', 0))) { [void]$mt.RowStyles.Add((New-Object Windows.Forms.RowStyle($rs[0], $rs[1]))) }
$tpManage.Controls.Add($mt)
$mb = New-Object Windows.Forms.FlowLayoutPanel; $mb.AutoSize = $true; $mb.AutoSizeMode = 'GrowAndShrink'; $mb.WrapContents = $true; $mb.Dock = 'Top'; $mt.Controls.Add($mb, 0, 0)
function New-Btn($text) { $b = New-Object Windows.Forms.Button; $b.Text = $text; $b.AutoSize = $true; $b.AutoSizeMode = 'GrowAndShrink'; $b.Margin = New-Object Windows.Forms.Padding(0, 0, 8, 6); $mb.Controls.Add($b); $b }
$bRefresh = New-Btn 'Refresh'; $bUpdate = New-Btn 'Update now'; $bUpdate.Padding = New-Object Windows.Forms.Padding(0, 0, 10, 0); $bRoll = New-Btn 'Roll out...'; $bRoll.Visible = $false; $bStop = New-Btn 'Stop everything'; $bStart = New-Btn 'Start everything'; $bClean = New-Btn 'Remove unused'; $bClean.Visible = $false; $bRemove = New-Btn 'Remove background tasks'; $bFolder = New-Btn 'Open install folder'; $bLogs = New-Btn 'Open logs folder'
$mSum = New-Object Windows.Forms.Label; $mSum.AutoSize = $true; $mSum.Font = New-Object Drawing.Font('Segoe UI Semibold', 11); $mSum.Margin = New-Object Windows.Forms.Padding(0, 2, 0, 4); $mt.Controls.Add($mSum, 0, 1)
function New-List($cols) { $l = New-Object Windows.Forms.ListView; $l.View = 'Details'; $l.FullRowSelect = $true; $l.GridLines = $true; $l.HideSelection = $false; $l.Dock = 'Fill'; $l.MultiSelect = $false; $l.ShowItemToolTips = $true; foreach ($c in $cols) { [void]$l.Columns.Add($c[0], $c[1]) }; $l }
$lvRun = New-List @(@('What', 230), @('Kind', 80), @('State', 150), @('Details', 400)); $mt.Controls.Add($lvRun, 0, 2)
$hCap = New-Object Windows.Forms.Label; $hCap.Text = 'Health'; $hCap.AutoSize = $true; $hCap.Font = New-Object Drawing.Font('Segoe UI Semibold', 11); $hCap.Margin = New-Object Windows.Forms.Padding(0, 8, 0, 4); $mt.Controls.Add($hCap, 0, 3)
$lvHealth = New-List @(@('Check', 230), @('Result', 560)); $mt.Controls.Add($lvHealth, 0, 4)
$mMsg = New-Object Windows.Forms.Label; $mMsg.AutoSize = $true; $mMsg.Margin = New-Object Windows.Forms.Padding(0, 6, 0, 0); $mt.Controls.Add($mMsg, 0, 5)
function Fit-Cols { foreach ($lv in $lvRun, $lvHealth) { $sum = 0; for ($i = 0; $i -lt $lv.Columns.Count - 1; $i++) { $sum += $lv.Columns[$i].Width }; $lv.Columns[$lv.Columns.Count - 1].Width = [Math]::Max(160, $lv.ClientSize.Width - $sum - 4) } }
$mt.Add_Resize({ Fit-Cols; $mMsg.MaximumSize = New-Object Drawing.Size([Math]::Max(240, $mt.ClientSize.Width - 30), 0) })
function Short($s, $n) { $s = [string]$s; if ($s.Length -gt $n) { $s.Substring(0, $n - 3) + '...' } else { $s } }
function Add-Row($lv, $cells, $color) { $it = New-Object Windows.Forms.ListViewItem((Short $cells[0] 40)); for ($i = 1; $i -lt $cells.Count; $i++) { [void]$it.SubItems.Add((Short $cells[$i] 78)) }; $it.ToolTipText = (($cells | ForEach-Object { [string]$_ }) -join "  |  "); if ($color) { $it.ForeColor = $color }; [void]$lv.Items.Add($it) }
function Fill-Running {
  $bRoll.Visible = [bool]($script:KindInfo -and (($script:KindInfo.Keys -contains 'host') -or ($script:KindInfo.Keys -contains 'hub') -or ($script:KindInfo.Keys -contains 'backup')))
  $lvRun.BeginUpdate(); $lvRun.Items.Clear(); $nTask = 0; $nRun = 0; $dups = 0
  foreach ($n in $FpTasks) { $t = Get-ScheduledTask -TaskName $n -ErrorAction SilentlyContinue; if (-not $t) { continue }; $nTask++
    $i = Get-ScheduledTaskInfo -TaskName $n -ErrorAction SilentlyContinue; $det = ''; if ($i -and $i.LastRunTime -and $i.LastRunTime.Year -gt 2000) { $det = 'last started ' + $i.LastRunTime.ToString('g') + $(if ($i.LastTaskResult -notin 0, 267009, 267011, 2147946720) { ' (result ' + $i.LastTaskResult + ')' } else { '' }) }
    $col = switch ([string]$t.State) { 'Disabled' { [Drawing.Color]::Gray } 'Running' { [Drawing.Color]::SeaGreen } default { [Drawing.Color]::Black } }
    Add-Row $lvRun @($n, 'Task', [string]$t.State, $det) $col }
  $progs = @(Get-FpProgs | Where-Object { $_.Name -ne 'conhost.exe' }); $groups = $progs | Group-Object Label
  foreach ($gr in $groups) { foreach ($p in $gr.Group) { $nRun++; $dup = $gr.Count -gt 1; if ($dup) { $dups++ }; $old = ($p.Path -and -not $p.Path.StartsWith($script:Root, 'OrdinalIgnoreCase'))
    $state = 'Running (pid ' + $p.Id + ')' + $(if ($dup) { '  - DUPLICATE' } else { '' }); $det = $p.Path + $(if ($old) { '   (from an OLD install folder)' } else { '' })
    Add-Row $lvRun @($p.Label, 'Program', $state, $det) $(if ($dup) { [Drawing.Color]::Firebrick } elseif ($old) { [Drawing.Color]::DarkOrange } else { [Drawing.Color]::SeaGreen }) } }
  $lvRun.EndUpdate(); Fit-Cols
  if (-not $nTask -and -not $nRun) { $mSum.ForeColor = [Drawing.Color]::Gray; $mSum.Text = 'Nothing from Form Platform is scheduled or running on this PC.' }
  else { $mSum.ForeColor = $(if ($dups) { [Drawing.Color]::Firebrick } else { [Drawing.Color]::Black }); $mSum.Text = "$nTask background task(s), $nRun program(s) running" + $(if ($dups) { "  -  $dups DUPLICATE(S): use Stop everything, then Start everything" } else { '' }) }
  $script:orphans = @(Get-Orphans); $bClean.Visible = ($script:orphans.Count -gt 0)
  if ($script:orphans.Count) { $names = ($script:orphans | ForEach-Object { Orphan-Label $_ }) -join ', '; $bClean.Text = 'Remove unused ('  + $names + ')'; $mSum.Text += '   |   not needed by the ticked roles: ' + $names }
}
function AgeAt($d, $now) { $s = [int]($now - $d).TotalSeconds; if ($s -lt 90) { $s = [Math]::Max(0, $s); "$s s ago" } elseif ($s -lt 5400) { "$([int]($s / 60)) min ago" } elseif ($s -lt 172800) { "$([int]($s / 3600)) h ago" } else { "$([int]($s / 86400)) days ago" } }
function Age($d) { $s = [int]((Get-Date) - $d).TotalSeconds; if ($s -lt 90) { "$s s ago" } elseif ($s -lt 5400) { "$([int]($s / 60)) min ago" } elseif ($s -lt 172800) { "$([int]($s / 3600)) h ago" } else { "$([int]($s / 86400)) days ago" } }
function LastLog($f) { if (Test-Path -LiteralPath $f) { $l = Get-Content -LiteralPath $f -Tail 1 -ErrorAction SilentlyContinue; if ($l -and $l -match '^(\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d)') { return [pscustomobject]@{ At = [datetime]$matches[1]; Text = ($l -replace '^\S+\s+', '') } } }; $null }
function Trace($m) { if ($env:FP_TRACE) { Add-Content -LiteralPath $env:FP_TRACE -Value ((Get-Date -Format 'HH:mm:ss.fff') + '  ' + $m) } }
function Fill-Health {
  $lvHealth.BeginUpdate(); $lvHealth.Items.Clear(); $ok = [Drawing.Color]::SeaGreen; $bad = [Drawing.Color]::Firebrick; $warn = [Drawing.Color]::DarkOrange; $gray = [Drawing.Color]::Gray
  $cfg = Join-Path $script:Root 'config'
  Trace 'health: version'
  # version
  try { $mine = InstalledVersion; if ($mine -eq '0.0.0') { $mine = MyVersion }; $latest = ''; try { $txt = (Invoke-WebRequest -Uri ($RelBase + '/LATEST.txt') -UseBasicParsing -TimeoutSec 6).Content; if ($txt -is [byte[]]) { $txt = [Text.Encoding]::UTF8.GetString($txt) }; $latest = [regex]::Match($txt, 'version\s+(\d+\.\d+\.\d+)').Groups[1].Value } catch { }
    if ($latest -and [version]$latest -gt [version]$mine) { Add-Row $lvHealth @('Programs', "version $mine installed; $latest is available (press Update now)") $warn } elseif ($latest) { Add-Row $lvHealth @('Programs', "version $mine (up to date)") $ok } else { Add-Row $lvHealth @('Programs', "version $mine (could not check for a newer one)") $gray } } catch { }
  Trace 'health: service'
  # service
  if (Test-Path (CfgPath)) { try { $c = ReadCfg; $tok = SignIn $c.email $c.password; $role = JwtRole $tok; $site = JwtSite $tok; $r = Get-Api '/rest/v1/documents?key=eq.config&select=key' $tok; Add-Row $lvHealth @('Service connection', "connected as '$($c.term)' (account type $role, site $site)") $ok } catch { Add-Row $lvHealth @('Service connection', $_.Exception.Message) $bad } } else { Add-Row $lvHealth @('Service connection', 'this PC is not signed in yet (Setup tab, sign-in step)') $gray }
  if ((Test-Path (CfgPath)) -and $script:KindInfo -and (($script:KindInfo.Keys -contains 'host') -or ($script:KindInfo.Keys -contains 'backup'))) {
    try { $c = ReadCfg; $tk = SignIn $c.email $c.password; $st = Post-Rpc 'fp_host_state' '{}' $tk
      if ($st.result -eq 'ok') { $col = $(if ($st.active -eq $st.primary -and [int]$st.primarySilentSeconds -lt 120) { $ok } elseif ($st.active -ne $st.primary) { $warn } else { $bad }); Add-Row $lvHealth @('Host lease', "main host: $($st.primary) (reported $($st.primarySilentSeconds) s ago); doing the host work: $($st.active)") $col }
      else { Add-Row $lvHealth @('Host lease', 'no main host recorded yet') $gray } } catch { Add-Row $lvHealth @('Host lease', 'not available (the service has no host-lease functions yet: run 0009_host_lease.sql)') $gray }
    if ($script:KindInfo.Keys -contains 'backup') { try { $ls = Get-Content (Join-Path $cfg 'host-lease.json') -Raw | ConvertFrom-Json; Add-Row $lvHealth @('This backup host', $(if ($ls.mine) { 'DOING the host work now' } else { 'waiting' }) + ': ' + $ls.note) $(if ($ls.mine) { $warn } else { $ok }) } catch { Add-Row $lvHealth @('This backup host', 'the watcher has not reported yet') $gray } }
  }  Trace 'health: feed'
  # feed
  $waiting = ((BackupOnly) -and -not (LeaseMine))
  if ($waiting) { Add-Row $lvHealth @('ERP feed', 'off on purpose: this backup host waits for the main host to go quiet') $gray }
  $p = ReadPlant; if (-not $waiting -and $p -and $p.dataDir) { $fs = Join-Path $p.dataDir 'feed-status.json'; if (Test-Path -LiteralPath $fs) { try { $j = Get-Content -LiteralPath $fs -Raw | ConvertFrom-Json; $at = [datetime]$j.at; $age = ((Get-Date) - $at).TotalSeconds; if ($j.ok -and $age -lt 180) { Add-Row $lvHealth @('ERP feed', "updated $(Age $at), $($j.racks) racks") $ok } elseif ($j.ok) { Add-Row $lvHealth @('ERP feed', "last update $(Age $at): the feed looks stopped") $bad } else { $since = ''; try { if ($j.outageSince) { $since = ", first failed $(Age ([datetime]$j.outageSince))" } } catch { }; if ([string]$j.error -match 'network-related|server was not found|transport-level|TCP Provider|timed out|timeout|actively refused') { Add-Row $lvHealth @('ERP feed', "cannot reach the ERP server (plant network or VPN?)$since") $bad } else { Add-Row $lvHealth @('ERP feed', "last run failed: $($j.error)") $bad } } } catch { Add-Row $lvHealth @('ERP feed', 'status file could not be read') $warn } } else { Add-Row $lvHealth @('ERP feed', 'no status yet (feed not started)') $gray } }
  foreach ($row in @(@('Publisher', 'publish-log.txt', 'FP Publisher'), @('Scanner sync', 'sync-scanner-log.txt', 'FP Scanner Sync'), @('Scanner uploader', 'upload-scanner-log.txt', 'FP Scanner Upload'))) {
    if (-not (TaskExists $row[2])) { continue }; if ($waiting -and $row[2] -eq 'FP Publisher') { Add-Row $lvHealth @($row[0], 'off on purpose: this backup host waits for the main host to go quiet') $gray; continue }; $ll = LastLog (Join-Path $cfg $row[1])
    if ($ll) { $col = $(if (((Get-Date) - $ll.At).TotalMinutes -lt 10) { $ok } else { $bad }); Add-Row $lvHealth @($row[0], ($(if ($ll.Text -like 'checked*') { 'last checked ' } else { 'last activity ' }) + (Age $ll.At) + ': ' + $ll.Text)) $col } else { Add-Row $lvHealth @($row[0], 'no log yet') $gray } }
  Trace 'health: logs done'
  # disk, data, windows
  try { $dr = (Get-PSDrive -Name ($script:Root.Substring(0, 1)) -ErrorAction Stop); $gb = [Math]::Round($dr.Free / 1GB, 1); Add-Row $lvHealth @('Disk space', "$gb GB free on drive $($script:Root.Substring(0, 1)):") $(if ($gb -lt 5) { $bad } elseif ($gb -lt 15) { $warn } else { $ok }) } catch { }
  try { $up = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime; Add-Row $lvHealth @('Windows', "started $(Age $up). Background programs run only while a user is signed in.") $gray } catch { }
  Trace 'health: end'; $lvHealth.EndUpdate(); Fit-Cols
}
function Do-Manage($what) {
  $script:busy = $true; $form.Cursor = 'WaitCursor'; [Windows.Forms.Application]::DoEvents()
  try {
    switch ($what) {
      'stop' { $r = Stop-FpAll; $t = 'Everything is stopped and switched off.'; if ($r.Left) { $t = "$($r.Left) program(s) would not stop." }; if ($r.Bad.Count) { $t += ' Could not switch off (made with higher rights): ' + ($r.Bad -join ', ') + '.' }; $mMsg.Text = $t }
      'start' { $bad = Start-FpAll; $mMsg.Text = $(if ($bad.Count) { 'Started, except: ' + ($bad -join ', ') + ' (made with higher rights).' } else { 'Everything was switched on and started.' }) }
      'remove' { $bad = Remove-FpTasks; $mMsg.Text = $(if ($bad.Count) { 'Removed, except: ' + ($bad -join ', ') + ' (made with higher rights; delete them once in Task Scheduler).' } else { 'The background tasks were removed. The programs and data stay; the Setup tab puts the tasks back.' }) }
    }
    Log ('Manage: ' + $mMsg.Text); Start-Sleep -Milliseconds 800; Fill-Running
  } catch { $mMsg.Text = $_.Exception.Message } finally { $script:busy = $false; $form.Cursor = 'Default' }
}
function Do-Update {   # check for a newer release, ask, install it over this PC's install folder, restart the programs, reopen this window
  $script:busy = $true; $form.Cursor = 'WaitCursor'; $reopen = $false
  try {
    $mMsg.Text = 'Looking for a newer version...'; [Windows.Forms.Application]::DoEvents()
    $inst = InstalledVersion; $newer = $null; $ver = ''; $mine = MyVersion
    if (((Resolve-Path $Zip).Path -ne (Resolve-Path $script:Root).Path) -and $mine -ne '?' -and [version]$mine -gt [version]$inst) { $newer = Join-Path $Zip 'Setup.ps1'; $ver = $mine }   # this window already is the newer copy
    else { $newer = Find-Newer -Force; if ($newer) { $ver = (Get-Content (Join-Path (Split-Path -Parent $newer) 'VERSION') -Raw).Trim() } }
    if (-not $newer) { $mMsg.Text = "This PC is up to date (version $inst). If the internet is down, the check cannot tell."; return }
    $form.Cursor = 'Default'
    if ([Windows.Forms.MessageBox]::Show("Version $ver is ready (this PC has $inst).`r`n`r`nInstall it now? The background programs stop for a minute, the new files are copied over the old ones (your data and sign-in stay), then everything starts again and this window reopens.", 'Update now', 'YesNo', 'Question') -ne 'Yes') { $mMsg.Text = "Version $ver was not installed."; return }
    $form.Cursor = 'WaitCursor'; $mMsg.Text = 'Installing version ' + $ver + '...'; [Windows.Forms.Application]::DoEvents()
    $mMsg.Text = (Apply-Update $newer) + ' Reopening...'; [Windows.Forms.Application]::DoEvents(); $reopen = $true
  } catch { $mMsg.Text = 'Update failed: ' + $_.Exception.Message } finally { $script:busy = $false; $form.Cursor = 'Default' }
  if ($reopen) { if ($script:Once) { try { $script:Once.ReleaseMutex() } catch { } }; Start-Process powershell.exe -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + (Join-Path $script:Root 'Setup.ps1') + '"'), '-Root', ('"' + $script:Root + '"'), '-NoUpdate') | Out-Null; $form.Close() }
}
# an orange dot on "Update now" while a newer version exists (a copy downloaded and waiting, or a newer published release)
$script:updNew = ''
$bUpdate.Add_Paint({ param($s, $e) if ($script:updNew) { $e.Graphics.SmoothingMode = 'AntiAlias'; $e.Graphics.FillEllipse([Drawing.Brushes]::OrangeRed, $s.Width - 13, 3, 10, 10) } })
$tipUpd = New-Object Windows.Forms.ToolTip
function Check-UpdateDot {
  try {
    $inst = InstalledVersion; $mine = MyVersion; $new = ''
    if ($mine -ne '?' -and $inst -ne '0.0.0' -and [version]$mine -gt [version]$inst) { $new = $mine }
    else { $pl = Get-PublishedLatest; if ($pl -and $inst -ne '0.0.0' -and [version]$pl.ver -gt [version]$inst) { $new = $pl.ver } }
    $script:updNew = $new
    $tipUpd.SetToolTip($bUpdate, $(if ($new) { "A newer version ($new) is available; this PC has $inst. Press to install it." } else { "This PC has the newest version ($inst)." }))
    $bUpdate.Invalidate()
  } catch { }
}
$bUpdate.Add_Click({ Do-Update })
# ---- Roll out: approve a version for ALL PCs (they install it by themselves), hold updates, and see who is on which version ----
function Get-PublishedLatest { try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; $tx = (Invoke-WebRequest -Uri ($RelBase + '/LATEST.txt') -UseBasicParsing -TimeoutSec 10).Content; if ($tx -is [byte[]]) { $tx = [Text.Encoding]::UTF8.GetString($tx) }; $v = [regex]::Match($tx, 'version\s+(\d+\.\d+\.\d+)').Groups[1].Value; $s = [regex]::Match($tx, 'sha256\s+([0-9a-fA-F]{64})').Groups[1].Value; if ($v -and $s) { return [pscustomobject]@{ ver = $v; sha = $s.ToLower() } } } catch { }; $null }
function Write-ReleasePolicy($dev, $obj) {
  $val = $obj | ConvertTo-Json -Depth 6 -Compress
  $body = '[{"key":"release-policy","value":' + $val + ',"updated_by":' + (ConvertTo-Json ([string]$dev.cfg.email) -Compress) + '}]'
  [void](Invoke-RestMethod -Uri ($Url + '/rest/v1/documents') -Method POST -Headers @{ apikey = $Key; Authorization = "Bearer $($dev.tok)"; Prefer = 'resolution=merge-duplicates,return=minimal' } -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json' -TimeoutSec 30)
}
function Show-Rollout {
  $dev = DevLogin; if (-not $dev) { [void][Windows.Forms.MessageBox]::Show('Sign this PC in to the service first (Setup tab, sign-in step).', 'Roll out', 'OK', 'Information'); return }
  $role = ''; try { $role = JwtRole $dev.tok } catch { }
  if ($role -notin 'host', 'admin') { [void][Windows.Forms.MessageBox]::Show("Only a host or hub PC (its account type is 'host' or 'admin') can approve updates for all PCs. This PC's account type is '$role'.", 'Roll out', 'OK', 'Information'); return }
  $dlg = New-Object Windows.Forms.Form; $dlg.Text = 'Roll out an update to all PCs'; $dlg.StartPosition = 'CenterParent'; $dlg.Size = New-Object Drawing.Size(820, 560); $dlg.MinimumSize = New-Object Drawing.Size(700, 480); $dlg.Font = New-Object Drawing.Font('Segoe UI', 9.5)
  $tl = New-Object Windows.Forms.TableLayoutPanel; $tl.Dock = 'Fill'; $tl.ColumnCount = 1; $tl.RowCount = 5; $tl.Padding = New-Object Windows.Forms.Padding(10); [void]$tl.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent', 100)))
  foreach ($rs in @(@('AutoSize', 0), @('Percent', 100), @('AutoSize', 0), @('AutoSize', 0), @('AutoSize', 0))) { [void]$tl.RowStyles.Add((New-Object Windows.Forms.RowStyle($rs[0], $rs[1]))) }
  $dlg.Controls.Add($tl)
  $lSum = New-Object Windows.Forms.Label; $lSum.AutoSize = $true; $lSum.Font = New-Object Drawing.Font('Segoe UI Semibold', 10.5); $lSum.Margin = New-Object Windows.Forms.Padding(0, 0, 0, 6); $tl.Controls.Add($lSum, 0, 0)
  $lv = New-Object Windows.Forms.ListView; $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.GridLines = $true; $lv.Dock = 'Fill'; $lv.HideSelection = $false; foreach ($c in @(@('PC', 150), @('Version', 80), @('State', 90), @('Last seen', 100), @('Note', 330))) { [void]$lv.Columns.Add($c[0], $c[1]) }; $tl.Controls.Add($lv, 0, 1)
  $opt = New-Object Windows.Forms.TableLayoutPanel; $opt.AutoSize = $true; $opt.ColumnCount = 4; $opt.Dock = 'Top'; $opt.Margin = New-Object Windows.Forms.Padding(0, 8, 0, 0); $tl.Controls.Add($opt, 0, 2)
  function Lbl($tx) { $l = New-Object Windows.Forms.Label; $l.Text = $tx; $l.AutoSize = $true; $l.Margin = New-Object Windows.Forms.Padding(0, 6, 6, 0); $l }
  $tbOnly = New-Object Windows.Forms.TextBox; $tbOnly.Width = 420; $tbFrom = New-Object Windows.Forms.TextBox; $tbFrom.Width = 60; $tbTo = New-Object Windows.Forms.TextBox; $tbTo.Width = 60
  $opt.Controls.Add((Lbl 'Only these PCs (names, comma separated; empty = every PC)'), 0, 0); $opt.SetColumnSpan($tbOnly, 3); $opt.Controls.Add($tbOnly, 1, 0)
  $opt.Controls.Add((Lbl 'Update window, from (HH:mm)'), 0, 1); $opt.Controls.Add($tbFrom, 1, 1); $opt.Controls.Add((Lbl 'to (HH:mm); both empty = any time'), 2, 1); $opt.Controls.Add($tbTo, 3, 1)
  $bp = New-Object Windows.Forms.FlowLayoutPanel; $bp.AutoSize = $true; $bp.Dock = 'Top'; $bp.Margin = New-Object Windows.Forms.Padding(0, 8, 0, 0); $tl.Controls.Add($bp, 0, 3)
  function RBtn($tx) { $b = New-Object Windows.Forms.Button; $b.Text = $tx; $b.AutoSize = $true; $b.Margin = New-Object Windows.Forms.Padding(0, 0, 8, 0); $bp.Controls.Add($b); $b }
  $bApprove = RBtn 'Approve the newest for all PCs'; $bHold = RBtn 'Hold all updates'; $bFree = RBtn 'Release the hold'; $bRef = RBtn 'Refresh'; $bClose = RBtn 'Close'
  $lMsg = New-Object Windows.Forms.Label; $lMsg.AutoSize = $true; $lMsg.MaximumSize = New-Object Drawing.Size(780, 0); $lMsg.Margin = New-Object Windows.Forms.Padding(0, 8, 0, 0); $tl.Controls.Add($lMsg, 0, 4)
  $state = @{ pol = $null; latest = $null }
  $load = {
    $lv.Items.Clear(); $lMsg.ForeColor = [Drawing.Color]::Black; $srvNow = ServerNowUtc $dev.tok   # every age below is measured on the SERVICE's clock, never this PC's
    try { $state.pol = Get-ReleasePolicy $dev.tok } catch { $state.pol = $null; $lMsg.Text = 'Could not read the rollout setting: ' + $_.Exception.Message }
    $state.latest = Get-PublishedLatest; $p = $state.pol
    $ap = $(if ($p -and $p.version) { [string]$p.version } else { 'nothing approved yet' }); $lt = $(if ($state.latest) { $state.latest.ver } else { 'unknown (could not reach the download site)' })
    $lSum.Text = "Newest published: $lt     Approved for all PCs: $ap" + $(if ($p -and $p.hold) { '     UPDATES ARE ON HOLD' } else { '' })
    $lSum.ForeColor = $(if ($p -and $p.hold) { [Drawing.Color]::Firebrick } else { [Drawing.Color]::Black })
    if ($p) { $tbOnly.Text = (@($p.only | Where-Object { $_ }) -join ', '); $tbFrom.Text = [string]$p.window.from; $tbTo.Text = [string]$p.window.to }
    try {
      $rows = @(Get-Api '/rest/v1/heartbeats?term=like.*%2Fconfig&select=term,at,version,status&order=term.asc' $dev.tok | ForEach-Object { $_ })
      foreach ($r in $rows) {
        $pc = ([string]$r.term) -replace '/config$', ''; $seen = $null; try { $seen = [DateTimeOffset]::Parse([string]$r.at).UtcDateTime } catch { }; $ver = [string]$r.version; $stt = [string]$r.status.state; $note = [string]$r.status.note
        if ($seen -and ($srvNow - $seen).TotalDays -gt 7) { continue }   # retired PCs (nothing for a week) are left out
        $stale = ($seen -and ($srvNow - $seen).TotalHours -gt 36)
        $col = if ($stale) { [Drawing.Color]::Gray } elseif ($stt -eq 'failed') { [Drawing.Color]::Firebrick } elseif ($p -and $p.version -and $ver -and ([version]$ver -ge [version]$p.version)) { [Drawing.Color]::SeaGreen } elseif ($stt -in 'waiting', 'held') { [Drawing.Color]::DarkOrange } else { [Drawing.Color]::Black }
        $it = New-Object Windows.Forms.ListViewItem($pc); [void]$it.SubItems.Add($ver); [void]$it.SubItems.Add($(if ($stale) { 'not seen' } else { $stt })); [void]$it.SubItems.Add($(if ($seen) { AgeAt $seen $srvNow } else { '' })); [void]$it.SubItems.Add($note); $it.ForeColor = $col; $it.ToolTipText = $note; [void]$lv.Items.Add($it)
      }
      if (-not $rows.Count) { $lMsg.Text = 'No PC has reported its version yet. A PC reports after it has been updated to this release and its update task has run once.' } elseif (-not $lMsg.Text) { $lMsg.Text = '' }
    } catch { $lMsg.Text = 'Could not read the PC list: ' + $_.Exception.Message }
  }
  $write = { param($obj, $okText) try { Write-ReleasePolicy $dev $obj; $lMsg.Text = ''; & $load; $lMsg.ForeColor = [Drawing.Color]::SeaGreen; $lMsg.Text = $okText; Log ('Rollout: ' + $okText) } catch { $lMsg.ForeColor = [Drawing.Color]::Firebrick; $lMsg.Text = 'Could not save: ' + $_.Exception.Message } }
  $curOpts = { $o = @($tbOnly.Text -split '[,;]' | ForEach-Object { $_.Trim().ToLower() } | Where-Object { $_ }); $w = $null; if ($tbFrom.Text.Trim() -and $tbTo.Text.Trim()) { foreach ($x in $tbFrom.Text.Trim(), $tbTo.Text.Trim()) { if ($x -notmatch '^\d{1,2}:\d{2}$') { throw 'Type the window times as HH:mm, for example 22:00 and 05:00 (or leave both empty).' } }; $w = @{ from = $tbFrom.Text.Trim(); to = $tbTo.Text.Trim() } }; @{ only = $o; window = $w } }
  $bApprove.Add_Click({
    try { $op = & $curOpts } catch { $lMsg.ForeColor = [Drawing.Color]::Firebrick; $lMsg.Text = $_.Exception.Message; return }
    $lt = $state.latest; if (-not $lt) { $lMsg.ForeColor = [Drawing.Color]::Firebrick; $lMsg.Text = 'The newest release could not be read from the download site, so nothing was approved.'; return }
    $who = $(if ($op.only.Count) { 'only these PCs: ' + ($op.only -join ', ') } else { 'ALL PCs' })
    if ([Windows.Forms.MessageBox]::Show("Approve version $($lt.ver) for $who?`r`n`r`nEach of those PCs installs it by itself within about 10 minutes (the host and the backup host a little later, one after the other), then restarts its background programs for a few seconds. Nothing newer than $($lt.ver) will be installed until you approve it.", 'Approve the update', 'YesNo', 'Question') -ne 'Yes') { return }
    $old = $state.pol; $hold = $false
    & $write @{ version = $lt.ver; sha256 = $lt.sha; atMs = [int64][DateTimeOffset]::new((ServerNowUtc $dev.tok)).ToUnixTimeMilliseconds(); hold = $hold; only = @($op.only); notBeforeMs = $null; window = $op.window; by = [string]$dev.cfg.email } "Approved version $($lt.ver) for $who."
  })
  $bHold.Add_Click({
    $p = $state.pol; if (-not $p -or -not $p.version) { $lMsg.ForeColor = [Drawing.Color]::Firebrick; $lMsg.Text = 'Nothing is approved yet, so there is nothing to hold. Approve a version first (a hold then stops everyone).'; return }
    if ([Windows.Forms.MessageBox]::Show('Put all updates on hold? No PC will install anything (including the nightly update) until you release the hold.', 'Hold all updates', 'YesNo', 'Question') -ne 'Yes') { return }
    & $write @{ version = [string]$p.version; sha256 = [string]$p.sha256; atMs = $p.atMs; hold = $true; only = @($p.only | Where-Object { $_ }); notBeforeMs = $p.notBeforeMs; window = $p.window; by = [string]$dev.cfg.email } 'Updates are on hold.'
  })
  $bFree.Add_Click({
    $p = $state.pol; if (-not $p) { return }
    & $write @{ version = [string]$p.version; sha256 = [string]$p.sha256; atMs = $p.atMs; hold = $false; only = @($p.only | Where-Object { $_ }); notBeforeMs = $p.notBeforeMs; window = $p.window; by = [string]$dev.cfg.email } 'The hold is released.'
  })
  $bRef.Add_Click({ & $load }); $bClose.Add_Click({ $dlg.Close() })
  $dlg.Add_Shown({ & $load }); [void]$dlg.ShowDialog($form)
}
$bRoll.Add_Click({ Show-Rollout })
$bClean.Add_Click({ $names = ($script:orphans | ForEach-Object { Orphan-Label $_ }) -join ', '; if ([Windows.Forms.MessageBox]::Show("The roles ticked at the top no longer need: $names.`r`n`r`nStop and remove them? Your data and sign-in stay, and ticking the role again lets Setup put them back.", 'Remove unused', 'YesNo', 'Question') -eq 'Yes') { $script:busy = $true; $form.Cursor = 'WaitCursor'; try { $bad = @(Remove-Orphans $script:orphans); $mMsg.Text = $(if ($bad.Count) { 'Removed, except: ' + ($bad -join ', ') + ' (made with higher rights; delete them once in Task Scheduler).' } else { 'Removed: ' + $names + '.' }); Log ('Manage: ' + $mMsg.Text); Fill-Running; Refresh } catch { $mMsg.Text = $_.Exception.Message } finally { $script:busy = $false; $form.Cursor = 'Default' } } })
$bRefresh.Add_Click({ $script:busy = $true; $form.Cursor = 'WaitCursor'; [Windows.Forms.Application]::DoEvents(); try { Fill-Running; Fill-Health; Check-UpdateDot } finally { $script:busy = $false; $form.Cursor = 'Default' } })
$bStop.Add_Click({ if ([Windows.Forms.MessageBox]::Show("Stop every Form Platform program on this PC and switch its background tasks off?`r`n`r`nThe screens and the cloud stop getting fresh data until you press Start everything.", 'Stop everything', 'YesNo', 'Warning') -eq 'Yes') { Do-Manage 'stop' } })
$bStart.Add_Click({ Do-Manage 'start' })
$bRemove.Add_Click({ if ([Windows.Forms.MessageBox]::Show("Delete the background tasks (publisher, feed, scanner sync, uploader, scan copier)?`r`n`r`nThe programs and your data stay. The Setup tab puts the tasks back.", 'Remove background tasks', 'YesNo', 'Warning') -eq 'Yes') { Do-Manage 'remove' } })
$bFolder.Add_Click({ Start-Process explorer.exe -ArgumentList ('"' + $script:Root + '"') })
$bLogs.Add_Click({ $d = Join-Path $script:Root 'config'; New-Item -ItemType Directory -Force $d | Out-Null; Start-Process explorer.exe -ArgumentList ('"' + $d + '"') })
$script:healthDone = $false; $script:busy = $false
$tabs.Add_SelectedIndexChanged({ if ($tabs.SelectedTab -eq $tpManage) { $script:busy = $true; $form.Cursor = 'WaitCursor'; [Windows.Forms.Application]::DoEvents(); try { Fill-Running; if (-not $script:healthDone) { Fill-Health; $script:healthDone = $true; Check-UpdateDot } } finally { $script:busy = $false; $form.Cursor = 'Default' } } })
# (no automatic refresh on purpose: a timer inside this window can freeze it; use Refresh)
$form.Add_FormClosed({ if ($script:Once) { try { $script:Once.ReleaseMutex() } catch { } } })
$form.Add_Shown({ try { if (-not $SelfTest -and ((Resolve-Path $Zip).Path -eq (Resolve-Path $script:Root).Path)) { Ensure-PolicyTask; Start-Process powershell.exe -WindowStyle Hidden -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + (Join-Path $script:Root 'Setup.ps1') + '"'), '-Root', ('"' + $script:Root + '"'), '-AutoUpdate', '-PolicyOnly') | Out-Null } } catch { }; Fit-Text; Fit-Cols; try { $split.Panel1MinSize = 240; $split.Panel2MinSize = 360 } catch { }; try { $split.SplitterDistance = [Math]::Min(480, [Math]::Max(300, [int]($split.Width * 0.38))) } catch { } })

# start on the kind this PC was last set up as, or ask
$start = 0; $sf = Join-Path $script:Root 'config\setup.json'
$startKind = $null; try { if ($Kind) { $startKind = Get-Kind $Kind } elseif (Test-Path $sf) { $startKind = Get-Kind ((Get-Content $sf -Raw | ConvertFrom-Json).kind) } } catch { }
if ($startKind) { foreach ($rk in $startKind.Keys) { $script:roleBoxes[$rk].Checked = $true } }
$script:loadingRoles = $false; Rebuild

# ---- layout checks: finds text that does not fit its space (used by -SelfTest, and by me before every release) ----
function Test-Clipping($ctl, $where) {
  $found = @()
  foreach ($c in $ctl.Controls) {
    if (-not $c.Visible) { continue }
    if ($c -is [Windows.Forms.Label] -or $c -is [Windows.Forms.Button]) { if ($c.Text) { $m = [Windows.Forms.TextRenderer]::MeasureText($c.Text, $c.Font, (New-Object Drawing.Size([Math]::Max(10, $c.ClientSize.Width + 12), 0)), ([Windows.Forms.TextFormatFlags]::WordBreak -bor [Windows.Forms.TextFormatFlags]::NoPadding)); if ($m.Height -gt $c.ClientSize.Height + 4) { $found += "$where : '$($c.Text.Substring(0, [Math]::Min(40, $c.Text.Length)))' is cut off (needs $($m.Height) px, has $($c.ClientSize.Height))" } } }
    if ($c -is [Windows.Forms.TreeView]) { foreach ($n in $c.Nodes) { if ($n.Bounds.Right -gt $c.ClientSize.Width - 2) { $found += "$where : step name '$($n.Text.Substring(0, [Math]::Min(40, $n.Text.Length)))' is wider than the list" } } }
    if ($c -is [Windows.Forms.ListView]) { for ($ci = 0; $ci -lt $c.Columns.Count; $ci++) { $w = $c.Columns[$ci].Width; foreach ($it in $c.Items) { $txt = $(if ($ci -eq 0) { $it.Text } else { $it.SubItems[$ci].Text }); $mw = [Windows.Forms.TextRenderer]::MeasureText($txt, $c.Font).Width + 14; if ($mw -gt $w) { $found += "$where : '$($txt.Substring(0, [Math]::Min(40, $txt.Length)))' does not fit its column"; break } } } }
    if ($c.HasChildren) { $found += Test-Clipping $c $where }
  }
  $found
}
function Save-Shot($name) { if ($env:FP_SHOTS) { try { if (-not ([System.Management.Automation.PSTypeName]'FpPrint').Type) { Add-Type -Namespace '' -Name FpPrint -MemberDefinition '[System.Runtime.InteropServices.DllImport("user32.dll")] public static extern bool PrintWindow(System.IntPtr h, System.IntPtr dc, int flags);' }; New-Item -ItemType Directory -Force $env:FP_SHOTS | Out-Null; [Windows.Forms.Application]::DoEvents(); $bm = New-Object Drawing.Bitmap($form.Width, $form.Height); $gr = [Drawing.Graphics]::FromImage($bm); $dc = $gr.GetHdc(); [void][FpPrint]::PrintWindow($form.Handle, $dc, 2); $gr.ReleaseHdc($dc); $gr.Dispose(); $bm.Save((Join-Path $env:FP_SHOTS ($name + '.png'))); $bm.Dispose() } catch { Write-Host ('screenshot failed: ' + $_.Exception.Message) } } }

if ($SelfTest) {
  if ($env:FP_TEST_UPDATE) { try { Write-Host ('update test: ' + (Apply-Update $env:FP_TEST_UPDATE) + '  | installed now ' + (InstalledVersion)) } catch { Write-Host ('update test FAILED: ' + $_.Exception.Message) } }   # checking only: FP_TEST_NOSTOP=1 leaves the real programs alone
  if ($env:FP_TEST_ROLES -ne $null) {   # checking only: re-tick the roles like a person would, print what the window then shows (nothing is removed)
    $script:loadingRoles = $true; foreach ($rk in $script:roleBoxes.Keys) { $script:roleBoxes[$rk].Checked = (@($env:FP_TEST_ROLES -split '[+,]') -contains $rk) }; $script:loadingRoles = $false; Rebuild
    Write-Host ('roles now [' + $env:FP_TEST_ROLES + ']: steps=' + $tree.Nodes.Count + '  title="' + $title.Text + '"  orphans=' + ((@(Get-Orphans) | ForEach-Object { Orphan-Label $_ }) -join ', ') + '  saved=' + (Get-Content (Join-Path $script:Root 'config\setup.json') -Raw).Trim())
  }  Write-Host ('self-test ok: ' + $tree.Nodes.Count + ' steps for ' + $script:KindInfo.name)
  if ($env:FP_SIZE -match '^(\d+)x(\d+)$') { $form.Size = New-Object Drawing.Size([int]$matches[1], [int]$matches[2]) }; $form.Show(); [Windows.Forms.Application]::DoEvents(); Fit-Text; Fit-Cols; try { $split.Panel1MinSize = 240; $split.Panel2MinSize = 360; $split.SplitterDistance = [Math]::Min(480, [Math]::Max(300, [int]($split.Width * 0.38))) } catch { }; [Windows.Forms.Application]::DoEvents(); $problems = @()
  foreach ($n in @($tree.Nodes)) { $tree.SelectedNode = $n; [Windows.Forms.Application]::DoEvents(); $problems += Test-Clipping $form ('Setup / ' + $n.Tag); Save-Shot ('setup-' + $script:KindKey + '-' + $n.Tag) }
  Write-Host 'layout: setup steps checked'; $script:healthDone = $true; $tabs.SelectedTab = $tpManage; Write-Host 'layout: manage tab opened'; [Windows.Forms.Application]::DoEvents(); $sw = [Diagnostics.Stopwatch]::StartNew(); Fill-Health; Check-UpdateDot; Write-Host ('layout: health checks took ' + [int]$sw.Elapsed.TotalSeconds + ' s'); $problems += Test-Clipping $form 'Manage'; Write-Host 'layout: manage checked'; Save-Shot ('manage-' + $script:KindKey); Write-Host 'layout: manage shot saved'; $tabs.SelectedTab = $tpSetup
  $problems = @($problems | Select-Object -Unique); Write-Host ('layout check: ' + $problems.Count + ' problem(s) at ' + $form.Width + 'x' + $form.Height); $problems | ForEach-Object { Write-Host ('  ' + $_) }
  if (Test-Path (CfgPath)) {   # press the real button on the connection check, to prove the click handler works
    $vn = $tree.Nodes | Where-Object { $_.Tag -eq 'verify' } | Select-Object -First 1; if ($vn) { try { $tree.SelectedNode = $vn; [Windows.Forms.Application]::DoEvents(); $btn.PerformClick(); Write-Host ('button result: ' + $msg.Text) } catch { Write-Host ('button test failed: ' + $_.Exception.Message) } }
  }
  $form.Close(); $form.Dispose(); return
}
[void]$form.ShowDialog()