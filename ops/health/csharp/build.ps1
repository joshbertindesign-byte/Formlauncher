# Builds FpHealth.exe with the .NET Framework C# compiler that ships with Windows (C# 5, /warnaserror), same approach as ops\goal-tracker\csharp\build.ps1.
#   .\build.ps1 -Out C:\somewhere      (default: a scratch folder under %TEMP%\FpHealth; never the share)
param([string]$Out = (Join-Path $env:TEMP 'FpHealth'))
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$csc = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { throw "The .NET Framework C# compiler was not found at $csc" }
New-Item -ItemType Directory -Force $Out | Out-Null
& $csc /nologo /target:winexe /platform:anycpu /optimize+ /warn:4 /warnaserror+ /out:"$Out\FpHealth.exe" `
  /r:System.dll /r:System.Core.dll /r:System.Drawing.dll /r:System.Windows.Forms.dll /r:System.Web.Extensions.dll /r:System.ServiceProcess.dll /r:System.Management.dll "$here\FpHealth.cs" "$here\FpHostOps.cs" "$here\FpHostTabs.cs" "$here\FpManifest.cs" /resource:"$here\..\host-manifest.json",host-manifest.json
if ($LASTEXITCODE -ne 0) { throw "Build failed ($LASTEXITCODE)" }
"Built $Out\FpHealth.exe"
