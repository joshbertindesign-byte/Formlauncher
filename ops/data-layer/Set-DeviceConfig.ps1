# Set-DeviceConfig.ps1 - run ONCE on each device. Writes this device's Supabase sign-in into a small file on the local disk
# (config\device-config.js next to the pages folder) that only this Windows user can read. The pages load it; it is never in the zip or the repo.
#   powershell -ExecutionPolicy Bypass -File tools\Set-DeviceConfig.ps1
param([string]$Url = 'https://zpiybfwgtxbnjwcmzpnu.supabase.co', [string]$Key = 'sb_publishable_AxAIzefgG3tzjqiGo-805g_mb4s8HbD')
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)   # the folder that holds tools\ and pages\
$cfgDir = Join-Path $root 'config'; New-Item -ItemType Directory -Force $cfgDir | Out-Null
$email = Read-Host 'Device email (for example terminal-1@fp-devices.example)'
$sec = Read-Host 'Device password (hidden)' -AsSecureString; $pw = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
$term = Read-Host 'Name of this terminal as the pages show it (press Enter to use the part of the email before the @)'; if (-not $term) { $term = $email.Split('@')[0] }
$obj = [ordered]@{ url = $Url; key = $Key; email = $email; password = $pw; term = $term.ToUpper() }
$file = Join-Path $cfgDir 'device-config.js'
Set-Content -LiteralPath $file -Value ('window.FP_DEVICE = ' + (ConvertTo-Json $obj -Compress) + ';') -Encoding UTF8
# only this user and the system may read it
& icacls $file /inheritance:r /grant:r "$($env:USERDOMAIN)\$($env:USERNAME):(F)" 'SYSTEM:(F)' | Out-Null
$pw = $null
Write-Host "Saved $file (readable only by $($env:USERNAME)). Now open pages\data-layer-test.html in Edge." -ForegroundColor Green
