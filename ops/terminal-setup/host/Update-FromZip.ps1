<#
  Update-FromZip.ps1 - RUN ON THE HOST PC (the one that holds the shared folder). Never run it on a terminal.

  Puts a downloaded terminal-setup zip onto the share, safely:
    1. finds the zip in Downloads (the exact name you give, or the newest terminal-setup-share_*.zip);
    2. unpacks it to a temporary folder and checks it is a terminal-setup zip, and that the commit in its file name matches the commit inside it;
    3. asks PowerShell to PARSE every script in it. If any has a syntax error, it STOPS and changes nothing;
    4. saves a zip of the scripts as they are now, outside the share (default C:\FPBackups);
    5. mirrors the new files over <share>\terminal-setup (stale files that are no longer in the zip are removed, so nothing old lingers);
    6. reads VERSION.txt back from the share to prove it took.
  It only ever touches <share>\terminal-setup. It never touches terminal-data (the live records), terminal-connect (the connect pack) or
  the platform's own data folder. A normal PowerShell window is enough if you can write to the share folder.

      powershell -ExecutionPolicy Bypass -File Update-FromZip.ps1 -ZipName terminal-setup-share_abc1234.zip
#>
param(
    [string]$ZipName   = '',
    [string]$ShareRoot = 'C:\BavarianApps',
    [string]$Downloads = (Join-Path $env:USERPROFILE 'Downloads'),
    [string]$BackupDir = 'C:\FPBackups'
)
$ErrorActionPreference = 'Stop'
function Say([string]$m, [string]$c = 'Gray') { Write-Host $m -ForegroundColor $c }
$script:Touched = $false      # becomes $true only once the share is being changed
function Fail([string]$m) {
    Say "`nSTOPPED: $m" 'Red'
    if ($script:Touched) { Say "The share may be partly updated." 'Red' } else { Say "Nothing on the share was changed." 'Red' }
    exit 1
}

if (-not (Test-Path -LiteralPath $ShareRoot)) { Fail "The shared folder $ShareRoot isn't on this PC. Run this on the host." }
$dest = Join-Path $ShareRoot 'terminal-setup'

# ---- 1. which zip ----
if ($ZipName) {
    $zip = Join-Path $Downloads $ZipName
    if (-not (Test-Path -LiteralPath $zip)) {
        $near = @(Get-ChildItem -LiteralPath $Downloads -Filter 'terminal-setup-share*.zip' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | ForEach-Object { $_.Name })
        Fail "Can't find $ZipName in $Downloads.`nZips of this kind that ARE there: $(if ($near) { $near -join ', ' } else { 'none' }).`nSave the zip from the chat into $Downloads, or pass -Downloads <folder>."
    }
} else {
    $f = Get-ChildItem -LiteralPath $Downloads -Filter 'terminal-setup-share*.zip' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $f) { Fail "No terminal-setup-share*.zip in $Downloads." }
    $zip = $f.FullName
    Say "No zip name given: using the newest one, $($f.Name) ($($f.LastWriteTime))." 'Yellow'
}
$zipFile = Split-Path $zip -Leaf
$nameCommit = if ($zipFile -match '_([0-9a-f]{7,})(?: \(\d+\))?\.zip$') { $Matches[1] } else { '' }
Say "Zip: $zip" 'Cyan'

# ---- 2. unpack and check ----
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('tss_' + (Get-Date).ToString('yyyyMMddHHmmss'))
try {
    Expand-Archive -LiteralPath $zip -DestinationPath $tmp -Force
    $src = Join-Path $tmp 'terminal-setup'
    if (-not (Test-Path -LiteralPath (Join-Path $src 'Setup-Terminal.ps1')) -or -not (Test-Path -LiteralPath (Join-Path $src 'VERSION.txt'))) { Fail "That zip doesn't look like a terminal-setup zip (no terminal-setup\Setup-Terminal.ps1 and VERSION.txt inside)." }
    $verLine = (Get-Content -LiteralPath (Join-Path $src 'VERSION.txt') -TotalCount 1)
    $inCommit = if ($verLine -match 'commit ([0-9a-f]+)') { $Matches[1] } else { '' }
    Say "Inside the zip: $verLine"
    if ($nameCommit -and $inCommit -and $nameCommit -ne $inCommit) { Fail "The file name says commit $nameCommit but the zip contains commit $inCommit. Download it again." }

    # ---- 3. parse every script BEFORE touching the share ----
    $bad = @()
    # (not -Include with -LiteralPath: Windows PowerShell 5.1 ignores it there and would hand every file, .xlsx and .md included, to the parser)
    $scripts = @(Get-ChildItem -LiteralPath $src -Recurse -File | Where-Object { $_.Extension -ieq '.ps1' })
    foreach ($s in $scripts) {
        $err = $null; $tok = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile($s.FullName, [ref]$tok, [ref]$err)
        foreach ($e in @($err)) { if ($e) { $bad += "$($s.Name) line $($e.Extent.StartLineNumber): $($e.Message)" } }
    }
    if ($bad.Count -gt 0) { Fail "A script in the zip has a syntax error, so it was NOT put on the share:`n  $($bad -join "`n  ")`nSend this to whoever maintains the scripts." }
    Say "Checked: all $($scripts.Count) scripts parse with no syntax errors." 'Green'

    # ---- 4. save what is there now ----
    if (Test-Path -LiteralPath $dest) {
        if (-not (Test-Path -LiteralPath $BackupDir)) { New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null }
        $bk = Join-Path $BackupDir ('terminal-setup-before_' + (Get-Date).ToString('yyyyMMdd-HHmmss') + '.zip')
        Compress-Archive -LiteralPath $dest -DestinationPath $bk
        Say "Saved the current scripts to $bk"
        $was = if (Test-Path -LiteralPath (Join-Path $dest 'VERSION.txt')) { Get-Content -LiteralPath (Join-Path $dest 'VERSION.txt') -TotalCount 1 } else { '(no VERSION.txt: an older copy)' }
        Say "On the share before: $was"
    }

    # ---- 5. replace (mirror: removes files that are no longer in the zip) ----
    $script:Touched = $true
    & robocopy.exe $src $dest /MIR /R:2 /W:2 /NFL /NDL /NJH /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { Fail "Copying to $dest failed (robocopy code $LASTEXITCODE). The share may be half-updated: run this again, and if it keeps failing restore from $BackupDir." }

    # ---- 6. prove it ----
    $now = Get-Content -LiteralPath (Join-Path $dest 'VERSION.txt') -TotalCount 1
    if ($now -ne $verLine) { Fail "After copying, the share says '$now', not '$verLine'." }
    Say "`nDONE. On the share now: $now" 'Green'
    Say "Untouched on purpose: terminal-data (live records), terminal-connect (connect pack) and the platform's data folder."
    Say "A running logger keeps running its old scripts until it restarts. To pick the new ones up on a terminal, run -Install there."
} finally {
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}
