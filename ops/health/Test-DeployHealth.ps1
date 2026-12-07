# Deploy test for the health app: copy FpHealth.exe from the scratch build into C:\BavarianApps\host\health, wait, check it survived, then open it.
# Run in an ELEVATED PowerShell:
#   powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Users\btomme\src\Formlauncher\ops\health\Test-DeployHealth.ps1"
# Undo: Remove-Item C:\BavarianApps\host\health\FpHealth.exe
param([string]$Exe = 'C:\Users\btomme\AppData\Local\Temp\FpHealth\FpHealth.exe', [string]$Dest = 'C:\BavarianApps\host\health', [int]$WaitSeconds = 180)
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $Exe)) { throw "Build it first: powershell -File C:\Users\btomme\src\Formlauncher\ops\health\csharp\build.ps1" }
New-Item -ItemType Directory -Force -Path $Dest | Out-Null
$to = Join-Path $Dest 'FpHealth.exe'
Copy-Item -LiteralPath $Exe -Destination $to -Force
$h = (Get-FileHash $Exe).Hash
Write-Host "Copied to $to (SHA-256 $h)"
Write-Host "Waiting $WaitSeconds s to see whether endpoint security removes or blocks it..."
Start-Sleep $WaitSeconds
if (-not (Test-Path -LiteralPath $to)) { Write-Host 'REMOVED: the exe is gone. Tell Claude; we use the PowerShell fallback.' -ForegroundColor Red; exit 1 }
if ((Get-FileHash $to).Hash -ne $h) { Write-Host 'CHANGED: the file differs from what was copied.' -ForegroundColor Red; exit 1 }
Write-Host 'Still there and unchanged. Opening it now (watch for any block message).' -ForegroundColor Green
try { Start-Process -FilePath $to; Start-Sleep 5; if (Get-Process FpHealth -ErrorAction SilentlyContinue) { Write-Host 'RUNNING: the window should be on screen.' -ForegroundColor Green } else { Write-Host 'NOT RUNNING after 5 s: probably blocked. Tell Claude what Windows or the security tool said.' -ForegroundColor Yellow } }
catch { Write-Host ('Could not start: ' + $_.Exception.Message) -ForegroundColor Red }
