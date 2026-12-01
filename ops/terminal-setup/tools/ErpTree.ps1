<#
  ErpTree.ps1 - map the ERP window's WHOLE structure, three ways, and search all of it for a word.   (diagnostic; read-only)

  Why: we have been guessing where the ERP puts its tabs (for example the Doomed list) from flat lists and from what is in front. This writes
  down the real tree, without deciding in advance where anything should be:
    A. the Windows window tree (every child window, hidden ones too: class, title, visible or not, position), as a TREE with the parent of each;
    B. the UI Automation tree (every element Windows accessibility offers: type, name, id, class; a grid's cells are not expanded);
    C. the older MSAA accessibility tree (where tab strips often list their tabs and say what pressing them does, with their screen position).
  Then it SEARCHES all three for a word (default: Doomed) and prints, for every hit, the full path from the top of the window down to it.

  It clicks nothing, types nothing and changes nothing. Run it on your NORMAL ERP window (not the hidden "[RACK WATCHER" copy), with the rack
  logger paused (RackLogger.ps1 -Uninstall, then -Stop; -Install afterwards).

  Run it TWICE, so we can see what changes with the front tab:
      1. with the Doomed list in front        (give the run the label  doomed-front)
      2. with the Warehouses list in front    (give the run the label  warehouses-front)
  and, if you can, a third with a Finished Goods list tab open and in front (label fg-front).

      powershell -ExecutionPolicy Bypass -File "\\<host IP>\<share>\terminal-setup\tools\ErpTree.ps1"
      powershell -ExecutionPolicy Bypass -File "...\ErpTree.ps1" -Word Doomed -MaxLines 8000

  The files go to <data>\diagnostics\<PC>\ErpTree_<label>.txt on the share (or this PC's FormPlatform\logs). They can be long (thousands of lines)
  and contain warehouse and article names; attach the file or paste the "SEARCH" section the screen prints at the end.
#>
param([string]$Word = 'Doomed', [int]$MaxLines = 6000)

Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
if (-not ('FP.TreeT' -as [type])) {
Add-Type -ReferencedAssemblies ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory() + 'Accessibility.dll') -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text; using Accessibility;
namespace FP { public static class TreeT {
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

  // every descendant window: handle <tab> parent <tab> visible <tab> class <tab> title <tab> x,y,w,h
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
    string n = "", r = "", d = ""; int x = 0, y = 0, w = 0, hh = 0;
    try { n = a.get_accName(id); } catch { } try { r = Convert.ToString(a.get_accRole(id)); } catch { } try { d = a.get_accDefaultAction(id); } catch { }
    try { a.accLocation(out x, out y, out w, out hh, id); } catch { }
    return "'" + Clean(n) + "' | role " + r + " | action " + Clean(d) + " | at " + x + "," + y + " " + w + "x" + hh;
  }
  static void Walk(IAccessible a, string trail, int depth, int maxDepth, int maxLines, List<string> o) {
    if (a == null || depth > maxDepth || o.Count >= maxLines) return;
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
  public static string[] Msaa(IntPtr h, int maxDepth, int maxLines) {
    List<string> o = new List<string>(); object obj;
    AccessibleObjectFromWindow(h, 0xFFFFFFFC, ref IID, out obj);
    Walk(obj as IAccessible, "window", 0, maxDepth, maxLines, o);
    return o.ToArray();
  }
} }
'@
}

$AE = [System.Windows.Automation.AutomationElement]
$T  = [System.Windows.Automation.TreeScope]
$sections = New-Object System.Collections.Generic.List[string]
$hits = New-Object System.Collections.Generic.List[string]
function Add-Line([string]$s) { [void]$sections.Add($s) }
function Add-Hit([string]$kind, [string]$text, [string]$path) { [void]$hits.Add("[$kind] $text`n      path: $path") }
function Test-Hit([string]$s) { return ($s -and $s.IndexOf($Word, [StringComparison]::OrdinalIgnoreCase) -ge 0) }

Write-Host "ErpTree on $env:COMPUTERNAME - searching for '$Word'" -ForegroundColor Cyan
$erps = @($AE::RootElement.FindAll($T::Children, [System.Windows.Automation.Condition]::TrueCondition) | Where-Object { $_.Current.Name -like '*ProvenSys*' })
$normal = @($erps | Where-Object { $_.Current.Name -notlike '*RACK WATCHER*' })
if ($normal.Count -eq 0) { Write-Host "No normal ERP window found." -ForegroundColor Red; exit 1 }
$w = $normal[0]; $mh = [IntPtr]$w.Current.NativeWindowHandle
Write-Host "Using '$($w.Current.Name)' (process $($w.Current.ProcessId))"
$label = (Read-Host "A short label for this run, e.g. doomed-front, warehouses-front, fg-front").Trim()
if (-not $label) { $label = 'run' }
$label = $label -replace '[^A-Za-z0-9_-]', '_'
$front = (Read-Host "In your own words, what is in front in the ERP right now? (e.g. 'Warehouse Management > Doomed list')").Trim()
Add-Line "ErpTree  label=$label  at $((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))  word='$Word'"
Add-Line "In front (said by the person): $front"
Add-Line "ERP window: '$($w.Current.Name)'  handle $mh  process $($w.Current.ProcessId)"

# ============ A. the Windows window tree ============
Write-Host "A. Windows window tree..." -ForegroundColor Gray
Add-Line ""; Add-Line "=== A. WINDOWS WINDOW TREE (every descendant window; hidden ones too). visible: 1 = shown, 0 = hidden ==="
$rows = New-Object System.Collections.Generic.List[object]
foreach ($ln in [FP.TreeT]::Windows($mh)) {
    $p = $ln -split "`t"
    [void]$rows.Add([pscustomobject]@{ H = [long]$p[0]; Parent = [long]$p[1]; Vis = $p[2]; Class = $p[3]; Title = $p[4]; Rect = $p[5] })
}
$kids = @{}
foreach ($r in $rows) { if (-not $kids.ContainsKey($r.Parent)) { $kids[$r.Parent] = New-Object System.Collections.Generic.List[object] }; [void]$kids[$r.Parent].Add($r) }
$script:aCount = 0
function Print-Win([long]$h, [int]$depth, [string]$trail) {
    if (-not $kids.ContainsKey($h)) { return }
    foreach ($r in $kids[$h]) {
        if ($script:aCount -ge $MaxLines) { return }
        $short = ($r.Class -replace '^WindowsForms10\.', 'WF.')
        Add-Line (('  ' * $depth) + "[{0}] vis {1}  {2}  '{3}'  {4}" -f $r.H, $r.Vis, $short, $r.Title, $r.Rect)
        $script:aCount++
        $t2 = $trail + ' > ' + $(if ($r.Title) { $r.Title } else { $short })
        if (Test-Hit $r.Title) { Add-Hit 'window title' "'$($r.Title)'  (class $short, visible $($r.Vis))" $t2 }
        if ($depth -lt 40) { Print-Win $r.H ($depth + 1) $t2 }
    }
}
Print-Win ([long]$mh) 0 "ERP window"
Add-Line "($($rows.Count) descendant windows in all; $($script:aCount) listed)"

# ============ B. the UI Automation tree ============
Write-Host "B. UI Automation tree (this can take a minute)..." -ForegroundColor Gray
Add-Line ""; Add-Line "=== B. UI AUTOMATION TREE (raw view; a grid's cells are counted, not listed) ==="
$walker = [System.Windows.Automation.TreeWalker]::RawViewWalker
$script:bCount = 0
function Walk-Uia($el, [int]$depth, [string]$trail) {
    if ($script:bCount -ge $MaxLines -or $depth -gt 40) { return }
    $c = $el.Current
    $ct = ($c.ControlType.ProgrammaticName -replace '^ControlType\.', '')
    $nm = [string]$c.Name
    Add-Line (('  ' * $depth) + "$ct  '$nm'  id '$($c.AutomationId)'  class '$($c.ClassName -replace '^WindowsForms10\.', 'WF.')'  offscreen $($c.IsOffscreen)")
    $script:bCount++
    $t2 = $trail + ' > ' + $(if ($nm) { "$ct '$nm'" } else { $ct })
    if (Test-Hit $nm) { Add-Hit 'UIA name' "$ct '$nm'  (id '$($c.AutomationId)', offscreen $($c.IsOffscreen))" $t2 }
    elseif (Test-Hit ([string]$c.AutomationId)) { Add-Hit 'UIA id' "$ct id '$($c.AutomationId)'" $t2 }
    if ($ct -eq 'DataGrid') {
        $n = @($el.FindAll($T::Children, [System.Windows.Automation.Condition]::TrueCondition)).Count
        Add-Line (('  ' * ($depth + 1)) + "(grid: $n top-level children, cells not listed)")
        return
    }
    $ch = $walker.GetFirstChild($el)
    while ($null -ne $ch) { Walk-Uia $ch ($depth + 1) $t2; $ch = $walker.GetNextSibling($ch) }
}
try { Walk-Uia $w 0 "ERP window" } catch { Add-Line "(stopped: $($_.Exception.Message))" }
Add-Line "($($script:bCount) UI Automation elements listed)"

# ============ C. the MSAA tree ============
Write-Host "C. MSAA (older accessibility) tree..." -ForegroundColor Gray
Add-Line ""; Add-Line "=== C. MSAA ACCESSIBILITY TREE of the main window (each line ends with the path to it) ==="
$msaa = @()
try { $msaa = @([FP.TreeT]::Msaa($mh, 14, $MaxLines)) } catch { Add-Line "(MSAA failed: $($_.Exception.Message))" }
foreach ($ln in $msaa) { Add-Line $ln; if (Test-Hit ($ln -replace '\s+<=.*$', '')) { $p2 = ($ln -split '<= ', 2); Add-Hit 'MSAA' ($p2[0].Trim()) ($p2[1] + ' > (this item)') } }
Add-Line "($($msaa.Count) MSAA items listed)"

# ============ search result ============
Add-Line ""; Add-Line "=== SEARCH for '$Word' in all three trees: $($hits.Count) hit(s) ==="
foreach ($h in $hits) { Add-Line $h }

$dir = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'FormPlatform\logs'
try {
    . (Join-Path $PSScriptRoot '..\lib\Fp-Common.ps1')
    if (Test-ShareUp) { $dir = Join-FpData "diagnostics\$($env:COMPUTERNAME)" }
} catch { }
if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
$path = Join-Path $dir "ErpTree_$label.txt"
$sections | Set-Content -LiteralPath $path -Encoding UTF8

Write-Host "`n=== SEARCH for '$Word': $($hits.Count) hit(s) ===" -ForegroundColor Cyan
foreach ($h in $hits) { Write-Host $h }
if ($hits.Count -eq 0) { Write-Host "  none in the Windows tree, the UI Automation tree or the MSAA tree." -ForegroundColor Yellow }
Write-Host "`nThe full map ($($sections.Count) lines) is in:`n  $path" -ForegroundColor Green
Write-Host "Attach that file (or paste the SEARCH section above). It has warehouse and article names in it."
