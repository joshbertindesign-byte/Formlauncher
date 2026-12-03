<#
  Stop-Old-Export.ps1 - switches the OLD PowerShell scan export (Export-Scans.ps1) off.

  It does three things, and by default only SHOWS them:
    1. Finds Windows scheduled tasks that run the old script.
    2. Finds copies of the old script running right now.
    3. With -Apply: disables those tasks (it does NOT delete them) and stops those running copies.
  Nothing is deleted. The old script, its CSV files and its _state folder are left exactly as they are, so you can go back.
  Stopping a running export is safe: it writes each CSV under a temporary name and only records its progress afterwards.

  Run it in a normal PowerShell window, as the Windows user who set the old export up (use "Run as administrator"
  only if it says it cannot see or change a task).

      powershell -ExecutionPolicy Bypass -File .\Stop-Old-Export.ps1            show what it found, change nothing
      powershell -ExecutionPolicy Bypass -File .\Stop-Old-Export.ps1 -Apply     switch the old export off
      powershell -ExecutionPolicy Bypass -File .\Stop-Old-Export.ps1 -Undo      switch the tasks it disabled back on
      powershell -ExecutionPolicy Bypass -File .\Stop-Old-Export.ps1 -Match "other-name"   look for a different word

  -Match is the text to look for in the tasks' commands (default Export-Scans). If the task runs a .bat or .cmd file that
  calls the script, give the name of that file instead.
#>
param([switch]$Apply, [switch]$Undo, [string]$Match = 'Export-Scans')

$ErrorActionPreference = 'Stop'
$store    = Join-Path $env:LOCALAPPDATA 'FpScanCopy'
$listFile = Join-Path $store 'old-export-tasks-disabled.txt'

if ($Undo) {
    if (-not (Test-Path $listFile)) { Write-Host 'Nothing to undo: no list of disabled tasks was saved on this PC.'; return }
    foreach ($line in (Get-Content $listFile)) {
        if (-not $line.Trim()) { continue }
        $path, $name = $line -split '\|', 2
        try { Enable-ScheduledTask -TaskPath $path -TaskName $name | Out-Null; Write-Host "Switched back on: $path$name" -ForegroundColor Green }
        catch { Write-Host "Could not switch on $path$name : $($_.Exception.Message)" -ForegroundColor Yellow }
    }
    return
}

# 1. scheduled tasks that run the old script
$tasks = @()
try {
    foreach ($t in (Get-ScheduledTask)) {
        $text = (($t.Actions | ForEach-Object { "$($_.Execute) $($_.Arguments) $($_.WorkingDirectory)" }) -join ' ; ')
        if ($text -match [regex]::Escape($Match)) { $tasks += [pscustomobject]@{ Task = $t; Command = $text } }
    }
} catch { Write-Host "Could not read the scheduled tasks: $($_.Exception.Message)" -ForegroundColor Yellow }

Write-Host ''
Write-Host "Scheduled tasks that mention '$Match':"
if (-not $tasks) { Write-Host '  none found' }
foreach ($x in $tasks) { Write-Host ("  {0}{1}   state: {2}`n      runs: {3}" -f $x.Task.TaskPath, $x.Task.TaskName, $x.Task.State, $x.Command) }

# 2. copies running now
$procs = @()
try {
    $procs = @(Get-CimInstance Win32_Process | Where-Object {
        $_.ProcessId -ne $PID -and $_.CommandLine -and $_.Name -match 'powershell|pwsh' -and $_.CommandLine -match [regex]::Escape($Match) })
} catch { Write-Host "Could not list running programs: $($_.Exception.Message)" -ForegroundColor Yellow }

Write-Host ''
Write-Host "Copies running right now:"
if (-not $procs) { Write-Host '  none' }
foreach ($p in $procs) { Write-Host ("  process {0}: {1}" -f $p.ProcessId, $p.CommandLine) }

if (-not $Apply) {
    Write-Host ''
    Write-Host 'Nothing was changed. Add -Apply to switch the old export off.' -ForegroundColor Cyan
    if (-not $tasks) { Write-Host "If you expected a task, try another word with -Match (the name of the .bat or .ps1 it runs), or look in Task Scheduler > Task Scheduler Library." }
    return
}

# 3. switch off
New-Item -ItemType Directory -Force -Path $store | Out-Null
foreach ($x in $tasks) {
    $t = $x.Task; $id = "$($t.TaskPath)$($t.TaskName)"
    try {
        if ($t.State -eq 'Running') { Stop-ScheduledTask -TaskPath $t.TaskPath -TaskName $t.TaskName }
        if ($t.State -ne 'Disabled') {
            Disable-ScheduledTask -TaskPath $t.TaskPath -TaskName $t.TaskName | Out-Null
            Add-Content -Path $listFile -Value ("{0}|{1}" -f $t.TaskPath, $t.TaskName)
            Write-Host "Disabled: $id" -ForegroundColor Green
        } else { Write-Host "Already disabled: $id" }
    } catch { Write-Host "Could not disable $id : $($_.Exception.Message)  (try again as Administrator)" -ForegroundColor Yellow }
}
foreach ($p in $procs) {
    try { Stop-Process -Id $p.ProcessId -Force; Write-Host "Stopped process $($p.ProcessId)" -ForegroundColor Green }
    catch { Write-Host "Could not stop process $($p.ProcessId): $($_.Exception.Message)" -ForegroundColor Yellow }
}
Write-Host ''
Write-Host 'Done. The old script and its files were not touched. To switch the tasks back on, run this again with -Undo.' -ForegroundColor Cyan
