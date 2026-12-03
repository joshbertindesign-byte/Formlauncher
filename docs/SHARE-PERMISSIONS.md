# Share permissions (for IT): who may write what

**Decided by the owner, 3 Dec 2026.** Status: a request to IT, **not yet applied**. Derived from `share-manifest.json` (program versus data), so if the manifest changes, this table must too.

## The rule

- **Operator terminals** (floor PCs, quality control, the scan PC, the ERP PC) may **read everything** and **write only the data folders**. They can never change the program.
- **The admin terminal(s)** may also **write the program folders**, because installing a program update (Admin > Updates) writes them.
- **The host** (the always-on PC) is where the share lives: its own account owns it, and the host-mode jobs (backup, email, reports) run under a dedicated account described at the bottom.

## Folders

| Folder | What it is | Operator terminals | Admin terminal | Notes |
|---|---|---|---|---|
| `data\`, `library\`, `users\`, `sites\`, `media\`, `outbox\`, `status\`, `schedule\`, `launchers\`, and every root folder starting with `_` (for example `_terminals\`, `_stats\`, `_clock\`, `_changes\`, `_health\`) | Data | **Modify** (read, create, change, no delete of the folder itself) | Modify | New data folders appear at the root as features arrive; the rule is "starts with an underscore, or listed as data in the manifest" |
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
4. **Operator account: read the program, modify only the data folders.** Take away its broad grant, give it read on everything, then modify on each data folder listed in `share-manifest.json` (the share zip creates all of them empty):
   ```powershell
   $root = "C:\<folder>"
   icacls $root /remove:g "<share account>"
   icacls $root /grant "<share account>:(OI)(CI)RX"
   $data = 'data','library','users','sites','media','outbox','status','schedule','launchers','_terminals','_health','_stats','_clock','_changes','terminal-setup\registered'
   foreach ($d in $data) { icacls "$root\$d" /grant "<share account>:(OI)(CI)M" }
   ```
5. **Admin account: modify everything:**
   ```powershell
   icacls $root /grant "<admin share account>:(OI)(CI)M"
   ```
6. **Check:** `icacls $root` and `icacls "$root\runtime"` (the operator account should show only RX; the admin account M), and `Get-SmbShareAccess -Name "<share>"`.
7. **On the admin terminal:** it must connect with the admin account. Windows keeps **one login per host per session**, so first remove the old connection, then connect again:
   ```powershell
   net use <letter>: /delete
   cmdkey /delete:<host IP>
   cmdkey /add:<host IP> /user:<host>\<admin share account> /pass
   net use <letter>: \\<host IP>\<share> /persistent:yes
   ```
8. **Test from an operator terminal:** saving a form works; creating a file in `runtime\` is **refused**.

**A new data folder** (a later release adds one to the manifest) needs its permission set the same way as in step 4, because a normal account can no longer create it with rights. Until the host's setup program applies the manifest's data list by itself (planned: host setup, run as an administrator on the host after a program update), a release that adds a data folder says so, and the owner runs the one `icacls` line it gives. The share zip always creates every listed data folder empty.

## What could break, and how it shows

- A feature that writes into a program folder from an operator terminal would now fail. None is known (the platform writes updates only from Admin), but if Admin > Health or a form shows "access denied" after this change, send the message; it means a path should be data in the manifest.
- The first run after the change is the time to find that, on the test terminal.

## Host-mode account (later)

The host-mode jobs (backup, email sender, scheduled reports) run as the shell in host mode. They need **read** on everything and **modify** on data folders and the backup folder, and for the email sender the mail credentials, which are stored encrypted for that account on the host. Use a dedicated account (for example `fp-host`), not a person's account.
