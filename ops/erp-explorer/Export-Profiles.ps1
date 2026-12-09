# One-time, READ-ONLY export of the ERP's profile (article) data into a FROZEN reference copy.
# Run on a PC that can reach the ERP SQL server, as the Windows user that saved the connection with ERP-Explorer.ps1 (option 1).
#   .\Export-Profiles.ps1 -OutDir <folder for the snapshot>      (Setup runs this for you)
# It runs only SELECT statements. The files it writes are a snapshot: nothing keeps them in step with the ERP afterwards.
# Per profile: number, label name, active flag, article class, pieces per rack (rack unit), rack tare weight, specific weight,
# the allowed lengths and colours, and every packaging unit the ERP lists. Plant data: keep the output out of the repository.
param([Parameter(Mandatory)][string]$OutDir, [switch]$Force)

Set-StrictMode -Off
$ErrorActionPreference = 'Stop'
$ConnFile = Join-Path (Split-Path -Parent $PSScriptRoot) 'config\erp-connection.xml'; if (-not (Test-Path -LiteralPath $ConnFile)) { $legacy = Join-Path $env:LOCALAPPDATA 'FpErp\connection.xml'; if (Test-Path -LiteralPath $legacy) { $ConnFile = $legacy } }
if (-not (Test-Path -LiteralPath $ConnFile)) { throw 'No saved ERP login. Do the Save the ERP login step in Setup first.' }
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir | Out-Null }
$jsonPath = Join-Path $OutDir 'erp-profiles.json'
if ((Test-Path -LiteralPath $jsonPath) -and -not $Force) { throw "$jsonPath already exists. It is meant to be a frozen copy: use -Force only to replace it on purpose (the old one is kept as .bak)." }

$c = Import-Clixml -LiteralPath $ConnFile
$b = New-Object System.Data.SqlClient.SqlConnectionStringBuilder
$b['Data Source'] = $c.Server; $b['Connect Timeout'] = 10; $b['Application Name'] = 'FP-ERP-Profile-Export'
if ($c.Database) { $b['Initial Catalog'] = $c.Database }
if ($c.TrustCert) { $b['TrustServerCertificate'] = $true }
if ($c.Windows) { $b['Integrated Security'] = $true }
else { $b['User ID'] = $c.User; $b['Password'] = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($c.Password)) }
$cn = New-Object System.Data.SqlClient.SqlConnection($b.ConnectionString)
$cn.Open()

function Get-Rows($sql) {
  $cmd = $cn.CreateCommand(); $cmd.CommandText = $sql; $cmd.CommandTimeout = 120
  $da = New-Object System.Data.SqlClient.SqlDataAdapter($cmd)
  $t = New-Object System.Data.DataTable
  [void]$da.Fill($t)
  , $t
}
function S($v) { if ($v -is [DBNull] -or $null -eq $v) { $null } else { [string]$v } }
function N($v) { if ($v -is [DBNull] -or $null -eq $v) { $null } else { [double]$v } }

$articles = Get-Rows @"
SELECT a.ID_Article, a.Number, a.active, a.ArtClass_ID, t1.ShowText AS LabelName, t2.ShowText AS LabelDescription
FROM dbo.Articles a
LEFT JOIN dbo.Texte t1 ON t1.ID_Text = a.ArtLabelText_ID AND t1.Language_ID = 1
LEFT JOIN dbo.Texte t2 ON t2.ID_Text = a.ArtLabelDescr_ID AND t2.Language_ID = 1
"@
$units = Get-Rows @"
SELECT u.Article_ID, u.PackagingUnit_ID, u.FactorToBase, un.UnitToken, un.Weight
FROM dbo.ArticlesInUnits u JOIN dbo.Units un ON un.ID_Unit = u.PackagingUnit_ID
"@
$opts = Get-Rows @"
SELECT ac.Article_ID, ac.Characteristic_ID, cv.VarArtNo, cv.FloatValue, t.ShowText AS VarName, v.FixValue
FROM dbo.ArticleCharacteristics ac
JOIN dbo.Variants v ON v.ID_Variant = ac.ValueVariant_ID
LEFT JOIN dbo.CharactValues cv ON cv.ID_CharactValue = v.CharactValue_ID
LEFT JOIN dbo.Texte t ON t.ID_Text = cv.VarText_ID AND t.Language_ID = 1
WHERE ac.Characteristic_ID IN (1, 2, 3)
"@
$chars = Get-Rows "SELECT ID_Characteristic, CharNameText_ID FROM dbo.Characteristics"
$classes = Get-Rows @"
SELECT ac.ID_ArticleClass, t.ShowText AS ClassName FROM dbo.ArticleClasses ac
LEFT JOIN dbo.Texte t ON t.ID_Text = ac.ArticleClassText_ID AND t.Language_ID = 1
"@
$cn.Close()

$unitsBy = @{}; foreach ($r in $units.Rows) { $k = [string]$r.Article_ID; if (-not $unitsBy[$k]) { $unitsBy[$k] = @() }; $unitsBy[$k] += $r }
$optsBy = @{}; foreach ($r in $opts.Rows) { $k = [string]$r.Article_ID; if (-not $optsBy[$k]) { $optsBy[$k] = @() }; $optsBy[$k] += $r }
$className = @{}; foreach ($r in $classes.Rows) { $className[[int]$r.ID_ArticleClass] = S $r.ClassName }

$list = @()
foreach ($a in $articles.Rows) {
  $id = [string]$a.ID_Article
  $u = @($unitsBy[$id]); $o = @($optsBy[$id])
  $rack = $u | Where-Object { [int]$_.PackagingUnit_ID -eq 17 } | Select-Object -First 1
  $sw = $o | Where-Object { [int]$_.Characteristic_ID -eq 1 } | Select-Object -First 1
  $list += [ordered]@{
    number            = S $a.Number
    labelName         = S $a.LabelName
    labelDescription  = S $a.LabelDescription
    active            = [bool]$a.active
    articleClassId    = [int]$a.ArtClass_ID
    articleClass      = $className[[int]$a.ArtClass_ID]
    piecesPerRack     = if ($rack) { N $rack.FactorToBase } else { $null }
    rackTareLbs       = if ($rack) { N $rack.Weight } else { $null }
    specificWeight    = if ($sw) { S $sw.FixValue } else { $null }
    lengths           = @($o | Where-Object { [int]$_.Characteristic_ID -eq 2 } | ForEach-Object { [ordered]@{ code = S $_.VarArtNo; value = N $_.FloatValue } })
    colours           = @($o | Where-Object { [int]$_.Characteristic_ID -eq 3 } | ForEach-Object { [ordered]@{ code = S $_.VarArtNo; name = S $_.VarName; factor = N $_.FloatValue } })
    packagingUnits    = @($u | ForEach-Object { [ordered]@{ unitId = [int]$_.PackagingUnit_ID; unit = S $_.UnitToken; factor = N $_.FactorToBase } })
  }
}
$list = @($list | Sort-Object { $_.number })

if (Test-Path -LiteralPath $jsonPath) { Copy-Item -LiteralPath $jsonPath -Destination ($jsonPath + '.bak') -Force }
$doc = [ordered]@{
  note        = 'FROZEN reference copy of the ERP profile data. Not updated from the ERP. Rack unit = packaging unit 17 ("rk.").'
  exportedAt  = (Get-Date).ToString('s')
  profileCount = $list.Count
  profiles    = $list
}
$utf8 = New-Object System.Text.UTF8Encoding($false)
[IO.File]::WriteAllText($jsonPath, ($doc | ConvertTo-Json -Depth 6), $utf8)

# Flat CSV for a spreadsheet: one row per profile
$csvPath = Join-Path $OutDir 'erp-profiles.csv'
$rows = $list | ForEach-Object {
  [PSCustomObject]@{
    Number = $_.number; LabelName = $_.labelName; Active = $_.active; ArticleClass = $_.articleClass
    PiecesPerRack = $_.piecesPerRack; RackTareLbs = $_.rackTareLbs; SpecificWeight = $_.specificWeight
    Lengths = (($_.lengths | ForEach-Object { $_.code }) -join ' | ')
    Colours = (($_.colours | ForEach-Object { $_.code }) -join ' | ')
  }
}
$rows | Export-Csv -LiteralPath $csvPath -NoTypeInformation -Encoding UTF8

Write-Output ("Profiles written: {0}; with a rack count: {1}; active: {2}" -f $list.Count, @($list | Where-Object { $null -ne $_.piecesPerRack }).Count, @($list | Where-Object { $_.active }).Count)
Write-Output $jsonPath
Write-Output $csvPath
