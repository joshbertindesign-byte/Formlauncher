<#
  TabPressTest.ps1 - can the ERP's tabs be switched by "pressing" them through the older accessibility interface (MSAA)?   (diagnostic)

  Why: the ERP map (ErpTree.ps1, 1 Dec 2026) showed that the main tab strip ("DotNetBar Bar") lists every tab as an item whose default action
  is "Press", while the standard "activate this window" message the logger used did nothing. This tries the Press, on every main tab, and
  CHECKS BY ITSELF whether the tab really came to the front (it asks Windows accessibility which tab is in front, so you are not asked).
  Then it looks inside the sub-tab strips (the ones titled "tabStrip1") from their own window handles and lists the items they offer, with
  names, actions and screen positions, because the main-window dump doesn't reach into them.

  It presses tabs (that changes which tab is in front in your NORMAL ERP window) and puts you back on the tab you started on. It uses no mouse
  and types nothing. Run it with the rack logger paused (RackLogger.ps1 -Uninstall, then -Stop; -Install afterwards).

  Before you start: in the normal ERP, have these open as tabs: Warehouse Management (the first tab), the Production list, and the Finished Goods
  list (double-click their rows on the Warehouses list). Leave the FIRST tab (Warehouse Management) in front, on the list you want to test with.

      powershell -ExecutionPolicy Bypass -File "\\<host IP>\<share>\terminal-setup\tools\TabPressTest.ps1"

  Report: <data>\diagnostics\<PC>\TabPressTest.txt (or this PC's FormPlatform\logs). It has warehouse names in it.
#>
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
if (-not ('FP.TabT' -as [type])) {
Add-Type -ReferencedAssemblies ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory() + 'Accessibility.dll') -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text; using Accessibility;
namespace FP { public static class TabT {
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("oleacc.dll")] static extern int AccessibleObjectFromWindow(IntPtr h, uint id, ref Guid iid, [MarshalAs(UnmanagedType.IUnknown)] out object o);
  [DllImport("oleacc.dll")] static extern int AccessibleChildren(IAccessible p, int start, int count, [Out] object[] kids, out int got);
  static Guid IID = new Guid("618736E0-3C3D-11CF-810C-00AA00389B71");
  static string Clean(string s) { return (s ?? "").Replace("\t", " ").Replace("\r", " ").Replace("\n", " "); }

  // handles of every descendant window with this exact title: "handle<tab>visible"
  public static string[] WindowsTitled(IntPtr root, string title) {
    List<string> l = new List<string>();
    EnumChildWindows(root, delegate(IntPtr h, IntPtr x) {
      StringBuilder t = new StringBuilder(512); GetWindowText(h, t, 512);
      if (t.ToString() == title) l.Add(h.ToInt64() + "\t" + (IsWindowVisible(h) ? "1" : "0"));
      return true; }, IntPtr.Zero);
    return l.ToArray();
  }

  static IAccessible Root(IntPtr h) { object o; AccessibleObjectFromWindow(h, 0xFFFFFFFC, ref IID, out o); return o as IAccessible; }
  static IAccessible FindBar(IAccessible a, int depth) {
    if (a == null || depth > 12) return null;
    int n = 0; try { n = a.accChildCount; } catch { } if (n <= 0) return null;
    object[] kids = new object[n]; int got = 0;
    try { AccessibleChildren(a, 0, n, kids, out got); } catch { return null; }
    for (int i = 0; i < got; i++) {
      IAccessible ka = kids[i] as IAccessible;
      if (ka == null) continue;
      string nm = ""; int role = 0;
      try { nm = ka.get_accName(0) ?? ""; } catch { }
      try { role = Convert.ToInt32(ka.get_accRole(0)); } catch { }
      if (nm == "DotNetBar Bar" && role == 22) return ka;
      IAccessible r = FindBar(ka, depth + 1); if (r != null) return r;
    }
    return null;
  }
  static void Kid(IAccessible bar, object[] kids, int i, out IAccessible owner, out object id) {
    IAccessible ka = kids[i] as IAccessible; id = ka != null ? (object)0 : kids[i]; owner = ka ?? bar;
  }
  // the items of the main tab strip, in order
  public static string[] TabNames(IntPtr h) {
    IAccessible bar = FindBar(Root(h), 0); if (bar == null) return new string[0];
    int n = 0; try { n = bar.accChildCount; } catch { }
    object[] kids = new object[n]; int got = 0; try { AccessibleChildren(bar, 0, n, kids, out got); } catch { return new string[0]; }
    List<string> l = new List<string>();
    for (int i = 0; i < got; i++) { IAccessible o; object id; Kid(bar, kids, i, out o, out id); string nm = ""; try { nm = o.get_accName(id) ?? ""; } catch { } l.Add(Clean(nm)); }
    return l.ToArray();
  }
  // press the index-th item of the main tab strip (0-based); true if the call went through
  public static bool PressTab(IntPtr h, int index) {
    IAccessible bar = FindBar(Root(h), 0); if (bar == null) return false;
    int n = 0; try { n = bar.accChildCount; } catch { }
    object[] kids = new object[n]; int got = 0; try { AccessibleChildren(bar, 0, n, kids, out got); } catch { return false; }
    if (index < 0 || index >= got) return false;
    IAccessible o; object id; Kid(bar, kids, index, out o, out id);
    try { o.accDoDefaultAction(id); return true; } catch { return false; }
  }

  // every accessible item under a window: name, role, default action, screen position, and the path to it
  static void Walk(IAccessible a, string trail, int depth, int maxDepth, int maxLines, List<string> o) {
    if (a == null || depth > maxDepth || o.Count >= maxLines) return;
    int n = 0; try { n = a.accChildCount; } catch { } if (n <= 0) return;
    object[] kids = new object[n]; int got = 0;
    try { AccessibleChildren(a, 0, n, kids, out got); } catch { return; }
    for (int i = 0; i < got && o.Count >= 0 && o.Count < maxLines; i++) {
      IAccessible ka = kids[i] as IAccessible; object id = ka != null ? (object)0 : kids[i]; IAccessible owner = ka ?? a;
      string nm = "", r = "", d = ""; int x = 0, y = 0, w = 0, hh = 0;
      try { nm = Clean(owner.get_accName(id)); } catch { } try { r = Convert.ToString(owner.get_accRole(id)); } catch { } try { d = Clean(owner.get_accDefaultAction(id)); } catch { }
      try { owner.accLocation(out x, out y, out w, out hh, id); } catch { }
      o.Add(new string(' ', depth * 2) + "'" + nm + "' | role " + r + " | action " + d + " | at " + x + "," + y + " " + w + "x" + hh);
      if (ka != null) Walk(ka, trail + " > " + nm, depth + 1, maxDepth, maxLines, o);
    }
  }
  public static string[] Items(IntPtr h, int maxDepth, int maxLines) {
    List<string> o = new List<string>(); Walk(Root(h), "", 0, maxDepth, maxLines, o); return o.ToArray();
  }
} }
'@
}

$AE = [System.Windows.Automation.AutomationElement]
$T  = [System.Windows.Automation.TreeScope]
$out = New-Object System.Collections.Generic.List[string]
function Say([string]$m, [string]$colour = 'Gray') { Write-Host $m -ForegroundColor $colour; [void]$out.Add($m) }
function Get-Front($erp) {
    # the tab(s) Windows accessibility says are showing: its window names
    $wc = New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, [System.Windows.Automation.ControlType]::Window)
    return @($erp.FindAll($T::Descendants, $wc) | ForEach-Object { $_.Current.Name }) -join ' | '
}

Say "TabPressTest on $env:COMPUTERNAME at $((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))" 'Cyan'
$erps = @($AE::RootElement.FindAll($T::Children, [System.Windows.Automation.Condition]::TrueCondition) | Where-Object { $_.Current.Name -like '*ProvenSys*' })
if ($erps.Count -eq 0) { Say "No ERP window found." 'Red'; exit 1 }
Say "ERP windows found: $($erps.Count)"
$defIdx = 0
for ($k = 0; $k -lt $erps.Count; $k++) {
    $e = $erps[$k]
    $marked = ($e.Current.Name -like '*RACK WATCHER*')
    $state = ''
    try { $wp = $e.GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern); $state = [string]$wp.Current.WindowVisualState } catch { }
    $note = if ($marked) { "<- the LOGGER'S hidden copy ('[RACK WATCHER'). NOT this one." } else { '' }
    Say ("   {0}. '{1}'   process {2}   {3}   {4}" -f ($k + 1), $e.Current.Name, $e.Current.ProcessId, $state, $note)
    if ($marked -and $defIdx -eq $k) { $defIdx = $k + 1 }
}
if ($defIdx -ge $erps.Count) { $defIdx = 0 }
Write-Host ""
Write-Host "Use YOUR normal ERP: the one you work in and can see on screen, NOT the logger's hidden copy (its title ends with [RACK WATCHER - leave open])."
$ans = (Read-Host "Which number is your normal ERP? [Enter = $($defIdx + 1)]").Trim()
$pickIdx = if ($ans -match '^\d+$' -and [int]$ans -ge 1 -and [int]$ans -le $erps.Count) { [int]$ans - 1 } else { $defIdx }
$w = $erps[$pickIdx]; $mh = [IntPtr]$w.Current.NativeWindowHandle
Say "Using #$($pickIdx + 1): '$($w.Current.Name)' (process $($w.Current.ProcessId))"
Write-Host "`nLeave the FIRST tab (Warehouse Management) in front. I will press the other tabs and come back to it."
[void](Read-Host "Press Enter to start")

# ---- 1. the main tab strip ----
Say "`n1. Main tab strip, as MSAA lists it" 'Cyan'
$names = @([FP.TabT]::TabNames($mh))
if ($names.Count -eq 0) { Say "   MSAA found no 'DotNetBar Bar' tab strip in the main window." 'Red'; exit 1 }
for ($i = 0; $i -lt $names.Count; $i++) { Say ("   [{0}] {1}" -f $i, $names[$i]) }
$startFront = Get-Front $w
Say "   In front now (Windows accessibility): $startFront"

# ---- 2. press each one and check ----
Say "`n2. Press each main tab, then ask Windows accessibility which tab is in front" 'Cyan'
$results = @()
for ($i = 0; $i -lt $names.Count; $i++) {
    $before = Get-Front $w
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $sent = [FP.TabT]::PressTab($mh, $i)
    $after = $before; $changed = $false
    while ($sw.Elapsed.TotalSeconds -lt 6) {
        Start-Sleep -Milliseconds 250
        $after = Get-Front $w
        if ($after -ne $before) { $changed = $true; break }
    }
    $ms = [int]$sw.Elapsed.TotalMilliseconds
    $hit = ($after -like "*$($names[$i])*")
    $verdict = if (-not $sent) { 'press call FAILED' } elseif ($hit) { "WORKED in $ms ms" } elseif ($changed) { "changed to something else in $ms ms" } else { 'no change within 6 s' }
    Say ("   [{0}] {1}: {2}.   now in front: {3}" -f $i, $names[$i], $verdict, $after) $(if ($hit) { 'Green' } else { 'Yellow' })
    $results += [pscustomobject]@{ Index = $i; Name = $names[$i]; Worked = $hit; Ms = $ms }
    Start-Sleep -Milliseconds 500
}

# ---- 3. put the person back where they were ----
$homeIdx = -1
for ($i = 0; $i -lt $names.Count; $i++) { if ($startFront -like "*$($names[$i])*") { $homeIdx = $i; break } }
if ($homeIdx -ge 0) { [void][FP.TabT]::PressTab($mh, $homeIdx); Say "`n   Went back to tab [$homeIdx] $($names[$homeIdx])." }
else { Say "`n   Couldn't tell which tab you started on - click the one you want." 'Yellow' }
Start-Sleep -Seconds 1

# ---- 4. inside the page: the sub-tab strips, from their own handles ----
Say "`n3. The sub-tab strips (windows titled 'tabStrip1'), read from their own handles" 'Cyan'
foreach ($ln in [FP.TabT]::WindowsTitled($mh, 'tabStrip1')) {
    $p = $ln -split "`t"
    $h = [IntPtr][long]$p[0]; $vis = $p[1]
    $items = @([FP.TabT]::Items($h, 6, 80) | Where-Object { $_ -notmatch "'(System|Application|IME|Minimize|Maximize|Context help|Close|Vertical|Horizontal|Line up|Page up|Page down|Line down|Column left|Page left|Page right|Column right|Position)'" -and $_ -notmatch "^\s*'' \| role (1|4|9) \|" })
    Say ("   strip handle {0}  visible {1}  : {2} accessible item(s)" -f $p[0], $vis, $items.Count)
    $shown = 0
    foreach ($it in $items) { if ($shown -ge 30) { Say "      ..."; break }; Say ("      " + $it.TrimStart()); $shown++ }
}

# ---- summary ----
$ok = @($results | Where-Object { $_.Worked }).Count
Say "`nSUMMARY: pressing through MSAA switched $ok of $($results.Count) main tabs." $(if ($ok -eq $results.Count) { 'Green' } else { 'Yellow' })
$dir = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'FormPlatform\logs'
try {
    . (Join-Path $PSScriptRoot '..\lib\Fp-Common.ps1')
    if (Test-ShareUp) { $dir = Join-FpData "diagnostics\$($env:COMPUTERNAME)" }
} catch { }
if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
$path = Join-Path $dir 'TabPressTest.txt'
$out | Set-Content -LiteralPath $path -Encoding UTF8
Write-Host "`nReport saved to $path - paste the screen (or attach the file). It has warehouse names in it." -ForegroundColor Green
