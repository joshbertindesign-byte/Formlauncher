# Check-WebView2.ps1 - can the Form Platform shell run on this PC WITHOUT administrator rights?
# Run it in a NORMAL PowerShell window (not "Run as administrator"), as the person who normally uses this PC.
# Part A changes nothing. Part B/C only run if you give the file paths, and only write to
# %LOCALAPPDATA%\FormPlatformCheck on this PC. Nothing is written to the share or the registry.
# See README.md in this folder. Status: written 3 Dec 2026, NOT yet run on a real PC.
param(
    [string]$FixedRuntimeCab = '',      # Part B: the fixed-version WebView2 runtime (.cab file from Microsoft)
    [string]$WebView2DllFolder = '',    # Part C: folder with Microsoft.Web.WebView2.Core.dll, ...WinForms.dll, WebView2Loader.dll
    [string]$EvergreenInstaller = '',   # Part D (installs for this user!): MicrosoftEdgeWebview2Setup.exe
    [string]$ReportFolder = ''
)
$ErrorActionPreference = 'Continue'
$lines = New-Object System.Collections.ArrayList
function Say([string]$t) { Write-Host $t; [void]$lines.Add($t) }
function Result([string]$name, [string]$verdict, [string]$detail) { Say ("{0,-46} {1,-8} {2}" -f $name, $verdict, $detail) }
$work = Join-Path $env:LOCALAPPDATA 'FormPlatformCheck'
New-Item -ItemType Directory -Path $work -Force -ErrorAction SilentlyContinue | Out-Null

Say "WebView2 / no-administrator check, $(Get-Date -Format 'yyyy-MM-dd HH:mm')"
Say "PC $env:COMPUTERNAME, user $env:USERNAME"
$lm = 'unknown'
try { $lm = [string]$ExecutionContext.SessionState.LanguageMode } catch { }
Say "PowerShell $($PSVersionTable.PSVersion), language mode: $lm  (ConstrainedLanguage means IT limits what scripts may do; Parts B and C cannot run then)"
$isAdmin = $false
try {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $isAdmin = ([Security.Principal.WindowsPrincipal]$id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
} catch { Say "Could not tell if this is an administrator window: $($_.Exception.Message)" }
try { Say "Windows $([Environment]::OSVersion.Version), 64-bit OS: $([Environment]::Is64BitOperatingSystem)" } catch { Say "Windows version not readable here: $($_.Exception.Message)" }
Say ""
if ($isAdmin) { Result 'Running as administrator?' 'WARNING' 'YES. Close this window and run it in a normal PowerShell window, or the answers mean nothing.' }
else { Result 'Running as administrator?' 'ok' 'No (this is what we want to test).' }

Say ""
Say "--- Part A: what is already on this PC (changes nothing) ---"
$guid = '{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}'
$keys = @(
    "HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\$guid",
    "HKLM:\SOFTWARE\Microsoft\EdgeUpdate\Clients\$guid",
    "HKCU:\Software\Microsoft\EdgeUpdate\Clients\$guid")
$found = $false
foreach ($k in $keys) {
    $v = $null
    try { $v = (Get-ItemProperty -Path $k -ErrorAction Stop).pv } catch { }
    if ($v) { Result 'WebView2 runtime installed' 'FOUND' "version $v  ($k)"; $found = $true }
}
if (-not $found) { Result 'WebView2 runtime installed' 'MISSING' 'Not installed for this PC or this user.' }
$edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($edge) { Result 'Microsoft Edge' 'FOUND' ((Get-Item $edge).VersionInfo.ProductVersion) } else { Result 'Microsoft Edge' 'MISSING' '' }
$pol = $null
try { $pol = Get-ItemProperty -Path 'HKLM:\SOFTWARE\Policies\Microsoft\EdgeUpdate' -ErrorAction Stop } catch { }
if ($pol) {
    $props = $pol.PSObject.Properties | Where-Object { $_.Name -match '^(Install|Update)' } | ForEach-Object { "$($_.Name)=$($_.Value)" }
    Result 'Edge/WebView2 update policy' 'SET' ($props -join '; ')
} else { Result 'Edge/WebView2 update policy' 'none' 'No EdgeUpdate policy set (installs are not blocked by policy).' }

# Can a program run from this user's own folder? (the shell will live there)
$probe = Join-Path $work 'probe.exe'
try {
    Copy-Item "$env:WINDIR\System32\whoami.exe" $probe -Force -ErrorAction Stop
    $out = & $probe 2>&1
    if ($LASTEXITCODE -eq 0) { Result 'Run a program from %LOCALAPPDATA%' 'ok' "ran as $out" }
    else { Result 'Run a program from %LOCALAPPDATA%' 'BLOCKED' "exit code ${LASTEXITCODE}, output: $out" }
} catch { Result 'Run a program from %LOCALAPPDATA%' 'BLOCKED' $_.Exception.Message }
try {
    $ap = Get-AppLockerPolicy -Effective -ErrorAction Stop
    $n = @($ap.RuleCollections).Count
    if ($n -eq 0) { Result 'AppLocker policy' 'none' 'No AppLocker rules in force.' }
    else { Result 'AppLocker policy' 'SET' "$n rule collection(s) in force. Ask IT to allow %LOCALAPPDATA%\FormPlatform\ if a program is blocked." }
} catch { Result 'AppLocker policy' 'none' 'Not readable or not set.' }

Say ""
Say "--- Part B: the fixed-version runtime, unpacked into this user's folder (no admin install) ---"
$fixedDir = $null
if ($FixedRuntimeCab) {
    if (-not (Test-Path $FixedRuntimeCab)) { Result 'Fixed runtime cab' 'SKIPPED' "File not found: $FixedRuntimeCab" }
    else {
        $dest = Join-Path $work 'fixed-runtime'
        New-Item -ItemType Directory -Path $dest -Force | Out-Null
        $p = Start-Process -FilePath "$env:WINDIR\System32\expand.exe" -ArgumentList @("`"$FixedRuntimeCab`"", '-F:*', "`"$dest`"") -Wait -PassThru -WindowStyle Hidden
        $exe = Get-ChildItem -Path $dest -Recurse -Filter 'msedgewebview2.exe' -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($exe) {
            $fixedDir = $exe.DirectoryName
            Result 'Unpack the fixed runtime (expand.exe)' 'ok' "$fixedDir  version $($exe.VersionInfo.ProductVersion)"
            try {
                $o = & $exe.FullName --version 2>&1
                Result 'Start msedgewebview2.exe from that folder' 'ok' "$o"
            } catch { Result 'Start msedgewebview2.exe from that folder' 'BLOCKED' $_.Exception.Message }
        } else { Result 'Unpack the fixed runtime (expand.exe)' 'FAILED' "expand exit code $($p.ExitCode); msedgewebview2.exe not found under $dest" }
    }
} else { Result 'Fixed runtime' 'SKIPPED' 'Give -FixedRuntimeCab "<path to the .cab>" to test this part.' }

Say ""
Say "--- Part C: open a real WebView2 window (uses the fixed runtime from Part B if given, otherwise the installed one; needs the three WebView2 DLLs) ---"
if (($fixedDir -or $found) -and $WebView2DllFolder) {
    $core = Join-Path $WebView2DllFolder 'Microsoft.Web.WebView2.Core.dll'
    $wf   = Join-Path $WebView2DllFolder 'Microsoft.Web.WebView2.WinForms.dll'
    $ldr  = Join-Path $WebView2DllFolder 'WebView2Loader.dll'
    if (-not ((Test-Path $core) -and (Test-Path $wf) -and (Test-Path $ldr))) {
        Result 'WebView2 DLLs' 'SKIPPED' 'Need Microsoft.Web.WebView2.Core.dll, ...WinForms.dll and WebView2Loader.dll in that folder.'
    } else {
        try {
            $env:PATH = "$WebView2DllFolder;$env:PATH"
            Add-Type -AssemblyName System.Windows.Forms
            [void][Reflection.Assembly]::LoadFrom($core)
            [void][Reflection.Assembly]::LoadFrom($wf)
            $form = New-Object System.Windows.Forms.Form
            $form.Text = 'WebView2 check (closes by itself)'; $form.Width = 600; $form.Height = 300
            $wv = New-Object Microsoft.Web.WebView2.WinForms.WebView2
            $wv.Dock = 'Fill'; $form.Controls.Add($wv)
            $form.Show()
            $data = Join-Path $work 'userdata'
            $browserFolder = $null
            if ($fixedDir) { $browserFolder = $fixedDir }
            $t = [Microsoft.Web.WebView2.Core.CoreWebView2Environment]::CreateAsync($browserFolder, $data, $null)
            $until = (Get-Date).AddSeconds(30)
            while (-not $t.IsCompleted -and (Get-Date) -lt $until) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 50 }
            if (-not $t.IsCompleted -or $t.IsFaulted) { throw "environment not created: $($t.Exception.InnerException.Message)" }
            $t2 = $wv.EnsureCoreWebView2Async($t.Result)
            $until = (Get-Date).AddSeconds(30)
            while (-not $t2.IsCompleted -and (Get-Date) -lt $until) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 50 }
            if (-not $t2.IsCompleted -or $t2.IsFaulted) { throw "WebView2 did not start: $($t2.Exception.InnerException.Message)" }
            $script:nav = $false
            $wv.CoreWebView2.add_NavigationCompleted({ $script:nav = $true })
            $wv.CoreWebView2.NavigateToString('<html><body><p id="x">webview2 ok</p><script>localStorage.setItem("t","1");</script></body></html>')
            $until = (Get-Date).AddSeconds(20)
            while (-not $script:nav -and (Get-Date) -lt $until) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 50 }
            $t3 = $wv.CoreWebView2.ExecuteScriptAsync('document.getElementById("x").textContent')
            $until = (Get-Date).AddSeconds(10)
            while (-not $t3.IsCompleted -and (Get-Date) -lt $until) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 50 }
            if ($t3.IsCompleted -and $t3.Result -like '*webview2 ok*') { Result 'WebView2 window opens and runs a page' 'ok' "page said $($t3.Result)" }
            else { Result 'WebView2 window opens and runs a page' 'FAILED' 'The window opened but the page did not answer.' }
            $form.Close()
        } catch { Result 'WebView2 window opens and runs a page' 'FAILED' $_.Exception.Message }
    }
} else { Result 'WebView2 window' 'SKIPPED' 'Give -WebView2DllFolder (the three Microsoft files) to test this part; add -FixedRuntimeCab to use the fixed runtime instead of the installed one.' }

Say ""
Say "--- Part D: the Evergreen installer, run WITHOUT administrator rights (this INSTALLS the runtime for this user) ---"
if ($EvergreenInstaller) {
    if (-not (Test-Path $EvergreenInstaller)) { Result 'Evergreen installer' 'SKIPPED' "File not found: $EvergreenInstaller" }
    else {
        $p = Start-Process -FilePath $EvergreenInstaller -ArgumentList '/silent', '/install' -Wait -PassThru
        Result 'Evergreen installer exit code' $(if ($p.ExitCode -eq 0) { 'ok' } else { 'FAILED' }) "exit code $($p.ExitCode) (0 = installed)"
        foreach ($k in $keys) { $v = $null; try { $v = (Get-ItemProperty -Path $k -ErrorAction Stop).pv } catch { }; if ($v) { Result 'Runtime after install' 'FOUND' "version $v  ($k)" } }
    }
} else { Result 'Evergreen installer' 'SKIPPED' 'Not run. Give -EvergreenInstaller "<path>" only if you want to test installing it (it installs for this user).' }

Say ""
Say "Send this whole text back. Nothing here was changed on the share."
if (-not $ReportFolder -or -not (Test-Path $ReportFolder)) {
    try { $ReportFolder = [Environment]::GetFolderPath('Desktop') } catch { }
    if (-not $ReportFolder -or -not (Test-Path $ReportFolder)) { $ReportFolder = $work }
}
try {
    $rep = Join-Path $ReportFolder ("WebView2-check-$($env:COMPUTERNAME)-$(Get-Date -Format 'yyyyMMdd-HHmm').txt")
    Set-Content -Path $rep -Value $lines -Encoding UTF8 -ErrorAction Stop
    Write-Host "Saved to $rep"
} catch { Write-Host "Could not save the report file ($($_.Exception.Message)); copy the text above instead." }
