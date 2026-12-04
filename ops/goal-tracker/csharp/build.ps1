# Builds FpTrackerFeed.exe with the .NET Framework C# compiler that ships with Windows (no installs). Output goes beside the templates by default.
#   .\build.ps1                       -> ..\FpTrackerFeed.exe   (next to tracker.css and the templates)
#   .\build.ps1 -Out C:\somewhere     -> C:\somewhere\FpTrackerFeed.exe
param([string]$Out)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $Out) { $Out = Split-Path -Parent $here }
$csc = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { throw "The .NET Framework C# compiler was not found at $csc" }
New-Item -ItemType Directory -Force $Out | Out-Null
& $csc /nologo /target:exe /platform:anycpu /optimize+ /warn:4 /warnaserror+ /out:"$Out\FpTrackerFeed.exe" `
  /r:System.dll /r:System.Core.dll /r:System.Data.dll /r:System.Xml.dll /r:System.Web.Extensions.dll /r:System.Security.dll "$here\FpTrackerFeed.cs"
if ($LASTEXITCODE -ne 0) { throw "Build failed ($LASTEXITCODE)" }
"Built $Out\FpTrackerFeed.exe"
