<#
  SearchDrive.ps1 - can a script run the ERP's Warehouse Search by itself?   (experiment, run by a person)

  The idea being tested: one ERP copy sitting on Warehouse Search could be told "show warehouse X" and read the racks (live and doomed, with the
  doomed reason) without switching tabs. Warehouse Search's boxes are separate Windows controls, so this tries, step by step:
     1. find the "Scan Warehouse or Article" box, the Search button, the results list and the Refresh button on the screen in front;
     2. type a warehouse ID into the scan box with a window message (no focus needed);
     3. make the search run, trying four ways in this order and stopping at the first that changes the results:
          a) the Enter key sent to the scan box,   b) a mouse click posted to the Search button (no real mouse),
          c) a button-click message to the Search button,   d) a real mouse click on the button (moves your mouse; skip with -NoRealClick);
     4. press the results toolbar's Refresh button and see that the list is still there;
     5. optionally put another warehouse back and search again (-RestoreTo, off by default).
  Each step says PASS or FAIL and what it saw. It changes nothing except the search box and the search that is run on that screen.

  BEFORE YOU RUN IT: your NORMAL ERP window, Search > Warehouse Search, Common tab, with a search already run (the same warehouse is fine). It
  asks for -Warehouse (default 28410 = Production Abilene, a short list that is instant by hand). NEVER use Finished Goods Abilene (110040): it has
  about 17,900 racks and the search locks the screen for a long time. The test decides that a search RAN when the "Please wait while searching in
  database..." message appears (or the results change), then waits for it to finish. Keep the rack logger stopped and your hands off the
  keyboard and mouse while it runs.

      powershell -ExecutionPolicy Bypass -File "C:\Users\Production1\SearchDrive.ps1"
      powershell -ExecutionPolicy Bypass -File "...\SearchDrive.ps1" -Warehouse 28410 -NoRealClick

  A short summary is printed and copied to the clipboard; the full report goes to the share's diagnostics folder (or this PC's FormPlatform\logs).
#>
param([string]$Warehouse = '28410', [string]$RestoreTo = '', [int]$WaitSec = 90, [switch]$NoRealClick)

Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms
if (-not ('FP.DriveT' -as [type])) {
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.Text;
namespace FP { public static class DriveT {
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr h, int m, IntPtr w, string l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr h, int m, IntPtr w, StringBuilder l);
  [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, int m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] static extern void mouse_event(uint f, uint x, uint y, uint d, UIntPtr e);
  public static string GetText(IntPtr h) { StringBuilder sb = new StringBuilder(1024); SendMessage(h, 0x000D, (IntPtr)1024, sb); return sb.ToString(); }
  public static void SetText(IntPtr h, string t) { SendMessage(h, 0x000C, IntPtr.Zero, t); }
  static IntPtr Pack(int x, int y) { return (IntPtr)((y << 16) | (x & 0xFFFF)); }
  public static void PostClick(IntPtr h, int x, int y) { PostMessage(h, 0x0200, IntPtr.Zero, Pack(x, y)); PostMessage(h, 0x0201, (IntPtr)1, Pack(x, y)); PostMessage(h, 0x0202, IntPtr.Zero, Pack(x, y)); }
  public static void PostEnter(IntPtr h) {
    PostMessage(h, 0x0100, (IntPtr)0x0D, (IntPtr)0x001C0001);
    PostMessage(h, 0x0102, (IntPtr)0x0D, (IntPtr)0x001C0001);
    PostMessage(h, 0x0101, (IntPtr)0x0D, unchecked((IntPtr)(int)0xC01C0001));
  }
  public static void BmClick(IntPtr h) { SendMessage(h, 0x00F5, IntPtr.Zero, IntPtr.Zero); }
  public static void RealClick(int x, int y) { SetCursorPos(x, y); System.Threading.Thread.Sleep(200); mouse_event(2, 0, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(80); mouse_event(4, 0, 0, 0, UIntPtr.Zero); }
} }
'@
}

$AE  = [System.Windows.Automation.AutomationElement]
$T   = [System.Windows.Automation.TreeScope]
$All = [System.Windows.Automation.Condition]::TrueCondition
$CT  = [System.Windows.Automation.ControlType]
$out = New-Object System.Collections.Generic.List[string]
function Say([string]$m, [string]$colour = 'Gray') { Write-Host $m -ForegroundColor $colour; [void]$out.Add($m) }
function Cond($ct) { return (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $ct)) }
function Find-Named($root, [string]$name, $ctype) {
    $c = New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, $name)
    if ($ctype) { $c = New-Object System.Windows.Automation.AndCondition($c, (Cond $ctype)) }
    return @($root.FindAll($T::Descendants, $c))
}
function Rect-Of($el) { return $el.Current.BoundingRectangle }

Say "SearchDrive on $env:COMPUTERNAME at $((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))   warehouse to ask for: '$Warehouse'   put back afterwards: '$(if ($RestoreTo) { $RestoreTo } else { '(nothing)' })'" 'Cyan'

# ---------- 1. find the controls ----------
$erps = @($AE::RootElement.FindAll($T::Children, $All) | Where-Object { $_.Current.Name -like '*ProvenSys*' -and $_.Current.Name -notlike '*RACK WATCHER*' })
if ($erps.Count -eq 0) { Say "FAIL: no normal ERP window found." 'Red'; exit 1 }
$w = $erps[0]
$wsList = @(Find-Named $w 'Warehouse Search' $CT::Window)
if ($wsList.Count -eq 0) { Say "FAIL: the Warehouse Search screen is not in front (open Search > Warehouse Search in the normal ERP, run one search, and try again)." 'Red'; exit 1 }
$ws = $wsList[0]

$label = @(Find-Named $ws 'Scan Warehouse or Article' $CT::Pane) | Select-Object -First 1
$searchBtn = @(Find-Named $ws 'Search' $CT::Pane) | Select-Object -First 1
$refreshBtn = @(Find-Named $ws 'Refresh' $CT::Button) | Select-Object -First 1
$grid = $ws.FindFirst($T::Descendants, (Cond $CT::DataGrid))
$edit = $null
if ($label) {
    $lr = Rect-Of $label
    $cands = @($ws.FindAll($T::Descendants, $All) | Where-Object { [string]$_.Current.ClassName -like '*edit*' })      # the real class is like WindowsForms10.Edit.app..., so match the word
    $best = 1e9
    foreach ($c in $cands) {
        $r = Rect-Of $c
        if ($r.X -ge ($lr.X + $lr.Width - 10) -and [Math]::Abs(($r.Y + $r.Height / 2) - ($lr.Y + $lr.Height / 2)) -lt 20 -and ($r.X - $lr.X) -lt $best) { $best = $r.X - $lr.X; $edit = $c }
    }
}
$eh = if ($edit) { [IntPtr]$edit.Current.NativeWindowHandle } else { [IntPtr]::Zero }
$sh = if ($searchBtn) { [IntPtr]$searchBtn.Current.NativeWindowHandle } else { [IntPtr]::Zero }
Say "`n1. FIND THE CONTROLS on Warehouse Search" 'Cyan'
if (-not $edit -and $label) { Say ("   (label found at {0},{1}; edit-like controls seen: {2})" -f [int]$lr.X, [int]$lr.Y, (($cands | ForEach-Object { "{0} at {1},{2}" -f $_.Current.ClassName, [int](Rect-Of $_).X, [int](Rect-Of $_).Y }) -join '; ')) }
Say ("   scan box (edit):  {0}" -f $(if ($edit) { "found, handle $eh, $(([int](Rect-Of $edit).Width))x$(([int](Rect-Of $edit).Height)) at $([int](Rect-Of $edit).X),$([int](Rect-Of $edit).Y)" } else { 'NOT FOUND' }))
Say ("   Search button:    {0}" -f $(if ($searchBtn) { "found, handle $sh, $(([int](Rect-Of $searchBtn).Width))x$(([int](Rect-Of $searchBtn).Height)) at $([int](Rect-Of $searchBtn).X),$([int](Rect-Of $searchBtn).Y)" } else { 'NOT FOUND' }))
Say ("   Refresh button:   {0}" -f $(if ($refreshBtn) { 'found' } else { 'NOT FOUND' }))
Say ("   results list:     {0}" -f $(if ($grid) { 'found' } else { 'NOT FOUND' }))
if (-not ($edit -and $searchBtn -and $grid) -or $eh -eq [IntPtr]::Zero -or $sh -eq [IntPtr]::Zero) { Say "FAIL: a control was not found, so the experiment can't go on." 'Red'; $stop = $true } else { $stop = $false }

function Get-Sig {
    # what the results show right now: row count from the list itself, the "of N" counter, and the first row's serial and location
    $g = $ws.FindFirst($T::Descendants, (Cond $CT::DataGrid))
    $rows = ''; $first = ''; $loc = ''; $of = ''
    if ($g) {
        try {
            $gp = $g.GetCurrentPattern([System.Windows.Automation.GridPattern]::Pattern)
            $rows = [string]$gp.Current.RowCount
            if ($gp.Current.RowCount -gt 0) {
                foreach ($col in 'Serial Nr', 'Location') {
                    try {
                        $cell = $g.FindFirst($T::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, "$col Row 0", [System.Windows.Automation.PropertyConditionFlags]::MatchSubstring)))
                        if ($cell) {
                            $p = $null
                            if ($cell.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$p)) { if ($col -eq 'Serial Nr') { $first = ([string]$p.Current.Value).Trim() } else { $loc = ([string]$p.Current.Value).Trim() } }
                        }
                    } catch { }
                }
            }
        } catch { }
    }
    foreach ($tx in @($ws.FindAll($T::Descendants, (Cond $CT::Text)))) { if ($tx.Current.Name -match '^of \d+') { $of = $tx.Current.Name; break } }
    return [pscustomobject]@{ Rows = $rows; Of = $of; First = $first; Loc = $loc; Key = "$rows|$of|$first|$loc" }
}
function Show-Sig($s) { return ("{0} row(s) in the list, counter '{1}', first row: serial {2}, location '{3}'" -f $s.Rows, $s.Of, $s.First, $s.Loc) }
function Wait-Change($base, [int]$sec) {
    $until = (Get-Date).AddSeconds($sec)
    while ((Get-Date) -lt $until) {
        Start-Sleep -Milliseconds 700
        $s = Get-Sig
        if ($s.Rows -ne '' -and $s.Key -ne $base.Key) { Start-Sleep -Milliseconds 1500; return (Get-Sig) }   # changed; give it a moment to finish filling
    }
    return $null
}

function Get-Busy {
    # true while the ERP says it is searching: the "Please wait while searching in database..." message is showing
    try {
        $e = $ws.FindFirst($T::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, 'Please wait while searching', [System.Windows.Automation.PropertyConditionFlags]::MatchSubstring)))
        if ($e) { return $true }
    } catch { }
    return $false
}
function Invoke-SearchMethod($m, [int]$limit) {
    # Fire one way of starting the search. Started = the busy message appeared (or the results changed within 8 s); Finished = the message went away within $limit seconds.
    $base = Get-Sig
    $t0 = Get-Date
    & $m.Run
    $started = $false
    $until = (Get-Date).AddSeconds(8)
    while ((Get-Date) -lt $until) {
        if (Get-Busy) { $started = $true; break }
        $s0 = Get-Sig
        if ($s0.Rows -ne '' -and $s0.Key -ne $base.Key) { $started = $true; break }
        Start-Sleep -Milliseconds 150
    }
    if (-not $started) { return [pscustomobject]@{ Started = $false; Finished = $false; Secs = 0; Sig = $null } }
    $until = (Get-Date).AddSeconds($limit)
    while ((Get-Date) -lt $until -and (Get-Busy)) { Start-Sleep -Milliseconds 400 }
    $busy = Get-Busy
    if (-not $busy) { Start-Sleep -Milliseconds 1200 }
    return [pscustomobject]@{ Started = $true; Finished = (-not $busy); Secs = ((Get-Date) - $t0).TotalSeconds; Sig = (Get-Sig) }
}

$verdict = New-Object System.Collections.Generic.List[string]
if (-not $stop) {
    # ---------- 2. before ----------
    $before = Get-Sig
    $origText = [FP.DriveT]::GetText($eh)
    Say "`n2. BEFORE" 'Cyan'
    Say "   scan box holds: '$origText'"
    Say "   results: $(Show-Sig $before)"
    if ($before.Rows -eq '') { Say "   NOTE: the results list reported no row count - run a search by hand first." 'Yellow' }

    # ---------- 3. type the warehouse ----------
    Say "`n3. TYPE THE WAREHOUSE into the scan box with a window message" 'Cyan'
    [FP.DriveT]::SetText($eh, $Warehouse)
    Start-Sleep -Milliseconds 500
    $now = [FP.DriveT]::GetText($eh)
    $typed = ($now -eq $Warehouse)
    Say ("   {0}: the box now holds '{1}'" -f $(if ($typed) { 'PASS' } else { 'FAIL' }), $now) $(if ($typed) { 'Green' } else { 'Red' })
    [void]$verdict.Add("type into the scan box: $(if ($typed) { 'PASS' } else { 'FAIL' })")

    # ---------- 4. make the search run ----------
    $sr = Rect-Of $searchBtn
    $cx = [int]($sr.Width / 2); $cy = [int]($sr.Height / 2)
    $methods = @(
        @{ Name = 'Enter key sent to the scan box';              Run = { [FP.DriveT]::PostEnter($eh) } },
        @{ Name = 'mouse click posted to the Search button';     Run = { [FP.DriveT]::PostClick($sh, $cx, $cy) } },
        @{ Name = 'button-click message to the Search button';   Run = { [FP.DriveT]::BmClick($sh) } }
    )
    if (-not $NoRealClick) { $methods += @{ Name = 'real mouse click on the Search button (moves your mouse)'; Run = { [FP.DriveT]::RealClick([int]($sr.X + $sr.Width / 2), [int]($sr.Y + $sr.Height / 2)) } } }
    Say "`n4. MAKE THE SEARCH RUN (stops at the first way that STARTS a search; then waits up to ${WaitSec}s for it to finish)" 'Cyan'
    if (Get-Busy) { Say "   STOP: the ERP is already searching ('Please wait while searching in database...'). Wait for it to finish (or close and reopen the ERP) and run this again." 'Red'; $winner = $null }
    else {
        $winner = $null; $result = $null
        foreach ($m in $methods) {
            try { $r = Invoke-SearchMethod $m $WaitSec } catch { Say "   $($m.Name): error $($_.Exception.Message)" 'Yellow'; continue }
            if (-not $r.Started) { Say ("   no sign of a search: {0}" -f $m.Name) 'Yellow'; [void]$verdict.Add("$($m.Name): did not start a search"); continue }
            $winner = $m; $result = $r
            if ($r.Finished) { Say ("   PASS: {0} STARTED the search and it finished after {1:N1}s: {2}" -f $m.Name, $r.Secs, (Show-Sig $r.Sig)) 'Green'; [void]$verdict.Add("$($m.Name): PASS - search ran and finished in $([int]$r.Secs)s") }
            else { Say ("   PARTIAL: {0} STARTED the search, but it was still running after {1}s (the message 'Please wait while searching in database...' did not go away)" -f $m.Name, $WaitSec) 'Yellow'; [void]$verdict.Add("$($m.Name): search started but did not finish in ${WaitSec}s") }
            break
        }
        if (-not $winner) { Say "   None of the ways made a search start (no busy message, no change in the results)." 'Red' }
    }

    # ---------- 5. Refresh ----------
    if ($winner -and $result.Finished -and $refreshBtn) {
        Say "`n5. REFRESH button on the results toolbar" 'Cyan'
        try {
            $pre = Get-Sig
            $refreshBtn.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
            $t1 = Get-Date
            $sawBusy = $false
            while (((Get-Date) - $t1).TotalSeconds -lt 8) { if (Get-Busy) { $sawBusy = $true; break }; Start-Sleep -Milliseconds 150 }
            while ((Get-Date) -lt $t1.AddSeconds($WaitSec) -and (Get-Busy)) { Start-Sleep -Milliseconds 400 }
            Start-Sleep -Milliseconds 1200
            $post = Get-Sig
            $ok = ($post.Rows -ne '')
            Say ("   {0}: pressed Refresh; the 'searching' message {1}; the list is {2}: {3}" -f $(if ($ok) { 'PASS' } else { 'FAIL' }), $(if ($sawBusy) { 'APPEARED (it re-queries the database)' } else { 'did not appear (it may only redraw)' }), $(if ($post.Key -eq $pre.Key) { 'unchanged' } else { 'different' }), (Show-Sig $post)) $(if ($ok) { 'Green' } else { 'Red' })
            [void]$verdict.Add("Refresh button: $(if ($ok) { 'pressed, list still readable' } else { 'FAIL' }); searching message $(if ($sawBusy) { 'appeared' } else { 'did not appear' })")
        } catch { Say "   FAIL: Refresh could not be pressed: $($_.Exception.Message)" 'Yellow'; [void]$verdict.Add('Refresh button: FAIL') }
    }

    # ---------- 6. optionally search another warehouse ----------
    if ($RestoreTo -and $winner -and $result.Finished) {
        Say "`n6. TYPE '$RestoreTo' and search again" 'Cyan'
        [FP.DriveT]::SetText($eh, $RestoreTo); Start-Sleep -Milliseconds 500
        try { $r2 = Invoke-SearchMethod $winner $WaitSec } catch { $r2 = $null }
        if ($r2 -and $r2.Started -and $r2.Finished) { Say ("   PASS: finished after {0:N1}s: {1}" -f $r2.Secs, (Show-Sig $r2.Sig)) 'Green' }
        else { Say "   the second search did not finish cleanly (the scan box holds '$([FP.DriveT]::GetText($eh))'; search by hand to put things back)" 'Yellow' }
    } elseif ($origText -ne $Warehouse -and -not $winner) {
        [FP.DriveT]::SetText($eh, $origText)
        Say "`n   Scan box put back to '$origText'." 'Gray'
    }
}

Say "`nSUMMARY" 'Cyan'
foreach ($v in $verdict) { Say "   $v" }
$dir = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'FormPlatform\logs'
try {
    . (Join-Path $PSScriptRoot '..\lib\Fp-Common.ps1')
    if (Test-ShareUp) { $dir = Join-FpData "diagnostics\$($env:COMPUTERNAME)" }
} catch { }
if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
$path = Join-Path $dir ("SearchDrive_{0}.txt" -f (Get-Date).ToString('yyyyMMdd-HHmmss'))
$out | Set-Content -LiteralPath $path -Encoding UTF8
try { ($out -join "`r`n") | Set-Clipboard; $clip = 'The whole result is copied to the clipboard: paste it into the chat with Ctrl+V.' } catch { $clip = 'Copy the result from the screen.' }
Write-Host "`nReport saved to $path" -ForegroundColor Green
Write-Host $clip -ForegroundColor Green
