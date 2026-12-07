# Drift check: is the repository (this clone, this branch) out of step with what is actually running on the shared folder / host?
# Read-only. Prints one line per check: OK, or DRIFT with what to do. Exit code = number of drifts.
# Run:  powershell -NoProfile -ExecutionPolicy Bypass -File ops\tools\drift-check.ps1
# Settings (defaults suit the owner's host; override with parameters).
param(
  [string]$Repo  = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path,
  [string]$Share = 'C:\BavarianApps',
  [string]$Scripts = 'C:\Scripts'
)
$drift = 0
function Ok($m)    { Write-Host "OK     $m" -ForegroundColor Green }
function Drift($m) { Write-Host "DRIFT  $m" -ForegroundColor Yellow; $script:drift++ }
function Info($m)  { Write-Host "       $m" }
# A text file's hash with line endings ignored, so a CRLF copy and an LF copy count as the same.
function TextHash($p) { if (-not (Test-Path -LiteralPath $p)) { return $null }; $t = [IO.File]::ReadAllText($p) -replace "`r`n", "`n"; $h = [Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($t)); [BitConverter]::ToString($h) }
function FileHash($p) { if (-not (Test-Path -LiteralPath $p)) { return $null }; (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash }
function Same($repoRel, $livePath, [switch]$binary) {
  $a = Join-Path $Repo $repoRel
  if (-not (Test-Path -LiteralPath $a)) { Info "(not in this branch: $repoRel)"; return }
  if (-not (Test-Path -LiteralPath $livePath)) { Drift "$livePath is missing; the repo has $repoRel"; return }
  $same = if ($binary) { (FileHash $a) -eq (FileHash $livePath) } else { (TextHash $a) -eq (TextHash $livePath) }
  if ($same) { Ok "$livePath matches the repo" } else { Drift "$livePath differs from $repoRel (copy the repo's file over it, or the other way round if the live one is newer)" }
}

Write-Host "Drift check, $(Get-Date -Format 'yyyy-MM-dd HH:mm')" -ForegroundColor Cyan
Push-Location $Repo
try {
  # 1. The repository itself
  $branch = (git rev-parse --abbrev-ref HEAD).Trim()
  Info "Branch: $branch"
  $dirty = @(git status --porcelain)
  if ($dirty.Count) { Drift "$($dirty.Count) file(s) changed here and not committed" } else { Ok 'Nothing uncommitted' }
  git fetch -q origin 2>$null
  $up = (git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>$null)
  if ($up) {
    $ahead = [int](git rev-list --count "$up..HEAD"); $behind = [int](git rev-list --count "HEAD..$up")
    if ($ahead)  { Drift "$ahead commit(s) not pushed to GitHub" } else { Ok 'Everything committed is pushed' }
    if ($behind) { Drift "GitHub has $behind newer commit(s) on this branch (for example the built scan copier): run git pull" } else { Ok 'Nothing newer on GitHub for this branch' }
  } else { Drift "Branch $branch has no upstream on GitHub (never pushed)" }
  $main = (git rev-parse --verify -q origin/main)
  if ($main) { $n = [int](git rev-list --count "origin/main..HEAD"); if ($n) { Info "$n commit(s) on this branch are not in main yet (main is the long-term line; the trim branch has not been merged)" } else { Ok 'Branch is contained in main' } }

  # 2. The platform release on the shared folder vs the repository's kernel
  $kernelVer = $null
  $m = Select-String -Path (Join-Path $Repo 'kernel\fp-admin.js') -Pattern "\['fp-admin'\] = '([^']+)'" -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($m) { $kernelVer = $m.Matches.Groups[1].Value }
  $sv = Join-Path $Share 'DataForms\SHARE-VERSION.json'
  if ((Test-Path $sv) -and $kernelVer) {
    $live = (Get-Content $sv -Raw | ConvertFrom-Json).platformRelease
    if ($live -eq $kernelVer) { Ok "Share runs platform $live (same as the repo's kernel)" }
    else { Drift "Share runs platform $live; the repo's kernel is $kernelVer. Install the newer release through Admin > Updates" }
    $staged = @(Get-ChildItem (Join-Path $Share 'DataForms\runtime') -Directory -ErrorAction SilentlyContinue | % Name)
    if ($staged.Count) { Info "Releases present on the share: $($staged -join ', ')" }
  } else { Info 'Share version not read (no SHARE-VERSION.json or kernel version).' }
  Info 'Note: the repo kernel on a trim branch has code removed; the share still runs the full 0.73.1 until a trimmed release is built and installed.'

  # 3. Scripts and tools that were copied out of the repo to a live place
  # the live backup script now runs from host\backup (moved 7 Dec 2026, batch B); C:\Scripts is retired
  Same 'ops\backup\backup-fp.ps1' (Join-Path $Share 'host\backup\backup-fp.ps1')
  Same 'ops\tools\drift-check.ps1' (Join-Path $Share 'host\tools\drift-check.ps1')
  if (Test-Path (Join-Path $Share 'host\health\FpHealth.exe')) { Info 'host\health\FpHealth.exe is deployed (built from ops\health\csharp; compare by rebuilding)' }
  $sc = Join-Path $Share 'FpScanCopy'
  Same 'ops\scan-copier\fp-scan-copy.exe' (Join-Path $sc 'fp-scan-copy.exe') -binary
  if (Test-Path (Join-Path $Repo 'ops\scan-copier\fp-scan-copy-BACKGROUND-TEST.exe')) {
    Same 'ops\scan-copier\fp-scan-copy-BACKGROUND-TEST.exe' (Join-Path $sc 'fp-scan-copy-BACKGROUND-TEST.exe') -binary
  }
  foreach ($f in '9-TEST-Start-Invisible.bat', '9b-TEST-Stop-Invisible.bat', 'Scan-Copier-Window.bat', 'FP-Scan-Copier-Window.ps1', 'FP-Scan-Copier-Guard.ps1', 'Install-Autostart.ps1', '4-Keep-Copying-Leave-Window-Open.bat', '8-Status.bat', 'README.txt', 'CONTRACT.md') {
    Same "ops\scan-copier\$f" (Join-Path $sc $f)
  }

  # 4. The goal trackers: the runnable copy on the share (GoalTracker\app) must match ops\goal-tracker. The exe is built from csharp\ on the host, so only its source is compared.
  $gt = Join-Path $Share 'GoalTracker\app'
  if (Test-Path $gt) {
    foreach ($f in 'Update-Trackers.ps1', 'Install-TrackerFeed.ps1', 'Check-TrackerFeed.ps1', 'Write-WeekReport.ps1', 'Watch-WsParts.ps1', 'tracker-goals.template.html', 'tracker-schedule.template.html', 'tracker.css', 'tracker-common.js', 'enter-needs.html', 'Make-ProfileList.ps1', 'README.txt') {
      Same "ops\goal-tracker\$f" (Join-Path $gt $f)
    }
    foreach ($f in 'enter-needs.html') { Same "ops\goal-tracker\$f" (Join-Path $Share "GoalTracker\$f") }
    if (-not (Test-Path (Join-Path $gt 'FpTrackerFeed.exe'))) { Drift "$gt\FpTrackerFeed.exe is missing (build it: ops\goal-tracker\csharp\build.ps1 -Out $gt)" }
    else {
      $exeTime = (Get-Item (Join-Path $gt 'FpTrackerFeed.exe')).LastWriteTime; $srcTime = (Get-Item (Join-Path $Repo 'ops\goal-tracker\csharp\FpTrackerFeed.cs')).LastWriteTime
      if ($srcTime -gt $exeTime) { Drift "FpTrackerFeed.cs is newer than the deployed FpTrackerFeed.exe: rebuild and redeploy" } else { Ok "FpTrackerFeed.exe is not older than its source" }
    }
  } else { Info "(no GoalTracker\app on this share)" }
}
finally { Pop-Location }
Write-Host ''
if ($drift) { Write-Host "$drift thing(s) have drifted." -ForegroundColor Yellow } else { Write-Host 'Nothing has drifted.' -ForegroundColor Green }
exit $drift
