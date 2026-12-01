# OpenGoalTracker.ps1 - runs FROM THE SHARED FOLDER. The taskbar icon starts it through the small start-up stub on this PC
# (LOCAL-DRIVE-ONLY\FpStart.vbs goal-tracker), which waits for the share first.
# If the Goal Tracker's Excel window is already open, maximizes it, brings it to the front and switches to the Entry tab.
# Otherwise opens the file maximized and switches to the Entry tab once it has loaded.
# The workbook is wherever this PC's rack-logger settings say (the shared folder, goal-tracker\, unless -Setup chose another place).

$name  = 'Goal_Tracker_Picker'
$sheet = 'Entry'
. (Join-Path $PSScriptRoot '..\lib\Fp-Common.ps1')
$path = ''
try { $path = Get-FpWorkbookPath (Get-FpPcSettings 'rack-logger') } catch { }

Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
Add-Type -Namespace GT -Name W -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
'@

function Find-Window {
    $AE = [System.Windows.Automation.AutomationElement]
    $AE::RootElement.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition) |
        Where-Object { $_.Current.ClassName -eq 'XLMAIN' -and $_.Current.Name -like "$name*" } | Select-Object -First 1
}

function Show-EntryTab {
    # Ask Excel to switch the Goal Tracker to the Entry tab. Returns $true if it worked.
    try {
        $xl = [Runtime.InteropServices.Marshal]::GetActiveObject('Excel.Application')
        foreach ($wb in $xl.Workbooks) {
            if ($wb.Name -like "$name*") { $wb.Worksheets.Item($sheet).Activate(); return $true }
        }
    } catch { }
    return $false
}

function Use-Keys($w) {
    # Fallback when Excel won't take commands yet: focus the window and press Ctrl+PageUp a few times.
    # Entry is the first tab, so this always ends on Entry.
    Add-Type -AssemblyName System.Windows.Forms
    $h = [IntPtr]$w.Current.NativeWindowHandle
    [GT.W]::SetForegroundWindow($h) | Out-Null
    Start-Sleep -Milliseconds 300
    for ($k = 0; $k -lt 6; $k++) { [System.Windows.Forms.SendKeys]::SendWait('^{PGUP}'); Start-Sleep -Milliseconds 80 }
}

$logFile = Join-Path $env:TEMP 'OpenGoalTracker.log'
function Log($m) { Add-Content $logFile ("{0:HH:mm:ss} {1}" -f (Get-Date), $m) }

function Set-OpenOnEntry {
    # While the workbook is CLOSED: set the tab it opens on to the first tab (Entry), and un-select the other tabs.
    # A backup of the file is kept in %TEMP% first.
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    Copy-Item $path (Join-Path $env:TEMP 'Goal_Tracker_Picker_backup.xlsx') -Force
    $zip = [IO.Compression.ZipFile]::Open($path, 'Update')
    try {
        function Edit-Entry($zip, $entryName, [scriptblock]$change) {
            $e = $zip.GetEntry($entryName); if (-not $e) { return }
            $st = $e.Open()
            try {
                $sr = New-Object IO.StreamReader($st, [Text.Encoding]::UTF8, $true, 4096, $true); $xml = $sr.ReadToEnd(); $sr.Dispose()
                $new = & $change $xml
                if ($new -ne $xml) {
                    $st.SetLength(0)
                    $bytes = (New-Object Text.UTF8Encoding($false)).GetBytes($new); $st.Write($bytes, 0, $bytes.Length)
                }
            } finally { $st.Dispose() }
        }
        Edit-Entry $zip 'xl/workbook.xml' { param($x) $x -replace 'activeTab="\d+"', 'activeTab="0"' -replace '(<workbookView\b)(?![^>]*activeTab)', '$1 activeTab="0"' }
        # every sheet except the first: remove tabSelected (the small Goals / Lists sheets)
        $rels = $null
        $wbx = $null
        $sr = New-Object IO.StreamReader($zip.GetEntry('xl/workbook.xml').Open()); $wbx = $sr.ReadToEnd(); $sr.Dispose()
        $sr = New-Object IO.StreamReader($zip.GetEntry('xl/_rels/workbook.xml.rels').Open()); $rels = $sr.ReadToEnd(); $sr.Dispose()
        $ids = [regex]::Matches($wbx, '<sheet\b[^>]*r:id="([^"]+)"') | ForEach-Object { $_.Groups[1].Value }
        foreach ($rid in ($ids | Select-Object -Skip 1)) {
            $m = [regex]::Match($rels, "<Relationship\b[^>]*Id=`"$rid`"[^>]*Target=`"([^`"]+)`"")
            if (-not $m.Success) { $m = [regex]::Match($rels, "<Relationship\b[^>]*Target=`"([^`"]+)`"[^>]*Id=`"$rid`"") }
            if ($m.Success) {
                $t = $m.Groups[1].Value.TrimStart('/'); if ($t -notlike 'xl/*') { $t = 'xl/' + $t }
                Edit-Entry $zip $t { param($x) $x -replace ' tabSelected="1"', '' }
            }
        }
        Log 'Set the workbook to open on Entry.'
    } finally { $zip.Dispose() }
}

$win = Find-Window
if ($win) {
    $h = [IntPtr]$win.Current.NativeWindowHandle
    [GT.W]::ShowWindow($h, 3) | Out-Null                                  # 3 = maximize (also un-minimizes)
    [GT.W]::SetForegroundWindow($h) | Out-Null
    if (-not (Show-EntryTab)) { Use-Keys $win }
} elseif ($path -and (Test-Path $path)) {
    try { Set-OpenOnEntry } catch { Log "Couldn't set the opening tab: $($_.Exception.Message)" }
    # Through Excel itself, not the Windows shell: a file on a share reached by IP address would open in Protected View, where the logger can't write.
    if (-not (Open-FpWorkbook -Path $path -WaitSeconds 45)) {
        Log "Excel automation didn't open $path : $script:FpExcelError"
        if (-not $script:FpExcelFallback) { Add-Type -AssemblyName PresentationFramework; [System.Windows.MessageBox]::Show("Excel didn't open the Goal Tracker.`n`n$script:FpExcelError`n`nTry again in a moment.", 'Goal Tracker') | Out-Null }
    }
    # Wait (up to 30 seconds) for the window to appear.
    $w = $null
    for ($i = 0; $i -lt 60 -and -not $w; $i++) { Start-Sleep -Milliseconds 500; $w = Find-Window }
    if ($w) {
        # Excel started from this hidden script can come up minimized: maximize it and bring it forward explicitly.
        $h = [IntPtr]$w.Current.NativeWindowHandle
        [GT.W]::ShowWindow($h, 3) | Out-Null
        [GT.W]::SetForegroundWindow($h) | Out-Null
        Start-Sleep -Seconds 1                                  # let it finish loading
        $done = $false
        for ($i = 0; $i -lt 6 -and -not $done; $i++) { $done = Show-EntryTab; if (-not $done) { Start-Sleep -Milliseconds 500 } }
        if (-not $done) { Log 'Excel not answering yet - used Ctrl+PageUp.'; Use-Keys $w } else { Log 'Switched to Entry.' }
    }
} else {
    Add-Type -AssemblyName PresentationFramework
    $why = if ($path -like '\\*' -and -not (Test-ShareUp)) { "The shared folder can't be reached right now, and the Goal Tracker is kept there.`nCheck the network, then click the icon again." } else { "Can't find the Goal Tracker at:`n$path`nAsk whoever sets up the PCs (see rack-logger\README.md, 'The Goal Tracker workbook')." }
    [System.Windows.MessageBox]::Show($why, 'Goal Tracker') | Out-Null
}
