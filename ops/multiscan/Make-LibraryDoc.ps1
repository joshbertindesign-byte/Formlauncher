# Make-LibraryDoc.ps1 - turns a Multiscan library folder (outlines.json + parts.json) into the one file the host publisher sends to the server.
#   powershell -ExecutionPolicy Bypass -File Make-LibraryDoc.ps1 -Library <folder with outlines.json and parts.json> -Out C:\FormPlatform\data\GoalTracker\multiscan-library.json
# The publisher (Publish-Docs.ps1) picks the file up within a minute and sends it as the document 'multiscan-library'; every PC with the Multiscan
# step then downloads it by itself. Nothing is sent from here. The file holds plant part drawings: keep it out of the repository and the release.
param([Parameter(Mandatory)][string]$Library, [Parameter(Mandatory)][string]$Out, [string]$Identity = '')
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)
Add-Type -AssemblyName System.Web.Extensions; $js = New-Object System.Web.Script.Serialization.JavaScriptSerializer; $js.MaxJsonLength = [int]::MaxValue; $js.RecursionLimit = 100
function Whole([string]$f) {
  if (-not (Test-Path -LiteralPath $f)) { throw "Not found: $f" }
  $t = [IO.File]::ReadAllText($f).Trim().TrimStart([char]0xFEFF)
  if (-not ($t.Length -gt 2 -and $t.StartsWith('{') -and $t.EndsWith('}'))) { throw "$f does not look like a library file." }
  # checked with the same reader the publisher uses: ConvertFrom-Json refuses a file with two names that differ only by upper/lower case, which a library may hold
  try { [void]$js.DeserializeObject($t) } catch { throw "$f is not valid JSON: $($_.Exception.Message)" }
  $t
}
$o = Whole (Join-Path $Library 'outlines.json'); $p = Whole (Join-Path $Library 'parts.json')
# -Identity <the library's identity.json>: outlines that file lists as replaced ("supersededOutlines") are left out, so New scan can only name the current outline of a profile.
$left = @()
if ($Identity) {
  $drop = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::Ordinal)
  foreach ($m in [regex]::Matches((Whole $Identity), '"supersededOutlines"\s*:\s*\[([^\]]*)\]')) { foreach ($n in [regex]::Matches($m.Groups[1].Value, '"((?:[^"\\]|\\.)*)"')) { [void]$drop.Add($n.Groups[1].Value) } }
  if ($drop.Count) {
    $d = $js.DeserializeObject($o); foreach ($k in @($d.Keys)) { if ($drop.Contains([string]$k)) { [void]$d.Remove($k); $left += [string]$k } }
    if ($left.Count) { $o = $js.Serialize($d) }
  }
}
$doc = '{"version":1,"saved":"' + (Get-Date -Format 's') + '","outlines":' + $o + ',"specs":' + $p + '}'
$tmp = $Out + '.new'; [IO.File]::WriteAllText($tmp, $doc, $utf8); Move-Item -LiteralPath $tmp -Destination $Out -Force
$(if ($left.Count) { 'Left out ' + $left.Count + ' replaced outline(s): ' + (($left | Sort-Object) -join ', ') + '. ' } else { '' }) + 'Wrote ' + $Out + ' (' + [math]::Round($doc.Length / 1KB) + ' KB). The publisher sends it on its next pass.'
