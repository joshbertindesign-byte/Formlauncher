# TabTest.ps1 - can the logger read (and refresh) a warehouse list whose tab is NOT in front?
# Read-only apart from pressing Refresh. Use your normal ERP copy (any copy that is NOT the hidden RACK WATCHER).
#  1. In that copy, open the Production and Finished Goods warehouse lists (each as its own tab),
#     and on the Warehouse Management screen click the Doomed tab.
#  2. Run this script. It asks you to bring each one to the front in turn and press Enter.
#  3. Leave any one of them in front and type "done". It then tries to read all of them.

Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
if (-not ('AccT' -as [type])) {
Add-Type -ReferencedAssemblies ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory() + 'Accessibility.dll') -TypeDefinition @'
using System; using System.Runtime.InteropServices; using Accessibility;
public static class AccT {
  [DllImport("oleacc.dll")] static extern int AccessibleObjectFromWindow(IntPtr h, uint id, ref Guid iid, [MarshalAs(UnmanagedType.IUnknown)] out object o);
  [DllImport("oleacc.dll")] static extern int AccessibleChildren(IAccessible p, int start, int count, [Out] object[] kids, out int got);
  static Guid IID = new Guid("618736E0-3C3D-11CF-810C-00AA00389B71");
  static bool Walk(IAccessible a, int depth, string target) {
    if (a == null || depth > 5) return false;
    int n = 0; try { n = a.accChildCount; } catch {} if (n <= 0) return false;
    object[] kids = new object[n]; int got = 0; try { AccessibleChildren(a, 0, n, kids, out got); } catch { return false; }
    for (int i = 0; i < got; i++) {
      IAccessible ka = kids[i] as IAccessible; object id = ka != null ? (object)0 : kids[i]; IAccessible owner = ka ?? a;
      string name = ""; try { name = owner.get_accName(id) ?? ""; } catch {}
      if (name.Trim().Equals(target, StringComparison.OrdinalIgnoreCase)) { owner.accDoDefaultAction(id); return true; }
      if (ka != null && Walk(ka, depth + 1, target)) return true;
    }
    return false;
  }
  public static bool Press(IntPtr h, string target) { object o; AccessibleObjectFromWindow(h, 0xFFFFFFFC, ref IID, out o); return Walk(o as IAccessible, 0, target); }
}
'@
}

$AE = [System.Windows.Automation.AutomationElement]; $scope = [System.Windows.Automation.TreeScope]; $all = [System.Windows.Automation.Condition]::TrueCondition
function Cond($p, $v) { New-Object System.Windows.Automation.PropertyCondition($p, $v) }
$marker = '[RACK WATCHER'

$erp = $AE::RootElement.FindAll($scope::Children, $all) |
    Where-Object { $_.Current.Name -like '*ProvenSys*' -and -not $_.Current.Name.Contains($marker) } | Select-Object -First 1
if (-not $erp) { Write-Host "No spare ERP copy found (it must not be the RACK WATCHER)."; exit 1 }
Write-Host "Using the spare ERP copy, process $($erp.Current.ProcessId)."

function Read-Grid($g) {
    # first 2 rows: Serial Nr + Description/Article, to show it's really readable
    $rows = @($g.FindAll($scope::Children, $all) | Where-Object { $_.Current.Name -match '^Row \d+$' })
    $sample = foreach ($r in ($rows | Select-Object -First 2)) {
        $vals = foreach ($c in $r.FindAll($scope::Children, $all)) {
            $p = $null
            if ($c.Current.Name -match '^(Serial Nr|Description|Article Number) Row' -and $c.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$p)) { $p.Current.Value }
        }
        ($vals | Where-Object { $_ }) -join ' / '
    }
    "$($rows.Count) rows; first: " + ($sample -join '  |  ')
}

$recorded = [ordered]@{}
while ($true) {
    $ans = Read-Host "Bring a list to the front in the spare copy, click into it once, then press Enter (or type done)"
    if ($ans -eq 'done') { break }
    foreach ($w in $erp.FindAll($scope::Descendants, (Cond $AE::ControlTypeProperty ([System.Windows.Automation.ControlType]::Window)))) {
        $g = $w.FindFirst($scope::Descendants, (Cond $AE::ControlTypeProperty ([System.Windows.Automation.ControlType]::DataGrid)))
        $b = $w.FindFirst($scope::Descendants, (Cond $AE::NameProperty 'customBar1'))
        if (-not $g) { continue }
        $key = $w.Current.Name
        # On Warehouse Management, tell the sub-tabs apart by which columns the grid has
        $hdr = ($g.FindAll($scope::Descendants, (Cond $AE::ControlTypeProperty ([System.Windows.Automation.ControlType]::Header))) | ForEach-Object { $_.Current.Name } | Where-Object { $_ }) -join ','
        $key = "$key  [$($hdr.Substring(0, [Math]::Min(60, $hdr.Length)))]"
        $recorded[$key] = [pscustomobject]@{ Grid = $g.Current.NativeWindowHandle; Bar = $(if ($b) { $b.Current.NativeWindowHandle } else { 0 }) }
        Write-Host "  recorded: $key   (grid handle $($g.Current.NativeWindowHandle))"
        Write-Host "    now:   $(Read-Grid $g)"
    }
}

Write-Host "`n=== Reading every recorded list, whatever tab is in front now ==="
foreach ($k in $recorded.Keys) {
    $rec = $recorded[$k]
    Write-Host "`n$k"
    try {
        $g = $AE::FromHandle([IntPtr]$rec.Grid)
        Write-Host "  read:    $(Read-Grid $g)"
    } catch { Write-Host "  read:    FAILED - $($_.Exception.Message)" }
    if ($rec.Bar) {
        try { $ok = [AccT]::Press([IntPtr]$rec.Bar, 'Refresh'); Write-Host "  refresh: $(if ($ok) { 'pressed' } else { 'button not found' })" } catch { Write-Host "  refresh: FAILED - $($_.Exception.Message)" }
    } else { Write-Host "  refresh: no toolbar recorded" }
}
