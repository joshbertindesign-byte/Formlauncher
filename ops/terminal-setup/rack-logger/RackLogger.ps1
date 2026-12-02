<#
  RackLogger.ps1 - logs new rack serial numbers from ProvenSys ERP into Excel.

  RUNS FROM THE SHARED FOLDER. Nothing is copied to the PC except the small start-up stub (../LOCAL-DRIVE-ONLY/).
  Where things go (full table: ../README.md, "What lives where"):
    - history, purge audit trail, health log, workbook copies, this PC's settings, heartbeat -> the SHARE (data folder).
      If the share can't be reached, lines wait in a local outbox and are sent when it is back; nothing is lost.
    - the encrypted ERP login, the "already seen" lists and the log -> THIS PC only (%LOCALAPPDATA%\FormPlatform\).
  Run Setup-Terminal.ps1 once on each PC first: it tells this script where the share is.

  First run  -Setup  on each PC: it reads the ERP's Warehouses list and saves which warehouse is
  Production (and optionally Finished Goods) for that PC. No plant-specific names or IDs are kept in this script.
  The logger keeps its own hidden copy of the ERP (the "watcher") with the Production list open as the tab in front. The script marks that copy "[RACK WATCHER - leave open]", moves it
  off-screen (no taskbar button), and puts it back when the logger stops.

  How it works:
    1. Presses Refresh on the watcher's Production list every 10 seconds (every 3 seconds for a
       while after a "Label" print job) through Windows accessibility - no mouse, nothing on screen.
    2. Adds each new rack to the next empty row of Goal_Tracker_Picker > Entry (Serial#, Profile#, Color, Time,
       ERP Article) and to the history CSV on the share. Profile# and Color come from the ERP tables on the Lists tab.

  Commands (run in a NORMAL, not Administrator, PowerShell window). From the shared folder, with its path in $rl:
      $rl = "<tools folder>\rack-logger\RackLogger.ps1"
      powershell -ExecutionPolicy Bypass -File $rl -Status
  Each command below is added after that, e.g.  ... -File $rl -Setup
      -Setup         pick this PC's Production / Finished Goods warehouses (by ID), the ERP program, the printer, the workbook location
      -SetErpLogin   save the ERP login (encrypted, on this PC only) so the watcher copy can be restarted automatically
      -Install       start automatically at Windows login (hidden) and every 5 minutes if stopped, and start it now
      -Uninstall     stop starting automatically
      -Stop          stop the running logger (it puts the watcher window back)
      -Status        show the last lines of the log
      -Health        show the health log (Finished Goods racks never seen in Production, restarts, Excel trouble)
      -ShowWatcher   bring the watcher ERP copy back on screen (e.g. after a crash)
      -TestRestart   open, log in and set up a NEW watcher copy right now (to test the auto-restart)
      -Test          one refresh + read, logs nothing
      -Backfill "11/30/2026 2:00 PM"   add every rack on the list that entered since then and isn't on Entry yet
      -Purge "100001,100002"                          remove those racks from Entry (asks for a reason, keeps an audit copy)
      -Purge "11/30/2026 6:00 PM to 12/1/2026 6:00 AM" remove every row whose Time falls in that range
      -Restore "20261201-071500"   put back everything from that purge (or give serial numbers)
      -PurgeLog      list every purge and restore so far
      -FixColors     fill in blank Profile#/Color on rows that have an ERP Article (e.g. after adding a color code)
      -Shortcuts     make the Goal Tracker icon on the Desktop and in the Start menu (-Install does this too; you pin it to the taskbar yourself, once)
      -ExportMap     write a copy of the Lists-tab maps (ERP article -> Profile#/Color, color codes) to the share now (it also happens every 30 minutes while the logger runs)
      -Migrate       one time, on a PC that ran the older Documents-based logger: copy its files to where they live now (copies only; deletes nothing)
      (no command)   run in this window (Ctrl+C to stop)
#>
param([switch]$Test, [switch]$Install, [switch]$Uninstall, [switch]$Stop, [switch]$Status, [switch]$ShowWatcher, [string]$Backfill, [switch]$SetErpLogin, [switch]$TestRestart,
      [string]$Purge, [string]$Restore, [string]$Reason, [switch]$PurgeLog, [switch]$FixColors, [switch]$Setup, [switch]$Health, [switch]$Migrate, [switch]$ExportMap, [switch]$Shortcuts)

# ======================= Settings =======================
$PrinterName     = ''                       # label printer to watch for print jobs ('' = the first Zebra printer found; -Setup can set it)
$WatchScreen     = ''                       # set from the -Setup file (the Production list's tab name)
$ToolbarName     = 'customBar1'
$RefreshButton   = 'Refresh'
$CheckEvery      = 3                        # seconds between refreshes after a print...
$CheckFor        = 120                      # ...for up to this many seconds (stops once the rack is found)
$PollSeconds     = 10                       # refresh this often all the time, even if a print wasn't caught
$ReadDelayMs     = 1000                     # wait this long after pressing Refresh before reading (lets the ERP finish reloading)
$AlertAfterMin   = 2                        # pop up a warning if the watcher copy has been missing this long (repeats hourly)
$CatchUpMinutes  = 720                      # on (re)start, racks that entered within this many minutes and aren't logged yet still get logged
$MaxNewPerCheck  = 8                        # more "new" racks than this in one check = probably the wrong screen; log nothing and warn
$ErpExe          = ''                       # ERP program to start ('' = taken from a running ERP copy; -Setup saves it)
$WarehouseToOpen = ''                       # Production warehouse name and ID, set by -Setup: the row to double-click on the
$WarehouseId     = ''                       # ERP's Warehouses list, found by its ID in the Serial Nr column
$WakeClickFromTry = 3                      # a slow ERP copy is only waited for on the first tries; from this try on its title bar is clicked to wake it
$AutoRestart     = $true                    # relaunch + log in + open the list if the watcher copy crashes or freezes
$RestartAfterSec = 60                       # watcher gone / frozen this long before restarting it
$HideWatcher     = $true                    # move the watcher ERP copy off-screen and off the taskbar while running
$WorkbookName    = 'Goal_Tracker_Picker'    # workbook to write into (name starts with this)
$SheetName       = 'Entry'                  # rows 11-2010: A Serial#, B Profile#, C Color, I Time, K ERP Article
$SheetPassword   = ''                       # Entry sheet protection password (blank = none). Must match the workbook.
$FirstRow        = 11
$LastRow         = 2010
$TaskName        = 'RackLogger watchdog'
$FgCheckMinutes  = 20                       # how often to compare Finished Goods against what Production logged

# ---- Where things go. See ../README.md "What lives where".  (Fp-Common.ps1 is on the share, next to this folder.)
. (Join-Path $PSScriptRoot '..\lib\Fp-Common.ps1')
try { $Fp = Get-FpTerminal } catch { Write-Host $_.Exception.Message -ForegroundColor Yellow; exit 1 }
$FpBuild = Get-FpBuild
if ($Setup -or $Install -or $SetErpLogin -or $Migrate) { Write-Host "Terminal scripts: $FpBuild" -ForegroundColor DarkGray }
$Pc = $env:COMPUTERNAME

# THIS PC ONLY (local drive): secrets, what the logger has already seen, its log. Safe to lose except the ERP login.
$StateDir        = Get-FpLocalDir 'state'
$StateFile       = Join-Path $StateDir 'RackLogger_seen.txt'
$LastGoodFile    = Join-Path $StateDir 'RackLogger_lastgood.txt'   # when the list was last read successfully
$FgBaselineFile  = Join-Path $StateDir 'RackLogger_fg_baseline.txt'   # racks already in Finished Goods at the first check (never flagged)
$FgReportedFile  = Join-Path $StateDir 'RackLogger_fg_reported.txt'   # racks already written to the health log (flagged once only)
$StopFile        = Join-Path $StateDir 'RackLogger.stop'
$PauseFile       = Join-Path $StateDir 'RackLogger.pause'          # while this exists the logger holds new rows instead of writing them
$CredFile        = Join-Path (Get-FpLocalDir 'secrets') 'RackLogger_erp.cred'   # ERP login, encrypted for this Windows user on this PC (never on the share)
$LogFile         = Join-Path (Get-FpLocalDir 'logs') 'RackLogger_log.txt'       # copied to the share every 5 minutes (logs\<PC>\)

# THE SHARE (data folder). Lines go through the local outbox when the share can't be reached.
$HistoryRel      = "rack-logger\rack-history_$Pc.csv" # every logged rack, schema 2 (one file per PC). A reader ignores a repeated serial.
$EventsRel       = "rack-logger\rack-events_$Pc.csv"   # later steps of a rack's life (arrived in Finished Goods...); one file per PC
$MapRel          = 'rack-logger\article-map.csv'       # a copy of the Lists-tab maps, so the platform has its own
$HistoryLegacy   = "rack-logger\history_$Pc.csv"      # the older 6-column file, only ever copied here by -Migrate and never written to
$HealthRel       = 'rack-logger\health.csv'          # things worth a look: Finished Goods racks never seen in Production, restarts, Excel trouble
$PurgeLogFile    = Join-FpData 'rack-logger\purges.csv'     # audit trail: every purged row (all its values) and every restore
$BackupDir       = Join-FpData 'rack-logger\backups'        # a full copy of the workbook is saved here before each purge/restore
$HealthFile      = Join-FpData $HealthRel
# ========================================================

# ---- Per-terminal settings, written by -Setup: on the share (config\<PC>\rack-logger.json), with a copy on this PC for when the share is down
$WatchName  = $WarehouseToOpen              # the Production list's tab is titled like this (e.g. "<warehouse name> - <company>")
$FgId = ''; $FgName = ''; $DoomedOn = $false
$cfg = $null
try { $cfg = Get-FpPcSettings 'rack-logger' } catch { Write-Host "Couldn't read this PC's settings ($($_.Exception.Message))." }
if ($cfg) {
    try {
        if ($cfg.ProductionId)   { $WarehouseId = [string]$cfg.ProductionId; $WarehouseToOpen = [string]$cfg.ProductionName; $WatchName = $WarehouseToOpen; $WatchScreen = "$WatchName*" }
        if ($cfg.FinishedGoodsId) { $FgId = [string]$cfg.FinishedGoodsId; $FgName = [string]$cfg.FinishedGoodsName }
        $DoomedOn = [bool]$cfg.CheckDoomed
        if ($cfg.ErpExe)      { $ErpExe = [string]$cfg.ErpExe }
        if ($cfg.PrinterName) { $PrinterName = [string]$cfg.PrinterName }
    } catch { Write-Host "This PC's settings look damaged ($($_.Exception.Message)) - run -Setup again." }
}
$WorkbookPath = Get-FpWorkbookPath $cfg     # opened at startup if Excel isn't running (on the share unless -Setup chose another place)

Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms

# Helper that presses toolbar buttons through the older Windows accessibility interface (MSAA).
if (-not ('Acc' -as [type])) {
Add-Type -ReferencedAssemblies ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory() + 'Accessibility.dll') -TypeDefinition @'
using System; using System.Runtime.InteropServices; using Accessibility;
public static class Acc {
  [DllImport("oleacc.dll")] static extern int AccessibleObjectFromWindow(IntPtr h, uint id, ref Guid iid, [MarshalAs(UnmanagedType.IUnknown)] out object o);
  [DllImport("oleacc.dll")] static extern int AccessibleChildren(IAccessible p, int start, int count, [Out] object[] kids, out int got);
  static Guid IID = new Guid("618736E0-3C3D-11CF-810C-00AA00389B71");
  static bool Walk(IAccessible a, int depth, string target) {
    if (a == null || depth > 5) return false;
    int n = 0; try { n = a.accChildCount; } catch {} if (n <= 0) return false;
    object[] kids = new object[n]; int got = 0;
    try { AccessibleChildren(a, 0, n, kids, out got); } catch { return false; }
    for (int i = 0; i < got; i++) {
      IAccessible ka = kids[i] as IAccessible; object id = ka != null ? (object)0 : kids[i]; IAccessible owner = ka ?? a;
      string name = ""; try { name = owner.get_accName(id) ?? ""; } catch {}
      if (name.Trim().Equals(target, StringComparison.OrdinalIgnoreCase)) { owner.accDoDefaultAction(id); return true; }
      if (ka != null && Walk(ka, depth + 1, target)) return true;
    }
    return false;
  }
  public static bool Press(IntPtr h, string target) {
    object o; AccessibleObjectFromWindow(h, 0xFFFFFFFC, ref IID, out o);
    return Walk(o as IAccessible, 0, target);
  }
}
'@
}

$AE    = [System.Windows.Automation.AutomationElement]
$Scope = [System.Windows.Automation.TreeScope]
$All   = [System.Windows.Automation.Condition]::TrueCondition
function New-Cond($prop, $val) { New-Object System.Windows.Automation.PropertyCondition($prop, $val) }
function Stamp { (Get-Date).ToString('HH:mm:ss') }

if (-not ('RL.W32v6' -as [type])) {
Add-Type -Namespace RL -Name W32v6 -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern bool SetWindowText(IntPtr h, string text);
[DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
[DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int i, int v);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint f);
[StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left; public int Top; public int Right; public int Bottom; }
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
[DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
[DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr pid);
[DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
[DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
[DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
[DllImport("user32.dll")] public static extern void mouse_event(uint f, uint x, uint y, uint d, UIntPtr e);
[DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint f, UIntPtr e);
[StructLayout(LayoutKind.Sequential)] public struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
[DllImport("user32.dll")] public static extern bool GetLastInputInfo(ref LASTINPUTINFO p);
public static double IdleSeconds() {
    LASTINPUTINFO i = new LASTINPUTINFO(); i.cbSize = (uint)Marshal.SizeOf(i);
    GetLastInputInfo(ref i);
    return ((uint)Environment.TickCount - i.dwTime) / 1000.0;
}
'@
}

if (-not ('RL.Win1' -as [type])) {
Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices; using System.Text;
namespace RL { public static class Win1 {
    delegate bool EnumProc(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
    public static string Text(IntPtr h) { StringBuilder sb = new StringBuilder(512); GetWindowText(h, sb, 512); return sb.ToString(); }
    public static IntPtr[] Children(IntPtr p) { List<IntPtr> l = new List<IntPtr>(); EnumChildWindows(p, delegate(IntPtr h, IntPtr x) { l.Add(h); return true; }, IntPtr.Zero); return l.ToArray(); }
} }
'@
}

# ---------- Tabs inside an ERP copy (each open list is its own window, even when its tab is behind another) ----------
function Test-ScreenName($text, $name) { $text -and $name -and ($text -eq $name -or $text.StartsWith("$name - ")) }
function Get-MdiChild([IntPtr]$main, $name) {
    # The window of the tab called $name inside this ERP copy (found even when the tab isn't in front), or 0.
    foreach ($h in [RL.Win1]::Children($main)) { if (Test-ScreenName ([RL.Win1]::Text($h)) $name) { return $h } }
    return [IntPtr]::Zero
}
function Set-MdiActive([IntPtr]$child) {
    # Bring a tab to the front inside its ERP copy (the standard "activate this document" message - no mouse, no focus change).
    if ($child -eq [IntPtr]::Zero) { return }
    [RL.Win1]::SendMessage([RL.Win1]::GetParent($child), 0x0222, $child, [IntPtr]::Zero) | Out-Null   # WM_MDIACTIVATE
}
function Find-Screen($erp, $name) {
    # The tab called $name in this ERP copy, if it's the one showing (the ERP only reports the tab in front).
    if (-not $erp -or -not $name) { return $null }
    $winCond = New-Cond $AE::ControlTypeProperty ([System.Windows.Automation.ControlType]::Window)
    $erp.FindAll($Scope::Descendants, $winCond) | Where-Object { Test-ScreenName $_.Current.Name $name } | Select-Object -First 1
}
function Get-GridInBackground([IntPtr]$tab) {
    # The rack grid of a tab that's NOT in front, found through its window handle.
    foreach ($h in [RL.Win1]::Children($tab)) {
        try { $e = $AE::FromHandle($h); if ($e.Current.ControlType -eq [System.Windows.Automation.ControlType]::DataGrid) { return $e } } catch { }
    }
    return $null
}

# ---------- Health log ----------
function Write-Health($kind, $serial, $article, $detail) {
    Write-Host "$(Stamp) [health] $kind $serial $detail"
    try {
        # to the share; if it can't be reached (or the file is open in Excel) the line waits in the local outbox
        Add-FpCsvRow $HealthRel ([pscustomobject]@{ When = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); PC = $env:COMPUTERNAME; Kind = $kind; Serial = $serial; Article = $article; Detail = $detail })
    } catch { }   # the line is still in the log file
}
$script:HealthLast = @{}
function Write-HealthOnce($key, $kind, $detail, [int]$everyMin = 240) {
    # Same problem again: health log at most every few hours.
    if (-not $script:HealthLast.ContainsKey($key) -or ((Get-Date) - $script:HealthLast[$key]).TotalMinutes -ge $everyMin) {
        $script:HealthLast[$key] = Get-Date; Write-Health $kind '' '' $detail
    }
}

function Find-ErpExe {
    # The ERP program's path, taken from any running ERP copy.
    $p = Get-Process | Where-Object { $_.MainWindowTitle -like '*ProvenSys*' -and $_.Path } | Select-Object -First 1
    if ($p) { return $p.Path } else { return '' }
}
function Find-LabelPrinter {
    $p = Get-Printer -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'ZDesigner|Zebra' } | Select-Object -First 1
    if ($p) { return $p.Name } else { return '' }
}
function Assert-Setup {
    if (-not $WarehouseId) { Write-Host "This PC's rack logger isn't set up yet (no warehouse chosen). Run it with -Setup." -ForegroundColor Yellow; exit 1 }
}

[RL.W32v6]::SetProcessDPIAware() | Out-Null    # same pixel units for UI Automation and the mouse, whatever the display scaling
$script:WatcherPid = $null
$Marker = ' [RACK WATCHER - leave open]'
$script:SavedPos = @{}          # window handle -> original position, so it can be put back

# ---------- Finding the watcher copy ----------
function Get-ErpWindows {
    @($AE::RootElement.FindAll($Scope::Children, $All) | Where-Object { $_.Current.Name -like '*ProvenSys*' })
}

function Set-Marker($erp) {
    $name = $erp.Current.Name
    if (-not $name.Contains($Marker)) { [RL.W32v6]::SetWindowText([IntPtr]$erp.Current.NativeWindowHandle, $name + $Marker) | Out-Null }
}

function Get-ScreenIn($erp, [switch]$Strict) {
    # The Production list inside one ERP copy, or $null.
    if (-not $erp) { return $null }
    $hit = Find-Screen $erp $WatchName
    if ($hit) { return $hit }
    if ($Strict) { return $null }
    # Some copies (e.g. minimized) don't report the screen's name - accept the copy if it shows a rack list,
    # but never when another known list (Finished Goods, Warehouse Management) is the one showing.
    foreach ($other in @($FgName, 'Warehouse Management')) { if ($other -and (Find-Screen $erp $other)) { return $null } }
    $hasBar = $erp.FindFirst($Scope::Descendants, (New-Cond $AE::NameProperty $ToolbarName))
    if ($hasBar -and (Read-Racks $erp).Count -gt 0) { return $erp }
    return $null
}

function Get-WatcherErp {
    # 1. the ERP window whose title carries the marker
    # 2. otherwise the same process as before (the ERP reset its title) - re-mark it
    # 3. otherwise, if 2+ ERP copies are open and exactly ONE has the Production list itself open (by name), pick that one
    $erps = Get-ErpWindows
    $w = $erps | Where-Object { $_.Current.Name.Contains($Marker) } | Select-Object -First 1
    if (-not $w -and $script:WatcherPid) {
        $w = $erps | Where-Object { $_.Current.ProcessId -eq $script:WatcherPid } | Select-Object -First 1
        if ($w) { Set-Marker $w }
    }
    if (-not $w -and $erps.Count -ge 2) {
        $withList = @($erps | Where-Object { Get-ScreenIn $_ -Strict })
        if ($withList.Count -eq 1) {
            $w = $withList[0]; Set-Marker $w
            Write-Host "$(Stamp) Picked the ERP copy with process ID $($w.Current.ProcessId) as the rack watcher."
        }
    }
    if ($w) { $script:WatcherPid = $w.Current.ProcessId; if ($HideWatcher) { Hide-Watcher $w } }
    return $w
}

function Get-WatchScreen { Get-ScreenIn (Get-WatcherErp) }

# ---------- Hiding / showing the watcher copy ----------
function Hide-Watcher($erp) {
    $h = [IntPtr]$erp.Current.NativeWindowHandle
    if ($h -eq [IntPtr]::Zero) { return }
    $ex = [RL.W32v6]::GetWindowLong($h, -20)                          # GWL_EXSTYLE
    $r = New-Object RL.W32v6+RECT
    [RL.W32v6]::GetWindowRect($h, [ref]$r) | Out-Null
    $iconic = [RL.W32v6]::IsIconic($h)
    if ((($ex -band 0x80) -ne 0) -and -not $iconic -and $r.Left -le -10000) { return }   # already off-screen and off the taskbar
    if ($iconic) {
        [RL.W32v6]::ShowWindow($h, 4) | Out-Null                      # un-minimize without taking focus
        Start-Sleep -Milliseconds 300
        [RL.W32v6]::GetWindowRect($h, [ref]$r) | Out-Null
    }
    if ($r.Left -gt -10000) { $script:SavedPos[[string]$h] = $r }  # remember where it was (only if it was on screen)
    [RL.W32v6]::SetWindowPos($h, [IntPtr]::Zero, -20000, -20000, 0, 0, 0x15) | Out-Null   # move off-screen (no size/z-order/focus change)
    [RL.W32v6]::ShowWindow($h, 0) | Out-Null                          # hide briefly so the taskbar notices...
    [RL.W32v6]::SetWindowLong($h, -20, (($ex -bor 0x80) -band (-bnot 0x40000))) | Out-Null   # ...that it's now a tool window
    [RL.W32v6]::ShowWindow($h, 8) | Out-Null                          # show again (off-screen), no focus
    Write-Host "$(Stamp) Watcher ERP copy moved off-screen and off the taskbar."
}

function Show-Watcher($erp, [switch]$Normal) {
    $h = [IntPtr]$erp.Current.NativeWindowHandle
    if ($h -eq [IntPtr]::Zero) { return }
    $ex = [RL.W32v6]::GetWindowLong($h, -20)
    [RL.W32v6]::ShowWindow($h, 0) | Out-Null
    [RL.W32v6]::SetWindowLong($h, -20, ($ex -band (-bnot 0x80))) | Out-Null
    $r = $script:SavedPos[[string]$h]
    if ($r) { $x = $r.Left; $y = $r.Top } else { $x = 100; $y = 100 }
    [RL.W32v6]::SetWindowPos($h, [IntPtr]::Zero, $x, $y, 0, 0, 0x15) | Out-Null
    if ($Normal) { [RL.W32v6]::ShowWindow($h, 1) | Out-Null } else { [RL.W32v6]::ShowWindow($h, 7) | Out-Null }   # normal / minimized
}

function Read-Racks($screen) {
    # Returns the racks (Serial, Article, Name, Entrance, User) listed on the screen.
    $racks = New-Object System.Collections.ArrayList
    if (-not $screen) { return ,$racks }
    $grid = if ($screen.Current.ControlType -eq [System.Windows.Automation.ControlType]::DataGrid) { $screen } else { $screen.FindFirst($Scope::Descendants, (New-Cond $AE::ControlTypeProperty ([System.Windows.Automation.ControlType]::DataGrid))) }
    if (-not $grid) { return ,$racks }
    foreach ($row in $grid.FindAll($Scope::Children, $All)) {
        if ($row.Current.Name -notmatch '^Row \d+$') { continue }
        $rec = @{}
        foreach ($cell in $row.FindAll($Scope::Children, $All)) {
            $p = $null
            if ($cell.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$p)) {
                $col = ($cell.Current.Name -replace '\s+Row \d+.*$', '').Trim()
                if (-not $col) { continue }
                if ($rec.ContainsKey($col)) { $col = "$col (2)" }
                $rec[$col] = $p.Current.Value
            }
        }
        # Only accept rows from the real rack list (it has these columns); ignore any other grid.
        if (-not ($rec.ContainsKey('Serial Nr') -and $rec.ContainsKey('Entrance Time') -and $rec.ContainsKey('Articlename'))) { continue }
        $serKey = 'Serial Nr'
        if (-not $rec[$serKey]) { continue }
        $userKey = $rec.Keys | Where-Object { $_ -match 'user|creat|booked|employee' } | Select-Object -First 1
        $art = if ($rec.ContainsKey('Article Number (2)')) { $rec['Article Number (2)'] } else { $rec['Article Number'] }
        if (-not $art) { continue }      # a real rack always has an article; warehouse rows (and other lists) don't
        [void]$racks.Add([pscustomobject]@{
            Serial   = [string]$rec[$serKey]
            Article  = $art
            Name     = $rec['Articlename']
            Entrance = $rec['Entrance Time']
            User     = $(if ($userKey) { $rec[$userKey] } else { '' })
            Columns  = ($rec.Keys -join ', ')
            Raw      = ($rec | ConvertTo-Json -Compress)    # every cell the ERP list showed for this rack, so nothing is lost if the platform needs another column later
        })
    }
    return ,$racks
}

function Invoke-Refresh($screen) {
    $bar = $screen.FindFirst($Scope::Descendants, (New-Cond $AE::NameProperty $ToolbarName))
    if (-not $bar) { Note 'toolbar' "Toolbar '$ToolbarName' not found."; return $false }
    try { $ok = [Acc]::Press([IntPtr]$bar.Current.NativeWindowHandle, $RefreshButton) } catch { $ok = $false }
    if (-not $ok) { Note 'refresh' "Couldn't press '$RefreshButton'." }
    return $ok
}

# ---------- Excel ----------
$script:Pending      = New-Object System.Collections.ArrayList   # racks waiting to go into Excel
$script:LastExcelTry = [datetime]::MinValue
$script:LastExcelMsg = ''

function Get-ErpTranslation($ws, $article) {
    # Turns an ERP article like 817-W-212" into Profile# and Color, using the tables on the Lists tab:
    #   K:M  "ERP article starts with" -> Profile# (and optional Color)
    #   O:P  "ERP color code" (second-to-last part of the article) -> Color
    $lists = $ws.Parent.Worksheets.Item('Lists')
    $art = [string]$article
    $parts = $art -split '-'
    $profile = $parts[0].Trim()
    $color = ''
    $map = $lists.Range('K2:M300').Value2
    $best = 0
    for ($i = 1; $i -le $map.GetLength(0); $i++) {
        $pre = [string]$map[$i, 1]
        if ($pre -and $art.StartsWith($pre, [StringComparison]::OrdinalIgnoreCase) -and $pre.Length -gt $best) {
            $best = $pre.Length
            if ($map[$i, 2]) { $profile = [string]$map[$i, 2] }
            if ($map[$i, 3]) { $color = [string]$map[$i, 3] }
        }
    }
    if (-not $color -and $parts.Count -ge 2) {
        # The ERP spells colors several ways (W / WH / WHITE / White), so for each part of the article, in order
        # (second-to-last part first, where the color usually sits):
        #   1. an exact code from O:P            ("W"  -> White)
        #   2. an exact color name from column P ("WHITE" or "White" -> White)
        #   3. the start of exactly ONE color name, 2+ letters ("WH" -> White; skipped if it could be two colors)
        $codes = $lists.Range('O2:P300').Value2
        $pairs = @()
        for ($i = 1; $i -le $codes.GetLength(0); $i++) {
            $c = ([string]$codes[$i, 1]).Trim(); $n = ([string]$codes[$i, 2]).Trim()
            if ($n) { $pairs += ,@($c, $n) }
        }
        $cands = @()
        if ($parts.Count -ge 3) { $cands += $parts[$parts.Count - 2].Trim() }
        for ($p = 1; $p -lt $parts.Count; $p++) { $x = $parts[$p].Trim(); if ($x -and $cands -notcontains $x) { $cands += $x } }
        foreach ($code in $cands) {
            foreach ($pr in $pairs) { if ($pr[0] -and $pr[0] -ieq $code) { $color = $pr[1]; break } }
            if (-not $color) { foreach ($pr in $pairs) { if ($pr[1] -ieq $code) { $color = $pr[1]; break } } }
            if (-not $color -and $code -match '^[A-Za-z]{2,}$') {
                $hits = @($pairs | ForEach-Object { $_[1] } | Where-Object { $_.StartsWith($code, [StringComparison]::OrdinalIgnoreCase) } | Select-Object -Unique)
                if ($hits.Count -eq 1) { $color = $hits[0] }
            }
            if ($color) { break }
        }
    }
    return @($profile, $color)
}

function Lock-Entry($ws, $wasProtected) {
    # Lock the sheet again with the same options the workbook uses: column/row sizing and filtering allowed.
    if ($wasProtected) {
        $ws.Protect($SheetPassword, $false, $true, $false, $false, $false, $true, $true,
                    $false, $false, $false, $false, $false, $false, $true, $false) | Out-Null
    }
}

$script:PurgedSet  = New-Object 'System.Collections.Generic.HashSet[string]'
$script:PurgedSeen = [datetime]::MinValue
function Get-PurgedSerials {
    # Serial numbers that are currently purged (purged and not restored since). The logger never re-adds these.
    try {
        if (-not (Test-ShareUp)) { return ,$script:PurgedSet }   # share not reachable: keep using the last copy of the list
        if (-not (Test-Path $PurgeLogFile)) { $script:PurgedSet.Clear(); return ,$script:PurgedSet }
        $stamp = (Get-Item $PurgeLogFile).LastWriteTimeUtc
        if ($stamp -ne $script:PurgedSeen) {
            $set = New-Object 'System.Collections.Generic.HashSet[string]'
            foreach ($r in (Import-Csv $PurgeLogFile)) {
                if ($r.Action -eq 'Purged') { [void]$set.Add($r.Serial) } elseif ($r.Action -eq 'Restored') { [void]$set.Remove($r.Serial) }
            }
            $script:PurgedSet = $set; $script:PurgedSeen = $stamp
        }
    } catch { }   # unreadable for a moment (open in Excel?) - keep using the last good copy
    return ,$script:PurgedSet
}

function Write-ExcelOnce($rows) {
    # Adds each rack to the next empty row of the Entry sheet: Serial#, Profile#, Color, Time, ERP Article.
    # Line, Shift, Operator and Comments are left for the operator.
    try {
        $xl = [Runtime.InteropServices.Marshal]::GetActiveObject('Excel.Application')
        $wb = $null
        foreach ($w in $xl.Workbooks) { if ($w.Name -like "$WorkbookName*") { $wb = $w; break } }
        if (-not $wb) { throw "Workbook '$WorkbookName' is not open" }
        $ws = $wb.Worksheets.Item($SheetName)
        $us = [Globalization.CultureInfo]::GetCultureInfo('en-US')
        $wasProtected = [bool]$ws.ProtectContents
        if ($wasProtected) { $ws.Unprotect($SheetPassword) }      # the sheet is locked for operators; unlock just to write
        $purged = Get-PurgedSerials
        try {
        foreach ($rk in $rows) {
            if ($rk.Written) { continue }
            if ($purged.Contains([string]$rk.Serial)) {
                Write-Host "  $(Stamp) Rack $($rk.Serial) was purged earlier (see RackLogger_purges.csv) - not added back. To bring it back: -Restore $($rk.Serial)"
                $rk | Add-Member Written $true -Force; continue
            }
            $data = $ws.Range("A$($FirstRow):I$($LastRow)").Value2
            $target = $null; $dupe = $false
            for ($i = 1; $i -le $data.GetLength(0); $i++) {
                if ([string]$data[$i, 1] -eq $rk.Serial) { $dupe = $true; break }
                if (-not $target -and -not $data[$i, 1] -and -not $data[$i, 2] -and -not $data[$i, 3] -and -not $data[$i, 9]) { $target = $FirstRow + $i - 1 }
            }
            if ($dupe) { Write-Host "  $(Stamp) Rack $($rk.Serial) is already on the Entry sheet - not added again."; $rk | Add-Member Written $true -Force; continue }
            if (-not $target) { throw "The Entry sheet is full (rows $FirstRow-$LastRow)" }
            $tr = Get-ErpTranslation $ws $rk.Article
            $t = [datetime]::MinValue
            if (-not [datetime]::TryParse([string]$rk.Entrance, $us, [Globalization.DateTimeStyles]::None, [ref]$t)) { $t = Get-Date }
            $ws.Cells.Item($target, 1).Value2 = [string]$rk.Serial      # A Serial#
            if ($tr[0]) { $ws.Cells.Item($target, 2).Value2 = [string]$tr[0] }   # B Profile#
            if ($tr[1]) { $ws.Cells.Item($target, 3).Value2 = [string]$tr[1] }   # C Color
            $ws.Cells.Item($target, 9).Value2 = $t.ToOADate()           # I Time (Date in J follows from it)
            $ws.Cells.Item($target, 11).Value2 = [string]$rk.Article    # K ERP Article
            $rk | Add-Member Written $true -Force
            Write-Host "$(Stamp)   -> Entry row $($target): $($rk.Serial) | $($tr[0]) | $($tr[1]) | $($t.ToString('M/d h:mm tt'))"
        }
        } finally { Lock-Entry $ws $wasProtected }
        return $true
    } catch {
        $msg = $_.Exception.Message
        if ($msg -ne $script:LastExcelMsg) { Write-Host "  $(Stamp) Can't write to Excel yet ($msg). Will keep retrying; nothing is lost."; Write-HealthOnce "xl-$msg" 'Excel not reachable' $msg 60 }
        $script:LastExcelMsg = $msg
        return $false
    }
}

function Sync-Excel {
    # Try to push pending racks into Excel (called after each new rack and every 10 seconds).
    if ($script:Pending.Count -eq 0) { return }
    $script:LastExcelTry = Get-Date
    if ((Test-Path $PauseFile) -and ((Get-Date) - (Get-Item $PauseFile).LastWriteTime).TotalMinutes -lt 15) {
        Note 'paused' "A purge/restore is running - holding $($script:Pending.Count) new rack(s) until it's done."
        return
    }
    Clear-Note 'paused' "Purge/restore finished - writing held racks now."
    if (Write-ExcelOnce $script:Pending) {
        if ($script:LastExcelMsg) { Write-Host "$(Stamp) Excel is reachable again - caught up." }
        $script:Pending.Clear(); $script:LastExcelMsg = ''
    }
}

# ---------- History CSV (on the share; waits in the local outbox if the share is down or someone has the file open in Excel) ----------
function Add-HistoryRow($rk, [bool]$Live = $false) {
    # Schema 2: enough for the platform to build an entry from any terminal later without asking the ERP again.
    # The ERP's time is the ERP's own and is NEVER changed: it is kept as text and as ISO. Beside it goes how far that clock was from the
    # host's (master) time when the rack was seen live, and a plain-words flag when it differs by more than a minute (also in the health log).
    $us = [Globalization.CultureInfo]::GetCultureInfo('en-US'); $t = [datetime]::MinValue
    $ok = [datetime]::TryParse([string]$rk.Entrance, $us, [Globalization.DateTimeStyles]::None, [ref]$t)
    $iso = if ($ok) { $t.ToString('yyyy-MM-ddTHH:mm:ss') } else { '' }
    $prec = if ([string]$rk.Entrance -match '\d{1,2}:\d{2}:\d{2}') { 1 } else { 60 }     # does the ERP's time show seconds, or only the minute?
    $ck = Get-FpClockNote $(if ($ok) { $t } else { [datetime]::MinValue }) $Live $prec
    if ($ck.ClockFlag) { Write-HealthOnce 'clock-rack' 'Clock differs from host' "Rack $($rk.Serial): $($ck.ClockFlag). Times on the ERP are recorded as the ERP gave them." 60 }
    Add-FpCsvRow $HistoryRel ([pscustomobject]@{
        Schema = 2; Pc = $env:COMPUTERNAME; WarehouseId = $WarehouseId; WarehouseName = $WarehouseToOpen
        Serial = $rk.Serial; Article = $rk.Article; ArticleName = $rk.Name
        EntranceText = $rk.Entrance; EntranceIso = $iso
        ErpUser = $rk.User; LoggedAt = $rk.LoggedAt; LoggedAtIso = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss')
        Live = $ck.Live; PcClockOffsetSec = $ck.PcClockOffsetSec; ErpVsPcSec = $ck.ErpVsPcSec; ErpVsHostSec = $ck.ErpVsHostSec; ClockFlag = $ck.ClockFlag
        Raw = $rk.Raw })
}
function Add-EventRow([string]$Event, $WhId, $WhName, $rk, [bool]$InProduction, [string]$Source = 'live', [string]$EventText = '', [string]$Reason = '', [string]$Location = '') {
    # A later step in a rack's life (so the platform can show the whole journey, not only where it started): arrived in Finished Goods, or doomed.
    # One column set for every kind of event, so the file's header always fits. EventTime is the ERP's own time of the event: its entrance time
    # for Finished Goods, its "Change date" for Doomed. Source: 'live' (seen as it happened) or 'baseline' (already there at the first read).
    $us = [Globalization.CultureInfo]::GetCultureInfo('en-US'); $t = [datetime]::MinValue; $t2 = [datetime]::MinValue
    $iso = if ([datetime]::TryParse([string]$rk.Entrance, $us, [Globalization.DateTimeStyles]::None, [ref]$t)) { $t.ToString('yyyy-MM-ddTHH:mm:ss') } else { '' }
    $evIso = if ($EventText -and [datetime]::TryParse($EventText, $us, [Globalization.DateTimeStyles]::None, [ref]$t2)) { $t2.ToString('yyyy-MM-ddTHH:mm:ss') } else { '' }
    $off = $script:FpClock.OffsetSec
    Add-FpCsvRow $EventsRel ([pscustomobject]@{
        Schema = 2; Pc = $env:COMPUTERNAME; Event = $Event; Source = $Source; WarehouseId = $WhId; WarehouseName = $WhName
        Serial = $rk.Serial; Article = $rk.Article; ArticleName = $rk.Name
        EntranceText = $rk.Entrance; EntranceIso = $iso; EventTimeText = $EventText; EventTimeIso = $evIso; Reason = $Reason; Location = $Location
        SeenInProduction = $InProduction; ErpUser = $rk.User; SeenAtIso = (Get-Date).ToString('yyyy-MM-ddTHH:mm:ss')
        PcClockOffsetSec = $(if ($null -ne $off) { $off } else { '' }); Raw = $rk.Raw })
}
$script:OutboxWarned = $false
function Sync-Csv {
    # Send whatever is waiting in the outbox (history and health lines) to the share.
    if (-not (Test-FpOutboxWaiting)) { if ($script:OutboxWarned) { Write-Host "$(Stamp) The shared folder has caught up - everything waiting was sent."; $script:OutboxWarned = $false }; return }
    if (Send-FpOutbox) { if ($script:OutboxWarned) { Write-Host "$(Stamp) The shared folder has caught up - everything waiting was sent."; $script:OutboxWarned = $false } }
    elseif (-not $script:OutboxWarned) { Write-Host "  $(Stamp) Can't reach the shared folder (or the file is open in Excel). Rack lines are kept on this PC and will be sent when it's back."; $script:OutboxWarned = $true }
}

function Open-WorkbookIfNeeded {
    # Only at startup: if Excel isn't running at all, open the workbook so it's ready.
    # Opened through Excel itself, not the Windows shell: a file on a share reached by IP address would otherwise open in
    # Protected View, where the logger can't write to it.
    if (Get-Process EXCEL -ErrorAction SilentlyContinue) {
        # Excel is already running. If it has the Goal Tracker open, just make sure its window is visible (a hidden one looks like "it closed").
        if (Test-GoalOpen) { Show-FpExcel (Get-FpExcel) $WorkbookPath; return }
        # running but without the Goal Tracker: fall through and open it in that Excel
    }
    if ($WorkbookPath -like '\\*' -and -not (Test-ShareUp)) {
        Write-Host "$(Stamp) Excel isn't running and the shared folder can't be reached, so the Goal Tracker can't be opened yet. Racks are still logged to the history file; open the Goal Tracker from the taskbar icon once the share is back (it will catch up)."
        return
    }
    if (Test-Path $WorkbookPath) {
        Write-Host "$(Stamp) Excel isn't running - opening $WorkbookPath"
        $xl = Open-FpWorkbook -Path $WorkbookPath -WaitSeconds 45
        if (-not $xl) { Write-Host "$(Stamp) Couldn't open the Goal Tracker through Excel ($script:FpExcelError) - open it yourself from the taskbar icon."; Write-HealthOnce 'xl-open' 'Excel could not open the Goal Tracker' $script:FpExcelError 60; return }
        # Excel started from this hidden script can come up minimized: wait (up to 30 s) for its window and maximize it.
        for ($i = 0; $i -lt 60; $i++) {
            Start-Sleep -Milliseconds 500
            $xlWin = Get-Process EXCEL -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne [IntPtr]::Zero } | Select-Object -First 1
            if ($xlWin) { [RL.W32v6]::ShowWindow($xlWin.MainWindowHandle, 3) | Out-Null; break }   # 3 = maximize
        }
    } else {
        Write-Host "$(Stamp) Excel isn't running and $WorkbookPath doesn't exist - copy the Goal Tracker template there (see rack-logger/README.md), or run -Setup to choose where it is."
    }
}

$script:NoteLast = @{}
function Note($key, $msg) {
    # Logs a repeated problem once, then at most every 10 minutes.
    $now = Get-Date
    if (-not $script:NoteLast.ContainsKey($key) -or ($now - $script:NoteLast[$key]).TotalMinutes -ge 10) {
        Write-Host "  $(Stamp) $msg"; $script:NoteLast[$key] = $now
    }
}
function Clear-Note($key, $msg) {
    if ($script:NoteLast.ContainsKey($key)) { $script:NoteLast.Remove($key); if ($msg) { Write-Host "$(Stamp) $msg" } }
}

$script:LastGoodSaved = [datetime]::MinValue
function Save-LastGood {
    # Remember when the list was last read successfully (written at most once a minute).
    if (((Get-Date) - $script:LastGoodSaved).TotalSeconds -ge 60) {
        try { Set-Content -Path $LastGoodFile -Value ((Get-Date).ToString('o')) -ErrorAction Stop; $script:LastGoodSaved = Get-Date } catch { }
    }
}

$script:MissingSince = $null
$script:LastAlert    = [datetime]::MinValue
function Show-Alert($text) {
    # Non-blocking pop-up on top of everything, shown through a tiny one-off script.
    try {
        $vbsPath = Join-Path $env:TEMP 'RackLogger_alert.vbs'
        $safe = ($text -replace '"', "'") -replace "`r?`n", '" & vbCrLf & "'     # VBScript strings can't hold raw line breaks
        Set-Content -Path $vbsPath -Encoding ASCII -Value ('CreateObject("WScript.Shell").Popup "' + $safe + '", 0, "Rack logger", 48 + 4096')
        Start-Process -FilePath (Join-Path ([Environment]::SystemDirectory) 'wscript.exe') -ArgumentList ('"' + $vbsPath + '"')
    } catch { }
}

# ---------- Restarting the watcher copy ----------
function Bring-Forward($h) {
    # Bring a window to the front from a background script: borrow the current foreground window's input
    # permission (AttachThreadInput) and tap Alt, the two standard ways around Windows' focus-stealing block.
    if ([RL.W32v6]::IsIconic($h)) { [RL.W32v6]::ShowWindow($h, 9) | Out-Null }
    $fg = [RL.W32v6]::GetForegroundWindow()
    $me = [RL.W32v6]::GetCurrentThreadId()
    $fgThread = if ($fg -ne [IntPtr]::Zero) { [RL.W32v6]::GetWindowThreadProcessId($fg, [IntPtr]::Zero) } else { 0 }
    if ($fgThread -and $fgThread -ne $me) { [RL.W32v6]::AttachThreadInput($me, $fgThread, $true) | Out-Null }
    [RL.W32v6]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero); [RL.W32v6]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
    [RL.W32v6]::BringWindowToTop($h) | Out-Null
    [RL.W32v6]::SetForegroundWindow($h) | Out-Null
    if ($fgThread -and $fgThread -ne $me) { [RL.W32v6]::AttachThreadInput($me, $fgThread, $false) | Out-Null }
}
function Click-At([int]$x, [int]$y, [int]$times = 1) {
    # Click at an exact screen spot (absolute coordinates, so a mouse moved mid-click doesn't matter); cursor put back after.
    $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen
    $ax = [uint32][Math]::Round(($x - $vs.Left) * 65535.0 / [Math]::Max(1, $vs.Width - 1))
    $ay = [uint32][Math]::Round(($y - $vs.Top) * 65535.0 / [Math]::Max(1, $vs.Height - 1))
    $abs = 0x0001 -bor 0x8000 -bor 0x4000          # MOVE | ABSOLUTE | VIRTUALDESK
    $old = [System.Windows.Forms.Cursor]::Position
    [RL.W32v6]::mouse_event($abs, $ax, $ay, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 120
    for ($k = 0; $k -lt $times; $k++) {
        [RL.W32v6]::mouse_event(($abs -bor 0x0002), $ax, $ay, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 30
        [RL.W32v6]::mouse_event(($abs -bor 0x0004), $ax, $ay, 0, [UIntPtr]::Zero); Start-Sleep -Milliseconds 70
    }
    Start-Sleep -Milliseconds 150
    [RL.W32v6]::SetCursorPos($old.X, $old.Y) | Out-Null
}
function Find-WarehouseCell($main, $id = $WarehouseId, $name = $WarehouseToOpen) {
    $g = $main.FindFirst($Scope::Descendants, (New-Cond $AE::ControlTypeProperty ([System.Windows.Automation.ControlType]::DataGrid)))
    if (-not $g) { return $null }
    foreach ($c in $g.FindAll($Scope::Descendants, (New-Cond $AE::ControlTypeProperty ([System.Windows.Automation.ControlType]::DataItem)))) {
        $n = $c.Current.Name
        if ($n -like 'Serial Nr Row*' -or $n -like 'Description Row*') {
            $p = $null
            if ($c.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$p)) {
                $v = ([string]$p.Current.Value).Trim()
                if (($n -like 'Serial Nr Row*' -and $v -eq $id) -or ($n -like 'Description Row*' -and $name -and $v -eq $name)) { return $c }
            }
        }
    }
    return $null
}
function Wait-Idle([double]$sec, [int]$maxWaitSec = 300) {
    # Wait until nobody has touched the keyboard/mouse for $sec seconds. Gives up (throws) after $maxWaitSec.
    $until = (Get-Date).AddSeconds($maxWaitSec)
    while ([RL.W32v6]::IdleSeconds() -lt $sec) {
        if ((Get-Date) -gt $until) { throw "the PC was in use the whole time - will try again later" }
        Start-Sleep -Milliseconds 200
    }
}
function Find-TopWindow($procId, $pattern) {
    $AE::RootElement.FindAll($Scope::Children, $All) | Where-Object { $_.Current.ProcessId -eq $procId -and $_.Current.Name -like $pattern } | Select-Object -First 1
}
function Wait-For([scriptblock]$probe, [int]$seconds) {
    $until = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $until) { $r = & $probe; if ($r) { return $r }; Start-Sleep -Milliseconds 500 }
    return $null
}
function Escape-Keys($text) { -join ($text.ToCharArray() | ForEach-Object { if ('+^%~(){}[]'.Contains([string]$_)) { '{' + $_ + '}' } else { [string]$_ } }) }

function Ensure-LargeWindow($h) {
    # A new ERP copy can open as a tiny window (e.g. 387x256). Its lists then show no rows to Windows accessibility, so nothing can be read.
    # Give it a normal working size (not maximized, so hiding it off-screen later behaves as before).
    $r = New-Object RL.W32v6+RECT
    [RL.W32v6]::GetWindowRect($h, [ref]$r) | Out-Null
    $w = $r.Right - $r.Left; $ht = $r.Bottom - $r.Top
    if ([RL.W32v6]::IsIconic($h) -or $w -lt 1000 -or $ht -lt 600) {
        # Maximize it, the same thing a person does by hand (a plain resize left some copies blank).
        if ([RL.W32v6]::IsIconic($h)) { [RL.W32v6]::ShowWindow($h, 9) | Out-Null; Start-Sleep -Milliseconds 500 }
        [RL.W32v6]::ShowWindow($h, 3) | Out-Null
        Write-Host "$(Stamp)   ERP copy was small (${w}x${ht}) - maximized it"
        Start-Sleep -Seconds 3
    }
}

function Wait-RowReachable($c, $procId, $mh) {
    # Bring the ERP copy to the front and check its row is really on top (not covered by another window, e.g. the PowerShell window being watched).
    # Tries up to 5 times, a few seconds apart, then leaves it to the click step to report what is covering it.
    for ($t = 1; $t -le 5; $t++) {
        Wait-Idle 2; Bring-Forward $mh; Start-Sleep -Milliseconds 700
        try {
            $r = $c.Current.BoundingRectangle
            $hit = $AE::FromPoint((New-Object System.Windows.Point([int]($r.X + [Math]::Min(40, $r.Width / 2)), [int]($r.Y + $r.Height / 2))))
            if ($hit -and $hit.Current.ProcessId -eq $procId) { return $true }
            Write-Host "$(Stamp)   the row is covered by '$($hit.Current.Name)' (process $($hit.Current.ProcessId)) - bringing the ERP copy forward again (try $t of 5)"
        } catch { }
        Start-Sleep -Seconds 3
    }
    return $false
}

function Restart-Watcher {
    # Opens a new ERP copy, logs in, opens the Production list, marks it as the watcher and tucks it away.
    # The new copy shows on screen for ~30 seconds while this happens; clicks only happen after 2 seconds of no keyboard/mouse use.
    if (-not $ErpExe) { $script:ErpExe = Find-ErpExe; $ErpExe = $script:ErpExe }
    if (-not $ErpExe -or -not (Test-Path $ErpExe)) { Note 'noexe' "Don't know where the ERP program is (open the ERP once, or run -Setup) - can't restart the watcher."; return $false }
    if (-not (Test-Path $CredFile)) { Note 'nocred' "No ERP login saved - run  -SetErpLogin  so the watcher can be restarted automatically."; return $false }
    try { $cred = Import-Clixml $CredFile } catch { Note 'badcred' "Couldn't read the saved ERP login - run -SetErpLogin again."; return $false }
    Write-Host "$(Stamp) Restarting the watcher copy of the ERP..."
    $prevFg = [RL.W32v6]::GetForegroundWindow()
    $proc = Start-Process -FilePath $ErpExe -WorkingDirectory (Split-Path $ErpExe) -PassThru
    $newPid = $proc.Id
    try {
        # 1. Log in
        $login = Wait-For { Find-TopWindow $newPid 'Login' } 60
        if (-not $login) { throw "the login window didn't appear" }
        Wait-Idle 2; Bring-Forward ([IntPtr]$login.Current.NativeWindowHandle); Start-Sleep -Milliseconds 800
        $user = $login.FindFirst($Scope::Descendants, (New-Cond $AE::AutomationIdProperty 'txtUserName'))
        $pass = $login.FindFirst($Scope::Descendants, (New-Cond $AE::AutomationIdProperty 'pbPassword'))
        $ok   = $login.FindFirst($Scope::Descendants, (New-Cond $AE::AutomationIdProperty 'btnOK'))
        if (-not ($user -and $pass -and $ok)) { throw "couldn't find the login fields" }
        $user.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($cred.UserName)
        $pw = $cred.GetNetworkCredential().Password
        try { $pass.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($pw) }
        catch { $pass.SetFocus(); [System.Windows.Forms.SendKeys]::SendWait((Escape-Keys $pw)) }
        $ok.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()

        # 2. Main window, on the Warehouses list
        $main = Wait-For { Find-TopWindow $newPid '*ProvenSys*' } 120
        if (-not $main) { throw "the main window didn't appear after logging in" }
        $mh = [IntPtr]$main.Current.NativeWindowHandle
        Bring-Forward $mh; Start-Sleep -Seconds 2          # the ERP only starts answering once it has been in front
        Ensure-LargeWindow $mh
        $cell = Wait-For { $m2 = Find-TopWindow $newPid '*ProvenSys*'; if ($m2) { Find-WarehouseCell $m2 } } 20
        # Still silent (a cold ERP just after boot can take a couple of minutes to build its screen): wake it again every ~30 s, up to 5 times.
        for ($wake = 1; -not $cell -and $wake -le 5; $wake++) {
            if ($wake -ge $WakeClickFromTry) { Wait-Idle 2; Bring-Forward $mh; Start-Sleep -Milliseconds 400 }      # the first tries only wait: no key taps, no clicks
            $m2 = Find-TopWindow $newPid '*ProvenSys*'; if ($m2) { $main = $m2; $mh = [IntPtr]$main.Current.NativeWindowHandle }
            Ensure-LargeWindow $mh
            $wr = $main.Current.BoundingRectangle
            $tx = [int]($wr.X + $wr.Width / 2); $ty = [int]($wr.Y + 12)
            $hit = $null; try { $hit = $AE::FromPoint((New-Object System.Windows.Point($tx, $ty))) } catch { }
            $hitPid = if ($hit) { $hit.Current.ProcessId } else { 0 }
            Write-Host "$(Stamp)   ERP window not answering yet (try $wake of 5) - $(if ($wake -ge $WakeClickFromTry) { 'clicking its title bar' } else { 'only waiting, not touching it' }) at $tx,$ty to wake it (responding: $((Get-Process -Id $newPid -ErrorAction SilentlyContinue).Responding); window $([int]$wr.Width)x$([int]$wr.Height) at $([int]$wr.X),$([int]$wr.Y); under the mouse: process $hitPid, ERP is $newPid)"
            if ($wake -ge $WakeClickFromTry -and $hitPid -eq $newPid) { Click-At $tx $ty }
            Start-Sleep -Seconds 2
            $cell = Wait-For { $m2 = Find-TopWindow $newPid '*ProvenSys*'; if ($m2) { Find-WarehouseCell $m2 } } 25
        }
        if (-not $cell) {
            # say what the grid DID show, so a mismatch is easy to spot
            $g = $main.FindFirst($Scope::Descendants, (New-Cond $AE::ControlTypeProperty ([System.Windows.Automation.ControlType]::DataGrid)))
            $seenVals = @()
            if ($g) { foreach ($c in $g.FindAll($Scope::Descendants, (New-Cond $AE::ControlTypeProperty ([System.Windows.Automation.ControlType]::DataItem)))) {
                if ($c.Current.Name -like 'Serial Nr Row*' -or $c.Current.Name -like 'Description Row*') { $p = $null; if ($c.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$p)) { $seenVals += "[$($p.Current.Value)]" } } } }
            $kids = @($main.FindAll($Scope::Descendants, $All)).Count
            $screens = ($main.FindAll($Scope::Descendants, (New-Cond $AE::ControlTypeProperty ([System.Windows.Automation.ControlType]::Window))) | ForEach-Object { $_.Current.Name }) -join ', '
            Write-Host "$(Stamp)   window answered with $kids items; screens open: [$screens]; grid found: $([bool]$g); values: $($seenVals -join ' ')"
            throw "couldn't find '$WarehouseToOpen' (ID $WarehouseId) on the Warehouses list"
        }

        # 3. Open the lists as their own tabs by double-clicking their rows: Finished Goods first (if set up),
        #    then Production, so Production ends up as the tab in front.
        $bar = $main.FindFirst($Scope::Descendants, (New-Cond $AE::NameProperty $ToolbarName))
        if ($bar) { try { [Acc]::Press([IntPtr]$bar.Current.NativeWindowHandle, 'Open warehouses in new window') | Out-Null } catch { } }
        function Click-Cell($c, [int]$times, $label) {
            $r = $c.Current.BoundingRectangle
            $x = [int]($r.X + [Math]::Min(40, $r.Width / 2)); $y = [int]($r.Y + $r.Height / 2)
            $hit = $AE::FromPoint((New-Object System.Windows.Point($x, $y)))
            Write-Host "$(Stamp)   clicking '$($c.Current.Name)' at $x,$y (under the mouse: '$($hit.Current.Name)', process $($hit.Current.ProcessId))"
            if (-not $hit -or $hit.Current.ProcessId -ne $newPid) { throw "the '$label' row was covered by another window" }
            Click-At $x $y $times
        }
        function Open-Row($c, $label) {
            [void](Wait-RowReachable $c $newPid $mh)
            Click-Cell $c 1 $label; Start-Sleep -Milliseconds 400          # select the row
            Click-Cell $c 2 $label                                          # then double-click it
        }
        if ($FgId -and $script:FgInProdCopy) {      # switched off 1 Dec 2026: the ERP ignores tab switching from scripts. Finished Goods has its own copy now (Start-FgWatcher)
            try {
                $fcell = Find-WarehouseCell $main $FgId $FgName
                if (-not $fcell) { throw "it isn't on the Warehouses list" }
                Open-Row $fcell $FgName
                $fgw = Wait-For { $h = Get-MdiChild $mh $FgName; if ($h -ne [IntPtr]::Zero) { $h } } 30
                if (-not $fgw) { throw "its list didn't open" }
                Start-Sleep -Seconds 2
                # back to the Warehouses list for Production
                $wm = Get-MdiChild $mh 'Warehouse Management'
                if ($wm -ne [IntPtr]::Zero) { Set-MdiActive $wm }
                if (-not (Wait-For { $m2 = Find-TopWindow $newPid '*ProvenSys*'; if ($m2) { Find-WarehouseCell $m2 } } 10)) {
                    [RL.Win1]::PostMessage($fgw, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null    # WM_CLOSE: close that tab again
                    throw "couldn't switch back to the Warehouses list afterwards, so its tab was closed again"
                }
                Write-Host "$(Stamp)   '$FgName' list open (for the Finished Goods check)."
            } catch {
                Write-Host "$(Stamp)   Finished Goods list not opened: $($_.Exception.Message). The Finished Goods check is skipped until the next restart."
                Write-Health 'Finished Goods list not opened' '' '' $_.Exception.Message
            }
            $cell = Wait-For { $m2 = Find-TopWindow $newPid '*ProvenSys*'; if ($m2) { Find-WarehouseCell $m2 } } 15
            if (-not $cell) { throw "the Warehouses list didn't come back after opening Finished Goods" }
        }
        Open-Row $cell $WarehouseToOpen
        if (-not (Wait-For { Get-ScreenIn (Find-TopWindow $newPid '*ProvenSys*') } 10)) {
            # second try on the other cell (Description / Serial Nr) of the same row
            $rowNo = ($cell.Current.Name -replace '^(Description|Serial Nr) (Row \d+).*$', '$2')
            $other = if ($cell.Current.Name -like 'Serial Nr*') { 'Description' } else { 'Serial Nr' }
            $alt = $main.FindFirst($Scope::Descendants, (New-Cond $AE::NameProperty ("$other $rowNo, Not sorted.")))
            if ($alt) { Write-Host "$(Stamp)   didn't open yet - trying the $other cell"; Wait-Idle 2; Bring-Forward $mh; Start-Sleep -Milliseconds 400; Click-Cell $alt 2 $WarehouseToOpen }
        }

        # 4. Wait for the list, then mark it, tuck it away and give the screen back
        $script:WatcherPid = $newPid
        Set-Marker $main
        $scr = Wait-For { Get-ScreenIn (Find-TopWindow $newPid '*ProvenSys*') } 45
        if (-not $scr) { throw "the '$WarehouseToOpen' list didn't open" }
        if ($HideWatcher) { Hide-Watcher (Find-TopWindow $newPid '*ProvenSys*') }
        if ($prevFg -ne [IntPtr]::Zero) { [RL.W32v6]::SetForegroundWindow($prevFg) | Out-Null }
        Write-Host "$(Stamp) Watcher copy restarted (process $newPid) - logging resumed."
        Write-Health 'Watcher restarted' '' '' "New watcher copy, process $newPid"
        return $true
    } catch {
        Write-Host "$(Stamp) Restart failed: $($_.Exception.Message). Closing that copy."
        Write-Health 'Watcher restart failed' '' '' $_.Exception.Message
        Stop-Process -Id $newPid -Force -ErrorAction SilentlyContinue
        if ($prevFg -ne [IntPtr]::Zero) { [RL.W32v6]::SetForegroundWindow($prevFg) | Out-Null }
        return $false
    }
}

$script:LastRestartTry = [datetime]::MinValue
$script:RestartFails   = 0
$script:HungSince      = $null
$script:LastWake       = [datetime]::MinValue
function Repair-Watcher {
    # Called while the list can't be found. Restarts the watcher copy if its process is gone or frozen.
    if (-not $AutoRestart) { return }
    $alive = $null
    if ($script:WatcherPid) { $alive = Get-Process -Id $script:WatcherPid -ErrorAction SilentlyContinue }
    if ($alive) {
        if ($alive.Responding) {
            # Alive and well. Either a tab was switched/closed (the alert covers that), or the ERP has gone quiet
            # for automation - bringing it to the front for a moment wakes it up (only when nobody is using the PC).
            $script:HungSince = $null
            if ($script:MissingSince -and ((Get-Date) - $script:MissingSince).TotalSeconds -ge $RestartAfterSec -and
                ((Get-Date) - $script:LastWake).TotalMinutes -ge 5 -and [RL.W32v6]::IdleSeconds() -ge 2) {
                $script:LastWake = Get-Date
                $w = Find-TopWindow $script:WatcherPid '*ProvenSys*'
                if ($w) {
                    $fg = [RL.W32v6]::GetForegroundWindow()
                    Bring-Forward ([IntPtr]$w.Current.NativeWindowHandle); Start-Sleep -Milliseconds 700
                    if ($fg -ne [IntPtr]::Zero) { [RL.W32v6]::SetForegroundWindow($fg) | Out-Null }
                    Write-Host "$(Stamp) Nudged the watcher copy awake."
                }
            }
            return
        }
        if (-not $script:HungSince) { $script:HungSince = Get-Date }
        if (((Get-Date) - $script:HungSince).TotalSeconds -lt $RestartAfterSec) { return }
        Write-Host "$(Stamp) The watcher copy (process $($script:WatcherPid)) has been frozen for $RestartAfterSec seconds - closing it."
        Stop-Process -Id $script:WatcherPid -Force -ErrorAction SilentlyContinue
        $script:HungSince = $null
    } elseif ($script:MissingSince -and ((Get-Date) - $script:MissingSince).TotalSeconds -lt $RestartAfterSec) { return }   # give a just-closed copy a minute (someone may be reopening it)
    # gone (crashed or closed): try a restart, at most every 5 minutes, and back off after 3 failures in a row
    $wait = if ($script:RestartFails -ge 3) { 60 } else { 5 }
    if (((Get-Date) - $script:LastRestartTry).TotalMinutes -lt $wait) { return }
    $script:LastRestartTry = Get-Date
    if (Restart-Watcher) { $script:RestartFails = 0 } else { $script:RestartFails++ }
}

function Invoke-Check {
    # Refresh, wait for the ERP to finish reloading, then read (up to 3 more seconds until something new shows).
    # Returns $null if it couldn't check, otherwise the list of NEW racks (may be empty).
    $screen = Get-WatchScreen
    if (-not $screen) {
        if (-not $script:MissingSince) { $script:MissingSince = Get-Date }
        Note 'missing' "Can't find the '$WatchScreen' list in the watcher copy of the ERP (closed, crashed, or another tab in front?)."
        Repair-Watcher
        if (Get-WatchScreen) { $script:MissingSince = $null; Clear-Note 'missing' "Watcher copy is back - logging resumed."; return ,(New-Object System.Collections.ArrayList) }
        if (((Get-Date) - $script:MissingSince).TotalMinutes -ge $AlertAfterMin -and ((Get-Date) - $script:LastAlert).TotalMinutes -ge 60) {
            $script:LastAlert = Get-Date
            Write-Health 'Not logging' '' '' "Watcher copy missing since $($script:MissingSince.ToString('h:mm tt')) - pop-up shown"
            Show-Alert ("The RACK WATCHER copy of the ERP is gone (since " + $script:MissingSince.ToString('h:mm tt') + ").`n`nRacks are NOT being logged to the Goal Tracker.`n`nOpen the ERP a second time and put Warehouse Management > " + $WatchName + " in front. Logging resumes and catches up by itself.")
        }
        return $null
    }
    if ($script:MissingSince) { $script:MissingSince = $null; Clear-Note 'missing' "Watcher copy found again - logging resumed." }
    if (-not (Invoke-Refresh $screen)) { return $null }
    Start-Sleep -Milliseconds $ReadDelayMs
    $new = New-Object System.Collections.ArrayList
    $racks = $null
    for ($i = 0; $i -lt 6; $i++) {
        try { $racks = Read-Racks (Get-WatchScreen) } catch { $racks = $null }
        if ($racks) { foreach ($rk in $racks) { if (-not $seen.Contains($rk.Serial)) { [void]$new.Add($rk) } } }
        if ($new.Count -gt 0) { break }
        Start-Sleep -Milliseconds 500
    }
    if ($racks -and $racks.Count -gt 0) { Save-LastGood }
    if ($new.Count -gt $MaxNewPerCheck) {
        Note 'toomany' "$($new.Count) 'new' racks at once - that looks like the wrong screen, so nothing was logged. Check the watcher copy."
        return $null
    }
    return ,$new
}

$script:FgNext     = (Get-Date).AddMinutes(3)     # first Finished Goods check a few minutes after start
$script:FgNoSwitch = $false                       # set if switching tabs inside the watcher doesn't work on this PC
function Invoke-FgCheck {
    # Every $FgCheckMinutes: read the Finished Goods list in the watcher copy and note (in the health log) any rack
    # there that Production never logged - skipped Production, or went through while the logger was down.
    if (-not $FgId) { return }
    $erp = Get-WatcherErp
    if (-not $erp) { return }
    $mh = [IntPtr]$erp.Current.NativeWindowHandle
    $fgTab = Get-MdiChild $mh $FgName
    if ($fgTab -eq [IntPtr]::Zero) {
        Write-HealthOnce 'fg-missing' 'Finished Goods check skipped' "The '$FgName' list isn't open in the watcher copy. It's opened automatically when the watcher restarts - to do it now run  -TestRestart"
        return
    }
    $prodTab = Get-MdiChild $mh $WatchName
    $t0 = Get-Date; $racks = $null; $how = ''

    # Preferred: bring the Finished Goods tab to the front inside the hidden watcher, refresh, read, switch back.
    if (-not $script:FgNoSwitch -and $prodTab -ne [IntPtr]::Zero) {
        try {
            Set-MdiActive $fgTab
            $scr = Wait-For { Find-Screen (Get-WatcherErp) $FgName } 8
            if ($scr) {
                Invoke-Refresh $scr | Out-Null
                Start-Sleep -Milliseconds ([Math]::Max(2000, $ReadDelayMs * 2))
                $racks = Read-Racks (Find-Screen (Get-WatcherErp) $FgName)
                $how = 'refreshed'
            } else {
                $script:FgNoSwitch = $true
                Write-Host "$(Stamp) Switching tabs inside the watcher didn't work here - Finished Goods will be read in the background instead."
            }
        } finally {
            Set-MdiActive $prodTab
            $back = Wait-For { Get-ScreenIn (Get-WatcherErp) } 8
            if (-not $back) { Set-MdiActive $prodTab; $back = Wait-For { Get-ScreenIn (Get-WatcherErp) } 8 }
            if (-not $back) { Write-Health 'Tab switch problem' '' '' "Production didn't come back to the front after the Finished Goods check - the logger will recover the watcher if needed."; $script:FgNoSwitch = $true }
        }
    }
    # Fallback: read it where it is, behind Production (works, but the list is only as fresh as its last refresh).
    if (-not $racks -or $racks.Count -eq 0) {
        $g = Get-GridInBackground $fgTab
        if ($g) { $racks = Read-Racks $g; $how = 'read in the background, not refreshed' }
    }
    if (-not $racks -or $racks.Count -eq 0) {
        Write-HealthOnce 'fg-read' 'Finished Goods check failed' "Couldn't read the '$FgName' list in the watcher copy."
        return
    }
    $secs = [int]((Get-Date) - $t0).TotalSeconds

    if (-not (Test-Path $FgBaselineFile)) {
        Set-Content $FgBaselineFile ($racks | ForEach-Object { $_.Serial })
        Write-Health 'Finished Goods baseline' '' '' "First check: $($racks.Count) racks already in $FgName are recorded as known. Only racks arriving after now are checked."
        return
    }
    $base = New-Object 'System.Collections.Generic.HashSet[string]'
    Get-Content $FgBaselineFile | ForEach-Object { if ($_) { [void]$base.Add($_.Trim()) } }
    $done = New-Object 'System.Collections.Generic.HashSet[string]'
    if (Test-Path $FgReportedFile) { Get-Content $FgReportedFile | ForEach-Object { if ($_) { [void]$done.Add($_.Trim()) } } }
    # Every rack that arrived since the baseline is recorded as an event (a normal rack's journey: Production, then Finished Goods).
    # Only the odd ones - never seen in Production - also go to the health log. A rack that left Finished Goods again within the
    # 20 minutes between checks is missed (the list only shows what is there when it is read).
    $fresh = @($racks | Where-Object { -not $base.Contains($_.Serial) -and -not $done.Contains($_.Serial) })
    $odd = 0
    foreach ($rk in $fresh) {
        $inProd = $seen.Contains($rk.Serial)
        try { Add-EventRow 'FinishedGoods' $FgId $FgName $rk $inProd } catch { Write-Host "  $(Stamp) Couldn't queue the Finished Goods event for $($rk.Serial): $($_.Exception.Message)" }
        Add-Content $FgReportedFile $rk.Serial
        if (-not $inProd) { $odd++; Write-Health 'In Finished Goods, never seen in Production' $rk.Serial $rk.Article "Entered $FgName $($rk.Entrance); never on the $WatchName list while the logger was watching" }
    }
    Write-Host "$(Stamp) Finished Goods check: $($racks.Count) racks ($how, $secs s); $($fresh.Count) new arrival(s) recorded, $odd never seen in Production."
}


# ======================= Extra watcher copies: Finished Goods and Doomed (1 Dec 2026 design) =======================
# The ERP ignores tab switching from scripts (tests of 1 Dec 2026), so instead of switching tabs inside one hidden copy, each list gets its OWN
# hidden ERP copy that stays on that list for good: Production (the original, above), Finished Goods, and Doomed. Each is found by a marker in its
# window title. Everything here is guarded in the main loop, so a failure in an extra copy can never stop Production logging.
$script:FgInProdCopy = $false
$FgMarker       = ' [RACK WATCHER FG - leave open]'
$DoomedMarker   = ' [RACK WATCHER DOOMED - leave open]'
$FgReadMin      = 2          # read the Finished Goods list this often (minutes)
$DoomedReadMin  = 5          # read the Doomed list this often (minutes)
$FgCols         = @('Serial Nr', 'Article Number', 'Articlename', 'Entrance Time', 'Username', 'Description', 'Location')   # the long Finished Goods list is read for these only
$DoomedDoneFile    = Join-Path $StateDir 'RackLogger_doomed_reported.txt'    # doomed racks already recorded (this PC)
$DoomedStartedFile = Join-Path $StateDir 'RackLogger_doomed_started.txt'     # exists once the first read of the Doomed list was recorded (the starting set)
$script:Role = @{
    fg     = @{ Enabled = $false; Marker = $FgMarker;     Pid = $null; Missing = $null; LastTry = [datetime]::MinValue; Fails = 0; Next = [datetime]::MinValue; Month = ''; NoScreen = 0; LastReadSec = 0 }
    doomed = @{ Enabled = $false; Marker = $DoomedMarker; Pid = $null; Missing = $null; LastTry = [datetime]::MinValue; Fails = 0; Next = [datetime]::MinValue; Month = ''; NoScreen = 0; LastReadSec = 0 }
}
$script:LoggerStarted = Get-Date
$script:LastRoleStart = [datetime]::MinValue
$script:RoleLastError = ''
$script:DoomedDone    = New-Object 'System.Collections.Generic.HashSet[string]'
$script:DoomedPending = New-Object System.Collections.ArrayList     # doomed racks waiting to be ticked in Excel
$script:DoomedTries   = @{}
$script:LastDoomedXl  = [datetime]::MinValue

function Set-RoleMarker($erp, [string]$marker) {
    $name = $erp.Current.Name
    if (-not $name.Contains($marker)) { [RL.W32v6]::SetWindowText([IntPtr]$erp.Current.NativeWindowHandle, $name + $marker) | Out-Null }
}
function Get-RoleErp([string]$role) {
    # The extra copy for this role: found by its marker, or (if the ERP reset its title) by its process, and put back to hiding.
    $r = $script:Role[$role]
    $erps = Get-ErpWindows
    $w = $erps | Where-Object { $_.Current.Name.Contains($r.Marker) } | Select-Object -First 1
    if (-not $w -and $r.Pid) {
        $w = $erps | Where-Object { $_.Current.ProcessId -eq $r.Pid } | Select-Object -First 1
        if ($w) { Set-RoleMarker $w $r.Marker }
    }
    if ($w) { $r.Pid = $w.Current.ProcessId; if ($HideWatcher) { Hide-Watcher $w } }
    return $w
}
function Get-ErpMb($procId) { if (-not $procId) { return '' }; try { return [int]((Get-Process -Id $procId -ErrorAction Stop).WorkingSet64 / 1MB) } catch { return '' } }

function Start-ErpSession([string]$what) {
    # Starts a new ERP copy, logs in with the saved login and waits until its Warehouses list answers (the same steps as Restart-Watcher).
    # Returns @{ Pid; Main; Mh; PrevFg } - or $null if it can't be tried at all. Throws (after closing the copy) if a step fails.
    if (-not $ErpExe) { $script:ErpExe = Find-ErpExe; $ErpExe = $script:ErpExe }
    if (-not $ErpExe -or -not (Test-Path $ErpExe)) { Note 'noexe' "Don't know where the ERP program is (run -Setup) - can't start the $what watcher."; return $null }
    if (-not (Test-Path $CredFile)) { Note 'nocred' "No ERP login saved - run -SetErpLogin so the $what watcher can be started."; return $null }
    try { $cred = Import-Clixml $CredFile } catch { Note 'badcred' "Couldn't read the saved ERP login - run -SetErpLogin again."; return $null }
    Write-Host "$(Stamp) Starting the $what watcher copy of the ERP..."
    $prevFg = [RL.W32v6]::GetForegroundWindow()
    $proc = Start-Process -FilePath $ErpExe -WorkingDirectory (Split-Path $ErpExe) -PassThru
    $newPid = $proc.Id
    try {
        $login = Wait-For { Find-TopWindow $newPid 'Login' } 60
        if (-not $login) { throw "the login window didn't appear" }
        Wait-Idle 2; Bring-Forward ([IntPtr]$login.Current.NativeWindowHandle); Start-Sleep -Milliseconds 800
        $user = $login.FindFirst($Scope::Descendants, (New-Cond $AE::AutomationIdProperty 'txtUserName'))
        $pass = $login.FindFirst($Scope::Descendants, (New-Cond $AE::AutomationIdProperty 'pbPassword'))
        $ok   = $login.FindFirst($Scope::Descendants, (New-Cond $AE::AutomationIdProperty 'btnOK'))
        if (-not ($user -and $pass -and $ok)) { throw "couldn't find the login fields" }
        $user.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($cred.UserName)
        $pw = $cred.GetNetworkCredential().Password
        try { $pass.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($pw) }
        catch { $pass.SetFocus(); [System.Windows.Forms.SendKeys]::SendWait((Escape-Keys $pw)) }
        $ok.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()

        $main = Wait-For { Find-TopWindow $newPid '*ProvenSys*' } 120
        if (-not $main) { throw "the main window didn't appear after logging in" }
        $mh = [IntPtr]$main.Current.NativeWindowHandle
        Bring-Forward $mh; Start-Sleep -Seconds 2          # the ERP only starts answering once it has been in front
        Ensure-LargeWindow $mh
        $cell = Wait-For { $m2 = Find-TopWindow $newPid '*ProvenSys*'; if ($m2) { Find-WarehouseCell $m2 } } 20
        for ($wake = 1; -not $cell -and $wake -le 5; $wake++) {      # a cold ERP can take a couple of minutes: wake it again every ~30 s
            if ($wake -ge $WakeClickFromTry) { Wait-Idle 2; Bring-Forward $mh; Start-Sleep -Milliseconds 400 }      # the first tries only wait: no key taps, no clicks
            $m2 = Find-TopWindow $newPid '*ProvenSys*'; if ($m2) { $main = $m2; $mh = [IntPtr]$main.Current.NativeWindowHandle }
            Ensure-LargeWindow $mh
            $wr = $main.Current.BoundingRectangle
            $tx = [int]($wr.X + $wr.Width / 2); $ty = [int]($wr.Y + 12)
            $hit = $null; try { $hit = $AE::FromPoint((New-Object System.Windows.Point($tx, $ty))) } catch { }
            $hitPid = if ($hit) { $hit.Current.ProcessId } else { 0 }
            Write-Host "$(Stamp)   ERP window not answering yet (try $wake of 5) - $(if ($wake -ge $WakeClickFromTry) { 'clicking its title bar' } else { 'only waiting, not touching it' }) at $tx,$ty (responding: $((Get-Process -Id $newPid -ErrorAction SilentlyContinue).Responding); window $([int]$wr.Width)x$([int]$wr.Height); under the mouse: process $hitPid, ERP is $newPid)"
            if ($wake -ge $WakeClickFromTry -and $hitPid -eq $newPid) { Click-At $tx $ty }
            Start-Sleep -Seconds 2
            $cell = Wait-For { $m2 = Find-TopWindow $newPid '*ProvenSys*'; if ($m2) { Find-WarehouseCell $m2 } } 25
        }
        if (-not $cell) { throw "the Warehouses list didn't answer after logging in" }
        return @{ Pid = $newPid; Main = $main; Mh = $mh; PrevFg = $prevFg }
    } catch {
        Stop-Process -Id $newPid -Force -ErrorAction SilentlyContinue
        if ($prevFg -ne [IntPtr]::Zero) { [RL.W32v6]::SetForegroundWindow($prevFg) | Out-Null }
        throw
    }
}

function Open-WarehouseRow($mh, $procId, $cell, [string]$label) {
    # Select a row on the Warehouses list, then double-click it (opens that warehouse as its own tab), as the Production restart does.
    [void](Wait-RowReachable $cell $procId $mh)
    foreach ($times in 1, 2) {
        $r = $cell.Current.BoundingRectangle
        $x = [int]($r.X + [Math]::Min(40, $r.Width / 2)); $y = [int]($r.Y + $r.Height / 2)
        $hit = $AE::FromPoint((New-Object System.Windows.Point($x, $y)))
        Write-Host "$(Stamp)   clicking '$($cell.Current.Name)' at $x,$y (under the mouse: '$($hit.Current.Name)', process $($hit.Current.ProcessId))"
        if (-not $hit -or $hit.Current.ProcessId -ne $procId) { throw "the '$label' row was covered by another window" }
        Click-At $x $y $times
        if ($times -eq 1) { Start-Sleep -Milliseconds 400 }
    }
}

function Start-FgWatcher {
    # A hidden ERP copy that opens the Finished Goods list as its own tab and stays on it.
    $s = $null
    try {
        $s = @(Start-ErpSession 'Finished Goods') | Where-Object { $_ -is [hashtable] } | Select-Object -First 1     # (only the real result, whatever else a step printed)
        if (-not $s) { return $false }
        $main = $s.Main
        $bar = $main.FindFirst($Scope::Descendants, (New-Cond $AE::NameProperty $ToolbarName))
        if ($bar) { try { [Acc]::Press([IntPtr]$bar.Current.NativeWindowHandle, 'Open warehouses in new window') | Out-Null } catch { } }
        $fcell = Wait-For { $m2 = Find-TopWindow $s.Pid '*ProvenSys*'; if ($m2) { Find-WarehouseCell $m2 $FgId $FgName } } 30      # the list can still be filling in
        if (-not $fcell) { throw "'$FgName' (ID $FgId) isn't on the Warehouses list" }
        Open-WarehouseRow $s.Mh $s.Pid $fcell $FgName
        $scr = Wait-For { Find-Screen (Find-TopWindow $s.Pid '*ProvenSys*') $FgName } 45
        if (-not $scr) { throw "the '$FgName' list didn't open" }
        $script:Role['fg'].Pid = $s.Pid
        $top = Find-TopWindow $s.Pid '*ProvenSys*'
        Set-RoleMarker $top $FgMarker
        if ($HideWatcher) { Hide-Watcher (Find-TopWindow $s.Pid '*ProvenSys*') }
        if ($s.PrevFg -ne [IntPtr]::Zero) { [RL.W32v6]::SetForegroundWindow($s.PrevFg) | Out-Null }
        Write-Host "$(Stamp) Finished Goods watcher started (process $($s.Pid))."
        Write-Health 'Finished Goods watcher started' '' '' "Process $($s.Pid), list '$FgName'"
        return $true
    } catch {
        $script:RoleLastError = $_.Exception.Message
        Write-Host "$(Stamp) Finished Goods watcher start failed: $($_.Exception.Message). Closing that copy."
        Write-Health 'Finished Goods watcher start failed' '' '' $_.Exception.Message
        if ($s) { Stop-Process -Id $s.Pid -Force -ErrorAction SilentlyContinue; if ($s.PrevFg -ne [IntPtr]::Zero) { [RL.W32v6]::SetForegroundWindow($s.PrevFg) | Out-Null } }
        return $false
    }
}

function Test-DoomedList($erp) {
    # 'yes' when the list in front has a "Doomed reason" column (only the Doomed list does), 'no' when it has rows but not that column,
    # 'unknown' when it has no rows at all (an empty Doomed list looks the same as any other empty list).
    if (-not $erp) { return 'unknown' }
    try {
        $cond = New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, 'Doomed reason Row', [System.Windows.Automation.PropertyConditionFlags]::MatchSubstring)
        if ($erp.FindFirst($Scope::Descendants, $cond)) { return 'yes' }
        $any = New-Object System.Windows.Automation.PropertyCondition($AE::NameProperty, ' Row ', [System.Windows.Automation.PropertyConditionFlags]::MatchSubstring)
        if ($erp.FindFirst($Scope::Descendants, $any)) { return 'no' }
        return 'unknown'
    } catch {
        foreach ($c in $erp.FindAll($Scope::Descendants, (New-Cond $AE::ControlTypeProperty ([System.Windows.Automation.ControlType]::DataItem)))) {
            if ($c.Current.Name -like 'Doomed reason Row*') { return 'yes' }
        }
        return 'unknown'
    }
}

function Start-DoomedWatcher {
    # A hidden ERP copy that lands on Warehouse Management > Warehouses, presses Ctrl+Tab until the Doomed list shows (it is three presses from
    # Warehouses on the QC terminal's ERP: Warehouses, Unconfirmed, Delivered, Doomed, Diagram), and stays on it.
    $s = $null
    try {
        $s = @(Start-ErpSession 'Doomed') | Where-Object { $_ -is [hashtable] } | Select-Object -First 1
        if (-not $s) { return $false }
        $mh = $s.Mh
        $verdict = 'no'
        for ($n = 1; $n -le 6; $n++) {
            Wait-Idle 2; Bring-Forward $mh; Start-Sleep -Milliseconds 700
            try { (Find-TopWindow $s.Pid '*ProvenSys*').SetFocus() } catch { }
            [System.Windows.Forms.SendKeys]::SendWait('^{TAB}')
            Start-Sleep -Milliseconds 1500
            $verdict = Test-DoomedList (Find-TopWindow $s.Pid '*ProvenSys*')
            Write-Host "$(Stamp)   Ctrl+Tab $n : $(if ($verdict -eq 'yes') { 'the Doomed list is showing' } elseif ($verdict -eq 'unknown') { 'a list with no rows (could be the Doomed list)' } else { 'not the Doomed list yet' })"
            if ($verdict -eq 'yes') { break }
            if ($verdict -eq 'unknown' -and $n -ge 3) { Write-Host "$(Stamp)   Assuming this empty list is Doomed (three presses from Warehouses). It is checked again as soon as it has rows."; break }
        }
        if ($verdict -eq 'no') { throw "pressed Ctrl+Tab 6 times and the Doomed list (the one with a 'Doomed reason' column) never showed" }
        $script:Role['doomed'].Pid = $s.Pid
        $top = Find-TopWindow $s.Pid '*ProvenSys*'
        Set-RoleMarker $top $DoomedMarker
        if ($HideWatcher) { Hide-Watcher (Find-TopWindow $s.Pid '*ProvenSys*') }
        if ($s.PrevFg -ne [IntPtr]::Zero) { [RL.W32v6]::SetForegroundWindow($s.PrevFg) | Out-Null }
        Write-Host "$(Stamp) Doomed watcher started (process $($s.Pid))."
        Write-Health 'Doomed watcher started' '' '' "Process $($s.Pid)"
        return $true
    } catch {
        $script:RoleLastError = $_.Exception.Message
        Write-Host "$(Stamp) Doomed watcher start failed: $($_.Exception.Message). Closing that copy."
        Write-Health 'Doomed watcher start failed' '' '' $_.Exception.Message
        if ($s) { Stop-Process -Id $s.Pid -Force -ErrorAction SilentlyContinue; if ($s.PrevFg -ne [IntPtr]::Zero) { [RL.W32v6]::SetForegroundWindow($s.PrevFg) | Out-Null } }
        return $false
    }
}

function Repair-Role([string]$role) {
    # Called while a role's copy can't be found. Starts it (or restarts it), but only when it is safe: Production's own copy first, never two starts
    # close together, and with a back-off (5 minutes; an hour after 3 failures in a row).
    $r = $script:Role[$role]
    if (-not $AutoRestart) { return }
    if ($script:MissingSince) { return }                                                   # Production comes first
    if (((Get-Date) - $script:LoggerStarted).TotalSeconds -lt 90) { return }
    if (-not $r.Missing) { $r.Missing = Get-Date }
    if ($r.Pid) {
        $alive = Get-Process -Id $r.Pid -ErrorAction SilentlyContinue
        if ($alive) {
            if (((Get-Date) - $r.Missing).TotalSeconds -lt 120) { return }                 # starting up, or just moved: give it two minutes
            Stop-Process -Id $r.Pid -Force -ErrorAction SilentlyContinue
        }
        $r.Pid = $null
    }
    $wait = if ($r.Fails -ge 3) { 60 } else { 5 }
    if ($r.LastTry -gt [datetime]::MinValue -and ((Get-Date) - $r.LastTry).TotalMinutes -lt $wait) { return }
    if (((Get-Date) - $script:LastRoleStart).TotalSeconds -lt 180) { return }
    $r.LastTry = Get-Date; $script:LastRoleStart = Get-Date
    $script:RoleLastError = ''
    $ok = if ($role -eq 'fg') { Start-FgWatcher } else { Start-DoomedWatcher }
    if ($ok) { $r.Fails = 0; $r.Missing = $null; $r.NoScreen = 0; $r.Month = (Get-Date).ToString('yyyy-MM') }
    elseif ($script:RoleLastError -notmatch 'in use') { $r.Fails++ }                       # "the PC was in use" is not a failure of the copy
}

function Read-ListRows($erp, [string[]]$Cols = $null) {
    # Every row of the list in front (inside an ERP window, or a list window): column name -> value. $Cols limits which columns are read,
    # which makes a long list (Finished Goods has 400+ rows) much quicker to read.
    $rows = New-Object System.Collections.ArrayList
    if (-not $erp) { return ,$rows }
    $grid = if ($erp.Current.ControlType -eq [System.Windows.Automation.ControlType]::DataGrid) { $erp } else { $erp.FindFirst($Scope::Descendants, (New-Cond $AE::ControlTypeProperty ([System.Windows.Automation.ControlType]::DataGrid))) }
    if (-not $grid) { return ,$rows }
    $byRow = @{}
    foreach ($c in $grid.FindAll($Scope::Descendants, (New-Cond $AE::ControlTypeProperty ([System.Windows.Automation.ControlType]::DataItem)))) {
        $nm = $c.Current.Name
        if ($nm -match '^(.+?)\s+Row (\d+)') { $col = $matches[1].Trim(); $key = [int]$matches[2] } else { continue }
        if ($Cols -and ($Cols -notcontains $col)) { continue }
        $p = $null
        if (-not $c.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$p)) { continue }
        if (-not $byRow.ContainsKey($key)) { $byRow[$key] = @{} }
        $byRow[$key][$col] = ([string]$p.Current.Value).Trim()
    }
    foreach ($k in ($byRow.Keys | Sort-Object)) { [void]$rows.Add($byRow[$k]) }
    return ,$rows
}
function ConvertTo-RackObject($row) {
    return [pscustomobject]@{
        Serial = [string]$row['Serial Nr']; Article = [string]$row['Article Number']; Name = [string]$row['Articlename']
        Entrance = [string]$row['Entrance Time']; User = [string]$row['Username']; Raw = ($row | ConvertTo-Json -Compress)
    }
}
function Invoke-RefreshOrApply($erp) {
    # The Refresh button on the list's toolbar if there is one; otherwise the month filter's Apply filter button (the Doomed list reloads on that).
    $bar = $erp.FindFirst($Scope::Descendants, (New-Cond $AE::NameProperty $ToolbarName))
    if ($bar) { try { if ([Acc]::Press([IntPtr]$bar.Current.NativeWindowHandle, $RefreshButton)) { return 'Refresh' } } catch { } }
    $nav = $erp.FindFirst($Scope::Descendants, (New-Cond $AE::NameProperty 'Navigator'))
    if ($nav) { try { if ([Acc]::Press([IntPtr]$nav.Current.NativeWindowHandle, 'Apply filter')) { return 'Apply filter' } } catch { } }
    return ''
}

function Invoke-FgWatcher {
    $r = $script:Role['fg']
    $erp = Get-RoleErp 'fg'
    if (-not $erp) { Repair-Role 'fg'; return }
    $r.Missing = $null
    $scr = Find-Screen $erp $FgName
    if (-not $scr) {
        $r.NoScreen++
        Note 'fgscr' "Can't see the '$FgName' list in the Finished Goods watcher copy (try $($r.NoScreen))."
        if ($r.NoScreen -ge 4) { Write-Host "$(Stamp) Finished Goods watcher copy lost its list - closing it so it is rebuilt."; Stop-Process -Id $r.Pid -Force -ErrorAction SilentlyContinue; $r.Pid = $null; $r.NoScreen = 0 }
        return
    }
    $r.NoScreen = 0
    $t0 = Get-Date
    [void](Invoke-Refresh $scr)
    Start-Sleep -Milliseconds 2500
    $rows = Read-ListRows (Find-Screen $erp $FgName) $FgCols
    $r.LastReadSec = [int]((Get-Date) - $t0).TotalSeconds
    if ($r.LastReadSec -ge 20) { Note 'fgslow' "Reading the Finished Goods list took $($r.LastReadSec) s ($($rows.Count) racks) - Production checks wait while it is read." }
    $racks = @($rows | ForEach-Object { ConvertTo-RackObject $_ } | Where-Object { $_.Serial -and $_.Article })
    if ($racks.Count -eq 0) { Write-HealthOnce 'fg-read' 'Finished Goods check failed' "Couldn't read the '$FgName' list in its watcher copy."; return }
    if (-not (Test-Path $FgBaselineFile)) {
        Set-Content $FgBaselineFile ($racks | ForEach-Object { $_.Serial })
        Write-Health 'Finished Goods baseline' '' '' "First read: $($racks.Count) racks already in $FgName are recorded as known. Only racks arriving after now are recorded."
        return
    }
    $base = New-Object 'System.Collections.Generic.HashSet[string]'
    Get-Content $FgBaselineFile | ForEach-Object { if ($_) { [void]$base.Add($_.Trim()) } }
    $done = New-Object 'System.Collections.Generic.HashSet[string]'
    if (Test-Path $FgReportedFile) { Get-Content $FgReportedFile | ForEach-Object { if ($_) { [void]$done.Add($_.Trim()) } } }
    $fresh = @($racks | Where-Object { -not $base.Contains($_.Serial) -and -not $done.Contains($_.Serial) })
    $odd = 0
    foreach ($rk in $fresh) {
        $inProd = $seen.Contains($rk.Serial)
        try { Add-EventRow 'FinishedGoods' $FgId $FgName $rk $inProd 'live' $rk.Entrance '' '' } catch { Write-Host "  $(Stamp) Couldn't queue the Finished Goods event for $($rk.Serial): $($_.Exception.Message)" }
        Add-Content $FgReportedFile $rk.Serial
        if (-not $inProd) { $odd++; Write-Health 'In Finished Goods, never seen in Production' $rk.Serial $rk.Article "Entered $FgName $($rk.Entrance); never on the $WatchName list while the logger was watching" }
    }
    if ($fresh.Count -gt 0) { Write-Host "$(Stamp) Finished Goods: $($fresh.Count) new rack(s) recorded ($odd never seen in Production). Read $($racks.Count) racks in $($r.LastReadSec) s."; Sync-Csv }
}

function Invoke-DoomedWatcher {
    $r = $script:Role['doomed']
    $erp = Get-RoleErp 'doomed'
    if (-not $erp) { Repair-Role 'doomed'; return }
    $r.Missing = $null
    if (-not $r.Month) { try { $r.Month = (Get-Process -Id $r.Pid -ErrorAction Stop).StartTime.ToString('yyyy-MM') } catch { } }      # a copy adopted after a logger restart: the month it was started in
    if ($r.Month -and $r.Month -ne (Get-Date).ToString('yyyy-MM')) {
        # the Doomed list shows one month: a copy started last month would keep showing it. Close it; it is rebuilt on the current month.
        Write-Host "$(Stamp) A new month has started - rebuilding the Doomed watcher copy so it shows the current month."
        Stop-Process -Id $r.Pid -Force -ErrorAction SilentlyContinue; $r.Pid = $null; $r.Month = ''
        return
    }
    $t0 = Get-Date
    $how = Invoke-RefreshOrApply $erp
    if (-not $how) { Note 'dmref' "Couldn't press Refresh or Apply filter on the Doomed list - reading it as it is." }
    Start-Sleep -Milliseconds 2500
    $rows = Read-ListRows $erp $null
    $r.LastReadSec = [int]((Get-Date) - $t0).TotalSeconds
    if ($rows.Count -gt 0 -and -not $rows[0].ContainsKey('Doomed reason')) {
        Write-Health 'Doomed watcher is not on the Doomed list' '' '' "The list it shows has no 'Doomed reason' column - closing the copy so it is rebuilt."
        Stop-Process -Id $r.Pid -Force -ErrorAction SilentlyContinue; $r.Pid = $null
        return
    }
    $source = if (Test-Path $DoomedStartedFile) { 'live' } else { 'baseline' }
    $new = 0; $skipped = 0
    foreach ($row in $rows) {
        $serial = [string]$row['Serial Nr']
        if (-not $serial -or $script:DoomedDone.Contains($serial)) { continue }
        if (-not $seen.Contains($serial)) { $skipped++; continue }                          # ours only: racks this terminal has seen in Production
        $rk = ConvertTo-RackObject $row
        try { Add-EventRow 'Doomed' '' '' $rk $true $source ([string]$row['Change date']) ([string]$row['Doomed reason']) ([string]$row['Location']) } catch { Write-Host "  $(Stamp) Couldn't queue the Doomed event for ${serial}: $($_.Exception.Message)"; continue }
        [void]$script:DoomedDone.Add($serial); Add-Content $DoomedDoneFile $serial
        [void]$script:DoomedPending.Add($serial)
        $new++
        Write-Host "$(Stamp) Doomed ($source): rack $serial - $($row['Doomed reason'])"
    }
    if (-not (Test-Path $DoomedStartedFile) -and ($rows.Count -gt 0 -or $r.LastReadSec -gt 0)) { Set-Content $DoomedStartedFile ((Get-Date).ToString('o')) }
    if ($new -gt 0) { Sync-Csv; Sync-DoomedExcel }
    Note 'dmread' "Doomed list read: $($rows.Count) row(s) in $($r.LastReadSec) s via $(if ($how) { $how } else { 'no refresh' }); $new new for this terminal, $skipped not seen here."
}

function Sync-DoomedExcel {
    # Ticks the Doomed column on the Entry row of each doomed rack (by serial). The column is locked for operators; the logger unlocks the sheet to write.
    if ($script:DoomedPending.Count -eq 0) { return }
    $script:LastDoomedXl = Get-Date
    if ((Test-Path $PauseFile) -and ((Get-Date) - (Get-Item $PauseFile).LastWriteTime).TotalMinutes -lt 15) { return }
    $xl = Get-FpExcel
    if (-not $xl) { return }
    $wb = $null
    try { foreach ($w in $xl.Workbooks) { if ($w.Name -like "$WorkbookName*") { $wb = $w; break } } } catch { return }
    if (-not $wb) { return }
    try {
        $ws = $wb.Worksheets.Item($SheetName)
        $wasProtected = [bool]$ws.ProtectContents
        if ($wasProtected) { $ws.Unprotect($SheetPassword) }
        try {
            $data = $ws.Range("A$($FirstRow):A$($LastRow)").Value2
            $rowOf = @{}
            for ($i = 1; $i -le $data.GetLength(0); $i++) { $v = [string]$data[$i, 1]; if ($v) { $rowOf[$v] = $FirstRow + $i - 1 } }
            foreach ($serial in @($script:DoomedPending)) {
                if ($rowOf.ContainsKey($serial)) {
                    $ws.Cells.Item($rowOf[$serial], 12).Value2 = $true            # column L = Doomed
                    Write-Host "$(Stamp)   -> Doomed ticked on Entry row $($rowOf[$serial]) for rack $serial"
                    [void]$script:DoomedPending.Remove($serial)
                } else {
                    $n = 1 + [int]$script:DoomedTries[$serial]; $script:DoomedTries[$serial] = $n
                    if ($n -ge 6) { Write-Host "$(Stamp)   Rack $serial isn't on the Entry sheet - giving up on ticking Doomed for it (the event is recorded)."; [void]$script:DoomedPending.Remove($serial) }
                }
            }
        } finally { Lock-Entry $ws $wasProtected }
    } catch { Note 'dm-xl' "Couldn't tick Doomed in Excel yet ($($_.Exception.Message.Split([char]10)[0])) - will retry." }
}

# ----------------------- Commands -----------------------
if ($Install) {
    Assert-Setup
    # If a logger is already running (maybe an older version), stop it first so the new one actually starts.
    # An older logger watched a stop file in Documents; a current one watches the one in this PC's state folder. Ask both.
    $oldStop = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'RackLogger.stop'
    $m = $null
    if ([System.Threading.Mutex]::TryOpenExisting('Local\RackLogger', [ref]$m)) {
        $m.Dispose()
        Write-Host "Stopping the logger that's already running..."
        New-Item -ItemType File -Path $StopFile -Force | Out-Null
        try { New-Item -ItemType File -Path $oldStop -Force | Out-Null } catch { }
        $until = (Get-Date).AddSeconds(30)
        while ((Get-Date) -lt $until) {
            Start-Sleep -Milliseconds 500
            $m = $null
            if (-not [System.Threading.Mutex]::TryOpenExisting('Local\RackLogger', [ref]$m)) { break }
            $m.Dispose()
        }
        foreach ($f in $StopFile, $oldStop) { if (Test-Path $f) { Remove-Item $f -Force -ErrorAction SilentlyContinue } }
    }
    # The start-up items must be on THIS PC's own drive (../LOCAL-DRIVE-ONLY/). Setup-Terminal.ps1 puts them there; refresh them now.
    try { $dst = Install-FpStartupFiles $Fp.ToolsDir; Write-Host "Start-up files are on this PC: $dst" } catch { Write-Host "Couldn't copy the start-up files: $($_.Exception.Message)" -ForegroundColor Red; exit 1 }
    Write-Host (Register-FpRackLoggerStartup)
    New-FpGoalTrackerShortcuts | ForEach-Object { Write-Host $_ }
    $stub = Join-Path (Get-FpLocalDir 'startup') 'FpStart.vbs'
    Start-Process -FilePath (Join-Path ([Environment]::SystemDirectory) 'wscript.exe') -ArgumentList ('"' + $stub + '" rack-logger -WaitSeconds 120')   # start it now
    Write-Host "Installed. It's starting now (it runs from the shared folder). Check on it with:  -Status"
    exit 0
}
if ($Uninstall) {
    (Unregister-FpRackLoggerStartup) | ForEach-Object { Write-Host $_ }
    Remove-FpGoalTrackerShortcuts; Write-Host "Removed the Goal Tracker icons."
    Write-Host "(If it's running right now, stop it with:  -Stop)"
    exit 0
}
if ($Shortcuts) {
    try { Install-FpStartupFiles $Fp.ToolsDir | Out-Null; New-FpGoalTrackerShortcuts | ForEach-Object { Write-Host $_ } } catch { Write-Host "Couldn't make the icons: $($_.Exception.Message)" -ForegroundColor Red; exit 1 }
    exit 0
}
if ($SetErpLogin) {
    Write-Host "ERP login for the RACK WATCHER copy (saved encrypted on THIS PC only - it can't be read by another PC or user, and is never put on the share)."
    $u = Read-Host 'ERP username'
    $pw = Read-Host 'ERP password' -AsSecureString
    if (-not $u) { Write-Host "No username entered - nothing saved."; exit 1 }
    $c = New-Object System.Management.Automation.PSCredential($u, $pw)
    $c | Export-Clixml -Path $CredFile
    Write-Host "Saved to $CredFile. The logger can now restart the watcher copy by itself."
    exit 0
}
if ($TestRestart) {
    Assert-Setup
    # close the current watcher copy first, so there's only ever one
    foreach ($w in (Get-ErpWindows | Where-Object { $_.Current.Name.Contains($Marker) })) {
        Write-Host "Closing the current watcher copy (process $($w.Current.ProcessId))..."
        Stop-Process -Id $w.Current.ProcessId -Force -ErrorAction SilentlyContinue
    }
    Start-Sleep -Seconds 2
    if (Restart-Watcher) { Write-Host "Test restart worked." } else { Write-Host "Test restart failed - see the message above." }
    exit 0
}
if ($Stop) {
    New-Item -ItemType File -Path $StopFile -Force | Out-Null
    Write-Host "Stop requested - the logger will stop within a second or two and put the watcher window back."
    Write-Host "Note: if the watchdog is installed it will start the logger again within 5 minutes. To stop it for good:  -Uninstall"
    exit 0
}
if ($Status) {
    if (Test-Path $LogFile) { Get-Content $LogFile -Tail 25 } else { Write-Host "No log yet on this PC ($LogFile)." }
    if (-not (Test-ShareUp)) { Write-Host "(The shared folder can't be reached from this PC right now.)" -ForegroundColor Yellow }
    elseif (Test-FpOutboxWaiting) { Write-Host "(Some rack lines are waiting on this PC to be sent to the shared folder.)" -ForegroundColor Yellow }
    exit 0
}
if ($ShowWatcher) {
    $any = $false
    foreach ($mk in $Marker, $FgMarker, $DoomedMarker) {
        $w = Get-ErpWindows | Where-Object { $_.Current.Name.Contains($mk) } | Select-Object -First 1
        if ($w) { Show-Watcher $w -Normal; $any = $true; Write-Host "Watcher copy '$($w.Current.Name)' is back on screen." }
    }
    if (-not $any) { Write-Host "No ERP copy is marked as a watcher." }
    exit 0
}

# ---------------- Purge / Restore / FixColors (work on the open Goal Tracker) ----------------
# Entry columns the purge moves: A-C (Serial, Profile, Color), E-I (Line, Shift, Operator, Comments, Time), K-L (ERP Article, Doomed).
# D and J are formulas and are left alone.
function Open-GoalSheet {
    try { $xl = [Runtime.InteropServices.Marshal]::GetActiveObject('Excel.Application') } catch { throw "Excel isn't open (or this PowerShell window is 'Run as administrator'). Open the Goal Tracker and use a normal PowerShell window." }
    foreach ($w in $xl.Workbooks) { if ($w.Name -like "$WorkbookName*") { return @{ Wb = $w; Ws = $w.Worksheets.Item($SheetName) } } }
    throw "The Goal Tracker workbook isn't open. Open it and run this again."
}
function Get-EntryRows($ws) {
    $a = $ws.Range("A$($FirstRow):C$($LastRow)").Value2
    $e = $ws.Range("E$($FirstRow):I$($LastRow)").Value2
    $k = $ws.Range("K$($FirstRow):L$($LastRow)").Value2
    $list = New-Object System.Collections.ArrayList
    for ($i = 1; $i -le $a.GetLength(0); $i++) {
        $r = [pscustomobject]@{
            Row = $FirstRow + $i - 1
            A = @($a[$i,1], $a[$i,2], $a[$i,3])
            E = @($e[$i,1], $e[$i,2], $e[$i,3], $e[$i,4], $e[$i,5])
            K = @($k[$i,1], $k[$i,2])
        }
        $empty = $true
        foreach ($v in ($r.A + $r.E + @($r.K[0]))) { if ($null -ne $v -and [string]$v -ne '') { $empty = $false } }
        if ($r.K[1] -eq $true) { $empty = $false }
        $r | Add-Member Empty $empty
        [void]$list.Add($r)
    }
    return ,$list
}
function Set-EntryRows($ws, $rows) {
    # Writes the given rows from the top of the Entry table down, with no gaps; everything below is cleared.
    $n = $LastRow - $FirstRow + 1
    if ($rows.Count -gt $n) { throw "That would need $($rows.Count) rows but the Entry sheet only has $n." }
    $A = New-Object 'object[,]' $n, 3; $E = New-Object 'object[,]' $n, 5; $K = New-Object 'object[,]' $n, 2
    for ($i = 0; $i -lt $n; $i++) {
        if ($i -lt $rows.Count) {
            $r = $rows[$i]
            for ($j = 0; $j -lt 3; $j++) { $A[$i, $j] = $r.A[$j] }
            for ($j = 0; $j -lt 5; $j++) { $E[$i, $j] = $r.E[$j] }
            $K[$i, 0] = $r.K[0]; $K[$i, 1] = [bool]($r.K[1] -eq $true)
        } else { $K[$i, 1] = $false }   # empty row: Doomed checkbox unticked
    }
    $ws.Range("A$($FirstRow):C$($LastRow)").Value2 = $A
    $ws.Range("E$($FirstRow):I$($LastRow)").Value2 = $E
    $ws.Range("K$($FirstRow):L$($LastRow)").Value2 = $K
}
function Format-OADate($v) {
    if ($null -eq $v -or [string]$v -eq '') { return '' }
    try { return [datetime]::FromOADate([double]$v).ToString('yyyy-MM-dd HH:mm:ss') } catch { return [string]$v }
}
function Show-RowTable($rows) {
    $rows | ForEach-Object { [pscustomobject]@{ Row = $_.Row; Serial = $_.A[0]; Profile = $_.A[1]; Color = $_.A[2]; Line = $_.E[0]; Shift = $_.E[1]
        Operator = $_.E[2]; Time = (Format-OADate $_.E[4]); Article = $_.K[0]; Doomed = [bool]($_.K[1] -eq $true) } } |
        Format-Table -AutoSize | Out-String -Width 220 | Write-Host
}
function Test-Writable($path) {
    if (-not (Test-Path $path)) { return $true }
    try { $f = [IO.File]::Open($path, 'Append', 'Write', 'None'); $f.Close(); return $true } catch { return $false }
}
function Get-Reason($prompt) {
    $r = $Reason
    while (-not $r -or -not $r.Trim()) { $r = Read-Host $prompt }
    return $r.Trim()
}
function Save-Backup($wb, $id, $what) {
    if (-not (Test-Path $BackupDir)) { New-Item -ItemType Directory -Path $BackupDir | Out-Null }
    $bk = Join-Path $BackupDir "Goal_Tracker_before_$($what)_$id.xlsx"
    $wb.SaveCopyAs($bk)
    if (-not (Test-Path $bk)) { throw "Couldn't save the backup copy to $bk" }
    return $bk
}
function Write-Audit($records, $id) {
    try { $records | Export-Csv $PurgeLogFile -Append -NoTypeInformation -ErrorAction Stop }
    catch {
        $alt = Join-Path $StateDir "RackLogger_purges_$id.csv"
        $records | Export-Csv $alt -NoTypeInformation
        Write-Host "!! Couldn't add to $PurgeLogFile (open somewhere, or the shared folder dropped?). The audit lines were saved on this PC in $alt instead - paste them into purges.csv on the share later." -ForegroundColor Yellow
    }
}

function Test-GoalOpen {
    # Is the Goal Tracker open in an Excel this window can control? (Quiet: no error if not.)
    $xl = Get-FpExcel
    if (-not $xl) { return $false }
    try { foreach ($w in $xl.Workbooks) { if ($w.Name -like "$WorkbookName*") { return $true } } } catch { }
    return $false
}
$script:MapNext = [datetime]::MinValue
function Export-ArticleMap {
    # A copy of the Lists-tab maps (ERP article start -> Profile#/Color, ERP color code -> color name) on the share, so the platform has its own
    # copy and can map any rack the way the workbook did. The current copy is article-map.csv; every CHANGE also keeps a dated copy in
    # article-map-history\, so an old rack can be mapped as it was then. Returns 'written', 'unchanged' or 'not written'.
    param([switch]$Force)
    if (-not $Force -and (Get-Date) -lt $script:MapNext) { return 'unchanged' }
    $script:MapNext = (Get-Date).AddMinutes(30)
    if (-not (Test-ShareUp)) { return 'not written' }
    $g = Open-GoalSheet                    # throws if the workbook isn't open: the caller handles it
    $lists = $g.Wb.Worksheets.Item('Lists')
    $map = $lists.Range('K2:M300').Value2; $codes = $lists.Range('O2:P300').Value2
    $rows = New-Object System.Collections.ArrayList
    # (Built in steps, not inside one long method call: Windows PowerShell rejects an index like $map[$i, 2] there.)
    for ($i = 1; $i -le $map.GetLength(0); $i++) {
        $k = ([string]$map[$i, 1]).Trim()
        if ($k) {
            $pf = [string]$map[$i, 2]; $cl = [string]$map[$i, 3]
            $row = [pscustomobject]@{ Kind = 'article-prefix'; Key = $k; Profile = $pf; Color = $cl }
            [void]$rows.Add($row)
        }
    }
    for ($i = 1; $i -le $codes.GetLength(0); $i++) {
        $cc = ([string]$codes[$i, 1]).Trim(); $nm = ([string]$codes[$i, 2]).Trim()
        if ($nm) {
            $row = [pscustomobject]@{ Kind = 'color-code'; Key = $cc; Profile = ''; Color = $nm }
            [void]$rows.Add($row)
        }
    }
    if ($rows.Count -eq 0) { return 'not written' }
    $text = (($rows | ConvertTo-Csv -NoTypeInformation) -join "`r`n") + "`r`n"
    $sha = [Security.Cryptography.SHA256]::Create()
    $hash = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($text)))
    $cur = Join-FpData $MapRel
    if (Test-Path -LiteralPath $cur) {
        $old = [IO.File]::ReadAllText($cur)
        if ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($old))) -eq $hash) { return 'unchanged' }
    }
    if (-not (Write-FpDataFile $MapRel $text)) { return 'not written' }
    [void](Write-FpDataFile ("rack-logger\article-map-history\article-map_{0}.csv" -f (Get-Date).ToString('yyyyMMdd-HHmmss')) $text)
    return 'written'
}

if ($ExportMap) {
    try { Write-Host "Article map: $(Export-ArticleMap -Force)  ($(Join-FpData $MapRel))" } catch { Write-Host "Stopped: $($_.Exception.Message)" -ForegroundColor Red; exit 1 }
    exit 0
}

if ($Health) {
    if (-not (Test-ShareUp)) { Write-Host "The shared folder can't be reached from this PC right now, so the health log can't be read." -ForegroundColor Yellow; exit 1 }
    if (Test-FpOutboxWaiting) { Write-Host "Note: some health lines are still waiting on this PC to be sent." -ForegroundColor Yellow }
    if (-not (Test-Path $HealthFile)) { Write-Host "Nothing in the health log yet."; exit 0 }
    Import-Csv $HealthFile | Select-Object -Last 30 | Format-Table When, Kind, Serial, Article, Detail -AutoSize -Wrap | Out-String -Width 220 | Write-Host
    Write-Host "Full log: $HealthFile"
    exit 0
}

if ($Setup) {
    if (-not (Test-ShareUp)) { Write-Host "The shared folder can't be reached from this PC, and -Setup saves this PC's settings there. Fix the connection first (see SHARE-ACCESS.md), then run -Setup again." -ForegroundColor Yellow; exit 1 }
    Write-Host "Rack logger setup for this PC ($env:COMPUTERNAME). Settings are saved on the shared folder (config\$env:COMPUTERNAME\rack-logger.json), with a copy on this PC."
    # Read the Warehouses list (ID + name) from whichever ERP copy has it showing.
    # The ERP only answers Windows accessibility once it has just been in front, and this window has been in front instead: so from the
    # second try on, bring each ERP window forward for a moment, read, then hand the keyboard back to this window.
    $list = @(); $diag = @()
    $consoleFg = [RL.W32v6]::GetForegroundWindow()
    for ($attempt = 1; $attempt -le 5 -and $list.Count -eq 0; $attempt++) {
        $diag = @("attempt ${attempt}:")
        $wins = @(Get-ErpWindows)
        $diag += "  $($wins.Count) ERP window(s) found"
        foreach ($erp in $wins) {
            $h = [IntPtr]$erp.Current.NativeWindowHandle
            $diag += "  window '$($erp.Current.Name)' (process $($erp.Current.ProcessId), minimized: $([RL.W32v6]::IsIconic($h)))"
            if ($attempt -ge 2) { try { Bring-Forward $h; Start-Sleep -Milliseconds 1500 } catch { } }
            $g = $erp.FindFirst($Scope::Descendants, (New-Cond $AE::ControlTypeProperty ([System.Windows.Automation.ControlType]::DataGrid)))
            if (-not $g) { $diag += "    no list (grid) visible to Windows accessibility in this window"; continue }
            $rows = @{}; $cols = @{}
            foreach ($c in $g.FindAll($Scope::Descendants, (New-Cond $AE::ControlTypeProperty ([System.Windows.Automation.ControlType]::DataItem)))) {
                if ($c.Current.Name -match '^(.+?)\s+Row (\d+)') {
                    $colName = $matches[1].Trim(); $rowKey = "Row $($matches[2])"
                    $cols[$colName] = $true
                    if ($colName -eq 'Serial Nr' -or $colName -eq 'Description' -or $colName -eq 'Article Number' -or $colName -eq 'Entrance Time') {
                        $p = $null
                        if ($c.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$p)) {
                            if (-not $rows.ContainsKey($rowKey)) { $rows[$rowKey] = @{} }
                            $rows[$rowKey][$colName] = ([string]$p.Current.Value).Trim()
                        }
                    }
                }
            }
            $artFilled  = @($rows.Values | Where-Object { $_['Article Number'] }).Count
            $entrFilled = @($rows.Values | Where-Object { $_['Entrance Time'] }).Count
            $diag += "    a list with $($rows.Count) readable row(s) ($artFilled with an article number, $entrFilled with an entrance time); columns: $(($cols.Keys | Sort-Object) -join ', ')"
            # On some ERPs the Warehouses list is laid out exactly like a rack list (same columns, filled article numbers), so the columns
            # can't tell them apart. If the rows look like warehouses (no article numbers or entrance times) take them; otherwise SHOW the
            # rows and ask the person, who can see at once whether they are warehouse names or racks.
            if ($rows.Count -gt 0 -and $cols.ContainsKey('Serial Nr') -and $cols.ContainsKey('Description')) {
                $cand = @($rows.Values | Where-Object { $_['Serial Nr'] } | ForEach-Object { [pscustomobject]@{ ID = $_['Serial Nr']; Name = $_['Description'] } } | Sort-Object Name)
                if ($cand.Count -gt 0) {
                    if ($artFilled -eq 0 -and $entrFilled -eq 0) { $list = $cand; break }
                    if ($consoleFg -ne [IntPtr]::Zero) { [RL.W32v6]::SetForegroundWindow($consoleFg) | Out-Null }   # keyboard back to this window to answer
                    Write-Host "`nThe list in front of the ERP has $($cand.Count) rows (the first ones):"
                    $cand | Select-Object -First 15 | Format-Table ID, Name -AutoSize | Out-String -Width 160 | Write-Host
                    $yn = (Read-Host "Is this your WAREHOUSES list (names of warehouses, not racks)? y/n [y]").Trim()
                    if (-not $yn -or $yn -match '^y') { $list = $cand; break }
                    $diag += "    (you said that list is not the Warehouses list)"
                }
            }
        }
        if ($list.Count -eq 0 -and $attempt -lt 5) { Write-Host "  Looking for the Warehouses list (try $attempt of 5)..."; Start-Sleep -Seconds 2 }
    }
    if ($consoleFg -ne [IntPtr]::Zero) { [RL.W32v6]::SetForegroundWindow($consoleFg) | Out-Null }   # keyboard back to this window
    if ($list.Count -eq 0) {
        Write-Host "Couldn't read the Warehouses list. What it saw (send this to whoever maintains the scripts):" -ForegroundColor Yellow
        $diag | ForEach-Object { Write-Host "  $_" -ForegroundColor Yellow }
        Write-Host "Check: the NORMAL ERP window is open (not minimized), Warehouse Management is open, the Warehouses tab is in front, and you clicked once inside the list. Then run -Setup again." -ForegroundColor Yellow
        exit 1
    }
    $list | Format-Table ID, Name -AutoSize | Out-String -Width 160 | Write-Host
    function Ask-Id($what, $current, [switch]$Optional) {
        while ($true) {
            $hint = if ($current) { " [Enter = keep $current]" } elseif ($Optional) { " [Enter = none]" } else { '' }
            $a = (Read-Host "$what warehouse ID$hint").Trim()
            if (-not $a -and $current) {
                $keep = $list | Where-Object { $_.ID -eq $current } | Select-Object -First 1
                if ($keep) { Write-Host "  -> $($keep.Name)"; return $keep }
                Write-Host "  $current isn't on the list above - type an ID."; $current = ''; continue
            }
            if (-not $a -and $Optional) { return $null }
            if ($a -eq '-' -and $Optional) { return $null }
            $hit = $list | Where-Object { $_.ID -eq $a } | Select-Object -First 1
            if ($hit) { Write-Host "  -> $($hit.Name)"; return $hit }
            Write-Host "  $a isn't on the list above - try again."
        }
    }
    $prod = Ask-Id 'PRODUCTION (racks are logged to Excel from here)' $WarehouseId
    $fg   = Ask-Id 'FINISHED GOODS (cross-check; type - for none)' $FgId -Optional
    $d    = (Read-Host "Run the Doomed watcher (records doomed racks and ticks Doomed in Excel; Warehouse Management > Doomed, all sites, only racks seen here)? y/n [$(if ($DoomedOn) { 'y' } else { 'n' })]").Trim()
    $doom = if ($d) { $d -match '^y' } else { $DoomedOn }
    $exeNow = if ($ErpExe) { $ErpExe } else { Find-ErpExe }
    $e = (Read-Host "ERP program [Enter = $(if ($exeNow) { $exeNow } else { 'not found - type the full path to the ERP .exe' })]").Trim().Trim('"')
    $exe = if ($e) { $e } else { $exeNow }
    if ($exe -and -not (Test-Path $exe)) { Write-Host "  $exe doesn't exist - saved anyway; fix it with -Setup if restarts fail." -ForegroundColor Yellow }
    $prnNow = if ($PrinterName) { $PrinterName } else { Find-LabelPrinter }
    Write-Host "Printers on this PC: $((Get-Printer -ErrorAction SilentlyContinue | ForEach-Object { $_.Name }) -join '; ')"
    $pr = (Read-Host "Label printer to watch for print jobs [Enter = $(if ($prnNow) { $prnNow } else { 'none' })]").Trim()
    $prn = if ($pr) { $pr } else { $prnNow }
    $defWb = Get-FpWorkbookPath $null
    Write-Host "The Goal Tracker workbook lives on the shared folder by default, so it's the same file wherever it's opened: $defWb"
    Write-Host "(Excel can only have it open on one PC at a time. A path on this PC's own drive also works, but then the workbook isn't backed up with the shared folder.)"
    Write-Host "Press Enter to use that. (This is NOT a yes/no question: only type something if you want a different file, as a full path ending in .xlsx.)"
    $wbPath = ''
    while ($true) {
        $wbIn = (Read-Host "Goal Tracker workbook [Enter = $(if ($cfg -and $cfg.WorkbookPath -and $cfg.WorkbookPath -match '\.xls[xm]$') { $cfg.WorkbookPath } else { $defWb })]").Trim().Trim('"')
        if (-not $wbIn) { if ($cfg -and $cfg.WorkbookPath -and ([string]$cfg.WorkbookPath) -match '\.xls[xm]$') { $wbPath = [string]$cfg.WorkbookPath }; break }   # '' = the default on the share
        if ($wbIn -match '\.xls[xm]$') { $wbPath = $wbIn; break }
        Write-Host "  '$wbIn' isn't a workbook path (it must end in .xlsx). Press Enter for the default, or type the full path." -ForegroundColor Yellow
    }
    $saved = Save-FpPcSettings 'rack-logger' ([pscustomobject]@{
        PC = $env:COMPUTERNAME; SavedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); SavedBy = $env:USERNAME
        ProductionId = $prod.ID; ProductionName = $prod.Name
        FinishedGoodsId = $(if ($fg) { $fg.ID } else { '' }); FinishedGoodsName = $(if ($fg) { $fg.Name } else { '' })
        CheckDoomed = [bool]$doom
        ErpExe = $exe; PrinterName = $prn; WorkbookPath = $wbPath
    })
    if (-not $saved) { Write-Host "Couldn't save the settings to the shared folder - nothing was saved. Run -Setup again." -ForegroundColor Red; exit 1 }
    Write-Host "`nSaved. Production: $($prod.Name) ($($prod.ID))   Finished Goods: $(if ($fg) { "$($fg.Name) ($($fg.ID))" } else { 'none' })   Doomed watcher: $(if ($doom) { 'on' } else { 'off' })"
    Write-Host "Next:  -Install    (restarts the logger with these settings)"
    if ($fg) { Write-Host "(Finished Goods and Doomed each get their own hidden ERP copy when the logger starts; Production's copy is not touched.)" }
    exit 0
}

if ($PurgeLog) {
    if (-not (Test-ShareUp)) { Write-Host "The shared folder can't be reached from this PC right now." -ForegroundColor Yellow; exit 1 }
    if (-not (Test-Path $PurgeLogFile)) { Write-Host "No purges yet."; exit 0 }
    Import-Csv $PurgeLogFile | Group-Object PurgeId | ForEach-Object {
        $f = $_.Group[0]
        [pscustomobject]@{ Id = $_.Name; Action = $f.Action; When = $f.When; By = $f.By; Racks = $_.Count; Reason = $f.Reason }
    } | Format-Table -AutoSize -Wrap | Out-String -Width 220 | Write-Host
    Write-Host "Full detail (every value of every row): $PurgeLogFile    Workbook copies from before each change: $BackupDir"
    exit 0
}

if ($Purge -or $Restore) {
    $us = [Globalization.CultureInfo]::GetCultureInfo('en-US')
    $id = (Get-Date).ToString('yyyyMMdd-HHmmss')
    $who = "$env:USERNAME on $env:COMPUTERNAME"
    try {
        if (-not (Test-ShareUp)) { throw "The shared folder can't be reached. A purge or restore keeps its audit record and a workbook copy there, so it can't run until the share is back." }
        $g = Open-GoalSheet; $wb = $g.Wb; $ws = $g.Ws
        $all = Get-EntryRows $ws
        $kept = New-Object System.Collections.ArrayList
        foreach ($r in $all) { if (-not $r.Empty) { [void]$kept.Add($r) } }

        if ($Purge) {
            # --- what to purge: serial numbers, or a time range on column I ---
            $hit = New-Object System.Collections.ArrayList
            if ($Purge -match '[/:]') {
                $bits = $Purge -split '\s+to\s+', 2
                $from = [datetime]::MinValue; $to = [datetime]::MaxValue
                if (-not [datetime]::TryParse($bits[0], $us, [Globalization.DateTimeStyles]::None, [ref]$from)) { throw "Couldn't read '$($bits[0])' as a date/time. Example: -Purge `"11/30/2026 6:00 PM to 12/1/2026 6:00 AM`"" }
                if ($bits.Count -gt 1 -and -not [datetime]::TryParse($bits[1], $us, [Globalization.DateTimeStyles]::None, [ref]$to)) { throw "Couldn't read '$($bits[1])' as a date/time." }
                Write-Host "Rows with a Time from $($from.ToString('M/d/yyyy h:mm tt')) to $(if ($to -eq [datetime]::MaxValue) { 'now' } else { $to.ToString('M/d/yyyy h:mm tt') }):"
                foreach ($r in $kept) {
                    if ($null -ne $r.E[4] -and [string]$r.E[4] -ne '') {
                        try { $t = [datetime]::FromOADate([double]$r.E[4]); if ($t -ge $from -and $t -le $to) { [void]$hit.Add($r) } } catch { }
                    }
                }
            } else {
                $want = @($Purge -split '[,;\s]+' | Where-Object { $_ })
                foreach ($r in $kept) { if ($want -contains [string]$r.A[0]) { [void]$hit.Add($r) } }
                $missing = @($want | Where-Object { $s = $_; -not ($hit | Where-Object { [string]$_.A[0] -eq $s }) })
                if ($missing.Count) { Write-Host "Not on the Entry sheet: $($missing -join ', ')" }
            }
            if ($hit.Count -eq 0) { Write-Host "Nothing matched - nothing changed."; exit 0 }
            Show-RowTable $hit
            $manual = @($hit | Where-Object { -not $_.K[0] }).Count
            if ($manual) { Write-Host "Note: $manual of these have no ERP Article, so they were typed in by hand, not logged by the script." -ForegroundColor Yellow }
            $why = Get-Reason "Reason for removing these $($hit.Count) row(s)"
            if ((Read-Host "Type PURGE to remove them (anything else cancels)") -cne 'PURGE') { Write-Host "Cancelled - nothing changed."; exit 0 }

            if (-not (Test-Writable $PurgeLogFile)) { throw "$PurgeLogFile is open somewhere (Excel?). Close it so the purge can be recorded, then run this again." }
            New-Item -ItemType File -Path $PauseFile -Force | Out-Null; Start-Sleep -Seconds 2   # let the logger finish any write in progress
            $bk = Save-Backup $wb $id 'purge'
            $records = foreach ($r in $hit) {
                [pscustomobject]@{ PurgeId = $id; Action = 'Purged'; When = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); By = $who; Reason = $why; Selection = $Purge
                    SheetRow = $r.Row; Serial = [string]$r.A[0]; Profile = [string]$r.A[1]; Color = [string]$r.A[2]; Line = [string]$r.E[0]; Shift = [string]$r.E[1]
                    Operator = [string]$r.E[2]; Comments = [string]$r.E[3]; Time = (Format-OADate $r.E[4]); ErpArticle = [string]$r.K[0]
                    Doomed = [bool]($r.K[1] -eq $true); Backup = (Split-Path $bk -Leaf) }
            }
            $remain = New-Object System.Collections.ArrayList
            foreach ($r in $kept) { if (-not $hit.Contains($r)) { [void]$remain.Add($r) } }
            $wasP = [bool]$ws.ProtectContents; if ($wasP) { $ws.Unprotect($SheetPassword) }
            try { Set-EntryRows $ws $remain } finally { Lock-Entry $ws $wasP }
            Write-Audit $records $id
            try { $wb.Save() } catch { Write-Host "Couldn't save the workbook automatically - press Ctrl+S in Excel." -ForegroundColor Yellow }
            Write-Host "Purged $($hit.Count) row(s); the rows below moved up to close the gap. Purge ID: $id"
            Write-Host "Audit record: $PurgeLogFile   Workbook copy from before: $bk"
            Write-Host "The logger won't add these racks again. To undo:  -Restore $id"
        }
        else {
            # --- restore: a purge ID, or serial numbers ---
            if (-not (Test-Path $PurgeLogFile)) { throw "There's no purge log yet, so nothing to restore." }
            $log = @(Import-Csv $PurgeLogFile)
            $latest = @{}
            foreach ($r in $log) { if ($r.Action -eq 'Purged') { $latest[$r.Serial] = $r } elseif ($r.Action -eq 'Restored') { $latest.Remove($r.Serial) } }
            $want = @($Restore -split '[,;\s]+' | Where-Object { $_ })
            $pick = if ($Restore -match '^\d{8}-\d{6}$') { @($latest.Values | Where-Object { $_.PurgeId -eq $Restore }) } else { @($latest.Values | Where-Object { $want -contains $_.Serial }) }
            $onSheet = @{}; foreach ($r in $kept) { $onSheet[[string]$r.A[0]] = $true }
            $pick = @($pick | Where-Object { if ($onSheet.ContainsKey($_.Serial)) { Write-Host "Rack $($_.Serial) is already on the Entry sheet - skipped."; $false } else { $true } })
            if ($pick.Count -eq 0) { Write-Host "Nothing to restore (not found among purged racks, or already back) - nothing changed."; exit 0 }
            $pick | Select-Object Serial, Profile, Color, Line, Shift, Operator, Time, ErpArticle, Doomed, PurgeId | Format-Table -AutoSize | Out-String -Width 220 | Write-Host
            $why = Get-Reason "Reason for restoring these $($pick.Count) row(s)"
            if ((Read-Host "Type RESTORE to put them back (anything else cancels)") -cne 'RESTORE') { Write-Host "Cancelled - nothing changed."; exit 0 }

            if (-not (Test-Writable $PurgeLogFile)) { throw "$PurgeLogFile is open somewhere (Excel?). Close it so the restore can be recorded, then run this again." }
            New-Item -ItemType File -Path $PauseFile -Force | Out-Null; Start-Sleep -Seconds 2
            $bk = Save-Backup $wb $id 'restore'
            foreach ($p in ($pick | Sort-Object Time)) {
                $oa = $null; $t = [datetime]::MinValue
                if ($p.Time -and [datetime]::TryParseExact($p.Time, 'yyyy-MM-dd HH:mm:ss', $us, [Globalization.DateTimeStyles]::None, [ref]$t)) { $oa = $t.ToOADate() }
                $new = [pscustomobject]@{ Row = 0; A = @($p.Serial, $p.Profile, $p.Color); E = @($p.Line, $p.Shift, $p.Operator, $p.Comments, $oa); K = @($p.ErpArticle, ($p.Doomed -eq 'True')); Empty = $false }
                for ($j = 0; $j -lt 3; $j++) { if ($new.A[$j] -eq '') { $new.A[$j] = $null } }
                for ($j = 0; $j -lt 4; $j++) { if ($new.E[$j] -eq '') { $new.E[$j] = $null } }
                if ($new.K[0] -eq '') { $new.K[0] = $null }
                # put it back in time order: before the first row that's later than it (rows without a time stay put)
                $at = $kept.Count
                if ($null -ne $oa) { for ($i = 0; $i -lt $kept.Count; $i++) { $v = $kept[$i].E[4]; if ($null -ne $v -and [string]$v -ne '' -and [double]$v -gt $oa) { $at = $i; break } } }
                $kept.Insert($at, $new)
            }
            $wasP = [bool]$ws.ProtectContents; if ($wasP) { $ws.Unprotect($SheetPassword) }
            try { Set-EntryRows $ws $kept } finally { Lock-Entry $ws $wasP }
            $records = foreach ($p in $pick) {
                $o = $p.PSObject.Copy(); $o.Action = 'Restored'; $o.When = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); $o.By = $who; $o.Reason = $why
                $o.Selection = "restore $Restore (from purge $($p.PurgeId))"; $o.PurgeId = $id; $o.SheetRow = ''; $o.Backup = (Split-Path $bk -Leaf); $o
            }
            Write-Audit $records $id
            try { $wb.Save() } catch { Write-Host "Couldn't save the workbook automatically - press Ctrl+S in Excel." -ForegroundColor Yellow }
            Write-Host "Restored $($pick.Count) row(s) in time order. Restore ID: $id   Workbook copy from before: $bk"
        }
    } catch {
        $m = $_.Exception.Message
        if ($m -match '0x800AC472|0x80010001|rejected') { $m = "Excel is busy - click out of any cell being typed in (or close any open dialog) and run this again." }
        Write-Host "Stopped: $m" -ForegroundColor Red
        Write-Host "If the sheet was being changed when this happened, the copy saved in $BackupDir has it as it was before."
        exit 1
    } finally {
        if (Test-Path $PauseFile) { Remove-Item $PauseFile -Force -ErrorAction SilentlyContinue }
    }
    exit 0
}

if ($FixColors) {
    try {
        $g = Open-GoalSheet; $ws = $g.Ws
        $data = $ws.Range("A$($FirstRow):K$($LastRow)").Value2
        $wasP = [bool]$ws.ProtectContents; if ($wasP) { $ws.Unprotect($SheetPassword) }
        $n = 0; $still = @()
        try {
            for ($i = 1; $i -le $data.GetLength(0); $i++) {
                $art = [string]$data[$i, 11]
                if (-not $art -or ($data[$i, 2] -and $data[$i, 3])) { continue }
                $tr = Get-ErpTranslation $ws $art; $row = $FirstRow + $i - 1
                if (-not $data[$i, 2] -and $tr[0]) { $ws.Cells.Item($row, 2).Value2 = [string]$tr[0] }
                if (-not $data[$i, 3] -and $tr[1]) { $ws.Cells.Item($row, 3).Value2 = [string]$tr[1]; $n++; Write-Host "Row $($row): $($data[$i,1])  $art  -> $($tr[1])" }
                if (-not $data[$i, 3] -and -not $tr[1]) { $still += "$art (row $row)" }
            }
        } finally { Lock-Entry $ws $wasP }
        Write-Host "Filled in the color on $n row(s)."
        if ($still.Count) { Write-Host "Still no color for: $($still -join '; ')`nAdd those codes to the Lists tab (columns O:P) and run -FixColors again." -ForegroundColor Yellow }
    } catch { Write-Host "Stopped: $($_.Exception.Message)" -ForegroundColor Red; exit 1 }
    exit 0
}

if ($Migrate) {
    # Older versions kept everything in Documents. This COPIES it to where it lives now. Nothing in Documents is changed or
    # deleted, and nothing already at the destination is overwritten (so it is safe to run twice).
    $old = [Environment]::GetFolderPath('MyDocuments')
    if (-not (Test-Path (Join-Path $old 'RackLogger.ps1')) -and -not (Test-Path (Join-Path $old "RackLogger_config_$Pc.json")) -and -not (Test-Path (Join-Path $old 'RackLogger_history.csv'))) {
        Write-Host "Nothing to migrate: no older rack logger files in $old."; exit 0
    }
    $m = $null
    if ([System.Threading.Mutex]::TryOpenExisting('Local\RackLogger', [ref]$m)) { $m.Dispose(); Write-Host "A rack logger is running. Stop it first with -Stop (the older one may take a few seconds), then run -Migrate again." -ForegroundColor Yellow; exit 1 }
    if (-not (Test-ShareUp)) { Write-Host "The shared folder can't be reached from this PC, so there is nowhere to copy to yet. See SHARE-ACCESS.md." -ForegroundColor Yellow; exit 1 }
    if (Get-Process EXCEL -ErrorAction SilentlyContinue) { Write-Host "Excel is running. Save and close the Goal Tracker first, so the copy has the latest rows (press Ctrl+C now to stop, or Enter to carry on)." -ForegroundColor Yellow; [void](Read-Host) }
    function Copy-Once($from, $to, $label) {
        if (-not (Test-Path -LiteralPath $from)) { return }
        if (Test-Path -LiteralPath $to) { Write-Host "  $label : already at the new place - left alone (compare by hand if you need to merge)"; return }
        $d = Split-Path $to; if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
        Copy-Item -LiteralPath $from -Destination $to
        Write-Host "  $label : copied"
    }
    Write-Host "`nTo this PC's local drive ($(Get-FpLocalRoot)):"
    Copy-Once (Join-Path $old 'RackLogger_erp.cred')          $CredFile       'ERP login (encrypted for this Windows user, so it still opens)'
    Copy-Once (Join-Path $old 'RackLogger_seen.txt')          $StateFile      'racks already seen'
    Copy-Once (Join-Path $old 'RackLogger_lastgood.txt')      $LastGoodFile   'last good read'
    Copy-Once (Join-Path $old 'RackLogger_fg_baseline.txt')   $FgBaselineFile 'Finished Goods baseline'
    Copy-Once (Join-Path $old 'RackLogger_fg_reported.txt')   $FgReportedFile 'Finished Goods already reported'
    Write-Host "`nTo the shared folder ($($Fp.DataDir)):"
    $oldCfg = Join-Path $old "RackLogger_config_$Pc.json"
    if ((Test-Path $oldCfg) -and -not $cfg) {
        try { if (Save-FpPcSettings 'rack-logger' (Get-Content $oldCfg -Raw | ConvertFrom-Json)) { Write-Host "  this PC's settings : copied" } else { Write-Host "  this PC's settings : couldn't be saved to the share" -ForegroundColor Yellow } } catch { Write-Host "  this PC's settings : $($_.Exception.Message)" -ForegroundColor Yellow }
    } elseif ($cfg) { Write-Host "  this PC's settings : already at the new place - left alone" }
    Copy-Once (Join-Path $old 'RackLogger_history.csv') (Join-FpData $HistoryLegacy) 'rack history (older 6-column file, kept as it was)'
    Copy-Once (Join-Path $old 'RackLogger_purges.csv')  $PurgeLogFile              'purge audit trail'
    Copy-Once (Join-Path $old 'RackLogger_health.csv')  $HealthFile                'health log'
    $oldBk = Join-Path $old 'RackLogger_backups'
    if (Test-Path $oldBk) { foreach ($f in (Get-ChildItem $oldBk -File)) { Copy-Once $f.FullName (Join-Path $BackupDir $f.Name) "workbook copy $($f.Name)" } }
    Copy-Once (Join-Path $old 'Goal_Tracker_Picker.xlsx') $WorkbookPath 'Goal Tracker workbook'
    Write-Host "`nDone. Nothing in $old was changed or removed."
    Write-Host "Next: -Install (points the start-up at the shared folder and starts the logger). Then open the Goal Tracker from the taskbar icon so Excel uses the copy on the shared folder, not the old one."
    Write-Host "When you are happy it works, the old files in $old can be deleted by hand: RackLogger*.ps1/.vbs/.csv/.txt/.cred/.json, the RackLogger_backups folder, and the old OneDrive copy of the workbook."
    exit 0
}

if ($Test) {
    Assert-Setup
    $HideWatcher = $false
    $screen = Get-WatchScreen
    if (-not $screen) { Write-Host "Can't find the watcher copy with the '$WatchScreen' list. Open the ERP twice, with the Production list in front in one copy."; exit 1 }
    Write-Host "TEST MODE"
    if (Invoke-Refresh $screen) { Write-Host "Refresh pressed." }
    Start-Sleep -Seconds 2
    $after = Read-Racks (Get-WatchScreen)
    Write-Host "Read $($after.Count) racks:"
    $after | Select-Object Serial, Article, Name, Entrance, User | Format-Table -AutoSize | Out-String | Write-Host
    exit 0
}

if ($Backfill) {
    Assert-Setup
    $us = [Globalization.CultureInfo]::GetCultureInfo('en-US')
    $since = [datetime]::MinValue
    if (-not [datetime]::TryParse($Backfill, $us, [Globalization.DateTimeStyles]::None, [ref]$since)) { Write-Host "Couldn't read '$Backfill' as a date/time, e.g. -Backfill `"11/30/2026 2:00 PM`""; exit 1 }
    $screen = Get-WatchScreen
    if (-not $screen) { Write-Host "Can't find the watcher copy with the '$WatchScreen' list."; exit 1 }
    Invoke-Refresh $screen | Out-Null; Start-Sleep -Milliseconds $ReadDelayMs
    $racks = Read-Racks (Get-WatchScreen)
    $pick = New-Object System.Collections.ArrayList
    foreach ($rk in $racks) {
        $t = [datetime]::MinValue
        if ([datetime]::TryParse([string]$rk.Entrance, $us, [Globalization.DateTimeStyles]::None, [ref]$t) -and $t -ge $since) {
            $rk | Add-Member -NotePropertyName LoggedAt -NotePropertyValue ((Get-Date).ToString('M/d/yyyy h:mm:ss tt')) -Force
            [void]$pick.Add($rk)
        }
    }
    Write-Host "$($pick.Count) rack(s) on the list entered since $($since.ToString('M/d h:mm tt')). Adding any that aren't on Entry yet (racks already there are skipped)..."
    if ($pick.Count -gt 0) {
        if (Write-ExcelOnce $pick) {
            foreach ($rk in $pick) { Add-Content $StateFile $rk.Serial }
            foreach ($rk in $pick) { try { Add-HistoryRow $rk } catch { } }
            Write-Host "Done."
        } else { Write-Host "Couldn't reach Excel - open the Goal Tracker and run this again." }
    }
    Write-Host "Note: racks that have already been moved OUT of the Production warehouse aren't on this list, so they can't be recovered from it."
    exit 0
}

# ----------------------- Logger -----------------------
Assert-Setup
if (-not $PrinterName) { $PrinterName = Find-LabelPrinter }
$created = $false
$mutex = New-Object System.Threading.Mutex($true, 'Local\RackLogger', [ref]$created)
if (-not $created) { Write-Host "The rack logger is already running."; exit 0 }

Rotate-FpLog $LogFile
Start-Transcript -Path $LogFile -Append | Out-Null
Write-Host "$(Stamp) Rack logger starting on $Pc, running from $PSScriptRoot ($FpBuild)"
Write-Host "$(Stamp) Settings from $script:FpSettingsSource. Data folder on the share: $($Fp.DataDir) ($(if (Test-ShareUp) { 'reachable' } else { 'NOT reachable right now - lines will wait on this PC until it is' }))"
if (Test-Path $StopFile) { Remove-Item $StopFile -Force }
if ((New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole('Administrators')) {
    Write-Host "$(Stamp) WARNING: running as Administrator - Excel probably can't be reached. Start it from a normal window or with -Install."
}
Open-WorkbookIfNeeded

try {
    # Wait (as long as it takes) for the watcher copy with the Production list.
    $screen = $null; $lastMsg = [datetime]::MinValue
    while (-not $screen) {
        if (Test-Path $StopFile) { Remove-Item $StopFile -Force; Write-Host "$(Stamp) Stop requested."; return }
        try { $screen = Get-WatchScreen } catch { $screen = $null }
        if (-not $screen) {
            if (-not $script:MissingSince) { $script:MissingSince = Get-Date }
            if (((Get-Date) - $lastMsg).TotalMinutes -ge 10) {
                $how = if ($AutoRestart -and (Test-Path $CredFile)) { "starting one automatically at the next pause in keyboard/mouse use" } else { "open the ERP a second time with Warehouse Management > $WatchName in front (or run -SetErpLogin so it can start one itself)" }
                Write-Host "$(Stamp) No watcher copy yet - $how."
                $lastMsg = Get-Date
            }
            # No watcher at all: build one (same routine as a crash restart: waits for a pause, opens, logs in, opens the list)
            try { Repair-Watcher; $screen = Get-WatchScreen } catch { Note 'uia-wait' "Windows accessibility hiccup ($($_.Exception.Message.Split([char]10)[0])) - carrying on."; $screen = $null }
            if (-not $screen) { Start-Sleep -Seconds 5 }
        }
    }

    # Everything already on the list counts as "seen" - except racks that entered in the last few minutes.
    $seen = New-Object 'System.Collections.Generic.HashSet[string]'
    if (Test-Path $StateFile) { Get-Content $StateFile | ForEach-Object { if ($_) { [void]$seen.Add($_.Trim()) } } }
    $cutoff = (Get-Date).AddMinutes(-$CatchUpMinutes)
    if (Test-Path $LastGoodFile) {
        # catch up on everything since the last successful read (10 minutes' margin), however long the outage was
        $lg = [datetime]::MinValue
        if ([datetime]::TryParse((Get-Content $LastGoodFile -TotalCount 1), [ref]$lg)) {
            $fromLastGood = $lg.AddMinutes(-10)
            if ($fromLastGood -lt $cutoff) { $cutoff = $fromLastGood }
            Write-Host "$(Stamp) Last good read was $($lg.ToString('M/d h:mm tt')) - catching up on racks since then."
        }
    }
    $us = [Globalization.CultureInfo]::GetCultureInfo('en-US')
    foreach ($rk in (Read-Racks $screen)) {
        $t = [datetime]::MinValue
        $recent = [datetime]::TryParse([string]$rk.Entrance, $us, [Globalization.DateTimeStyles]::None, [ref]$t) -and $t -ge $cutoff
        if (-not $recent -and $seen.Add($rk.Serial)) { Add-Content $StateFile $rk.Serial }
    }
    Write-Host "$(Stamp) Watching '$WatchName' (ID $WarehouseId). $($seen.Count) racks already known. Stop with:  -Stop"
    $script:Role['fg'].Enabled = [bool]$FgId
    $script:Role['doomed'].Enabled = [bool]$DoomedOn
    $script:Role['fg'].Next = (Get-Date).AddSeconds(100); $script:Role['doomed'].Next = (Get-Date).AddMinutes(5)     # first starts a little after Production is settled, one at a time
    if (Test-Path $DoomedDoneFile) { Get-Content $DoomedDoneFile | ForEach-Object { if ($_) { [void]$script:DoomedDone.Add($_.Trim()) } } }
    if ($FgId) { Write-Host "$(Stamp) Finished Goods watcher: its own hidden ERP copy on '$FgName' (ID $FgId), read every $FgReadMin minutes." } else { Write-Host "$(Stamp) No Finished Goods warehouse set up (run -Setup to add one)." }
    if ($DoomedOn) { Write-Host "$(Stamp) Doomed watcher: its own hidden ERP copy on Warehouse Management > Doomed, read every $DoomedReadMin minutes (only racks seen here are recorded)." } else { Write-Host "$(Stamp) Doomed watcher is off (run -Setup to turn it on)." }
    $script:LoggerStarted = Get-Date

    $prevJobs   = @{}
    $lastBeat   = Get-Date
    $script:LastOutboxTry = Get-Date
    $script:BeatExtraAt = [datetime]::MinValue; $script:BeatExtra = @{}
    $watchUntil = $null
    $nextCheck  = Get-Date
    $lastCheck  = [datetime]::MinValue
    $readOkAt   = [datetime]::MinValue      # when the list was last read successfully: a rack seen within a minute of that is "live"

    while ($true) {
        if (Test-Path $StopFile) { Remove-Item $StopFile -Force; Write-Host "$(Stamp) Stop requested."; break }

        # 1. Spot new "Label" print jobs - after one, check more often for a while.
        $curJobs = @{}
        foreach ($j in @(if ($PrinterName) { Get-PrintJob -PrinterName $PrinterName -ErrorAction SilentlyContinue })) {
            $curJobs[$j.Id] = $true
            if (-not $prevJobs.ContainsKey($j.Id) -and $j.DocumentName -eq 'Label') {
                Write-Host "$(Stamp) Label printed - watching for the new rack."
                $watchUntil = (Get-Date).AddSeconds($CheckFor)
                $nextCheck  = (Get-Date).AddSeconds($CheckEvery)
            }
        }
        $prevJobs = $curJobs

        # 2. Is a check due?
        $due = $false
        if ($watchUntil -and (Get-Date) -ge $nextCheck) { $due = $true }
        elseif (-not $watchUntil -and ((Get-Date) - $lastCheck).TotalSeconds -ge $PollSeconds) { $due = $true }

        # 3. Refresh, read, log anything new.
        if ($due) {
            $wasLive = ($readOkAt -gt [datetime]::MinValue) -and (((Get-Date) - $readOkAt).TotalSeconds -lt 60)
            try { $new = Invoke-Check } catch { Note 'uia-loop' "Windows accessibility hiccup ($($_.Exception.Message.Split([char]10)[0])) - carrying on."; $new = $null }
            if ($null -ne $new) { $readOkAt = Get-Date }
            $lastCheck = Get-Date
            $nextCheck = (Get-Date).AddSeconds($CheckEvery)
            if ($new -and $new.Count -gt 0) {
                foreach ($rk in $new) {
                    $rk | Add-Member -NotePropertyName LoggedAt -NotePropertyValue ((Get-Date).ToString('M/d/yyyy h:mm:ss tt')) -Force
                    [void]$seen.Add($rk.Serial); Add-Content $StateFile $rk.Serial
                    [void]$script:Pending.Add($rk)
                    try { Add-HistoryRow $rk $wasLive } catch { Write-Host "  $(Stamp) Couldn't queue rack $($rk.Serial) for the history file: $($_.Exception.Message)" }
                    Write-Host "$(Stamp) Logged rack $($rk.Serial)  $($rk.Article)"
                }
                Sync-Csv
                Sync-Excel
                $watchUntil = $null
            } elseif ($watchUntil -and (Get-Date) -ge $watchUntil) {
                Write-Host "$(Stamp) No new rack appeared within $CheckFor seconds of the print."
                $watchUntil = $null
            }
        }

        # 3b. The extra watcher copies (never while waiting for a just-printed rack). Each is guarded, so a problem in one can never stop Production logging.
        if (-not $watchUntil) {
            if ($script:Role['fg'].Enabled -and (Get-Date) -ge $script:Role['fg'].Next) {
                $script:Role['fg'].Next = (Get-Date).AddMinutes($FgReadMin)
                try { Invoke-FgWatcher } catch { Note 'fgw' "Finished Goods watcher hiccup ($($_.Exception.Message.Split([char]10)[0])) - carrying on." }
            }
            if ($script:Role['doomed'].Enabled -and (Get-Date) -ge $script:Role['doomed'].Next) {
                $script:Role['doomed'].Next = (Get-Date).AddMinutes($DoomedReadMin)
                try { Invoke-DoomedWatcher } catch { Note 'dmw' "Doomed watcher hiccup ($($_.Exception.Message.Split([char]10)[0])) - carrying on." }
            }
        }
        if ($script:DoomedPending.Count -gt 0 -and ((Get-Date) - $script:LastDoomedXl).TotalSeconds -ge 15) { try { Sync-DoomedExcel } catch { } }

        # 4. Retry Excel every 10 seconds if anything is waiting.
        if ($script:Pending.Count -gt 0 -and ((Get-Date) - $script:LastExcelTry).TotalSeconds -ge 10) { Sync-Excel; Sync-Csv }
        elseif (((Get-Date) - $script:LastOutboxTry).TotalSeconds -ge 20) { $script:LastOutboxTry = Get-Date; Sync-Csv }

        # 4b. Master time: how far is this PC from the host (every 10 min), and a copy of the Lists-tab maps (every 30 min, only when changed).
        try { [void](Measure-FpClockOffset) } catch { }
        if ($script:MapNext -le (Get-Date)) {
            if (Test-GoalOpen) { try { [void](Export-ArticleMap) } catch { $script:MapNext = (Get-Date).AddMinutes(5) } }
            else { $script:MapNext = (Get-Date).AddMinutes(2) }      # the workbook isn't open yet: look again in a couple of minutes, quietly
        }

        # 5. Tell the host we're alive (heartbeat, once a minute) and copy the log to the share (every 5 minutes). Both skipped quietly if the share is down.
        if (((Get-Date) - $script:BeatExtraAt).TotalSeconds -ge 60) {
            $script:BeatExtraAt = Get-Date
            $script:BeatExtra = @{
                productionMb = (Get-ErpMb $script:WatcherPid)
                fgWatcher = $(if (-not $script:Role['fg'].Enabled) { 'off' } elseif ($script:Role['fg'].Missing) { 'missing' } elseif ($script:Role['fg'].Pid) { 'ok' } else { 'starting' }); fgMb = (Get-ErpMb ($script:Role['fg'].Pid)); fgReadSec = $script:Role['fg'].LastReadSec
                doomedWatcher = $(if (-not $script:Role['doomed'].Enabled) { 'off' } elseif ($script:Role['doomed'].Missing) { 'missing' } elseif ($script:Role['doomed'].Pid) { 'ok' } else { 'starting' }); doomedMb = (Get-ErpMb ($script:Role['doomed'].Pid)); doomedReadSec = $script:Role['doomed'].LastReadSec
            }
        }
        $beat = @{ lastGoodRead = $(if ($script:LastGoodSaved -gt [datetime]::MinValue) { $script:LastGoodSaved.ToString('yyyy-MM-ddTHH:mm:ss') } else { '' }); racksKnown = $seen.Count; waitingForExcel = $script:Pending.Count; pcClockOffsetSec = $script:FpClock.OffsetSec; watcherMissing = [bool]$script:MissingSince }
        foreach ($k in $script:BeatExtra.Keys) { $beat[$k] = $script:BeatExtra[$k] }
        Write-FpHeartbeat 'rack-logger' $(if ($script:MissingSince) { 'error' } else { 'ok' }) $beat
        Copy-FpLogToShare $LogFile "logs\$Pc\RackLogger_log.txt"

        if (((Get-Date) - $lastBeat).TotalMinutes -ge 30) { Write-Host "$(Stamp) Still watching ($($seen.Count) racks known)."; $lastBeat = Get-Date }

        Start-Sleep -Milliseconds 50
    }
}
catch {
    Write-Host "$(Stamp) ERROR - the logger stopped because of: $($_.Exception.Message)  (line $($_.InvocationInfo.ScriptLineNumber))"
}
finally {
    # Runs on -Stop, Ctrl+C or an error: put the watcher copy back (minimized, on the taskbar).
    try { foreach ($mk in $Marker, $FgMarker, $DoomedMarker) { $w = Get-ErpWindows | Where-Object { $_.Current.Name.Contains($mk) } | Select-Object -First 1; if ($w) { Show-Watcher $w } } } catch { }
    Sync-Csv
    if ($script:Pending.Count -gt 0) { Write-Host "$(Stamp) $($script:Pending.Count) rack(s) never reached Excel: $(($script:Pending | ForEach-Object { $_.Serial }) -join ', ')  (they ARE in the history file or its outbox)" }
    if (Test-FpOutboxWaiting) { Write-Host "$(Stamp) Some lines are still waiting on this PC to be sent to the shared folder ($(Get-FpLocalDir 'outbox')). They are sent the next time the logger runs and the share is reachable." }
    Write-FpHeartbeat 'rack-logger' 'error' @{ stopped = $true } -EverySec 0
    Write-Host "$(Stamp) Logger stopped."
    Stop-Transcript | Out-Null
    Copy-FpLogToShare $LogFile "logs\$Pc\RackLogger_log.txt" -Force
    $mutex.ReleaseMutex()
}
