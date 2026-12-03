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

## What could break, and how it shows

- A feature that writes into a program folder from an operator terminal would now fail. None is known (the platform writes updates only from Admin), but if Admin > Health or a form shows "access denied" after this change, send the message; it means a path should be data in the manifest.
- The first run after the change is the time to find that, on the test terminal.

## Host-mode account (later)

The host-mode jobs (backup, email sender, scheduled reports) run as the shell in host mode. They need **read** on everything and **modify** on data folders and the backup folder, and for the email sender the mail credentials, which are stored encrypted for that account on the host. Use a dedicated account (for example `fp-host`), not a person's account.
