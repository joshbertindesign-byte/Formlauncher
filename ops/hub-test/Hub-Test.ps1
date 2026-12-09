# Hub-Test.ps1 - a test "admin hub" window. TEST ONLY: nothing here touches the live share.
# It uses ONLY the files next to it:  forms\   (renamed copies of three pages)   and   backup-data\   (a frozen copy of the data).
#   - buttons open the copied forms in their own Edge app windows (own throw-away profile, folder edge-profile)
#   - "Pull data" and "Health check" read the backup files from inside this script (that is the part we want to see SentinelOne's reaction to)
# Run from a LOCAL folder, e.g. C:\Temp\HubTest:
#   powershell -ExecutionPolicy Bypass -File C:\Temp\HubTest\Hub-Test.ps1
# Every action is written to hub-test-log.txt next to this script, so a block shows up as the last line.
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path; if (-not $root) { $root = (Get-Location).Path }
# Folders are looked for next to this script first, then one folder up (the release zip keeps this script in hub\, with pages\ beside it).
function FindDir($name) { foreach ($c in @((Join-Path $root $name), (Join-Path (Split-Path -Parent $root) $name))) { if (Test-Path $c) { return $c } }; return (Join-Path $root $name) }
$forms = FindDir 'forms'; $data = FindDir 'backup-data'; $pages = FindDir 'pages'
if (-not (Test-Path (Join-Path $data 'erp-feed.json'))) { $hit = Get-ChildItem (Split-Path -Parent $root) -Recurse -Depth 3 -Filter 'erp-feed.json' -ErrorAction SilentlyContinue | Select-Object -First 1; if ($hit) { $data = $hit.DirectoryName } } $prof = Join-Path $root 'edge-profile'; $log = Join-Path $root 'hub-test-log.txt'
function Log($t) { try { Add-Content -Path $log -Value ('{0}  {1}' -f (Get-Date -Format 'HH:mm:ss'), $t) } catch { } }
Log "---- hub started on $env:COMPUTERNAME as $env:USERNAME, folder $root; forms=$forms; data=$data; pages=$pages"
Add-Type -AssemblyName System.Windows.Forms, System.Drawing

$edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
function Say($t) { $script:box.AppendText($t + "`r`n"); Log ($t -replace "`r?`n", ' | ') }
function ReadJson($name) { $p = Join-Path $data $name; if (-not (Test-Path $p)) { Say "missing: $name (data folder: $data)"; return $null }; try { return (Get-Content -Raw -Path $p -Encoding UTF8 | ConvertFrom-Json) } catch { Say "could not read $name : $($_.Exception.Message)"; return $null } }

function OpenForm($file, $name) {
  $p = Join-Path $forms $file
  if (-not (Test-Path $p)) { $alt = @{ 'test-form-1.html' = 'shift-sheet.html'; 'test-form-2.html' = 'production-report.html'; 'test-form-3.html' = 'operator-tags.html' }[$file]; $q = if ($alt) { Join-Path $pages $alt } else { $null }; if ($q -and (Test-Path $q)) { $p = $q } }
  if (-not $edge) { Say 'Edge was not found.'; return }
  if (-not (Test-Path $p)) { Say "missing form: $file (looked in $forms and $pages)"; return }
  $uri = ([Uri]$p).AbsoluteUri
  try { Start-Process -FilePath $edge -ArgumentList @("--app=$uri", "--user-data-dir=`"$prof`"", '--no-first-run', '--window-size=1280,800') | Out-Null; Say "opened $name" } catch { Say "could not open $name : $($_.Exception.Message)" }
}
function CloseForms {
  $n = 0; Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and $_.CommandLine -like '*edge-profile*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue; $n++ }
  Say "closed $n form process(es)"
}
function PullData {
  Say '--- Pull data (backup copy) ---'
  if (-not (Test-Path $data)) { Say "The data folder does not exist: $data"; Say 'Put a folder named backup-data (with erp-feed.json, schedule.json ...) next to this script or one folder up.'; return }
  $f = ReadJson 'erp-feed.json'
  if ($f) { $r = @($f.racks); Say ("racks in feed: {0}, generated {1}" -f $r.Count, $f.generated); $r | Group-Object line | Sort-Object Name | ForEach-Object { Say ("   {0}: {1} racks, {2} pieces" -f $(if ($_.Name) { $_.Name } else { '(no line)' }), $_.Count, (($_.Group | Measure-Object pieces -Sum).Sum)) } }
  $s = ReadJson 'schedule.json'; if ($s) { Say ("needs in schedule: {0}" -f @($s.needs).Count) }
  $w = ReadJson 'profile-weights.json'; if ($w -and $w.plants) { Say ("parts on the weights sheet: {0}" -f @($w.plants.TX.parts.PSObject.Properties).Count) }
  $sd = Join-Path $data 'shift-data'
  if (Test-Path $sd) { $n = 0; $types = @{}; Get-ChildItem $sd -Filter *.jsonl | ForEach-Object { Get-Content $_.FullName | ForEach-Object { if ($_.Trim()) { try { $e = $_ | ConvertFrom-Json; $n++; $types[$e.t] = 1 + [int]$types[$e.t] } catch { } } } }; Say ("shift entries: {0} ({1})" -f $n, (($types.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ', ')) }
}
function WriteTest {
  Say '--- Write test (backup folder only) ---'
  Say "folder used: $data"
  $p = Join-Path $data 'hub-write-test.txt'
  try {
    if (-not (Test-Path $data)) { New-Item -ItemType Directory -Force -Path $data -ErrorAction Stop | Out-Null; Say 'the folder did not exist, so the hub created it' }
    Set-Content -Path $p -Value ("written by the hub at {0}" -f (Get-Date -Format 's')) -Encoding UTF8 -ErrorAction Stop
    Add-Content -Path $p -Value 'second line appended' -ErrorAction Stop
    $back = @(Get-Content -Path $p -ErrorAction Stop); Say ("wrote and read back {0} lines from hub-write-test.txt" -f $back.Count)
    if ($back.Count -ne 2) { Say 'WRITE TEST FAILED: expected 2 lines' }
  } catch { Say "WRITE TEST FAILED: $($_.Exception.Message)"; return }
  $sdir = Join-Path $data 'shift-data'; $sd = Join-Path $sdir 'hub-test.jsonl'
  try {
    New-Item -ItemType Directory -Force -Path $sdir -ErrorAction Stop | Out-Null
    $line = '{"t":"hub-test","at":"' + (Get-Date -Format 's') + '"}'
    Add-Content -Path $sd -Value $line -ErrorAction Stop
    $n = @(Get-Content -Path $sd -ErrorAction Stop).Count; Say ("appended one line to shift-data\hub-test.jsonl (the file now has {0} line(s))" -f $n)
  } catch { Say "APPEND FAILED: $($_.Exception.Message)" }
}
function RunCheck {
  Say '--- Run check script (a second PowerShell, hidden) ---'
  $c = Join-Path $root 'Check-Child.ps1'; $o = Join-Path $root 'child-output.txt'
  if (-not (Test-Path $c)) { Say 'missing Check-Child.ps1'; return }
  Remove-Item $o -ErrorAction SilentlyContinue
  try {
    $p = Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$c`"", '-Out', "`"$o`"") -PassThru -WindowStyle Hidden
    if ($p.WaitForExit(20000)) { Say ("child exited with code {0}" -f $p.ExitCode); if (Test-Path $o) { Get-Content $o | ForEach-Object { Say ('   ' + $_) } } else { Say 'child wrote no output file (blocked?)' } } else { Say 'child still running after 20 s'; Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
  } catch { Say "could not start the child script: $($_.Exception.Message)" }
}
function ControlTest {
  Say '--- Control test: start and stop a program (ping, hidden; Notepad is a Store app and cannot be used for this) ---'
  try {
    $p = Start-Process -FilePath "$env:SystemRoot\System32\PING.EXE" -ArgumentList @('-t', '127.0.0.1') -WindowStyle Hidden -PassThru
    Start-Sleep -Seconds 2
    $alive = [bool](Get-Process -Id $p.Id -ErrorAction SilentlyContinue); Say ("started ping, process {0}, running: {1}" -f $p.Id, $alive)
    Stop-Process -Id $p.Id -Force -ErrorAction Stop; Start-Sleep -Seconds 1
    $gone = -not (Get-Process -Id $p.Id -ErrorAction SilentlyContinue); Say ("stopped it, gone: {0}" -f $gone)
    Say $(if ($alive -and $gone) { 'control test OK: the hub can start and end a program' } else { 'control test FAILED' })
  } catch { Say "failed: $($_.Exception.Message)" }
}
function Health {
  Say '--- Health check (this PC and the backup copy) ---'
  $d = Get-PSDrive -Name C -ErrorAction SilentlyContinue; if ($d) { Say ("disk C: free {0:N1} GB" -f ($d.Free / 1GB)) }
  $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue; if ($os) { Say ("up since {0}" -f $os.LastBootUpTime) }
  Say ("Edge: {0}" -f $(if ($edge) { 'found' } else { 'NOT found' }))
  $e = @(Get-Process msedge -ErrorAction SilentlyContinue).Count; Say ("Edge processes running: $e")
  Get-ChildItem $data -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 6 | ForEach-Object { Say ("   {0}  {1:N0} KB  {2:yyyy-MM-dd HH:mm}" -f $_.Name, ($_.Length / 1KB), $_.LastWriteTime) }
  $sec = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -match 'Sentinel' }).Count; Say ("SentinelOne processes visible: $sec")
}

$f = New-Object System.Windows.Forms.Form; $f.Text = 'Admin hub (TEST - backup data only)'; $f.Width = 980; $f.Height = 700; $f.StartPosition = 'CenterScreen'; $f.Font = New-Object System.Drawing.Font('Segoe UI', 12)
$top = New-Object System.Windows.Forms.Label; $top.Text = 'TEST HUB - works only on the copied backup data, never the live share'; $top.Dock = 'Top'; $top.Height = 34; $top.TextAlign = 'MiddleCenter'; $top.BackColor = [System.Drawing.Color]::FromArgb(31, 78, 121); $top.ForeColor = [System.Drawing.Color]::White; $f.Controls.Add($top)
$script:box = New-Object System.Windows.Forms.TextBox; $script:box.Multiline = $true; $script:box.ReadOnly = $true; $script:box.ScrollBars = 'Vertical'; $script:box.Dock = 'Fill'; $script:box.Font = New-Object System.Drawing.Font('Consolas', 11); $f.Controls.Add($script:box)
$side = New-Object System.Windows.Forms.FlowLayoutPanel; $side.Dock = 'Left'; $side.Width = 300; $side.FlowDirection = 'TopDown'; $side.WrapContents = $false; $side.Padding = New-Object System.Windows.Forms.Padding(8); $f.Controls.Add($side)
$status = New-Object System.Windows.Forms.Label; $status.Dock = 'Bottom'; $status.Height = 28; $status.TextAlign = 'MiddleLeft'; $f.Controls.Add($status)
function Btn($text, $action) { $b = New-Object System.Windows.Forms.Button; $b.Text = $text; $b.Width = 270; $b.Height = 46; $b.Margin = New-Object System.Windows.Forms.Padding(0, 0, 0, 6); $b.Add_Click($action); $side.Controls.Add($b) }
Btn 'Form 1: shift sheet (copy)' { Log 'click form 1'; OpenForm 'test-form-1.html' 'form 1' }
Btn 'Form 2: production report (copy)' { Log 'click form 2'; OpenForm 'test-form-2.html' 'form 2' }
Btn 'Form 3: badge cards (copy)' { Log 'click form 3'; OpenForm 'test-form-3.html' 'form 3' }
Btn 'Pull data' { Log 'click pull data'; PullData }
Btn 'Health check' { Log 'click health'; Health }
Btn 'Write test (backup folder)' { Log 'click write test'; WriteTest }
Btn 'Run check script (2nd PowerShell)' { Log 'click run check'; RunCheck }
Btn 'Control test (start/stop a program)' { Log 'click control test'; ControlTest }
Btn 'Open backup folder' { Log 'click folder'; try { Start-Process explorer.exe $data; Say 'opened the backup folder' } catch { Say $_.Exception.Message } }
Btn 'Close all forms' { Log 'click close forms'; CloseForms }
Btn 'Quit hub' { Log 'click quit'; $f.Close() }
$tm = New-Object System.Windows.Forms.Timer; $tm.Interval = 10000
$tm.Add_Tick({ try { $p = Join-Path $data 'erp-feed.json'; if (Test-Path $p) { $age = [int]((Get-Date) - (Get-Item $p).LastWriteTime).TotalMinutes; $status.Text = ("  backup feed file is {0} minutes old; checked {1:HH:mm:ss}" -f $age, (Get-Date)) } else { $status.Text = '  backup feed file missing' } } catch { $status.Text = '  ' + $_.Exception.Message } })
$tm.Start(); $tm.Interval = 10000
$f.Add_Shown({ Say 'Hub ready. Press the buttons.'; Say ("Edge: {0}" -f $(if ($edge) { $edge } else { 'not found' })); Say ("Backup data folder: {0}" -f $data) })
$f.Add_FormClosed({ Log 'hub closed' })
[void]$f.ShowDialog()
