# Builds FormPlatformSetup.exe (and the test program) with the C# compiler that ships inside Windows (.NET Framework 4.8).
# Nothing to install. Run from any PowerShell:   powershell -ExecutionPolicy Bypass -File ops\setup\build.ps1
# Output: ops\setup\FormPlatformSetup.exe  and  ops\setup\out\SetupTests.exe
param([switch]$SkipTests)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$csc = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path $csc)) { throw "The .NET Framework C# compiler was not found at $csc" }
$out = Join-Path $here 'out'; New-Item -ItemType Directory -Force $out | Out-Null

$src = Get-ChildItem (Join-Path $here 'src') -Filter *.cs | ForEach-Object { $_.FullName }
& $csc /nologo /target:winexe /platform:anycpu /optimize+ /warn:4 /warnaserror+ `
  /out:"$here\FormPlatformSetup.exe" `
  /r:System.dll /r:System.Core.dll /r:System.Windows.Forms.dll /r:System.Drawing.dll $src
if ($LASTEXITCODE -ne 0) { throw "Build failed" }
"built $here\FormPlatformSetup.exe ($([int]((Get-Item "$here\FormPlatformSetup.exe").Length / 1024)) KB)"

if (-not $SkipTests) {
  # the tests use the same engine files, without the window and the entry point
  $engine = Get-ChildItem (Join-Path $here 'src') -Filter *.cs | Where-Object { $_.Name -notin 'Wizard.cs','Program.cs' } | ForEach-Object { $_.FullName }
  $tests = Get-ChildItem (Join-Path $here 'tests') -Filter *.cs | ForEach-Object { $_.FullName }
  & $csc /nologo /target:exe /platform:anycpu /warn:4 /warnaserror+ /out:"$out\SetupTests.exe" `
    /r:System.dll /r:System.Core.dll $engine $tests
  if ($LASTEXITCODE -ne 0) { throw "Test build failed" }
  "built $out\SetupTests.exe"
}
