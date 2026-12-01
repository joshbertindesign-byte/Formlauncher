<#
  BarDump.ps1 - list what the ERP's toolbars offer through the older accessibility interface (MSAA).   (diagnostic; read-only)

  The logger already presses toolbar buttons that way (Refresh, "Open warehouses in new window" on the toolbar called customBar1). The full ERP map
  (ErpTree.ps1) showed those toolbars exist but its main-window MSAA walk did not reach inside them. This reads each window titled
  "customBar1" (and "Navigator") from its OWN window handle and lists every item: name, role, default action, screen position.
  If "Doomed" is a toolbar menu or button, it should show up here.

  It clicks nothing and changes nothing. Run it on your NORMAL ERP window with the Warehouses (or Doomed) list in front.

      powershell -ExecutionPolicy Bypass -File "\\<host IP>\<share>\terminal-setup\tools\BarDump.ps1"

  Report: <data>\diagnostics\<PC>\BarDump.txt (or this PC's FormPlatform\logs).
#>
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
if (-not ('FP.BarT' -as [type])) {
Add-Type -ReferencedAssemblies ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory() + 'Accessibility.dll') -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text; using Accessibility;
namespace FP { public static class BarT {
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("oleacc.dll")] static extern int AccessibleObjectFromWindow(IntPtr h, uint id, ref Guid iid, [MarshalAs(UnmanagedType.IUnknown)] out object o);
  [DllImport("oleacc.dll")] static extern int AccessibleChildren(IAccessible p, int start, int count, [Out] object[] kids, out int got);
  static Guid IID = new Guid("618736E0-3C3D-11CF-810C-00AA00389B71");
  static string Clean(string s) { return (s ?? "").Replace("\t", " ").Replace("\r", " ").Replace("\n", " "); }
  public static string[] WindowsTitled(IntPtr root, string title) {
    List<string> l = new List<string>();
    EnumChildWindows(root, delegate(IntPtr h, IntPtr x) {
      StringBuilder t = new StringBuilder(512); GetWindowText(h, t, 512);
      if (t.ToString() == title) l.Add(h.ToInt64() + "\t" + (IsWindowVisible(h) ? "1" : "0"));
      return true; }, IntPtr.Zero);
    return l.ToArray();
  }
  static void Walk(IAccessible a, int depth, int maxDepth, int maxLines, List<string> o) {
    if (a == null || depth > maxDepth || o.Count >= maxLines) return;
    int n = 0; try { n = a.accChildCount; } catch { } if (n <= 0) return;
    object[] kids = new object[n]; int got = 0;
    try { AccessibleChildren(a, 0, n, kids, out got); } catch { return; }
    for (int i = 0; i < got && o.Count < maxLines; i++) {
      IAccessible ka = kids[i] as IAccessible; object id = ka != null ? (object)0 : kids[i]; IAccessible owner = ka ?? a;
      string nm = "", r = "", d = "", st = ""; int x = 0, y = 0, w = 0, hh = 0;
      try { nm = Clean(owner.get_accName(id)); } catch { } try { r = Convert.ToString(owner.get_accRole(id)); } catch { }
      try { d = Clean(owner.get_accDefaultAction(id)); } catch { } try { st = Convert.ToString(owner.get_accState(id)); } catch { }
      try { owner.accLocation(out x, out y, out w, out hh, id); } catch { }
      o.Add(new string(' ', depth * 2) + "'" + nm + "' | role " + r + " | action " + d + " | state " + st + " | at " + x + "," + y + " " + w + "x" + hh);
      if (ka != null) Walk(ka, depth + 1, maxDepth, maxLines, o);
    }
  }
  public static string[] Items(IntPtr h, int maxDepth, int maxLines) {
    List<string> o = new List<string>(); object obj; AccessibleObjectFromWindow(h, 0xFFFFFFFC, ref IID, out obj);
    Walk(obj as IAccessible, 0, maxDepth, maxLines, o); return o.ToArray();
  }
} }
'@
}
$AE = [System.Windows.Automation.AutomationElement]; $T = [System.Windows.Automation.TreeScope]
$out = New-Object System.Collections.Generic.List[string]
function Say([string]$m, [string]$colour = 'Gray') { Write-Host $m -ForegroundColor $colour; [void]$out.Add($m) }

Say "BarDump on $env:COMPUTERNAME at $((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))" 'Cyan'
$erps = @($AE::RootElement.FindAll($T::Children, [System.Windows.Automation.Condition]::TrueCondition) | Where-Object { $_.Current.Name -like '*ProvenSys*' })
if ($erps.Count -eq 0) { Say "No ERP window found." 'Red'; exit 1 }
Say "ERP windows found: $($erps.Count)"
$defIdx = 0
for ($k = 0; $k -lt $erps.Count; $k++) {
    $marked = ($erps[$k].Current.Name -like '*RACK WATCHER*')
    Say ("   {0}. '{1}'   process {2}   {3}" -f ($k + 1), $erps[$k].Current.Name, $erps[$k].Current.ProcessId, $(if ($marked) { "<- the LOGGER'S hidden copy. NOT this one." } else { '' }))
    if ($marked -and $defIdx -eq $k) { $defIdx = $k + 1 }
}
if ($defIdx -ge $erps.Count) { $defIdx = 0 }
Write-Host "`nUse YOUR normal ERP (the one you work in), NOT the logger's hidden copy ([RACK WATCHER - leave open])."
$ans = (Read-Host "Which number is your normal ERP? [Enter = $($defIdx + 1)]").Trim()
$pickIdx = if ($ans -match '^\d+$' -and [int]$ans -ge 1 -and [int]$ans -le $erps.Count) { [int]$ans - 1 } else { $defIdx }
$w = $erps[$pickIdx]; $mh = [IntPtr]$w.Current.NativeWindowHandle
Say "Using #$($pickIdx + 1): '$($w.Current.Name)' (process $($w.Current.ProcessId))"
$front = (Read-Host "What is in front right now? (e.g. 'Warehouse Management, the Doomed list')").Trim()
Say "In front (said by the person): $front"

foreach ($title in 'customBar1', 'Navigator') {
    Say "`n=== windows titled '$title' ===" 'Cyan'
    foreach ($ln in [FP.BarT]::WindowsTitled($mh, $title)) {
        $p = $ln -split "`t"
        $items = @([FP.BarT]::Items([IntPtr][long]$p[0], 8, 120) | Where-Object { $_ -notmatch "'(System|Application|IME|Minimize|Maximize|Context help|Close|Vertical|Horizontal|Line up|Page up|Page down|Line down|Column left|Page left|Page right|Column right|Position)'" })
        Say ("   window {0}  visible {1}  : {2} accessible item(s)" -f $p[0], $p[1], $items.Count)
        foreach ($it in $items) { Say ("      " + $it.TrimStart()) }
    }
}
$hits = @($out | Where-Object { $_ -match 'doom' })
Say "`n=== items mentioning 'doom': $($hits.Count) ===" 'Cyan'
foreach ($h in $hits) { Say ("   " + $h.Trim()) 'Green' }

$dir = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'FormPlatform\logs'
try { . (Join-Path $PSScriptRoot '..\lib\Fp-Common.ps1'); if (Test-ShareUp) { $dir = Join-FpData "diagnostics\$($env:COMPUTERNAME)" } } catch { }
if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
$path = Join-Path $dir 'BarDump.txt'
$out | Set-Content -LiteralPath $path -Encoding UTF8
Write-Host "`nReport saved to $path - paste the screen." -ForegroundColor Green
