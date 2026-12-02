<#
  DropdownProbe.ps1 - can a script choose a warehouse from Warehouse Search's "or choose Warehouse" drop-down, and run that search?   (experiment)

  By hand you click the drop-down's arrow, a list of warehouses (with their IDs) opens, you pick one and press Search: a short, instant list. The scan
  box is a different search (it stuck). This does the by-hand route and writes down what Windows can see at each step:
     1. find the drop-down beside "or choose Warehouse" and report what it is (its window, accessibility info, whether it answers combo-box messages);
     2. click its arrow with a REAL mouse click (your mouse moves for a moment; the ERP must be in front) and list every new window and control that
        appears (the popup list), both through UI Automation and the older MSAA interface;
     3. find the warehouse you asked for (-Pick, default 'Production Abilene') in that list and click it, then read back what the drop-down now shows;
     4. unless -NoSearch: press the Search button (a posted click first, a real click if that does nothing), wait for "Please wait while searching in
        database..." to finish and read the results: row count, the "of N" counter and the first row.
  If the popup can't be handled it is closed with Escape. Nothing else in the ERP is changed. NEVER pick Finished Goods Abilene (about 17,900 racks).

  BEFORE YOU RUN IT: your NORMAL ERP window on Search > Warehouse Search, Common tab, with the ERP idle (no search running). The rack logger stopped.
  Keep your hands off the keyboard and mouse while it runs (about a minute).

      powershell -ExecutionPolicy Bypass -File "C:\Users\Production1\DropdownProbe.ps1"
      powershell -ExecutionPolicy Bypass -File "...\DropdownProbe.ps1" -Pick "Production Abilene" -NoSearch

  A summary is printed and copied to the clipboard; the full report (every element seen) goes to the share's diagnostics folder or this PC's logs.
#>
param([string]$Pick = 'Production Abilene', [switch]$NoSearch, [int]$WaitSec = 60)

Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
if (-not ('FP.ProbeT' -as [type])) {
Add-Type -ReferencedAssemblies ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory() + 'Accessibility.dll') -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text; using Accessibility;
namespace FP { public static class ProbeT {
  [StructLayout(LayoutKind.Sequential)] struct POINT { public int X; public int Y; }
  [DllImport("user32.dll")] static extern IntPtr SendMessageTimeout(IntPtr h, int m, IntPtr w, IntPtr l, uint flags, uint ms, out IntPtr res);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessageTimeout(IntPtr h, int m, IntPtr w, StringBuilder l, uint flags, uint ms, out IntPtr res);
  [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, int m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool GetCursorPos(out POINT p);
  [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] static extern void mouse_event(uint f, uint x, uint y, uint d, UIntPtr e);
  [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("oleacc.dll")] static extern int AccessibleObjectFromWindow(IntPtr h, uint id, ref Guid iid, [MarshalAs(UnmanagedType.IUnknown)] out object o);
  [DllImport("oleacc.dll")] static extern int AccessibleChildren(IAccessible p, int start, int count, [Out] object[] kids, out int got);
  static Guid IID = new Guid("618736E0-3C3D-11CF-810C-00AA00389B71");
  static string Clean(string s) { return (s ?? "").Replace("\t", " ").Replace("\r", " ").Replace("\n", " "); }

  public static string GetText(IntPtr h) { StringBuilder sb = new StringBuilder(1024); IntPtr r; SendMessageTimeout(h, 0x000D, (IntPtr)1024, sb, 2, 1000, out r); return sb.ToString(); }
  public static string Msg(IntPtr h, int m) { IntPtr r; IntPtr ok = SendMessageTimeout(h, m, IntPtr.Zero, IntPtr.Zero, 2, 1000, out r); return ok == IntPtr.Zero ? "no answer" : ((long)r).ToString(); }
  public static void Foreground(IntPtr h) { SetForegroundWindow(h); }
  public static void RealClick(int x, int y) {
    POINT old; GetCursorPos(out old);
    SetCursorPos(x, y); System.Threading.Thread.Sleep(250);
    mouse_event(2, 0, 0, 0, UIntPtr.Zero); System.Threading.Thread.Sleep(90); mouse_event(4, 0, 0, 0, UIntPtr.Zero);
    System.Threading.Thread.Sleep(200); SetCursorPos(old.X, old.Y);
  }
  public static void Key(byte vk) { keybd_event(vk, 0, 0, UIntPtr.Zero); keybd_event(vk, 0, 2, UIntPtr.Zero); }
  static IntPtr Pack(int x, int y) { return (IntPtr)((y << 16) | (x & 0xFFFF)); }
  public static void PostClick(IntPtr h, int x, int y) { PostMessage(h, 0x0200, IntPtr.Zero, Pack(x, y)); PostMessage(h, 0x0201, (IntPtr)1, Pack(x, y)); PostMessage(h, 0x0202, IntPtr.Zero, Pack(x, y)); }

  static string Info(IAccessible a, object id) {
    string n = "", r = "", d = "", v = ""; int st = 0, x = 0, y = 0, w = 0, hh = 0;
    try { n = a.get_accName(id); } catch { } try { r = Convert.ToString(a.get_accRole(id)); } catch { } try { d = a.get_accDefaultAction(id); } catch { }
    try { v = a.get_accValue(id); } catch { } try { st = Convert.ToInt32(a.get_accState(id)); } catch { }
    try { a.accLocation(out x, out y, out w, out hh, id); } catch { }
    return "'" + Clean(n) + "' | role " + r + " | action " + Clean(d) + " | value '" + Clean(v) + "' | state 0x" + st.ToString("X") + " | at " + x + "," + y + " " + w + "x" + hh;
  }
  static DateTime stopAt = DateTime.MaxValue;
  static void Walk(IAccessible a, int depth, int maxDepth, int maxLines, List<string> o) {
    if (a == null || depth > maxDepth || o.Count >= maxLines || DateTime.UtcNow > stopAt) return;
    int n = 0; try { n = a.accChildCount; } catch { } if (n <= 0) return;
    object[] kids = new object[n]; int got = 0;
    try { AccessibleChildren(a, 0, n, kids, out got); } catch { return; }
    for (int i = 0; i < got && o.Count < maxLines; i++) {
      IAccessible ka = kids[i] as IAccessible; object id = ka != null ? (object)0 : kids[i]; IAccessible owner = ka ?? a;
      o.Add(new string(' ', depth * 2) + Info(owner, id));
      if (ka != null) Walk(ka, depth + 1, maxDepth, maxLines, o);
    }
  }
  public static string[] Msaa(IntPtr h, int maxDepth, int maxLines, int seconds) {
    stopAt = DateTime.UtcNow.AddSeconds(seconds);
    List<string> o = new List<string>(); object obj;
    int hr = AccessibleObjectFromWindow(h, 0xFFFFFFFC, ref IID, out obj);
    IAccessible root = obj as IAccessible;
    if (root != null) { o.Add("(window itself) " + Info(root, 0)); Walk(root, 1, maxDepth, maxLines, o); }
    return o.ToArray();
  }
} }
'@
}

$AE  = [System.Windows.Automation.AutomationElement]
$T   = [System.Windows.Automation.TreeScope]
$All = [System.Windows.Automation.Condition]::TrueCondition
$CT  = [System.Windows.Automation.ControlType]
$out = New-Object System.Collections.Generic.List[string]     # the full report
$sum = New-Object System.Collections.Generic.List[string]     # the short summary
function Rep([string]$m) { [void]$out.Add($m) }
function Say([string]$m, [string]$colour = 'Gray') { Write-Host $m -ForegroundColor $colour; [void]$out.Add($m); [void]$sum.Add($m) }
function Cond($ct) { return (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $ct)) }
function Find-Named($root, [string]$name, $ctype) {
    $c = New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, $name)
    if ($ctype) { $c = New-Object System.Windows.Automation.AndCondition($c, (Cond $ctype)) }
    return @($root.FindAll($T::Descendants, $c))
}
function Rect-Of($el) { return $el.Current.BoundingRectangle }
function Where-Is($el) { try { $r = $el.Current.BoundingRectangle; if ($r.IsEmpty -or [double]::IsInfinity($r.X)) { return 'no position' }; return ('{0}x{1} at {2},{3}' -f [int]$r.Width, [int]$r.Height, [int]$r.X, [int]$r.Y) } catch { return 'no position' } }
function Get-Patterns($el) { try { return (($el.GetSupportedPatterns() | ForEach-Object { $_.ProgrammaticName -replace 'PatternIdentifiers\.Pattern$', '' }) -join ',') } catch { return '?' } }
function Get-Val($el) {
    try { $p = $null; if ($el.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$p)) { return ([string]$p.Current.Value).Trim() } } catch { }
    return ''
}
function Describe($el) {
    try {
        $c = $el.Current
        $ct = ($c.ControlType.ProgrammaticName -replace '^ControlType\.', '')
        return ("{0} '{1}' id '{2}' class '{3}' {4}{5} actions: {6}" -f $ct, $c.Name, $c.AutomationId, $c.ClassName, (Where-Is $el), $(if (Get-Val $el) { " value '$(Get-Val $el)'" } else { '' }), (Get-Patterns $el))
    } catch { return '(element went away)' }
}
function Snap-Ids { $d = @{}; foreach ($e in @($w.FindAll($T::Descendants, $All))) { try { $d[($e.GetRuntimeId() -join '.')] = $true } catch { } }; return $d }
function Top-Handles { return @($AE::RootElement.FindAll($T::Children, $All) | Where-Object { $_.Current.ProcessId -eq $erpPid } | ForEach-Object { [int]$_.Current.NativeWindowHandle }) }
function Get-Busy {
    try { if ($ws.FindFirst($T::Descendants, (New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, 'Please wait while searching', [System.Windows.Automation.PropertyConditionFlags]::MatchSubstring)))) { return $true } } catch { }
    return $false
}
function Get-Sig {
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
                        if ($cell) { if ($col -eq 'Serial Nr') { $first = Get-Val $cell } else { $loc = Get-Val $cell } }
                    } catch { }
                }
            }
        } catch { }
    }
    foreach ($tx in @($ws.FindAll($T::Descendants, (Cond $CT::Text)))) { if ($tx.Current.Name -match '^of \d+') { $of = $tx.Current.Name; break } }
    return [pscustomobject]@{ Rows = $rows; Of = $of; First = $first; Loc = $loc; Key = "$rows|$of|$first|$loc" }
}
function Show-Sig($s) { return ("{0} row(s), counter '{1}', first row: serial {2}, location '{3}'" -f $s.Rows, $s.Of, $s.First, $s.Loc) }

Say "DropdownProbe on $env:COMPUTERNAME at $((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))   pick: '$Pick'   search afterwards: $(if ($NoSearch) { 'no' } else { 'yes' })" 'Cyan'

# ---------- 1. find the drop-down ----------
$erps = @($AE::RootElement.FindAll($T::Children, $All) | Where-Object { $_.Current.Name -like '*ProvenSys*' -and $_.Current.Name -notlike '*RACK WATCHER*' })
if ($erps.Count -eq 0) { Say "FAIL: no normal ERP window found." 'Red'; exit 1 }
$w = $erps[0]; $erpPid = $w.Current.ProcessId; $mh = [IntPtr]$w.Current.NativeWindowHandle
$wsl = @(Find-Named $w 'Warehouse Search' $CT::Window)
if ($wsl.Count -eq 0) { Say "FAIL: the Warehouse Search screen is not in front." 'Red'; exit 1 }
$ws = $wsl[0]
$label = @(Find-Named $ws 'or choose Warehouse' $CT::Pane) | Select-Object -First 1
$searchBtn = @(Find-Named $ws 'Search' $CT::Pane) | Select-Object -First 1
$combo = $null
if ($label) {
    $lr = Rect-Of $label; $best = 1e9
    foreach ($c in @($ws.FindAll($T::Descendants, $All))) {
        try {
            if ($c.Current.ControlType -ne $CT::Pane -or [string]$c.Current.ClassName -like '*edit*' -or $c.Current.Name) { continue }
            $r = Rect-Of $c
            if ($r.Width -gt 100 -and $r.X -ge ($lr.X + $lr.Width - 10) -and [Math]::Abs(($r.Y + $r.Height / 2) - ($lr.Y + $lr.Height / 2)) -lt 15 -and ($r.X - $lr.X) -lt $best) { $best = $r.X - $lr.X; $combo = $c }
        } catch { }
    }
}
Say "`n1. THE DROP-DOWN beside 'or choose Warehouse'" 'Cyan'
if (-not $combo -or -not $searchBtn) { Say "FAIL: couldn't find the drop-down ($([bool]$combo)) or the Search button ($([bool]$searchBtn))." 'Red'; exit 1 }
$ch = [IntPtr]$combo.Current.NativeWindowHandle
$cr = Rect-Of $combo
Say ("   found: {0}" -f (Describe $combo))
Say ("   window messages: text '{0}', CB_GETCOUNT {1}, CB_GETCURSEL {2}   (numbers mean it is a standard combo box; 0 / 'no answer' / -1 mean it is not)" -f [FP.ProbeT]::GetText($ch), [FP.ProbeT]::Msg($ch, 0x146), [FP.ProbeT]::Msg($ch, 0x147))
$ms = @([FP.ProbeT]::Msaa($ch, 3, 60, 8))
Say "   MSAA view of it ($($ms.Count) item(s)):"
foreach ($l in ($ms | Select-Object -First 12)) { Say "      $l" }

# ---------- 2. open it ----------
$beforeIds = Snap-Ids
$beforeTop = @(Top-Handles)
[FP.ProbeT]::Foreground($mh); Start-Sleep -Milliseconds 600
$ax = [int]($cr.X + $cr.Width - 9); $ay = [int]($cr.Y + $cr.Height / 2)
Say "`n2. OPEN IT with a real click on its arrow at $ax,$ay" 'Cyan'
[FP.ProbeT]::RealClick($ax, $ay)
Start-Sleep -Milliseconds 1500
$newTop = @(Top-Handles | Where-Object { $beforeTop -notcontains $_ })
$afterIds = Snap-Ids
$newEls = New-Object System.Collections.Generic.List[object]
foreach ($e in @($w.FindAll($T::Descendants, $All))) { try { if (-not $beforeIds.ContainsKey(($e.GetRuntimeId() -join '.'))) { [void]$newEls.Add($e) } } catch { } }
Say "   new top-level windows of the ERP: $($newTop.Count); new elements inside the ERP window: $($newEls.Count)"
$cands = New-Object System.Collections.Generic.List[object]       # things that might be the wanted list entry: @{Where=; X=; Y=; Text=}
foreach ($e in $newEls) { Rep ("      new element: {0}" -f (Describe $e)) }
foreach ($h in $newTop) {
    $te = $null; try { $te = $AE::FromHandle([IntPtr]$h) } catch { }
    if ($te) {
        Say ("   NEW WINDOW: {0}" -f (Describe $te))
        foreach ($e in @($te.FindAll($T::Descendants, $All) | Select-Object -First 300)) { Rep ("      in it: {0}" -f (Describe $e)) }
    }
    $mm = @([FP.ProbeT]::Msaa([IntPtr]$h, 6, 400, 15))
    Say "   MSAA view of that window ($($mm.Count) item(s); first 25 shown, all in the report):"
    $k = 0
    foreach ($l in $mm) { Rep "      msaa: $l"; if ($k -lt 25) { [void]$sum.Add("      $l"); Write-Host "      $l" -ForegroundColor DarkGray }; $k++ }
}
if ($newTop.Count -eq 0 -and $newEls.Count -eq 0) { Say "   NOTHING new appeared: the click may have missed the arrow, or the list is not exposed. (Report the position above.)" 'Yellow' }

# ---------- 3. find and click the wanted entry ----------
Say "`n3. FIND '$Pick' in what opened and click it" 'Cyan'
$target = $null; $how = ''
$uiaPool = @($newEls)
foreach ($h in $newTop) { try { $te = $AE::FromHandle([IntPtr]$h); $uiaPool += @($te.FindAll($T::Descendants, $All)) } catch { } }
foreach ($mode in 'exact', 'contains') {
    if ($target) { break }
    foreach ($e in $uiaPool) {
        try {
            $n = [string]$e.Current.Name; $v = Get-Val $e
            $hit = if ($mode -eq 'exact') { ($n -eq $Pick -or $v -eq $Pick) } else { ($n -like "*$Pick*" -or $v -like "*$Pick*") }
            $r = Rect-Of $e
            if ($hit -and $r.Width -gt 0 -and -not [double]::IsInfinity($r.X)) { $target = @{ X = [int]($r.X + [Math]::Min($r.Width / 2, 60)); Y = [int]($r.Y + $r.Height / 2); Text = (Describe $e) }; $how = "UI Automation ($mode)"; break }
        } catch { }
    }
}
if (-not $target) {
    foreach ($h in $newTop) {
        foreach ($l in @([FP.ProbeT]::Msaa([IntPtr]$h, 6, 400, 15))) {
            if ($l -match "^\s*'([^']*)'.*\| at (-?\d+),(-?\d+) (\d+)x(\d+)$" -and ($Matches[1] -eq $Pick -or $Matches[1] -like "*$Pick*") -and [int]$Matches[4] -gt 0) {
                $target = @{ X = [int]$Matches[2] + [Math]::Min([int]([int]$Matches[4] / 2), 60); Y = [int]$Matches[3] + [int]([int]$Matches[5] / 2); Text = $l.Trim() }; $how = 'MSAA'; break
            }
        }
        if ($target) { break }
    }
}
$picked = $false
if ($target) {
    Say "   found through ${how}: $($target.Text)"
    Say "   clicking it at $($target.X),$($target.Y)"
    [FP.ProbeT]::RealClick($target.X, $target.Y)
    Start-Sleep -Milliseconds 1200
    $picked = $true
} else {
    Say "   NOT FOUND in the new windows or elements. Closing the list with Escape." 'Yellow'
    [FP.ProbeT]::Key(0x1B); Start-Sleep -Milliseconds 600
}
$stillOpen = @(Top-Handles | Where-Object { $beforeTop -notcontains $_ })
if ($stillOpen.Count -gt 0) { Say "   (the popup is still open: sending Escape)" 'Yellow'; [FP.ProbeT]::Key(0x1B); Start-Sleep -Milliseconds 600 }
$ms2 = @([FP.ProbeT]::Msaa($ch, 3, 60, 8))
$now = Describe $combo
Say ("   the drop-down now: {0}" -f $now)
foreach ($l in ($ms2 | Select-Object -First 6)) { Say "      msaa: $l" }
Say ("   window text of it: '{0}'" -f [FP.ProbeT]::GetText($ch))
$sum2 = if ($picked) { "clicked '$Pick' through $how" } else { "could not find '$Pick' in the opened list" }

# ---------- 4. search ----------
$sres = $null
if ($picked -and -not $NoSearch) {
    Say "`n4. PRESS SEARCH and wait for the results" 'Cyan'
    if (Get-Busy) { Say "   STOP: the ERP is already searching." 'Red' }
    else {
        $before = Get-Sig
        $sr = Rect-Of $searchBtn
        [FP.ProbeT]::PostClick([IntPtr]$searchBtn.Current.NativeWindowHandle, [int]($sr.Width / 2), [int]($sr.Height / 2))
        $started = $false; $way = 'a click posted to the Search button'
        $until = (Get-Date).AddSeconds(5)
        while ((Get-Date) -lt $until) { if (Get-Busy) { $started = $true; break }; $s0 = Get-Sig; if ($s0.Rows -ne '' -and $s0.Key -ne $before.Key) { $started = $true; break }; Start-Sleep -Milliseconds 150 }
        if (-not $started) {
            Say "   the posted click did nothing; trying a real click on Search" 'Yellow'
            [FP.ProbeT]::Foreground($mh); Start-Sleep -Milliseconds 400
            [FP.ProbeT]::RealClick([int]($sr.X + $sr.Width / 2), [int]($sr.Y + $sr.Height / 2)); $way = 'a real mouse click on Search'
            $until = (Get-Date).AddSeconds(8)
            while ((Get-Date) -lt $until) { if (Get-Busy) { $started = $true; break }; $s0 = Get-Sig; if ($s0.Rows -ne '' -and $s0.Key -ne $before.Key) { $started = $true; break }; Start-Sleep -Milliseconds 150 }
        }
        if (-not $started) { Say "   no sign of a search after either click (check the screen: is there a popup, or did the pick not stick?)" 'Red' }
        else {
            $t0 = Get-Date
            while ((Get-Date) -lt $t0.AddSeconds($WaitSec) -and (Get-Busy)) { Start-Sleep -Milliseconds 400 }
            $busy = Get-Busy
            Start-Sleep -Milliseconds 1200
            $sres = Get-Sig
            if ($busy) { Say ("   PARTIAL: the search started (by {0}) but was still running after {1}s" -f $way, $WaitSec) 'Yellow' }
            else { Say ("   PASS: started by {0}; finished; {1}" -f $way, (Show-Sig $sres)) 'Green' }
        }
    }
}

Say "`nSUMMARY" 'Cyan'
Say "   drop-down found: yes; opened: $(if ($newTop.Count -gt 0 -or $newEls.Count -gt 0) { 'yes, new windows/controls appeared' } else { 'no new windows or controls seen' })"
Say "   pick: $sum2"
if ($sres) { Say "   search: $(Show-Sig $sres)" }
$dir = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'FormPlatform\logs'
try { . (Join-Path $PSScriptRoot '..\lib\Fp-Common.ps1'); if (Test-ShareUp) { $dir = Join-FpData "diagnostics\$($env:COMPUTERNAME)" } } catch { }
if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
$path = Join-Path $dir ("DropdownProbe_{0}.txt" -f (Get-Date).ToString('yyyyMMdd-HHmmss'))
$out | Set-Content -LiteralPath $path -Encoding UTF8
try { ($sum -join "`r`n") | Set-Clipboard; $clip = 'The summary is copied to the clipboard: paste it into the chat with Ctrl+V.' } catch { $clip = 'Copy the summary from the screen.' }
Write-Host "`nFull report ($($out.Count) lines): $path" -ForegroundColor Green
Write-Host $clip -ForegroundColor Green
