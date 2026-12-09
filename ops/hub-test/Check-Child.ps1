# Check-Child.ps1 - started by the hub as a separate hidden PowerShell. Reads only this PC; writes its result next to itself.
param([string]$Out)
$lines = @("child ran as {0} on {1} at {2}" -f $env:USERNAME, $env:COMPUTERNAME, (Get-Date -Format 's'))
$lines += "PowerShell " + $PSVersionTable.PSVersion
$lines += "processes running: " + @(Get-Process).Count
$lines += "Edge installed: " + (Test-Path "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe")
$lines += "C: free GB: " + [math]::Round((Get-PSDrive C).Free / 1GB, 1)
$lines | Set-Content -Path $Out -Encoding UTF8