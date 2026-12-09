<#
 Collects DWG and PDF drawings for named parts from the company OneDrive/SharePoint sync folder into one local folder,
 so we can see what we actually have.  Read-only on OneDrive (copies only).  Cloud-only files are downloaded by the copy.
 Part names = the scanner's parts + the names of the overlay PNGs.  Only QC / engineering style folders are searched (not HR, layouts, etc).
 usage:  .\collect-drawings.ps1 [-Dest C:\Users\me\PartDrawings] [-DryRun]
#>
param([string]$Dest = "$env:USERPROFILE\PartDrawings", [switch]$DryRun,
      [string]$Root = "$env:USERPROFILE\OneDrive - BAVARIAN POLYMERS",
      [string]$Overlays = 'C:\BavarianApps\SCANNER DOCS\Overlays',
      [string[]]$OnlyTokens)
$scope = @('Bavarian Polymers Sharepoint - Documents\QC', 'Bavarian Polymers Sharepoint - Documents\Product Engineering', 'Bavarian Polymers Sharepoint - Documents\Tooling',
           'Bavarian Polymers Sharepoint - Documents\Engineering', 'Bavarian Polymers Sharepoint - Documents\Bavarian Product Catalog', 'Bavarian Polymers Sharepoint - Documents\Projects',
           'Quality Control ABILENE\Qc Files Prints For Profiles')
$ov = Get-ChildItem $Overlays -File | ForEach-Object { ($_.BaseName -replace '(?i)overlay.*|gauge.*|reinf.*|rebar.*|-bad|cadconv|square.*', '').Trim() }
$tok = @('V819', 'V816', 'V817', '817', '818', '500', '502', '803', 'P014134', 'P014067') + $ov | ForEach-Object { ($_ -split '[ ,]+') } |
       Where-Object { $_ -match '^[A-Za-z]*\d{3,}[A-Za-z]*$' } | Sort-Object -Unique
$files = foreach ($s in $scope) { $p = Join-Path $Root $s; if (Test-Path $p) { Get-ChildItem $p -Recurse -File -Include *.dwg, *.pdf -ErrorAction SilentlyContinue } }
if ($OnlyTokens) { $tok = $OnlyTokens }
$rx = [regex]('(?i)(?<![0-9A-Za-z])(' + (($tok | ForEach-Object { [regex]::Escape($_) }) -join '|') + ')(?![0-9])')
$hits = foreach ($f in $files) { $m = $rx.Matches($f.BaseName); if ($m.Count) { [pscustomobject]@{ Part = $m[0].Groups[1].Value.ToUpper(); File = $f } } }
New-Item -ItemType Directory -Force $Dest | Out-Null
$manifest = @(); $seen = @{}
foreach ($h in $hits) {
    $f = $h.File; $key = "$($h.Part)|$($f.Name.ToLower())|$($f.Length)"
    $dup = $seen.ContainsKey($key); $seen[$key] = 1
    $target = Join-Path (Join-Path $Dest $h.Part) $f.Name
    if (-not $dup -and -not $DryRun) {
        New-Item -ItemType Directory -Force (Split-Path $target) | Out-Null
        if (Test-Path $target) { $tag = ($f.DirectoryName.Substring($Root.Length).Split('\')[-1] -replace '[^\w]+', '_'); $target = Join-Path (Split-Path $target) ($f.BaseName + ' [' + $tag + ']' + $f.Extension) }
        Copy-Item -LiteralPath $f.FullName -Destination $target
    }
    $manifest += [pscustomobject]@{ Part = $h.Part; Name = $f.Name; Type = $f.Extension.ToLower(); MB = [math]::Round($f.Length / 1MB, 2); Modified = $f.LastWriteTime.ToString('yyyy-MM-dd'); Duplicate = $dup; Source = $f.DirectoryName.Substring($Root.Length) }
}
$manifest | Export-Csv (Join-Path $Dest 'manifest.csv') -NoTypeInformation
"{0} matches ({1} duplicates skipped), parts: {2}" -f $manifest.Count, ($manifest | Where-Object Duplicate).Count, ($manifest.Part | Sort-Object -Unique).Count
