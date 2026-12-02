<#
  SearchMap.ps1 - map whatever is open in the ERP window, with what each control can DO.   (diagnostic; read-only unless -ExpandCombos is given)

  Written to answer: can the ERP's Warehouse Search screen (and any other screen) be read, and driven, by a script?
  For the screen in front it writes down:
    1. TABS      the main tab strip (older MSAA accessibility), which tab is selected, what pressing each does;
    2. CONTROLS  every control Windows accessibility offers on the front screen: type, name, id, class, enabled, position, current VALUE,
                 tick-box STATE, and which actions it supports (set a value, tick, press, expand, select, scroll);
    3. GRIDS     for every list: whether it reports a row/column count (the "1 of 17897" question), how much it scrolls, its column
                 headers, and the first rows read cell by cell;
    4. WINDOWS   the Windows window tree (every child window, hidden ones too);
    5. SEARCH    every place a word appears (default: Doomed), with its path.
  It clicks nothing, types nothing and changes nothing - unless you add -ExpandCombos, which opens each drop-down for a moment to read its
  items and closes it again (that is the only thing it ever does to the ERP).

  Use your NORMAL ERP window (not a "[RACK WATCHER" copy). Put the screen you want mapped in front first, e.g. Search > Warehouse Search, with
  a search already run so there are rows in Search Results. Run it once per screen you care about.

      powershell -ExecutionPolicy Bypass -File "\\<host IP>\<share>\terminal-setup\tools\SearchMap.ps1"
      powershell -ExecutionPolicy Bypass -File "...\SearchMap.ps1" -Label warehouse-search -ExpandCombos

  The full report goes to <data>\diagnostics\<PC>\SearchMap_<label>_<time>.txt (or this PC's FormPlatform\logs if the share can't be
  reached) and a SHORT summary is printed and copied to the clipboard: paste that. The file has warehouse and article names in it.
#>
param([string]$Word = 'Doomed', [string]$Label = '', [int]$MaxLines = 12000, [int]$MaxGridRows = 8, [int]$MaxSeconds = 240, [switch]$ExpandCombos)

Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
if (-not ('FP.SearchT' -as [type])) {
Add-Type -ReferencedAssemblies ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory() + 'Accessibility.dll') -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text; using Accessibility;
namespace FP { public static class SearchT {
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
  [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetParent(IntPtr h);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("oleacc.dll")] static extern int AccessibleObjectFromWindow(IntPtr h, uint id, ref Guid iid, [MarshalAs(UnmanagedType.IUnknown)] out object o);
  [DllImport("oleacc.dll")] static extern int AccessibleChildren(IAccessible p, int start, int count, [Out] object[] kids, out int got);
  static Guid IID = new Guid("618736E0-3C3D-11CF-810C-00AA00389B71");
  static string Clean(string s) { return (s ?? "").Replace("\t", " ").Replace("\r", " ").Replace("\n", " "); }

  public static string[] Windows(IntPtr root) {
    List<string> l = new List<string>();
    EnumChildWindows(root, delegate(IntPtr h, IntPtr x) {
      StringBuilder t = new StringBuilder(512); GetWindowText(h, t, 512);
      StringBuilder c = new StringBuilder(256); GetClassName(h, c, 256);
      RECT r; GetWindowRect(h, out r);
      l.Add(h.ToInt64() + "\t" + GetParent(h).ToInt64() + "\t" + (IsWindowVisible(h) ? "1" : "0") + "\t" + c.ToString() + "\t" + Clean(t.ToString()) + "\t" + r.Left + "," + r.Top + "," + (r.Right - r.Left) + "," + (r.Bottom - r.Top));
      return true; }, IntPtr.Zero);
    return l.ToArray();
  }
  static string Info(IAccessible a, object id) {
    string n = "", r = "", d = "", v = ""; int st = 0, x = 0, y = 0, w = 0, hh = 0;
    try { n = a.get_accName(id); } catch { } try { r = Convert.ToString(a.get_accRole(id)); } catch { } try { d = a.get_accDefaultAction(id); } catch { }
    try { v = a.get_accValue(id); } catch { } try { st = Convert.ToInt32(a.get_accState(id)); } catch { }
    try { a.accLocation(out x, out y, out w, out hh, id); } catch { }
    return "'" + Clean(n) + "' | role " + r + " | action " + Clean(d) + " | value '" + Clean(v) + "' | state 0x" + st.ToString("X") + ((st & 2) != 0 ? " SELECTED" : "") + ((st & 16) != 0 ? " CHECKED" : "") + " | at " + x + "," + y + " " + w + "x" + hh;
  }
  static DateTime stopAt = DateTime.MaxValue;
  static void Walk(IAccessible a, string trail, int depth, int maxDepth, int maxLines, List<string> o) {
    if (a == null || depth > maxDepth || o.Count >= maxLines || DateTime.UtcNow > stopAt) return;
    int n = 0; try { n = a.accChildCount; } catch { } if (n <= 0) return;
    object[] kids = new object[n]; int got = 0;
    try { AccessibleChildren(a, 0, n, kids, out got); } catch { return; }
    for (int i = 0; i < got && o.Count < maxLines; i++) {
      IAccessible ka = kids[i] as IAccessible; object id = ka != null ? (object)0 : kids[i]; IAccessible owner = ka ?? a;
      string info = Info(owner, id);
      string nm = ""; try { nm = Clean(owner.get_accName(id)); } catch { }
      o.Add(new string(' ', depth * 2) + info + "    <= " + trail);
      if (ka != null) Walk(ka, trail + " > " + (nm.Length > 40 ? nm.Substring(0, 40) : nm), depth + 1, maxDepth, maxLines, o);
    }
  }
  public static string[] Msaa(IntPtr h, int maxDepth, int maxLines, int seconds) {
    stopAt = DateTime.UtcNow.AddSeconds(seconds);
    List<string> o = new List<string>(); object obj;
    AccessibleObjectFromWindow(h, 0xFFFFFFFC, ref IID, out obj);
    Walk(obj as IAccessible, "window", 0, maxDepth, maxLines, o);
    return o.ToArray();
  }
} }
'@
}

$AE  = [System.Windows.Automation.AutomationElement]
$T   = [System.Windows.Automation.TreeScope]
$All = [System.Windows.Automation.Condition]::TrueCondition
$CT  = [System.Windows.Automation.ControlType]
$t0  = Get-Date
$deadline = $t0.AddSeconds($MaxSeconds)
$report  = New-Object System.Collections.Generic.List[string]     # the full file
$summary = New-Object System.Collections.Generic.List[string]     # what is printed and copied
$hits    = New-Object System.Collections.Generic.List[string]
function Rep([string]$s) { [void]$report.Add($s) }
function Sum([string]$s, [string]$colour = 'Gray') { [void]$summary.Add($s); [void]$report.Add($s); Write-Host $s -ForegroundColor $colour }
function Test-Hit([string]$s) { return ($s -and $s.IndexOf($Word, [StringComparison]::OrdinalIgnoreCase) -ge 0) }
function Time-Up { return ((Get-Date) -gt $deadline) }
function Cond($ct) { return (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $ct)) }
function Type-Name($el) { try { return ($el.Current.ControlType.ProgrammaticName -replace '^ControlType\.', '') } catch { return '?' } }

function Get-Patterns($el) {
    try { return (($el.GetSupportedPatterns() | ForEach-Object { $_.ProgrammaticName -replace 'PatternIdentifiers\.Pattern$', '' }) -join ',') } catch { return '?' }
}
function Get-State($el) {
    # what the control holds right now: its value, tick state, selection, expand state
    $parts = @()
    try {
        $p = $null
        if ($el.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$p)) { $parts += ("value='" + ([string]$p.Current.Value) + "'" + $(if ($p.Current.IsReadOnly) { ' (read-only)' } else { '' })) }
        $p = $null
        if ($el.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$p)) { $parts += ('toggle=' + $p.Current.ToggleState) }
        $p = $null
        if ($el.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$p)) { $parts += ('selected=' + $p.Current.IsSelected) }
        $p = $null
        if ($el.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$p)) { $parts += ('expand=' + $p.Current.ExpandCollapseState) }
        $p = $null
        if ($el.TryGetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern, [ref]$p)) { $parts += ('range=' + $p.Current.Value) }
    } catch { }
    return ($parts -join '; ')
}
function Get-Where($el) {
    try {
        $r = $el.Current.BoundingRectangle
        if ($r.IsEmpty -or [double]::IsInfinity($r.Width) -or [double]::IsInfinity($r.X)) { return 'no position' }
        return ('{0}x{1} at {2},{3}' -f [int]$r.Width, [int]$r.Height, [int]$r.X, [int]$r.Y)
    } catch { return 'no position' }
}

Write-Host "SearchMap on $env:COMPUTERNAME  (read-only$(if ($ExpandCombos) { ', except it opens drop-downs briefly' }))" -ForegroundColor Cyan

# ---- the normal ERP window ----
$erps = @($AE::RootElement.FindAll($T::Children, $All) | Where-Object { $_.Current.Name -like '*ProvenSys*' })
$normal = @($erps | Where-Object { $_.Current.Name -notlike '*RACK WATCHER*' })
if ($normal.Count -eq 0) { Write-Host "No normal ERP window found. Open the ERP, put the screen in front, and run this again." -ForegroundColor Red; exit 1 }
$w = $normal | Where-Object { -not $_.Current.IsOffscreen } | Select-Object -First 1
if (-not $w) { $w = $normal[0] }
$mh = [IntPtr]$w.Current.NativeWindowHandle
if (-not $Label) { $Label = (Read-Host "A short label for this run (e.g. warehouse-search); Enter for 'screen'").Trim() }
if (-not $Label) { $Label = 'screen' }
$Label = $Label -replace '[^A-Za-z0-9_-]', '_'
$front = (Read-Host "In your words, what is in front right now? (Enter to skip)").Trim()
Sum "SearchMap  label=$Label  $((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))  on $env:COMPUTERNAME  word='$Word'" 'Cyan'
Sum "In front (said by the person): $front"
Sum "ERP windows: $($erps.Count) ($($normal.Count) normal). Using '$($w.Current.Name)' (process $($w.Current.ProcessId), handle $mh, $(Get-Where $w))"

# ---- 1. TABS (MSAA) ----
Write-Host "1. Tabs..." -ForegroundColor DarkGray
Rep ""; Rep "=== 1. MSAA ACCESSIBILITY TREE of the main window (tabs: items whose action is Press) ==="
$msaa = @()
try { $msaa = @([FP.SearchT]::Msaa($mh, 12, 4000, 45)) } catch { Rep "(MSAA failed: $($_.Exception.Message))" }
foreach ($ln in $msaa) { Rep $ln; if (Test-Hit ($ln -replace '\s+<=.*$', '')) { $p2 = ($ln -split '<= ', 2); [void]$hits.Add("[MSAA] " + $p2[0].Trim() + "`n      path: " + $p2[1]) } }
Rep "($($msaa.Count) MSAA items; the walk is limited to 4000 items / 45 s)"
Sum "`n1. TABS (main tab strip, from MSAA; SELECTED = the one in front)" 'Cyan'
$frameBtn = "^\s*'(Minimize|Maximize|Restore|Context help|Close|Line up|Line down|Page up|Page down|Page left|Page right|Column left|Column right|Scroll .*)'"
$tabLines = @($msaa | Where-Object { $_ -match 'action Press' -and $_ -notmatch $frameBtn })
foreach ($tl in ($tabLines | Select-Object -First 25)) { Sum ('   ' + ($tl.Trim() -replace '\s+<=.*$', '')) }
if ($tabLines.Count -eq 0) { Sum "   (no tab items found through MSAA)" 'Yellow' }

# ---- 2. CONTROLS (UI Automation) ----
$deadline = (Get-Date).AddSeconds($MaxSeconds)
Write-Host "2. Controls..." -ForegroundColor DarkGray
Rep ""; Rep "=== 2. UI AUTOMATION TREE of the front screen (type, name, id, class, enabled, position, state, actions) ==="
$walker = [System.Windows.Automation.TreeWalker]::RawViewWalker
$script:n2 = 0
$inv = New-Object System.Collections.Generic.List[string]
$counts = @{}
$interesting = @('Edit', 'ComboBox', 'CheckBox', 'RadioButton', 'Button', 'Spinner', 'Tab', 'TabItem', 'DataGrid', 'Table', 'List', 'Slider', 'Hyperlink', 'MenuItem', 'SplitButton', 'ToolBar')
function Walk-Uia($el, [int]$depth, [string]$trail) {
    if ($script:n2 -ge $MaxLines -or $depth -gt 40 -or (Time-Up)) { return }
    $ct = Type-Name $el
    $nm = ''; $id = ''; $cls = ''; $en = ''; $off = ''
    try { $c = $el.Current; $nm = [string]$c.Name; $id = [string]$c.AutomationId; $cls = ([string]$c.ClassName -replace '^WindowsForms10\.', 'WF.'); $en = $c.IsEnabled; $off = $c.IsOffscreen } catch { return }
    $st = Get-State $el
    $line = ('  ' * $depth) + "$ct  '$nm'  id '$id'  class '$cls'  enabled $en  offscreen $off  $(Get-Where $el)" + $(if ($st) { "  [$st]" } else { '' })
    Rep $line
    $script:n2++
    if ($counts.ContainsKey($ct)) { $counts[$ct]++ } else { $counts[$ct] = 1 }
    $t2 = $trail + ' > ' + $(if ($nm) { "$ct '$nm'" } else { $ct })
    if ($interesting -contains $ct -and $ct -ne 'DataGrid' -and ($nm -or $id -or $st) -and $inv.Count -lt 120) {
        [void]$inv.Add(("   {0,-11} '{1}'{2}{3}  {4}  actions: {5}" -f $ct, $nm, $(if ($id) { "  id '$id'" } else { '' }), $(if ($st) { "  [$st]" } else { '' }), $(if ($en -eq $false) { '(disabled)' } else { '' }), (Get-Patterns $el)))
    }
    if (Test-Hit $nm) { [void]$hits.Add("[UIA name] $ct '$nm' (id '$id', offscreen $off)`n      path: $t2") }
    elseif (Test-Hit $id) { [void]$hits.Add("[UIA id] $ct id '$id'`n      path: $t2") }
    if ($ct -eq 'DataGrid' -or $ct -eq 'Table') {
        $n = 0; try { $n = @($el.FindAll($T::Children, $All)).Count } catch { }
        Rep (('  ' * ($depth + 1)) + "(grid: $n top-level children; cells are read in section 3)")
        return
    }
    $ch = $null; try { $ch = $walker.GetFirstChild($el) } catch { }
    while ($null -ne $ch) {
        Walk-Uia $ch ($depth + 1) $t2
        if (Time-Up) { return }
        try { $ch = $walker.GetNextSibling($ch) } catch { $ch = $null }
    }
}
try { Walk-Uia $w 0 'ERP window' } catch { Rep "(stopped: $($_.Exception.Message))" }
Rep "($($script:n2) UI Automation elements listed$(if (Time-Up) { '; stopped at the time limit' }))"
Sum "`n2. CONTROLS on the front screen ($($script:n2) elements; a short list of the ones you can type in, tick or press)" 'Cyan'
Sum ("   element counts: " + (($counts.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 12 | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ', '))
foreach ($l in $inv) { Sum $l }
if ($inv.Count -eq 0) { Sum "   (nothing found - the front screen is not offered to Windows accessibility)" 'Yellow' }

# ---- 2b. drop-down contents (only with -ExpandCombos) ----
if ($ExpandCombos) {
    Write-Host "2b. Opening drop-downs briefly..." -ForegroundColor DarkGray
    Sum "`n2b. DROP-DOWN ITEMS (each drop-down was opened for about a second, then closed)" 'Cyan'
    $combos = @($w.FindAll($T::Descendants, (Cond $CT::ComboBox)))
    $ci = 0
    foreach ($cb in $combos) {
        $ci++
        $p = $null; $opened = $false
        try {
            if (-not $cb.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$p)) { Sum "   combo $ci '$($cb.Current.Name)' id '$($cb.Current.AutomationId)': can't be opened by a script (no expand action)"; continue }
            $p.Expand(); $opened = $true; Start-Sleep -Milliseconds 900
            $items = @()
            foreach ($top in @($AE::RootElement.FindAll($T::Children, $All) | Where-Object { $_.Current.ProcessId -eq $w.Current.ProcessId })) {
                foreach ($li in @($top.FindAll($T::Descendants, (Cond $CT::ListItem)))) { $items += [string]$li.Current.Name }
            }
            $items = @($items | Where-Object { $_ } | Select-Object -Unique)
            Sum ("   combo {0} '{1}' id '{2}': {3} item(s): {4}" -f $ci, $cb.Current.Name, $cb.Current.AutomationId, $items.Count, (($items | Select-Object -First 40) -join ' | '))
        } catch { Sum "   combo ${ci}: could not be read ($($_.Exception.Message))" 'Yellow' }
        finally { if ($opened) { try { $p.Collapse() } catch { }; Start-Sleep -Milliseconds 300 } }
    }
    if ($combos.Count -eq 0) { Sum "   no drop-downs found" }
}

# ---- 3. GRIDS ----
$deadline = (Get-Date).AddSeconds($MaxSeconds)
Write-Host "3. Lists..." -ForegroundColor DarkGray
Sum "`n3. LISTS (grids) on the front screen" 'Cyan'
$grids = @($w.FindAll($T::Descendants, (Cond $CT::DataGrid)))
Sum "   $($grids.Count) list(s)"
$gi = 0
foreach ($g in $grids) {
    $gi++
    if (Time-Up) { Sum "   (time limit reached)" 'Yellow'; break }
    Sum ("   list {0}: name '{1}' id '{2}' {3}; actions: {4}" -f $gi, $g.Current.Name, $g.Current.AutomationId, (Get-Where $g), (Get-Patterns $g))
    try {
        $p = $null
        if ($g.TryGetCurrentPattern([System.Windows.Automation.GridPattern]::Pattern, [ref]$p)) { Sum ("      it REPORTS its size: {0} rows x {1} columns (compare with the record counter on screen)" -f $p.Current.RowCount, $p.Current.ColumnCount) }
        else { Sum "      it does not report a row/column count" }
        $p = $null
        if ($g.TryGetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern, [ref]$p)) { Sum ("      scroll: vertical {0}, view shows {1}% of the list, now at {2}%" -f $(if ($p.Current.VerticallyScrollable) { 'yes' } else { 'no' }), [int]$p.Current.VerticalViewSize, [int]$p.Current.VerticalScrollPercent) }
    } catch { Sum "      (size/scroll not readable: $($_.Exception.Message))" }
    $hd = @()
    try { foreach ($h in @($g.FindAll($T::Descendants, (Cond $CT::HeaderItem)))) { if ($h.Current.Name) { $hd += $h.Current.Name } } } catch { }
    $hd = @($hd | Select-Object -Unique)
    if ($hd.Count) { Sum ("      column headers ({0}): {1}" -f $hd.Count, ($hd -join ' | ')) }
    $rows = @{}; $rowKeys = New-Object System.Collections.Generic.List[string]; $cols = @{}; $noVal = 0
    try {
        foreach ($c in @($g.FindAll($T::Descendants, (Cond $CT::DataItem)))) {
            if ($c.Current.Name -match '^(.+?)\s+Row (\d+)') {
                $col = $Matches[1].Trim(); $rk = 'Row ' + $Matches[2]
                $cols[$col] = $true
                $v = $null; $p = $null
                if ($c.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$p)) { $v = ([string]$p.Current.Value).Trim() }
                elseif ($c.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$p)) { $v = '[toggle: ' + $p.Current.ToggleState + ']' }
                else { $noVal++ }
                if ($null -ne $v) {
                    if (-not $rows.ContainsKey($rk)) { $rows[$rk] = @{}; [void]$rowKeys.Add($rk) }
                    $rows[$rk][$col] = $v
                }
            }
        }
    } catch { Sum "      (cells not readable: $($_.Exception.Message))" }
    Sum ("      read cell by cell: {0} row(s) with values, {1} cell(s) with no readable value; columns: {2}" -f $rowKeys.Count, $noVal, (($cols.Keys | Sort-Object) -join ', '))
    $shown = 0
    foreach ($rk in $rowKeys) {
        if ($shown -ge $MaxGridRows) { Sum ("      ... $($rowKeys.Count - $MaxGridRows) more row(s) not listed"); break }
        $pp = @(); foreach ($col in $rows[$rk].Keys) { if ($rows[$rk][$col] -ne '') { $pp += "$col=$($rows[$rk][$col])" } }
        Sum ("      {0}: {1}" -f $rk, ($pp -join ' | '))
        $shown++
    }
    foreach ($rk in $rowKeys) { foreach ($col in $rows[$rk].Keys) { if (Test-Hit $rows[$rk][$col]) { [void]$hits.Add("[grid cell] list $gi $rk $col = '$($rows[$rk][$col])'") } } }
}

# ---- 4. WINDOWS ----
Write-Host "4. Windows..." -ForegroundColor DarkGray
Rep ""; Rep "=== 4. WINDOWS WINDOW TREE (every descendant window; vis 1 = shown) ==="
$wins = New-Object System.Collections.Generic.List[object]
foreach ($ln in [FP.SearchT]::Windows($mh)) {
    $p = $ln -split "`t"
    [void]$wins.Add([pscustomobject]@{ H = [long]$p[0]; Parent = [long]$p[1]; Vis = $p[2]; Class = ($p[3] -replace '^WindowsForms10\.', 'WF.'); Title = $p[4]; Rect = $p[5] })
}
$kids = @{}
foreach ($r in $wins) { if (-not $kids.ContainsKey($r.Parent)) { $kids[$r.Parent] = New-Object System.Collections.Generic.List[object] }; [void]$kids[$r.Parent].Add($r) }
$script:n4 = 0
function Print-Win([long]$h, [int]$depth, [string]$trail) {
    if (-not $kids.ContainsKey($h)) { return }
    foreach ($r in $kids[$h]) {
        if ($script:n4 -ge $MaxLines) { return }
        Rep (('  ' * $depth) + "[{0}] vis {1}  {2}  '{3}'  {4}" -f $r.H, $r.Vis, $r.Class, $r.Title, $r.Rect)
        $script:n4++
        $t2 = $trail + ' > ' + $(if ($r.Title) { $r.Title } else { $r.Class })
        if (Test-Hit $r.Title) { [void]$hits.Add("[window title] '$($r.Title)' (class $($r.Class), visible $($r.Vis))`n      path: $t2") }
        if ($depth -lt 40) { Print-Win $r.H ($depth + 1) $t2 }
    }
}
Print-Win ([long]$mh) 0 'ERP window'
Rep "($($wins.Count) descendant windows; $($script:n4) listed)"
Sum "`n4. WINDOWS: $($wins.Count) child windows in the ERP window (full tree in the file)" 'Cyan'

# ---- 5. SEARCH ----
Rep ""; Rep "=== 5. SEARCH for '$Word': $($hits.Count) hit(s) ==="
foreach ($h in $hits) { Rep $h }
Sum "`n5. SEARCH for '$Word': $($hits.Count) hit(s) in the tabs, controls, lists and windows" 'Cyan'
foreach ($h in ($hits | Select-Object -First 15)) { Sum ("   " + ($h -replace "`n\s+path: ", '   <= ')) }

# ---- save ----
$dir = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'FormPlatform\logs'
try {
    . (Join-Path $PSScriptRoot '..\lib\Fp-Common.ps1')
    if (Test-ShareUp) { $dir = Join-FpData "diagnostics\$($env:COMPUTERNAME)" }
} catch { }
if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
$path = Join-Path $dir ("SearchMap_{0}_{1}.txt" -f $Label, (Get-Date).ToString('yyyyMMdd-HHmmss'))
$report | Set-Content -LiteralPath $path -Encoding UTF8
$took = [int]((Get-Date) - $t0).TotalSeconds
try { ($summary -join "`r`n") | Set-Clipboard; $clip = 'The summary above is copied to the clipboard: paste it into the chat with Ctrl+V.' } catch { $clip = 'Copy the summary above from the screen.' }
Write-Host "`nDone in ${took}s. The full report ($($report.Count) lines) is in:`n  $path" -ForegroundColor Green
Write-Host $clip -ForegroundColor Green
