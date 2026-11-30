# <Kit name>: <one line: what it moves, from where, to where>

Version: <kit version> · Writes platform entry format: <v> · Works on Windows PowerShell 5.1

## What this does
<Two or three plain sentences. What it reads, what it writes into the shared data folder, how often. What it never does (it never changes, moves or deletes anything on this PC).>

## What you need before you start
- This PC is <the scan station / the ERP PC>, and you can sign in to it as an administrator.
- The shared data folder is reachable from this PC (try opening it in File Explorer).
- A feed account for the shared folder (ask whoever looks after the host). It needs write access only to <folders>.
- IT knows a scheduled task is being added to this PC.

## Install (about 10 minutes)
1. Copy this whole folder to <a folder on this PC, for example `C:\Bridges\<name>`>.
2. Open that folder, copy `config.example.json` to `config.json`, and open `config.json` in Notepad. Fill in the lines marked CHANGE: <list each value and where to find it>.
3. **Test first.** Right-click `Test.ps1` and choose Run with PowerShell. It reads the sample data and shows what it would write. It must say TEST OK.
4. Right-click `Install.ps1`, Run with PowerShell (as administrator). It asks for the feed account's password and stores it safely. It then creates the scheduled task.
5. Run the task once now (Task Scheduler, find "<task name>", Run). Wait a minute.

## Check it works
- The data folder now has <what appears, with the path>.
- `_state\heartbeat.json` in this folder says "status": "ok" and a recent time.
- In the platform, Admin shows <what>.

## If something is wrong
| What you see | What it means | What to do |
|---|---|---|
| `heartbeat.json` says "error" | <...> | <...> |
| Nothing new in the data folder | <...> | <...> |
| <...> | <...> | <...> |

## Change a setting later
Edit `config.json`, then run `Test.ps1` again. You do not need to reinstall unless the schedule or the account changes.

## Uninstall
Run `Uninstall.ps1` as administrator. It removes the scheduled task and the stored password. It leaves the data folder and this folder alone.

## What is site-specific
Everything in `config.json` (and `mapping.json`, if the export differs). Nothing else in this folder needs changing for another site.
