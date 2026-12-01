# Connecting a terminal to the shared folder

How to give a floor PC read and write access to the platform's shared folder on the host, and how to prove it works for hidden scripts at login. Written from the first real setup, on the ERP floor PC (1 Dec 2026).

Plant values (host name, IP address, share name, account name, password) are **never written here**. The placeholders below stand for them:

| Placeholder | Means |
|---|---|
| `<host>` | The always-on PC that holds the shared folder |
| `<host IP>` | That PC's fixed IPv4 address |
| `<share>` | The share's name, as `net share` lists it on the host |
| `<share account>` | The local Windows account on the host that terminals log in as |

## Status

| Item | State |
|---|---|
| ERP floor PC connected to the share | **Done, 1 Dec 2026**: read, write, reconnect at login and a hidden login script all tested |
| Host on a fixed IP | **Stopgap**: set by hand on the host, inside the router's automatic range. A reservation (or an address outside the range) has been asked of IT |
| Steps below done by `Setup-Terminal.ps1` | **Checked, not yet done for you**: Setup (0.2, untested) now *tests* the share (port 445, read, write) and stops with the fix to try, but the saved login and drive mapping in Part 2 are still done by hand |
| Scripts run from the share, data written to it | **Written 1 Dec 2026, untested** (`README.md`, "What lives where"). The rules below are what that relies on |

## Part 1: prepare the host (once)

Use an **elevated** PowerShell window (right-click Start > Terminal (Admin); the title bar must start with **Administrator:**). An admin account in a normal window gets "Access is denied".

1. **Keep it awake**: `powercfg /change standby-timeout-ac 0` and `powercfg /change hibernate-timeout-ac 0`. See also `docs/DEPLOYMENT.md` (lid, active hours, wired network).
2. **Give it a fixed address.** Best: a DHCP reservation on the router for the host's network adapter. Otherwise a static IP set on the host, ideally **outside** the router's automatic range (an address inside it can later be handed to another device and both drop off). If the host moves from Wi-Fi to a cable, the reservation must be redone for the wired adapter, which has a different MAC address.
3. **Keep the shared folder out of anyone's profile** (not on a Desktop or in Documents): a top-level folder such as `C:\<folder>` survives profile clean-ups and OneDrive redirection.
4. **Make one share account, a standard user** (never an administrator, so a terminal can't control the host):
   ```powershell
   New-LocalUser -Name "<share account>" -Password (Read-Host "Password" -AsSecureString) -PasswordNeverExpires
   ```
   "Never expires" matters: an expired password silently breaks every terminal's saved login.
5. **Give it access at both gates.** Windows checks the share permission *and* the folder permission, and the stricter one wins:
   ```powershell
   Grant-SmbShareAccess -Name "<share>" -AccountName "<share account>" -AccessRight Change -Force
   icacls "C:\<folder>" /grant "<share account>:(OI)(CI)M"
   ```
   Check with `Get-SmbShareAccess -Name "<share>"` and `icacls "C:\<folder>"`.
6. **Find the share's real name** with `net share` (ignore the ones ending in `$`). The terminal path is `\\<host IP>\<share>`.

## Part 2: connect a terminal

**Easiest:** run the connect pack (`README.md`, "Connecting a PC to the shared folder"): made once on the host by `Make-ConnectPack.ps1`, then one double-click on each terminal does steps 1-3 below and asks for the password. The manual steps follow, and are the fallback when the pack can't be used.

All in a **normal** PowerShell window (not admin), signed in as the Windows user that the floor scripts run as. Drive mappings and saved logins belong to one Windows user.

1. **Can it reach the host?**
   ```powershell
   Test-NetConnection <host IP> -Port 445
   ```
   `TcpTestSucceeded : True` means file sharing gets through. Use the **IP**, not the name: a PC on another subnet may not be able to look the name up (the ERP floor PC can't).
2. **Save the login and map the drive:**
   ```powershell
   cmdkey /add:<host IP> /user:<host>\<share account> /pass
   net use <letter>: \\<host IP>\<share> /persistent:yes
   ```
   `/user:` takes `<host>\<share account>` even when the host is reached by IP. The password prompt shows nothing while typing; the Map network drive window (with its eye icon) is easier to check.
3. **Write test:**
   ```powershell
   $s = '\\<host IP>\<share>'
   "test" | Out-File "$s\_writetest.txt"; Get-Content "$s\_writetest.txt"; Remove-Item "$s\_writetest.txt"
   ```
   It must print `test`.
4. **Login test**: prove a hidden script reaches the share at login, before anyone opens anything (below). Restart, wait two minutes, and look for the heartbeat file on the host.
5. **Platform data folder**: the browser refuses drive roots, so the platform's data folder must be a **subfolder** of the share, not the mapped drive's root (`docs/DEPLOYMENT.md`).

### Login test script

`sharetest.ps1`, next to the floor scripts:

```powershell
$share = '\\<host IP>\<share>'
for ($i = 0; $i -lt 30 -and -not (Test-Path $share); $i++) { Start-Sleep 5 }   # wait up to 2.5 min for the network
$line = "$(Get-Date -Format s)  user=$env:USERNAME  waited=$($i*5)s  reachable=$(Test-Path $share)"
if (Test-Path $share) { $line | Add-Content (Join-Path $share "_heartbeat_$env:COMPUTERNAME.txt") }
else                  { $line | Add-Content "$env:TEMP\sharetest_failed.txt" }
```

`sharetest.vbs`, in the Startup folder (`shell:startup`). `Chr(34)` avoids doubled quotes, which are easy to break when copying:

```vbscript
Set sh = CreateObject("WScript.Shell")
q = Chr(34)
ps1 = "C:\<scripts folder>\sharetest.ps1"
sh.Run "powershell.exe -NoProfile -ExecutionPolicy Bypass -File " & q & ps1 & q, 0, False
```

A `.ps1` placed in Startup does **not** run; Windows opens it in Notepad. Delete both test files and the heartbeat file afterwards.

## Rules for scripts that use the share

- **Scripts run from here too.** Run them as `powershell -ExecutionPolicy Bypass -File "\\<host IP>\<share>\terminal-setup\..."`. `-ExecutionPolicy Bypass` matters: under the usual `RemoteSigned` policy Windows treats a script on a share reached by IP address as downloaded from the internet and refuses it. (If IT sets the policy by group policy, Bypass is overridden: then the scripts can't start from the share, and the PC falls back to its local last-known-good copy.)
- **Start-up items stay on the PC.** Anything Windows runs by itself at login lives in `LOCAL-DRIVE-ONLY\` and is copied to the PC's own drive, because the share isn't there yet at that moment.
- **Never freeze on a dead share.** A file call to an unreachable share can hang for a long time. Ask the host on port 445 first (1.5 seconds at most), as `lib\Fp-Common.ps1` does.
- **Write through the outbox** (a line goes to the PC first, then to the share), so a drop loses nothing.
- **Excel files on the share** open in Protected View if opened from Windows by IP address. Open them through Excel (the taskbar icon does) or ask IT to trust the share.

- **Use the full path** `\\<host IP>\<share>\...`, never the drive letter. A drive letter exists only in the signed-in user's own session; a scheduled task, another account or an elevated window won't see it.
- **Wait for the network at start** (the `for ... Start-Sleep` loop above). Wi-Fi can come up after login.
- **Keep the share path in one place** (a setting in the PC's settings file), so a new host address is a one-line change.

## Troubleshooting (all met on 1 Dec 2026)

| What you see | Cause | Fix |
|---|---|---|
| Map fails by name, works by IP | The terminal can't look up the host's name across networks | Use the IP, or add `<host IP>  <host>` to `C:\Windows\System32\drivers\etc\hosts` (admin Notepad) |
| Asks for a password although the share says **Everyone** | "Everyone" means anyone the host *knows*; the terminal's own user is unknown to the host | Log in as `<host>\<share account>` |
| "Access is denied" creating an account | The window isn't elevated (check: `([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole('Administrator')` prints `False`) | Reopen as administrator |
| `Cannot validate argument on parameter 'Password'` | `$pw` was set in another window, or cancelled | Use the one-line form with `Read-Host` inside the command |
| Password prompt seems to ignore typing | Password prompts hide everything | Type it and press Enter, or use `Read-Host -AsSecureString` |
| "The specified network password is not correct" | Usually a mistyped hidden password | Retype in the Map network drive window with the eye icon. If it still fails, read the host's log right after: `Get-WinEvent -FilterHashtable @{LogName='Security';Id=4625} -MaxEvents 1 \| Format-List Message` (Sub Status `0xC000006A` = wrong password, `0xC0000064` = unknown account) |
| "Multiple connections … more than one user name" (1219) | An older connection to the host with other credentials | `net use * /delete`, then map again |
| Logged in fine, writes are denied | Share permission is still **Everyone: Read** | `Grant-SmbShareAccess … Change`, then disconnect and reconnect |
| Write test denied *on the host* | `net use` without `/user:` connected as the host's own signed-in user, who only has Read through the share | Not a fault; test from the terminal. Check the prompt: which PC are you on? |
| Pasted output runs as commands | Right-click in PowerShell **pastes and runs** the clipboard | Copy with select + Enter; don't right-click in the window |
| Notepad shows random symbols in a Startup item | It's a shortcut (`.lnk`), not the script itself | Turn on file name extensions; use Properties > Open File Location |
| `Expected end of statement` from a `.vbs` | Curly quotes or broken doubled quotes on the `Run` line | Use the `Chr(34)` form above |
