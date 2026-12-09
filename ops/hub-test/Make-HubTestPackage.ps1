# Make-HubTestPackage.ps1 - builds the self-contained test folder for Hub-Test.ps1 from the live GoalTracker folder.
# It only COPIES (nothing on the share is changed). Output goes to C:\BavarianApps\HubTest by default.
#   forms\test-form-1.html .. 3   renamed copies of the shift sheet, production report and badge cards (title changed)
#   backup-data\                  frozen copy of the data files (no PIN file, no operator names)
param([string]$Share = 'C:\BavarianApps\GoalTracker', [string]$Out = 'C:\BavarianApps\HubTest')
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
if (Test-Path $Out) { Remove-Item $Out -Recurse -Force }
New-Item -ItemType Directory -Force -Path "$Out\forms", "$Out\backup-data\shift-data" | Out-Null
$map = @{ 'shift-sheet.html' = @('test-form-1.html', 'Test form 1 (copy of the shift sheet)'); 'production-report.html' = @('test-form-2.html', 'Test form 2 (copy of the production report)'); 'operator-tags.html' = @('test-form-3.html', 'Test form 3 (copy of the badge cards)') }
foreach ($k in $map.Keys) {
  $t = [IO.File]::ReadAllText((Join-Path $Share $k)); $t = [regex]::Replace($t, '<title>[^<]*</title>', '<title>' + $map[$k][1] + '</title>', 1)
  [IO.File]::WriteAllText("$Out\forms\" + $map[$k][0], $t, (New-Object System.Text.UTF8Encoding($false)))
}
foreach ($f in 'erp-feed.json', 'schedule.json', 'rack-ledger.json', 'profile-weights.json', 'profile-customers.json', 'profile-settings.json', 'goals.json') { if (Test-Path "$Share\$f") { Copy-Item "$Share\$f" "$Out\backup-data\$f" } }
Get-ChildItem "$Share\shift-data" -Filter *.jsonl -ErrorAction SilentlyContinue | ForEach-Object { Copy-Item $_.FullName "$Out\backup-data\shift-data\" }
Copy-Item "$here\Hub-Test.ps1" "$Out\Hub-Test.ps1"
Copy-Item "$here\Check-Child.ps1" "$Out\Check-Child.ps1"
Copy-Item "$here\Launch-HubTest.cmd" "$Out\Launch-HubTest.cmd"
"Package written to $Out"; Get-ChildItem $Out -Recurse -File | ForEach-Object { '  ' + $_.FullName.Substring($Out.Length + 1) }
