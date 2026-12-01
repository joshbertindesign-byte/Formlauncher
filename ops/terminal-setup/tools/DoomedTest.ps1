<#
  DoomedTest.ps1 - what does the ERP's Doomed tab actually contain?   (diagnostic, run by a person; read-only)

  The rack logger is meant to tick "Doomed" on a rack's Entry row when the ERP dooms it. That needs the Doomed tab's columns, which were
  unknown until a doomed rack showed up. This reads the tab as Windows accessibility sees it and writes down: the column names, the rows
  with every cell, check boxes (a "doomed" tick would be one), any date filter controls, and whether the tab can still be read while
  another tab is in front. It clicks nothing, types nothing and changes nothing in the ERP.

  Before you start, in your NORMAL ERP window: Warehouse Management > the Doomed tab. It covers all sites and has a date filter that
  defaults to today, so set the filter to a day that has doomed racks and make sure the rows show. Leave the Doomed tab in front.

      powershell -ExecutionPolicy Bypass -File "\\<host IP>\<share>\terminal-setup\tools\DoomedTest.ps1"

  Run it BEFORE or AFTER MdiTest.ps1, not at the same time, and with the rack logger paused (it works on your normal ERP window, but a logger
  rebuilding its watcher clicks in the ERP). The report goes to <data>\diagnostics\<PC>\DoomedTest.txt (or this PC's FormPlatform\logs).
  It contains rack serial numbers and article names; blank anything you don't want to share.
#>
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
if (-not ('FP.DoomT' -as [type])) {
Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
namespace FP { public static class DoomT {
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  public static string Text(IntPtr h) { StringBuilder sb = new StringBuilder(512); GetWindowText(h, sb, 512); return sb.ToString(); }
  public static IntPtr[] Children(IntPtr p) { List<IntPtr> l = new List<IntPtr>(); EnumChildWindows(p, delegate(IntPtr h, IntPtr x) { l.Add(h); return true; }, IntPtr.Zero); return l.ToArray(); }
} }
'@
}

$AE = [System.Windows.Automation.AutomationElement]
$T  = [System.Windows.Automation.TreeScope]
$out = New-Object System.Collections.Generic.List[string]
function Say([string]$m, [string]$colour = 'Gray') { Write-Host $m -ForegroundColor $colour; [void]$out.Add($m) }
function Cond($ct) { return (New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $ct)) }

function Read-Grid {
    # Every cell of a list: column name -> value, row by row. Check boxes (no text value) are read as toggles.
    param($Grid)
    $rows = [ordered]@{}; $cols = @{}; $noValue = 0
    foreach ($c in $Grid.FindAll($T::Descendants, (Cond ([System.Windows.Automation.ControlType]::DataItem)))) {
        if ($c.Current.Name -match '^(.+?)\s+Row (\d+)') {
            $col = $matches[1].Trim(); $rk = 'Row ' + $matches[2]      # a text key: an ordered list treats a plain number as a position, not a key
            $cols[$col] = $true
            $val = $null; $p = $null
            if ($c.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$p)) { $val = ([string]$p.Current.Value).Trim() }
            elseif ($c.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$p)) { $val = '[toggle: ' + $p.Current.ToggleState + ']' }
            else { $noValue++ }
            if ($null -ne $val) {
                if (-not $rows.Contains($rk)) { $rows[$rk] = [ordered]@{} }
                $rows[$rk][$col] = $val
            }
        }
    }
    return [pscustomobject]@{ Columns = @($cols.Keys | Sort-Object); Rows = $rows; NoValueCells = $noValue }
}

Say "DoomedTest on $env:COMPUTERNAME at $((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))" 'Cyan'

# ---- 1. the normal ERP window ----
$erps = @($AE::RootElement.FindAll($T::Children, [System.Windows.Automation.Condition]::TrueCondition) | Where-Object { $_.Current.Name -like '*ProvenSys*' })
$normal = @($erps | Where-Object { $_.Current.Name -notlike '*RACK WATCHER*' })
Say "ERP windows found: $($erps.Count) ($($normal.Count) normal)"
if ($normal.Count -eq 0) { Say "No normal ERP window found. Open the normal ERP on the Doomed tab and run this again." 'Red'; exit 1 }
$w = $normal[0]
$mh = [IntPtr]$w.Current.NativeWindowHandle
Say "Using: '$($w.Current.Name)'"
Write-Host ""
Write-Host "Put the DOOMED tab in front, with the date filter on a day that has doomed racks and the rows showing."
[void](Read-Host "Press Enter when it is")

# ---- 2. what accessibility reports ----
Say "`n1. Tabs and windows reported" 'Cyan'
$names = @($w.FindAll($T::Descendants, (Cond ([System.Windows.Automation.ControlType]::Window))) | ForEach-Object { $_.Current.Name })
Say ("   [" + ($names -join ' | ') + "]")
$kids = @([FP.DoomT]::Children($mh) | Where-Object { [FP.DoomT]::Text($_) })
Say ("   titled child windows: " + (($kids | ForEach-Object { [FP.DoomT]::Text($_) }) -join ' | '))

# ---- 3. the list in front ----
Say "`n2. The list in front" 'Cyan'
$grids = @($w.FindAll($T::Descendants, (Cond ([System.Windows.Automation.ControlType]::DataGrid))))
Say "   $($grids.Count) list(s) (grid(s)) visible"
$gi = 0
foreach ($g in $grids) {
    $gi++
    $r = Read-Grid $g
    Say "   list ${gi}: $($r.Rows.Count) row(s) with readable values; $($r.NoValueCells) cell(s) with no readable value"
    Say ("   columns: " + ($r.Columns -join ', '))
    $n = 0
    foreach ($k in $r.Rows.Keys) {
        if ($n -ge 12) { Say "   ... ($($r.Rows.Count - 12) more row(s) not listed)"; break }
        $parts = @(); foreach ($col in $r.Rows[$k].Keys) { if ($r.Rows[$k][$col] -ne '') { $parts += "$col=$($r.Rows[$k][$col])" } }
        Say ("   ${k}: " + ($parts -join ' | '))
        $n++
    }
}

# ---- 4. a date filter, and anything that looks like one ----
Say "`n3. Filter controls (the Doomed tab has a date filter that defaults to today)" 'Cyan'
$shown = 0
foreach ($ct in @([System.Windows.Automation.ControlType]::Edit, [System.Windows.Automation.ControlType]::ComboBox, [System.Windows.Automation.ControlType]::Spinner)) {
    foreach ($e in $w.FindAll($T::Descendants, (Cond $ct))) {
        if ($shown -ge 30) { break }
        $v = ''; $p = $null
        if ($e.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$p)) { $v = [string]$p.Current.Value }
        Say ("   {0}  name '{1}'  id '{2}'  class '{3}'  value '{4}'" -f $ct.ProgrammaticName.Replace('ControlType.', ''), $e.Current.Name, $e.Current.AutomationId, $e.Current.ClassName, $v)
        $shown++
    }
}
if ($shown -eq 0) { Say "   none found" }

# ---- 5. can the Doomed tab be read while another tab is in front? ----
Say "`n4. Can the Doomed tab be read while ANOTHER tab is in front?" 'Cyan'
Write-Host ""
Write-Host "Now click a different tab in the ERP (for example the Warehouses tab) so the Doomed tab is behind it."
[void](Read-Host "Press Enter when another tab is in front")
$doomChild = [IntPtr]::Zero
foreach ($k in $kids) { if ([FP.DoomT]::Text($k) -like '*Doomed*') { $doomChild = $k; break } }
if ($doomChild -eq [IntPtr]::Zero) {
    Say "   No child window with 'Doomed' in its title (it may be a panel inside Warehouse Management rather than its own tab), so it can't be found by handle." 'Yellow'
} else {
    $bgGrid = $null
    foreach ($h in [FP.DoomT]::Children($doomChild)) {
        try { $e = $AE::FromHandle($h); if ($e.Current.ControlType -eq [System.Windows.Automation.ControlType]::DataGrid) { $bgGrid = $e; break } } catch { }
    }
    if (-not $bgGrid) { Say "   Found the Doomed window (title '$([FP.DoomT]::Text($doomChild))') but no list inside it through its handle." 'Yellow' }
    else {
        $r2 = Read-Grid $bgGrid
        Say "   Read the Doomed list from the background: $($r2.Rows.Count) row(s), columns: $($r2.Columns -join ', ')" 'Green'
    }
}

Say "`nDone. You can click any tab you like." 'Cyan'
$dir = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'FormPlatform\logs'
try {
    . (Join-Path $PSScriptRoot '..\lib\Fp-Common.ps1')
    if (Test-ShareUp) { $dir = Join-FpData "diagnostics\$($env:COMPUTERNAME)" }
} catch { }
if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
$path = Join-Path $dir 'DoomedTest.txt'
$out | Set-Content -LiteralPath $path -Encoding UTF8
Write-Host "`nReport saved to $path - paste it (or the screen) back to whoever maintains the scripts. It has rack serial numbers in it; blank any you don't want to share." -ForegroundColor Green
