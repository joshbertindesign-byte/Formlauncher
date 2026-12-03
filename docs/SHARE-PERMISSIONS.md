# Share permissions (for IT): who may write what

**Decided by the owner, 3 Dec 2026.** Status: a request to IT, **not yet applied**. Derived from `share-manifest.json` (program versus data), so if the manifest changes, this table must too.

## The rule

- **Operator terminals** (floor PCs, quality control, the scan PC, the ERP PC) may **read everything** and **write only the data folders**. They can never change the program.
- **The admin terminal(s)** may also **write the program folders**, because installing a program update (Admin > Updates) writes them.
- **The host** (the always-on PC) is where the share lives: its own account owns it, and the host-mode jobs (backup, email, reports) run under a dedicated account described at the bottom.

## Folders

| Folder | What it is | Operator terminals | Admin terminal | Notes |
|---|---|---|---|---|
| `data\`, `library\`, `users\`, `sites\`, `media\`, `outbox\`, `status\`, `schedule\`, `launchers\`, `inbox\`, `scans\`, and every root folder starting with `_` (for example `_terminals\`, `_stats\`, `_clock\`, `_changes\`, `_health\`) | Data | **Modify** (read, create, change, no delete of the folder itself) | Modify | New data folders appear at the root as features arrive; the rule is "starts with an underscore, or listed as data in the manifest" |
| `terminal-setup\registered\` | Each PC's record | Modify | Modify | Data inside a program folder |
| `runtime\`, `updates\`, `shell\`, `webview2\`, `packs\`, `launch.html`, `FormPlatform.exe` | Program | **Read only** | **Modify** | The change the owner asked for |
| `terminal-setup\`, `host-tools\`, `docs\`, `READ ME FIRST.txt`, `SHARE-VERSION.json`, `share-manifest.json` | Program (kit and documents) | Read only | Modify | |

Notes:
- **Modify**, not Full control: the account must not be able to change permissions.
- Set permissions on the **share and on the folders' NTFS security**; the stricter of the two applies.
- A terminal's share account today is one account on every terminal (`terminal-setup\SHARE-ACCESS.md`). Giving the admin terminal different rights means the admin terminal uses a **different share account** from the operator terminals (for example `fp-terminal` and `fp-admin`). That is the one thing setup cannot do for you.
- After changing permissions, check from an operator terminal that **creating a file in `runtime\` is refused** and that **saving a form still works**. The setup program does this check for the PC it is run on (it tries to create a temporary file in `runtime\` and in `data\`, then removes it) and reports plainly if an operator PC can still write the program.

## How to do it on the host (owner or IT, once)

Use an **elevated** PowerShell window on the host (right-click Start > Terminal (Admin); the title bar must start with **Administrator:**). Placeholders: `<folder>` is the share's folder on the host, `<share>` its share name, `<share account>` the account the terminals use today, `<admin share account>` the new one. No real names or passwords go in this document. Do it when nobody is working, and **try the test terminal first**.

1. **Back up the current permissions** (so you can undo everything below):
   ```powershell
   icacls "C:\<folder>" /save "$env:USERPROFILE\fp-acl-backup.txt" /t
   ```
   To undo later: `icacls "C:\" /restore "$env:USERPROFILE\fp-acl-backup.txt"`.
2. **Make the admin account** (a standard user, never an administrator, same rule as the terminal account):
   ```powershell
   New-LocalUser -Name "<admin share account>" -Password (Read-Host "Password" -AsSecureString) -PasswordNeverExpires
   ```
3. **Share level: the new admin account gets Change too.** There are only **two accounts in total**: `<share account>` (the one every terminal already uses; you made it earlier, so it already has Change) and `<admin share account>` (the new one from step 2, for the admin terminal only). The folder permissions below do the fine work, and the stricter of the two gates wins:
   ```powershell
   Grant-SmbShareAccess -Name "<share>" -AccountName "<admin share account>" -AccessRight Change -Force
   ```
   Nothing to do for `<share account>` here; it was set up before.
4. **First find your two folders.** The share's **top folder** (what the share points at, `<top>`) may hold more than the platform. The **platform folder** (`<platform>`) is the one that contains `runtime`, `data`, `library` and `users`: it is the folder chosen in "Choose data folder", and it can be one level below the top. Find it:
   ```powershell
   Get-ChildItem "<top>" -Directory -Recurse -Depth 2 | Where-Object { $_.Name -in 'runtime','library' } | Select-Object -ExpandProperty FullName
   ```
   Everything below uses `$top` and `$root` (the platform folder). **Do not run anything on `$top` that removes the operator account's write access before you have given it back where it is needed** (see the next step); other folders next to the platform (for example scanner or terminal data) may be written by the terminals too.
5. **Operator account: read the program, modify only the data folders.** In the platform folder, give modify to every folder except the program ones (this also covers data folders not listed here), create any listed data folder that is missing, then give modify back on any other folder under `$top` that terminals write to (for example scanner output):
   ```powershell
   $top  = "C:\<top>"
   $root = "C:\<top>\<platform>"
   icacls $top /remove:g "<share account>"
   icacls $top /grant "<share account>:(OI)(CI)RX"
   foreach ($d in 'data','library','users','sites','media','outbox','status','schedule','launchers','inbox','scans','_terminals','_health','_stats','_clock','_changes') {
     if (-not (Test-Path "$root\$d")) { New-Item -ItemType Directory -Path "$root\$d" | Out-Null }
   }
   $program = 'runtime','updates','packs','terminal-setup','host-tools','docs','shell','webview2'
   Get-ChildItem $root -Directory | Where-Object { $_.Name -notin $program } | ForEach-Object { icacls $_.FullName /grant "<share account>:(OI)(CI)M" }
   if (-not (Test-Path "$root\terminal-setup\registered")) { New-Item -ItemType Directory -Path "$root\terminal-setup\registered" | Out-Null }
   icacls "$root\terminal-setup\registered" /grant "<share account>:(OI)(CI)M"
   # other folders under $top that terminals write to (name them; example: scanner output)
   # icacls "$top\<folder>" /grant "<share account>:(OI)(CI)M"
   ```
   Note that `icacls $top /remove:g` removes the account's write access to **every** folder under `$top` at once, which is why the last line matters: any sibling folder a terminal writes to must be given modify again, or it will say "access denied".
7. **Admin account: modify everything under the top folder:**
   ```powershell
   icacls $top /grant "<admin share account>:(OI)(CI)M"
   ```
8. **Check:** `icacls $root` and `icacls "$root\runtime"` (the operator account should show only RX; the admin account M), and `Get-SmbShareAccess -Name "<share>"`.
9. **On the admin terminal:** it must connect with the admin account. Windows keeps **one login per host per session**, so first remove the old connection, then connect again:
   ```powershell
   net use <letter>: /delete
   cmdkey /delete:<host IP>
   cmdkey /add:<host IP> /user:<host>\<admin share account> /pass
   net use <letter>: \\<host IP>\<share> /persistent:yes
   ```
10. **Test from an operator terminal:** saving a form works; creating a file in `runtime\` is **refused**.

**A new data folder** (a later release adds one to the manifest) needs its permission set the same way as in step 4, because a normal account can no longer create it with rights. Until the host's setup program applies the manifest's data list by itself (planned: host setup, run as an administrator on the host after a program update), a release that adds a data folder says so, and the owner runs the one `icacls` line it gives. The share zip always creates every listed data folder empty.

## What could break, and how it shows

- A feature that writes into a program folder from an operator terminal would now fail. None is known (the platform writes updates only from Admin), but if Admin > Health or a form shows "access denied" after this change, send the message; it means a path should be data in the manifest.
- The first run after the change is the time to find that, on the test terminal.

## Host-mode account (later)

The host-mode jobs (backup, email sender, scheduled reports) run as the shell in host mode. They need **read** on everything and **modify** on data folders and the backup folder, and for the email sender the mail credentials, which are stored encrypted for that account on the host. Use a dedicated account (for example `fp-host`), not a person's account.
