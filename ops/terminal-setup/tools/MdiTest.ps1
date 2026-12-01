<#
  MdiTest.ps1 - why can't the logger switch back to the Warehouses tab after opening Finished Goods?   (diagnostic, run by a person)

  Runs from the shared folder, on the ERP terminal, against your NORMAL ERP window (not the hidden "[RACK WATCHER" copy).
  It clicks nothing with the mouse and types nothing. It only (1) looks at the ERP's tabs and windows, and (2) asks the ERP to bring a
  tab to the front, twice, in two different ways, and asks YOU whether it worked. Switching tabs changes what is in front in that ERP window
  and nothing else; at the end it tries to put the tab you started on back, and you can click any tab you like.

  Before you start: in that ERP window have Warehouse Management open, and have opened the Finished Goods list as its own tab
  (double-click its row on the Warehouses list). Leave the Finished Goods tab in front. Pause the rack logger first (RackLogger.ps1 -Uninstall, then -Stop: the 5-minute
  watchdog would otherwise restart it, and it clicks in the ERP while rebuilding its watcher), and run -Install again afterwards.

      powershell -ExecutionPolicy Bypass -File "\\<host IP>\<share>\terminal-setup\tools\MdiTest.ps1"

  It writes a report to <data>\diagnostics\<PC>\MdiTest.txt on the share (or this PC's FormPlatform\logs if the share is down) and prints
  where. The report has warehouse names in it; blank any you don't want to share.
#>
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
if (-not ('FP.MdiT' -as [type])) {
Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
namespace FP { public static class MdiT {
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
  public static string Text(IntPtr h) { StringBuilder sb = new StringBuilder(512); GetWindowText(h, sb, 512); return sb.ToString(); }
  public static string Class(IntPtr h) { StringBuilder sb = new StringBuilder(256); GetClassName(h, sb, 256); return sb.ToString(); }
  public static IntPtr[] Children(IntPtr p) { List<IntPtr> l = new List<IntPtr>(); EnumChildWindows(p, delegate(IntPtr h, IntPtr x) { l.Add(h); return true; }, IntPtr.Zero); return l.ToArray(); }
} }
'@
}

$AE = [System.Windows.Automation.AutomationElement]
$T  = [System.Windows.Automation.TreeScope]
$out = New-Object System.Collections.Generic.List[string]
function Say([string]$m, [string]$colour = 'Gray') { Write-Host $m -ForegroundColor $colour; [void]$out.Add($m) }
function YesNo([string]$q) {
    while ($true) {
        $a = (Read-Host "$q (y/n)").Trim().ToLower()
        if ($a -eq 'y' -or $a -eq 'n') { [void]$out.Add("   ANSWER to '$q': $a"); return ($a -eq 'y') }
    }
}
function Test-Name([string]$text, [string]$name) { return ($text -and $name -and ($text -eq $name -or $text.StartsWith("$name - "))) }

function Get-UiState {
    # What Windows accessibility reports right now: the tabs/windows it knows, and the list in front (row count and first descriptions).
    param($Erp)
    $winCond  = New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, [System.Windows.Automation.ControlType]::Window)
    $gridCond = New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, [System.Windows.Automation.ControlType]::DataGrid)
    $itemCond = New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, [System.Windows.Automation.ControlType]::DataItem)
    $names = @($Erp.FindAll($T::Descendants, $winCond) | ForEach-Object { $_.Current.Name })
    $g = $Erp.FindFirst($T::Descendants, $gridCond)
    $desc = @(); $rows = 0
    if ($g) {
        foreach ($c in $g.FindAll($T::Descendants, $itemCond)) {
            if ($c.Current.Name -like 'Description Row*') {
                $rows++
                if ($desc.Count -lt 3) { $p = $null; if ($c.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$p)) { $desc += [string]$p.Current.Value } }
            }
        }
    }
    $listText = if ($g) { "$rows row(s), first: " + ($desc -join '; ') } else { 'no list visible' }
    return "windows/tabs reported: [" + ($names -join ' | ') + "]; list in front: " + $listText
}

Say "MdiTest on $env:COMPUTERNAME at $((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))" 'Cyan'

# ---- 1. find the NORMAL ERP window ----
$erps = @($AE::RootElement.FindAll($T::Children, [System.Windows.Automation.Condition]::TrueCondition) | Where-Object { $_.Current.Name -like '*ProvenSys*' })
$normal = @($erps | Where-Object { $_.Current.Name -notlike '*RACK WATCHER*' })
Say "ERP windows found: $($erps.Count) ($($normal.Count) normal, $($erps.Count - $normal.Count) marked as the rack watcher)"
if ($normal.Count -eq 0) { Say "No normal ERP window found. Open the normal ERP (Warehouse Management open, Finished Goods opened as its own tab) and run this again." 'Red'; exit 1 }
$w = $normal[0]
$mh = [IntPtr]$w.Current.NativeWindowHandle
Say "Using: '$($w.Current.Name)' (process $($w.Current.ProcessId), window handle $mh)"
Write-Host ""
Write-Host "Have the Finished Goods list open as its own tab and IN FRONT in that ERP window."
[void](Read-Host "Press Enter when it is")

# ---- 2. what is there ----
Say "`n1. What Windows accessibility reports right now" 'Cyan'
Say ("   " + (Get-UiState $w))

Say "`n2. The ERP's own child windows with a title (these are what the logger looks for)" 'Cyan'
$kids = @([FP.MdiT]::Children($mh) | Where-Object { [FP.MdiT]::Text($_) })
Say "   $($kids.Count) titled child window(s)"
$shown = 0
foreach ($k in $kids) {
    if ($shown -ge 60) { Say "   ... (more not listed)"; break }
    $par = [FP.MdiT]::GetParent($k)
    Say ("   handle {0}  class '{1}'  title '{2}'  visible: {3}  parent: {4} ('{5}')" -f $k, [FP.MdiT]::Class($k), [FP.MdiT]::Text($k), [FP.MdiT]::IsWindowVisible($k), $par, [FP.MdiT]::Class($par))
    $shown++
}

Say "`n3. Tab-like controls Windows accessibility can see (a tab strip would show up here)" 'Cyan'
$tabCond = New-Object System.Windows.Automation.PropertyCondition($AE::ControlTypeProperty, [System.Windows.Automation.ControlType]::TabItem)
$tabs = @($w.FindAll($T::Descendants, $tabCond))
Say "   $($tabs.Count) tab item(s)"
foreach ($t in $tabs) {
    $pats = @($t.GetSupportedPatterns() | ForEach-Object { $_.ProgrammaticName -replace 'Identifiers\.Pattern$|Pattern$', '' })
    Say ("   '{0}'  can be driven by: {1}" -f $t.Current.Name, ($pats -join ', '))
}

# ---- 3. test A: the logger's own method ----
Say "`n4. Test A: the logger's own way (ask the ERP to activate the 'Warehouse Management' tab)" 'Cyan'
$wm = [IntPtr]::Zero
foreach ($k in $kids) { if (Test-Name ([FP.MdiT]::Text($k)) 'Warehouse Management') { $wm = $k; break } }
if ($wm -eq [IntPtr]::Zero) {
    Say "   No child window is titled exactly 'Warehouse Management' (or 'Warehouse Management - ...'), so the logger never sends the switch at all." 'Yellow'
    Say "   Titles that contain 'Warehouse': $((($kids | ForEach-Object { [FP.MdiT]::Text($_) }) | Where-Object { $_ -like '*Warehouse*' }) -join ' | ')"
    $okA = $false
} else {
    Say "   Found it: handle $wm. Sending the switch..."
    [void][FP.MdiT]::SendMessage([FP.MdiT]::GetParent($wm), 0x0222, $wm, [IntPtr]::Zero)     # WM_MDIACTIVATE, as the logger does
    Start-Sleep -Seconds 3
    Say ("   After 3 seconds: " + (Get-UiState $w))
    $okA = YesNo "Look at the ERP: is the WAREHOUSE MANAGEMENT (Warehouses) tab now in front"
}

# ---- 4. test B: through accessibility ----
Say "`n5. Test B: a different way (select the tab through Windows accessibility)" 'Cyan'
$okB = $null
$cand = @($tabs | Where-Object { $_.Current.Name -like '*Warehouse Management*' })
if ($cand.Count -eq 0) { Say "   No tab item named like 'Warehouse Management' is visible to accessibility, so this way isn't available here." 'Yellow' }
else {
    # put the Finished Goods tab back in front first, so the test starts from the same place
    foreach ($k in $kids) { if (Test-Name ([FP.MdiT]::Text($k)) 'Finished Goods') { [void][FP.MdiT]::SendMessage([FP.MdiT]::GetParent($k), 0x0222, $k, [IntPtr]::Zero); break } }
    Start-Sleep -Seconds 2
    [void](Read-Host "If Finished Goods isn't in front again, click its tab, then press Enter")
    $t = $cand[0]; $p = $null
    if ($t.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$p)) { $p.Select(); Say "   Selected '$($t.Current.Name)' with the selection pattern." }
    elseif ($t.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$p)) { $p.Invoke(); Say "   Invoked '$($t.Current.Name)'." }
    else { Say "   '$($t.Current.Name)' can't be selected or invoked through accessibility." 'Yellow' }
    Start-Sleep -Seconds 3
    Say ("   After 3 seconds: " + (Get-UiState $w))
    $okB = YesNo "Look at the ERP: is the WAREHOUSE MANAGEMENT (Warehouses) tab now in front"
}

# ---- 5. summary ----
Say "`nSUMMARY" 'Cyan'
Say ("   Test A (the logger's way): " + $(if ($okA) { 'WORKED' } else { 'did not work' }))
Say ("   Test B (accessibility): " + $(if ($null -eq $okB) { 'not available' } elseif ($okB) { 'WORKED' } else { 'did not work' }))
Say "   You can click any tab now to leave the ERP as you like."

$dir = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'FormPlatform\logs'
try {
    . (Join-Path $PSScriptRoot '..\lib\Fp-Common.ps1')
    if (Test-ShareUp) { $dir = Join-FpData "diagnostics\$($env:COMPUTERNAME)" }
} catch { }
if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
$path = Join-Path $dir 'MdiTest.txt'
$out | Set-Content -LiteralPath $path -Encoding UTF8
Write-Host "`nReport saved to $path - paste it (or the screen) back to whoever maintains the scripts. Warehouse names are in it; blank any you don't want to share." -ForegroundColor Green
