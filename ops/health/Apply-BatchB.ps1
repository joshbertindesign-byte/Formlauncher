# Batch B: point the nightly backup task FormPlatformBackup at the copy in C:\BavarianApps\host\backup, run it once, check the result.
# Run in an ELEVATED PowerShell, with the owner watching:
#   powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Users\btomme\src\Formlauncher\ops\health\Apply-BatchB.ps1"
# Undo (puts the old script path back):  ... Apply-BatchB.ps1 -Undo
param([switch]$Undo, [string]$Task = 'FormPlatformBackup')
$ErrorActionPreference = 'Stop'
$new = 'C:\BavarianApps\host\backup\backup-fp.ps1'
$old = 'C:\Scripts\backup-fp.ps1'
$target = if ($Undo) { $old } else { $new }
$status = 'C:\FPBackups\backup-status.json'
function Show { $a = (Get-ScheduledTask -TaskName $Task).Actions | Select-Object -First 1; Write-Host "Task action now: $($a.Execute) $($a.Arguments)" }

if (-not (Test-Path -LiteralPath $target)) { throw "Missing $target - stop, nothing changed." }
Write-Host 'Before:'; Show
$before = if (Test-Path $status) { (Get-Item $status).LastWriteTime } else { [datetime]::MinValue }
$act = New-ScheduledTaskAction -Execute 'powershell' -Argument ('-ExecutionPolicy Bypass -File ' + $target)
Set-ScheduledTask -TaskName $Task -Action $act | Out-Null
Write-Host 'After:'; Show

Write-Host "Running the task once now (a backup takes a minute or two)..."
Start-ScheduledTask -TaskName $Task
$end = (Get-Date).AddMinutes(8)
do { Start-Sleep 5; $info = Get-ScheduledTask -TaskName $Task; $upd = if (Test-Path $status) { (Get-Item $status).LastWriteTime } else { $before } } while ($info.State -eq 'Running' -and (Get-Date) -lt $end)
Start-Sleep 3
$upd = if (Test-Path $status) { (Get-Item $status).LastWriteTime } else { $before }
$s = Get-Content $status -Raw | ConvertFrom-Json
Write-Host ("backup-status.json: status={0}  time={1}  uploaded={2}  files={3}" -f $s.status, $s.time, $s.uploaded, $s.sourceFiles)
if ($upd -gt $before -and $s.status -eq 'ok' -and $s.uploaded) { Write-Host 'Batch B verified: task runs from host\backup and the backup is ok and uploaded.' -ForegroundColor Green }
else { Write-Host 'NOT verified. Undo with: ... Apply-BatchB.ps1 -Undo   and tell Claude what is printed above.' -ForegroundColor Yellow }
Write-Host 'Undo any time: powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Users\btomme\src\Formlauncher\ops\health\Apply-BatchB.ps1" -Undo'
