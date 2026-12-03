# WebView2 check: can the shell run on this PC without administrator rights?

This is the test behind the open question in `docs/roadmap/shell-rollout.md`: **can the WebView2 runtime (the Edge engine the shell uses) be put on a PC without administrator rights, and can a program run from the user's own folder?** The answer decides how setup works (Step 3) and what to ask IT.

**Status: written 3 Dec 2026, not yet run on a real PC.** It could not be run in the cloud session (no Windows). Read the first results with that in mind; if it errors, send the text back and it will be fixed.

## What it tests

| Part | Question | Changes anything? |
|---|---|---|
| A | Is the WebView2 runtime already here? Is Edge? Is an update policy set? Can a program run from this user's folder (`%LOCALAPPDATA%`)? Is AppLocker in force? | No. It copies one harmless Windows program (`whoami.exe`) into `%LOCALAPPDATA%\FormPlatformCheck` and runs it |
| B | Can the **fixed-version** runtime be unpacked into the user's own folder and started, with no administrator rights? | Writes only into `%LOCALAPPDATA%\FormPlatformCheck` |
| C | Does a real WebView2 window open and run a page from that folder? | Same folder |
| D | Can the **Evergreen** installer run without administrator rights? | **Installs the runtime for this user.** Only run on purpose |

**If Windows says "This file was blocked because files of this type from the internet can be dangerous":** the zip was marked when it was downloaded. Right-click the **zip**, Properties, tick **Unblock**, OK, and unzip again. (Or in PowerShell: `Get-ChildItem "<folder>" -Recurse | Unblock-File`.) Files copied from the share do not carry the mark. A PC with Smart App Control **On** may still refuse; that is not typical of the managed terminals, so use one where it is off.

## Steps (on one real terminal, as the normal user, NOT "Run as administrator")

1. Download from Microsoft (a PC with internet, for example your own) and put on the share, next to this folder, in a folder named `WebView2-Check\files`:
   - **Fixed Version runtime**, the `.cab` for x64 (Microsoft "WebView2 Runtime", Fixed Version tab).
   - **Evergreen Standalone or Bootstrapper installer** (`MicrosoftEdgeWebview2Setup.exe`), only for Part D.
   - The three WebView2 files from the Microsoft.Web.WebView2 package (NuGet, a `.nupkg` is a zip): `Microsoft.Web.WebView2.Core.dll` and `Microsoft.Web.WebView2.WinForms.dll` from `lib\net462`, and `WebView2Loader.dll` from `runtimes\win-x64\native`.
2. On the terminal, open a **normal** PowerShell window and run Part A only first:
   `powershell -ExecutionPolicy Bypass -File "<share>\terminal-setup\WebView2-Check\Check-WebView2.ps1"`
3. Then Parts B and C:
   `powershell -ExecutionPolicy Bypass -File "<share>\terminal-setup\WebView2-Check\Check-WebView2.ps1" -FixedRuntimeCab "<path to the .cab>" -WebView2DllFolder "<folder with the three files>"`
4. Only if you want to test Part D, add `-EvergreenInstaller "<path to MicrosoftEdgeWebview2Setup.exe>"`.
5. The result is shown on screen and saved to a text file on the Desktop (the double-click launcher also saves `check-output.txt` in this folder, errors included). Send the file, or a photo of the screen; you do not need to copy text.
6. To clean up: delete `%LOCALAPPDATA%\FormPlatformCheck`. (If you ran Part D, the runtime stays installed for that user; it can be removed in Apps and features.)

**First result (3 Dec 2026, a managed terminal):** Part A passed: runtime 158.0.4370.45 already installed for the whole PC, no update policy, no AppLocker rules, a program runs from the user's own folder, not an administrator, full PowerShell. So Part C can be run **without** the fixed-runtime `.cab`: give only `-WebView2DllFolder`.

## How to read the results

- **Part A "Run a program from %LOCALAPPDATA%" = ok:** the shell can live in the user's own folder.
- **Part B and C ok:** the fixed runtime needs no administrator rights, and setup can copy it like any other folder (the plan's preferred way).
- **Part D ok:** the Evergreen runtime can also be installed per user.
- **Anything BLOCKED or FAILED:** the text names what stopped it; that is the question for IT.

Do not run this on a PC while someone is in the middle of a job: Part C opens a small window for a few seconds.

## Double-click launchers

- `Run-Part-A.bat`: Part A only, no downloads needed.
- `Run-Part-C.bat`: Part C, opens a small WebView2 window using the runtime already on the PC. Needs the three Microsoft files in `files\` (`Microsoft.Web.WebView2.Core.dll`, `Microsoft.Web.WebView2.WinForms.dll`, `WebView2Loader.dll`). The zip sent to the owner on 3 Dec 2026 includes them (Microsoft.Web.WebView2 1.0.4370.26 from nuget.org, with Microsoft's licence file); they are **not** kept in the repository.
