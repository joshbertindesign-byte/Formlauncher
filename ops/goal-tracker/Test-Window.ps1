# Test-Window.ps1 - checks which kinds of window this PC lets a PowerShell script open.
# Touches NO plant data: it never reads the share, never opens a GoalTracker page, never connects to the network.
# Each stage opens a small window for a few seconds and closes it by itself. Results go to the screen and to
# window-test-result.txt in the same folder as this script (run it from a LOCAL folder, e.g. C:\Temp, not from the share).
#
# Run:   powershell -ExecutionPolicy Bypass -File .\Test-Window.ps1
#
# Stages:  A plain window   B window with a built-in web page   C is the modern web view installed   D Edge in its own app window
$ErrorActionPreference = 'Continue'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path; if (-not $here) { $here = (Get-Location).Path }
$out = Join-Path $here 'window-test-result.txt'
$res = New-Object System.Collections.ArrayList
function Note($stage, $ok, $text) { $line = ('{0}  {1,-4} {2}' -f $stage, $(if ($ok) { 'OK' } else { 'FAIL' }), $text); [void]$res.Add($line); Write-Host $line -ForegroundColor $(if ($ok) { 'Green' } else { 'Red' }) }
"Window test on $env:COMPUTERNAME as $env:USERNAME, $(Get-Date -Format 's')" | Set-Content $out
Write-Host 'Window test: four small windows will open and close by themselves (about 25 seconds). Do not click anything.' -ForegroundColor Cyan

# A: a plain window
try {
  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  $f = New-Object System.Windows.Forms.Form; $f.Text = 'Window test A'; $f.Width = 420; $f.Height = 200; $f.StartPosition = 'CenterScreen'; $f.TopMost = $true
  $l = New-Object System.Windows.Forms.Label; $l.Text = "Stage A: a plain window.`nIt closes by itself."; $l.Dock = 'Fill'; $l.TextAlign = 'MiddleCenter'; $l.Font = New-Object System.Drawing.Font('Segoe UI', 14); $f.Controls.Add($l)
  $t = New-Object System.Windows.Forms.Timer; $t.Interval = 4000; $t.Add_Tick({ $t.Stop(); $f.Close() }); $t.Start()
  [void]$f.ShowDialog(); Note 'A' $true 'plain window opened and closed'
} catch { Note 'A' $false $_.Exception.Message }

# B: a window holding a web page that lives inside the script (no address, no network)
try {
  $f = New-Object System.Windows.Forms.Form; $f.Text = 'Window test B'; $f.Width = 520; $f.Height = 300; $f.StartPosition = 'CenterScreen'; $f.TopMost = $true
  $w = New-Object System.Windows.Forms.WebBrowser; $w.Dock = 'Fill'; $w.ScriptErrorsSuppressed = $true; $w.DocumentText = '<html><body style="font-family:Segoe UI;text-align:center;padding-top:40px"><h2>Stage B</h2><p>A web page shown inside a window. It closes by itself.</p></body></html>'; $f.Controls.Add($w)
  $t = New-Object System.Windows.Forms.Timer; $t.Interval = 4000; $t.Add_Tick({ $t.Stop(); $f.Close() }); $t.Start()
  [void]$f.ShowDialog(); Note 'B' $true 'window with a built-in web page opened and closed (old Internet Explorer engine: fine for this test, too old for our pages)'
} catch { Note 'B' $false $_.Exception.Message }

# C: is the modern web view (WebView2) there, and does a .NET wrapper for it exist on this PC?
try {
  $rt = $null
  foreach ($k in 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}', 'HKLM:\SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}', 'HKCU:\SOFTWARE\Microsoft\EdgeUpdate\Clients\{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}') { if (Test-Path $k) { $v = (Get-ItemProperty $k -ErrorAction SilentlyContinue).pv; if ($v) { $rt = $v; break } } }
  $wrap = @(Get-ChildItem -Path "$env:ProgramFiles", "${env:ProgramFiles(x86)}", "$env:LOCALAPPDATA", $here -Filter 'Microsoft.Web.WebView2.WinForms.dll' -Recurse -ErrorAction SilentlyContinue -Depth 4 | Select-Object -First 1)
  Note 'C' ([bool]$rt) $(if ($rt) { "WebView2 runtime $rt is installed" } else { 'WebView2 runtime not found' })
  Note 'C2' ($wrap.Count -gt 0) $(if ($wrap.Count) { "wrapper found: $($wrap[0].FullName)" } else { 'no WebView2 .NET wrapper (Microsoft.Web.WebView2.WinForms.dll) on this PC: a script could not use the modern web view until IT allows that file' })
} catch { Note 'C' $false $_.Exception.Message }

# D: Edge in its own app window with a page held in the address itself, in a throw-away profile
try {
  $edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
  if (-not $edge) { Note 'D' $false 'msedge.exe not found' } else {
    $prof = Join-Path $env:TEMP ('window-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $page = 'data:text/html,<body style="font-family:Segoe UI;text-align:center;padding-top:60px"><h2>Stage D</h2><p>Edge in its own app window. It closes by itself.</p></body>'
    $p = Start-Process -FilePath $edge -ArgumentList @("--app=$page", "--user-data-dir=`"$prof`"", '--no-first-run', '--window-size=520,300') -PassThru
    Start-Sleep -Seconds 7
    $seen = @(Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and $_.CommandLine -like "*$([IO.Path]::GetFileName($prof))*" })
    $n = $seen.Count; $seen | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Seconds 1; Remove-Item $prof -Recurse -Force -ErrorAction SilentlyContinue
    Note 'D' ($n -gt 0) $(if ($n -gt 0) { "Edge app window ran ($n Edge processes) and was closed" } else { 'Edge did not stay running (blocked or handed off)' })
  }
} catch { Note 'D' $false $_.Exception.Message }

$res | Add-Content $out
Write-Host "`nResult saved to $out" -ForegroundColor Cyan
