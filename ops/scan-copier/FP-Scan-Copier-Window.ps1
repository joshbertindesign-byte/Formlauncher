# Scan copier window (PROTOTYPE, Dec 2026): a small Windows form instead of a shell, for the scan PC.
# One big light (green / amber / red) saying in plain words whether the scan copier is working, a RESTART button, and a
# "Send help info" button that writes everything needed to diagnose it into one file in the outbox folder.
# It does NOT need any compiled program: this is a plain PowerShell script using the forms library that is part of Windows.
# Start it with Scan-Copier-Window.bat (which hides the black console window). Closing the window does NOT stop the copier.
#
# It restarts the ordinary fp-scan-copy.exe (--watch) with no window at all, from this folder, as the user who runs it
# (the copier's notes and baseline are kept per Windows user, so always use the same user). It only ever starts or stops
# fp-scan-copy*.exe; it never copies, moves or deletes scanner files itself.
# -Check : prints what the light would say, in text, without opening a window (read-only).
# -Demo ok|stopped|silent|help  : draws the window with made-up data, saves a picture to -Picture, and exits (for testing).
param([string]$Demo = '', [string]$Picture = '', [switch]$Check)

Set-StrictMode -Off
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Exe  = Join-Path $Here 'fp-scan-copy.exe'
$IniPath = Join-Path $Here 'fp-scan-copy.ini'
$WindowVersion = '0.3 prototype'
$ExeNames = @('fp-scan-copy', 'fp-scan-copy-BACKGROUND-TEST')

# ---- settings (read the same ini the copier reads) ----
function Get-Ini {
  $o = @{ state = (Join-Path $env:LOCALAPPDATA 'FpScanCopy'); dest = ''; export_start = ''; export_interval_minutes = '15' }
  if (Test-Path -LiteralPath $IniPath) {
    foreach ($line in Get-Content -LiteralPath $IniPath) {
      if ($line -match '^\s*[;#]' -or $line -notmatch '=') { continue }
      $k, $v = $line.Split('=', 2); $o[$k.Trim().ToLower()] = $v.Trim().Trim('"')
    }
  }
  $o
}
function Age-Minutes($path) { if (Test-Path -LiteralPath $path) { [int]((Get-Date) - (Get-Item -LiteralPath $path).LastWriteTime).TotalMinutes } else { $null } }
function Read-Text($path) { if (Test-Path -LiteralPath $path) { (Get-Content -LiteralPath $path -Raw) } else { $null } }
function Read-Json($path) { $t = Read-Text $path; if ($t) { try { ConvertFrom-Json $t } catch { $null } } else { $null } }
function Mins-Since($dt) { if ($dt) { [int][Math]::Max(0, ((Get-Date) - $dt).TotalMinutes) } else { $null } }
# "5 minutes ago", "2 hours 10 minutes ago", "3 days ago"
function Ago($dt) {
  $n = Mins-Since $dt; if ($n -eq $null) { return 'unknown' }
  if ($n -lt 1) { return 'less than a minute ago' }
  if ($n -eq 1) { return '1 minute ago' }
  if ($n -lt 120) { return "$n minutes ago" }
  if ($n -lt 2880) { $h = [int][Math]::Floor($n / 60); return "$h hours $($n % 60) minutes ago" }
  "$([int][Math]::Floor($n / 1440)) days ago"
}
function To-Date($s) { if ($s) { try { [datetime]$s } catch { $null } } else { $null } }

# The newest scan file (png / tls) in a folder. Looked up at most every 30 s per folder (a folder can hold thousands).
$script:newestCache = @{}
function Newest-In($folder, $extensions) {
  if (-not $folder) { return $null }
  $c = $script:newestCache[$folder]
  if ($c -and ((Get-Date) - $c.at).TotalSeconds -lt 30) { return $c.value }
  $exts = @(($(if ($extensions) { $extensions } else { 'png,tls' }) -split ',') | ForEach-Object { '.' + $_.Trim().ToLower() })
  $v = $null
  try {
    if (Test-Path -LiteralPath $folder) {
      $f = Get-ChildItem -LiteralPath $folder -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $exts -contains $_.Extension.ToLower() } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
      if ($f) { $v = $f.LastWriteTime }
    }
  } catch { $v = $null }
  $script:newestCache[$folder] = @{ at = (Get-Date); value = $v }
  $v
}
# ---- what the light says ----
# Returns @{ Level = green|amber|red; Headline = '...'; Facts = @(...); Actions = @(...) }
function Get-ScanStatus($ini) {
  $running = @(Get-Process -Name $ExeNames -ErrorAction SilentlyContinue)
  $baseline = Test-Path -LiteralPath (Join-Path $ini.state 'baseline.txt')
  if (-not (Test-Path -LiteralPath $Exe)) { return @{ Level = 'red'; Headline = 'The copier program is missing.'; Facts = @("fp-scan-copy.exe is not in $Here."); Actions = @('Photograph this window and send it to support.') } }
  if (-not $baseline) { return @{ Level = 'red'; Headline = 'The copier has not been set up on this PC.'; Facts = @(); Actions = @('Do not press RESTART. Send help info to support.') } }
  $cs = Read-Json (Join-Path $ini.state 'copier-status.json')
  $ageCopy = Age-Minutes (Join-Path $ini.state 'copier-status.json')   # how long since the copier last looked
  $recorded = if ($cs) { To-Date $cs.lastCopyAt } else { $null }         # the copier's own record of its last copy
  $lastScan = Newest-In $(if ($ini.source) { $ini.source } else { 'C:\Users\Public\DOC\Samples' }) $ini.extensions   # when the scanner last made a file
  $onShare = Newest-In $ini.dest $ini.extensions                        # newest scan file on the share, whichever program put it there
  $lastCopied = $recorded; if ($onShare -and (-not $lastCopied -or $onShare -gt $lastCopied)) { $lastCopied = $onShare }
  $facts = @()
  $facts += $(if ($lastScan) { "Last scan taken: $(Ago $lastScan) ($($lastScan.ToString('h:mm tt, ddd d MMM')))." } else { 'Last scan taken: not found in the scanner folder.' })
  $facts += $(if ($lastCopied) { "Last scan copied to the outbox on this PC: $(Ago $lastCopied)." } else { 'Last scan copied to the outbox on this PC: not recorded yet.' }); $facts += 'This window is about copying only. Sending to the service is the Scanner uploader: see Config, Manage.'
  $facts += $(if ($ageCopy -ne $null) { "The copier last checked: $(Ago ((Get-Date).AddMinutes(-$ageCopy)))." } else { 'The copier has not checked yet.' })
  if (-not $running.Count -and $onShare -and (Mins-Since $onShare) -lt 15) {
    return @{ Level = 'amber'; Headline = 'Files are still reaching the outbox, but not from this program.'; Facts = $facts; Actions = @('Another copier (for example the older script) seems to be doing the job. Do not press RESTART unless you want this program to take over.') }
  }
  if (-not $running.Count) {
    return @{ Level = 'red'; Headline = 'The scan copier is NOT running.'; Facts = $facts; Actions = @('Press RESTART. If it is still red after a minute, press Send help info.') }
  }
  if ($ageCopy -eq $null) { return @{ Level = 'amber'; Headline = 'Running, but it has not reported yet.'; Facts = $facts; Actions = @('Wait two minutes. If it stays amber, press RESTART.') } }
  if ($ageCopy -gt 10) { return @{ Level = 'red'; Headline = "Running, but silent for $ageCopy minutes."; Facts = $facts; Actions = @('It may be stuck. Press RESTART. If it is still red after a minute, press Send help info.') } }
  if ($cs -and $cs.status -and $cs.status -ne 'ok') { return @{ Level = 'amber'; Headline = "Running, but it reports a problem ($($cs.status))."; Facts = $facts; Actions = @('The outbox folder may be unreachable. Press Send help info and tell support.') } }
  # Scans made well after the last copy that went across: they are waiting (or the copy is stuck).
  if ($lastScan -and $lastCopied -and $lastScan -gt $lastCopied.AddMinutes(10)) {
    return @{ Level = 'amber'; Headline = "Scans are waiting: the newest one was taken $(Ago $lastScan)."; Facts = $facts; Actions = @('If this stays amber for 10 minutes, press RESTART, then Send help info.') }
  }
  if ($ini.export_start) {
    $ageExp = Age-Minutes (Join-Path $ini.state 'heartbeat.json')
    $limit = 3 * [int]$ini.export_interval_minutes + 5
    if ($ageExp -ne $null -and $ageExp -gt $limit) { return @{ Level = 'amber'; Headline = "Copying files, but the data export is silent for $ageExp minutes."; Facts = $facts; Actions = @('Press RESTART. If it stays amber, press Send help info.') } }
  }
  @{ Level = 'green'; Headline = 'Working.'; Facts = $facts; Actions = @('Nothing to do.') }
}
# ---- restart ----
function Restart-Copier {
  Get-Process -Name $ExeNames -ErrorAction SilentlyContinue | ForEach-Object { try { $_.Kill() } catch {} }
  Start-Sleep -Seconds 2
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $Exe; $psi.Arguments = '--watch'; $psi.WorkingDirectory = $Here
  $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
  $p = [System.Diagnostics.Process]::Start($psi)
  Start-Sleep -Seconds 6
  if ($p.HasExited) {
    $why = switch ($p.ExitCode) { 2 { 'it is not set up on this PC' } 3 { 'another copy is already running' } 4 { 'the outbox folder cannot be reached' } default { "it stopped with code $($p.ExitCode)" } }
    return "It did not stay running: $why."
  }
  'Restarted.'
}

# ---- help info: one file with everything needed to diagnose it ----
function Send-HelpInfo($ini) {
  $stamp = Get-Date -Format 'yyyyMMdd-HHmm'
  $name = "help-$($env:COMPUTERNAME)-$stamp.txt"
  $sb = New-Object System.Text.StringBuilder
  [void]$sb.AppendLine("Scan copier help info, $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
  [void]$sb.AppendLine("Computer: $($env:COMPUTERNAME)   Windows user: $($env:USERNAME)   Window: $WindowVersion")
  $st = Get-ScanStatus $ini; [void]$sb.AppendLine("Light: $($st.Level) - $($st.Headline)")
  [void]$sb.AppendLine("Processes: " + ((Get-Process -Name $ExeNames -ErrorAction SilentlyContinue | ForEach-Object { "$($_.ProcessName) (pid $($_.Id), started $($_.StartTime))" }) -join '; '))
  [void]$sb.AppendLine("Program: $Exe  ($((Get-Item -LiteralPath $Exe -ErrorAction SilentlyContinue).Length) bytes, $((Get-Item -LiteralPath $Exe -ErrorAction SilentlyContinue).LastWriteTime))")
  [void]$sb.AppendLine("State folder: $($ini.state)"); [void]$sb.AppendLine("Outbox (dest): $($ini.dest)")
  [void]$sb.AppendLine('--- settings (fp-scan-copy.ini) ---'); [void]$sb.AppendLine((Read-Text $IniPath))
  foreach ($f in 'copier-status.json', 'heartbeat.json', 'last-export.json') {
    [void]$sb.AppendLine("--- $f (age $(Age-Minutes (Join-Path $ini.state $f)) min) ---"); [void]$sb.AppendLine((Read-Text (Join-Path $ini.state $f)))
  }
  $log = Join-Path $ini.state 'log.txt'
  [void]$sb.AppendLine('--- last 150 lines of log.txt ---')
  if (Test-Path -LiteralPath $log) { [void]$sb.AppendLine(((Get-Content -LiteralPath $log -Tail 150) -join "`r`n")) }
  $where = $null
  if ($ini.dest) {
    $dir = Join-Path $ini.dest '_state'
    try { if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir | Out-Null }; [IO.File]::WriteAllText((Join-Path $dir $name), $sb.ToString()); $where = "the outbox folder, in _state\$name" } catch { $where = $null }
  }
  if (-not $where) { $desk = [Environment]::GetFolderPath('Desktop'); [IO.File]::WriteAllText((Join-Path $desk $name), $sb.ToString()); $where = "the Desktop as $name (the outbox folder could not be reached; please send that file)" }
  "Done. The help info is on $where"
}

if ($Check) { $s = Get-ScanStatus (Get-Ini); Write-Output ("{0}: {1}" -f $s.Level.ToUpper(), $s.Headline); ($s.Facts + $s.Actions) | ForEach-Object { Write-Output "  $_" }; exit 0 }

# ---- the window ----
$colors = @{ green = [Drawing.Color]::FromArgb(46, 160, 67); amber = [Drawing.Color]::FromArgb(230, 150, 0); red = [Drawing.Color]::FromArgb(205, 50, 50) }
$form = New-Object Windows.Forms.Form
$form.Text = ('Scan copier  (window ' + $WindowVersion + ')'); $form.StartPosition = 'CenterScreen'; $form.ClientSize = New-Object Drawing.Size(560, 380)
$form.FormBorderStyle = 'FixedSingle'; $form.MaximizeBox = $false; $form.Font = New-Object Drawing.Font('Segoe UI', 11)
$band = New-Object Windows.Forms.Panel; $band.Location = '0,0'; $band.Size = '560,110'; $form.Controls.Add($band)
$head = New-Object Windows.Forms.Label; $head.Location = '16,14'; $head.Size = '528,84'; $head.ForeColor = [Drawing.Color]::White
$head.Font = New-Object Drawing.Font('Segoe UI', 17, [Drawing.FontStyle]::Bold); $head.TextAlign = 'MiddleLeft'; $band.Controls.Add($head)
$detail = New-Object Windows.Forms.Label; $detail.Location = '16,124'; $detail.Size = '528,110'; $form.Controls.Add($detail)
$result = New-Object Windows.Forms.Label; $result.Location = '16,238'; $result.Size = '528,48'; $result.ForeColor = [Drawing.Color]::FromArgb(60, 60, 60); $form.Controls.Add($result)
$btnRestart = New-Object Windows.Forms.Button; $btnRestart.Text = 'RESTART'; $btnRestart.Location = '16,296'; $btnRestart.Size = '250,64'
$btnRestart.Font = New-Object Drawing.Font('Segoe UI', 15, [Drawing.FontStyle]::Bold); $form.Controls.Add($btnRestart)
$btnHelp = New-Object Windows.Forms.Button; $btnHelp.Text = 'Send help info'; $btnHelp.Location = '280,296'; $btnHelp.Size = '170,64'; $form.Controls.Add($btnHelp)
$btnClose = New-Object Windows.Forms.Button; $btnClose.Text = 'Close'; $btnClose.Location = '462,296'; $btnClose.Size = '82,64'; $form.Controls.Add($btnClose)
$btnClose.Add_Click({ $form.Close() })

function Show-Status($st) {
  $band.BackColor = $colors[$st.Level]; $head.Text = $st.Headline
  $detail.Text = (($st.Facts -join "`r`n") + "`r`n`r`n" + ($st.Actions -join "`r`n"))
}
$script:ini = Get-Ini
function Refresh { $script:ini = Get-Ini; Show-Status (Get-ScanStatus $script:ini) }

if ($Demo) {
  # Made-up data: draw the window to a picture and stop. Nothing on this PC is read or changed.
  $fake = switch ($Demo) {
    'ok'      { @{ Level = 'green'; Headline = 'Working.'; Facts = @('Last scan taken: 6 minutes ago (7:58 AM, Fri 4 Dec).', 'Last scan copied to the outbox on this PC: 5 minutes ago.', 'The copier last checked: 1 minute ago.'); Actions = @('Nothing to do.') } }
    'stopped' { @{ Level = 'red'; Headline = 'The scan copier is NOT running.'; Facts = @('Last scan taken: 2 minutes ago (8:30 AM, Fri 4 Dec).', 'Last scan copied to the outbox on this PC: 47 minutes ago.', 'The copier last checked: 47 minutes ago.'); Actions = @('Press RESTART. If it is still red after a minute, press Send help info.') } }
    'silent'  { @{ Level = 'amber'; Headline = 'Scans are waiting: the newest one was taken 22 minutes ago.'; Facts = @('Last scan taken: 22 minutes ago (8:10 AM, Fri 4 Dec).', 'Last scan copied to the outbox on this PC: 1 hour 5 minutes ago.', 'The copier last checked: 1 minute ago.'); Actions = @('If this stays amber for 10 minutes, press RESTART, then Send help info.') } }
    default   { @{ Level = 'green'; Headline = 'Working.'; Facts = @('Last scan taken: 6 minutes ago.'); Actions = @('Nothing to do.') } }
  }
  Show-Status $fake
  if ($Demo -eq 'help') { $result.Text = 'Done. The help info is in the outbox folder, in _state\help-SCANPC-20261204-0800.txt' }
  $form.Show(); $form.Refresh()
  $bmp = New-Object Drawing.Bitmap($form.ClientSize.Width, $form.ClientSize.Height)
  $form.DrawToBitmap($bmp, (New-Object Drawing.Rectangle(0, 0, $bmp.Width, $bmp.Height)))
  if (-not $Picture) { $Picture = Join-Path $Here "window-$Demo.png" }
  $bmp.Save($Picture, [Drawing.Imaging.ImageFormat]::Png); $form.Dispose(); exit 0
}

# Only one window at a time.
$mutex = New-Object System.Threading.Mutex($false, 'Local\FpScanCopierWindow')
if (-not $mutex.WaitOne(0)) { [void][Windows.Forms.MessageBox]::Show('The scan copier window is already open.', 'Scan copier'); exit 0 }

$btnRestart.Add_Click({
  $btnRestart.Enabled = $false; $btnHelp.Enabled = $false
  $result.Text = 'Restarting. Please wait about 10 seconds...'; $form.Refresh()
  try { $result.Text = Restart-Copier } catch { $result.Text = "The restart did not work: $($_.Exception.Message)" }
  Refresh; $btnRestart.Enabled = $true; $btnHelp.Enabled = $true
})
$btnHelp.Add_Click({
  $btnRestart.Enabled = $false; $btnHelp.Enabled = $false
  $result.Text = 'Collecting information...'; $form.Refresh()
  try { $result.Text = Send-HelpInfo $script:ini } catch { $result.Text = "Could not collect it: $($_.Exception.Message)" }
  $btnRestart.Enabled = $true; $btnHelp.Enabled = $true
})
$timer = New-Object Windows.Forms.Timer; $timer.Interval = 10000; $timer.Add_Tick({ Refresh }); $timer.Start()
Refresh
[void]$form.ShowDialog()
$timer.Stop(); $mutex.ReleaseMutex()
