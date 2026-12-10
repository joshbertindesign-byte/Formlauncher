# Builds ops\data-layer\fp-loading.js (shipped as pages\fp-loading.js) from fp-loading.src.js and the artwork bavarian-loader.svg.
# Run it again whenever the artwork changes:   powershell -File ops\assets\Make-FpLoading.ps1
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$src = [IO.File]::ReadAllText((Join-Path $here 'fp-loading.src.js'))
$svg = ([IO.File]::ReadAllText((Join-Path $here 'bavarian-loader.svg'))).Trim() -replace "\r?\n", ''
$lit = "'" + ($svg -replace '\\', '\\' -replace "'", "\'") + "'"
$out = $src.Replace("/*LOADER_SVG*/''", $lit)
if ($out -eq $src) { throw 'The placeholder was not found in fp-loading.src.js.' }
$dest = Join-Path (Split-Path -Parent $here) 'data-layer\fp-loading.js'
[IO.File]::WriteAllText($dest, $out, (New-Object Text.UTF8Encoding($false)))
"wrote $dest ($([int]((Get-Item $dest).Length / 1024)) KB)"
