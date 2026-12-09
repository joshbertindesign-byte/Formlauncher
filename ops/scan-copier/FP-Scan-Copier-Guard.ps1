# Scan copier guard (Dec 2026): makes sure the copier is running. Started by Windows Task Scheduler (see Install-Autostart.ps1),
# never by hand. It only ever STARTS fp-scan-copy.exe --watch (hidden); it never stops, copies, moves or deletes anything.
#   Watchdog run (every 5 minutes): if the copier is not running, start it. If it is running, do nothing.
#   -AtLogon run (once, after sign-in): the same, then open the status window if it is not already open.
# The copier keeps only one copy of itself running (exit code 3 = another copy is already running), so a doubled start is harmless.
# What it did is written to guard-log.txt in the copier's state folder (%LOCALAPPDATA%\FpScanCopy), newest at the bottom.
param([switch]$AtLogon)

Set-StrictMode -Off
$ErrorActionPreference = 'Stop'
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Exe = Join-Path $Here 'fp-scan-copy.exe'
$WindowScript = Join-Path $Here 'FP-Scan-Copier-Window.ps1'
$State = Join-Path $env:LOCALAPPDATA 'FpScanCopy'; $iniF = Join-Path $Here 'fp-scan-copy.ini'; if (Test-Path -LiteralPath $iniF) { foreach ($ln in Get-Content -LiteralPath $iniF) { if ($ln -match '^\s*state\s*=\s*(.+?)\s*$') { $State = $Matches[1].Trim('"') } } }   # the notes folder named in the settings file, else the per-user default
$Log = Join-Path $State 'guard-log.txt'

function Write-GuardLog($text) {
  try {
    if (-not (Test-Path -LiteralPath $State)) { New-Item -ItemType Directory -Path $State | Out-Null }
    Add-Content -LiteralPath $Log -Value ("{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $text)
    $lines = @(Get-Content -LiteralPath $Log)
    if ($lines.Count -gt 300) { Set-Content -LiteralPath $Log -Value ($lines | Select-Object -Last 200) }
  } catch { }
}

function Copier-Running { [bool](Get-Process -Name 'fp-scan-copy', 'fp-scan-copy-BACKGROUND-TEST' -ErrorAction SilentlyContinue) }

try {
  if (-not (Test-Path -LiteralPath $Exe)) { Write-GuardLog "Cannot start the copier: $Exe is missing."; exit 1 }
  if (-not (Copier-Running)) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe; $psi.Arguments = '--watch'; $psi.WorkingDirectory = $Here
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $p = [System.Diagnostics.Process]::Start($psi)
    Start-Sleep -Seconds 8
    if ($p.HasExited) {
      $why = switch ($p.ExitCode) { 2 { 'it is not set up on this PC (fp-scan-copy.ini or the starting point)' } 3 { 'another copy is already running' } 4 { 'the share cannot be reached' } default { "it stopped with code $($p.ExitCode)" } }
      Write-GuardLog ("Copier was not running; started it, but it did not stay running: $why." + $(if ($AtLogon) { ' (after sign-in)' } else { '' }))
    } else {
      Write-GuardLog ('Copier was not running; started it' + $(if ($AtLogon) { ' (after sign-in)' } else { ' (watchdog)' }) + '.')
    }
  }
  if ($AtLogon -and (Test-Path -LiteralPath $WindowScript)) {
    $open = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -like '*FP-Scan-Copier-Window.ps1*' })
    if (-not $open.Count) {
      Start-Process -FilePath 'powershell.exe' -ArgumentList '-NoProfile', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-File', "`"$WindowScript`"" | Out-Null
      Write-GuardLog 'Opened the status window.'
    }
  }
} catch { Write-GuardLog "Guard error: $($_.Exception.Message)"; exit 1 }
exit 0
