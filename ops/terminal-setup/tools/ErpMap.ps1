# ErpMap.ps1 - maps what the ERP's newest main window exposes to automation, so the rack logger can be
# taught to navigate it. Read-only: it clicks nothing. Runs from the shared folder; writes ErpMap.txt to the share
# (diagnostics\<PC>\) if this PC is set up and can reach it, otherwise to this PC's local FormPlatform\logs folder.
#   Run with the newest ERP copy logged in and showing its main screen (the menu on the left visible).

Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
if (-not ('AccMap' -as [type])) {
Add-Type -ReferencedAssemblies ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory() + 'Accessibility.dll') -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.Collections.Generic; using Accessibility;
public static class AccMap {
  [DllImport("oleacc.dll")] static extern int AccessibleObjectFromWindow(IntPtr h, uint id, ref Guid iid, [MarshalAs(UnmanagedType.IUnknown)] out object o);
  [DllImport("oleacc.dll")] static extern int AccessibleChildren(IAccessible p, int start, int count, [Out] object[] kids, out int got);
  static Guid IID = new Guid("618736E0-3C3D-11CF-810C-00AA00389B71");
  static string Info(IAccessible a, object id) { string n="",r="",d=""; try{n=a.get_accName(id);}catch{} try{r=Convert.ToString(a.get_accRole(id));}catch{} try{d=a.get_accDefaultAction(id);}catch{} return n+" | role "+r+" | action "+d; }
  static void Walk(IAccessible a, string ind, List<string> outp, int depth) {
    if (a == null || depth > 7 || outp.Count > 600) return;
    int n = 0; try { n = a.accChildCount; } catch {} if (n <= 0) return;
    object[] kids = new object[n]; int got = 0; try { AccessibleChildren(a, 0, n, kids, out got); } catch { return; }
    for (int i = 0; i < got; i++) {
      IAccessible ka = kids[i] as IAccessible; object id = ka != null ? (object)0 : kids[i]; IAccessible owner = ka ?? a;
      string info = Info(owner, id);
      if (info.Trim() != "|  role  | action" && !info.StartsWith(" | role 10 |")) outp.Add(ind + info);
      if (ka != null) Walk(ka, ind + "  ", outp, depth + 1);
    }
  }
  public static List<string> Dump(IntPtr h) { var l = new List<string>(); object o; AccessibleObjectFromWindow(h, 0xFFFFFFFC, ref IID, out o); Walk(o as IAccessible, "", l, 0); return l; }
}
'@
}

$AE = [System.Windows.Automation.AutomationElement]
$scope = [System.Windows.Automation.TreeScope]
$all = [System.Windows.Automation.Condition]::TrueCondition
$out = New-Object System.Collections.Generic.List[string]

$w = $AE::RootElement.FindAll($scope::Children, $all) |
    Where-Object { (Get-Process -Id $_.Current.ProcessId -ErrorAction SilentlyContinue).ProcessName -eq 'ERP' -and $_.Current.Name -like '*ProvenSys*' } |
    Sort-Object { (Get-Process -Id $_.Current.ProcessId).StartTime } -Descending | Select-Object -First 1
if (-not $w) { Write-Host "No logged-in ERP main window found."; exit 1 }
$out.Add("Window: $($w.Current.Name)  (process $($w.Current.ProcessId))")

# 1. Panes with their own window handle, by name (the menu, toolbars, trees)
$out.Add(''); $out.Add('=== Named panes ===')
$panes = $w.FindAll($scope::Descendants, $all) | Where-Object { $_.Current.NativeWindowHandle -ne 0 -and $_.Current.Name }
foreach ($p in $panes) { $out.Add("$($p.Current.ControlType.ProgrammaticName.Replace('ControlType.','')) | $($p.Current.AutomationId) | $($p.Current.Name) | handle $($p.Current.NativeWindowHandle)") }

# 2. Older accessibility (MSAA) view of the menu and toolbars - where buttons usually show up
foreach ($p in $panes | Where-Object { $_.Current.ControlType.ProgrammaticName -notmatch 'ScrollBar|Edit' }) {
    $out.Add(''); $out.Add("=== MSAA: $($p.Current.Name) ===")
    try { foreach ($line in [AccMap]::Dump([IntPtr]$p.Current.NativeWindowHandle)) { $out.Add($line) } } catch { $out.Add("(error: $($_.Exception.Message))") }
}

# 3. The whole window in the newer view (first 300 items)
$out.Add(''); $out.Add('=== UI Automation (first 300) ===')
$i = 0
foreach ($e in $w.FindAll($scope::Descendants, $all)) {
    if ($i++ -ge 300) { break }
    $out.Add("$($e.Current.ControlType.ProgrammaticName.Replace('ControlType.','')) | $($e.Current.AutomationId) | $($e.Current.Name)")
}

$dir = Join-Path (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'FormPlatform') 'logs'
try {
    . (Join-Path $PSScriptRoot '..\lib\Fp-Common.ps1')
    if (Test-ShareUp) { $dir = Join-FpData "diagnostics\$($env:COMPUTERNAME)" }
} catch { }
if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
$path = Join-Path $dir 'ErpMap.txt'
$out | Set-Content -Path $path -Encoding UTF8
Write-Host "Saved $($out.Count) lines to $path"
