# Backing up the shared data folder

The platform's data folder lives on a shared drive on one PC (the host). These scripts keep copies of it. Nothing here is part of the kernel; it is for whoever looks after the host PC.

| File | What it does |
|---|---|
| `backup-fp.ps1` | The real backup (version 4). Copies the shared folder into a dated folder on the host's disk (`C:\FPBackups\<date>_<time>`; the `scans` folder is left out), **split in two**: `DATA\` (everything people made: records, users, library, media, terminals, scanner and rack-logger files, settings) and `PLATFORM\` (the program: `launch.html`, `runtime\`, `updates\`, `packs\`, `docs\`, `host-tools\`, the install files). Anything not listed as platform counts as data, so nothing new is left out. It checks that the two together hold every file the shared folder holds. If an upload folder is set **and reachable**, it puts **two zips** there, `FormPlatform_<date>_DATA.zip` and `FormPlatform_<date>_PLATFORM.zip` (the off-site copy, via OneDrive to SharePoint). If the upload folder cannot be reached the local copy still stands, the run is marked a **warning**, and the next night tries again. Removes copies older than 30 days, writes each run to `backup-history.txt`, and writes `backup-status.json` (ok / warning / error, with file counts) in the backup folder. Exit code 0 ok, 2 warning, 1 failed. |
| `backup-settings.json` | **Your settings, kept next to the script and never replaced by an update:** `{ "Source": "C:\\BavarianApps", "Destination": "C:\\FPBackups", "UploadFolder": "<the OneDrive-synced folder, or empty>", "KeepDays": 30 }`. Every line is optional; `PlatformPaths` and `DataInsidePlatform` (lists, see the top of the script) change which paths count as platform. This file holds your own paths, so it is not in the repository or the zip. |
| `backup-test.bat` | A one-off test: copies the data folder under your user folder and says which step failed. Proves the copy works; it is on the same disk, so it is not a backup. |

## Set up (on the host PC)

1. Save `backup-fp.ps1` as `C:\Scripts\backup-fp.ps1`. If it was downloaded as `.txt`, turn on File Explorer > View > Show > File name extensions and rename it.
2. Create `C:\Scripts\backup-settings.json` (Notepad; it must be saved as `.json`, not `.txt`) with only the settings you need to change:
   - `Source`: the shared folder (default `C:\BavarianApps`).
   - `Destination`: where the dated copies go (default `C:\FPBackups`; a different disk is safer).
   - `UploadFolder`: a folder that OneDrive syncs to SharePoint, for the off-site zip. Leave it out or `""` to keep local copies only. Stray quote marks from "Copy as path" are removed by the script. Remember to write each backslash twice in JSON (`C:\\Users\\...`).
   Updating the script later never changes this file.
3. Run it once by hand from an **administrator** PowerShell window: `powershell -ExecutionPolicy Bypass -File C:\Scripts\backup-fp.ps1`. Then read the last lines of `backup-history.txt`: **Copy OK**, **Zip placed for upload**, **Done.**
4. Schedule it (administrator PowerShell, one line). Runs at 2 AM as the signed-in user:

   `schtasks /Create /SC DAILY /ST 02:00 /TN "FormPlatformBackup" /TR "powershell -ExecutionPolicy Bypass -File C:\Scripts\backup-fp.ps1"`

   To run as the system account (no one needs to be signed in) add `/RU SYSTEM`; some PCs refuse it ("Access is denied").
5. Test the schedule: `schtasks /Run /TN "FormPlatformBackup"`, then check `backup-history.txt` a minute later.

## Restore

**After the platform has been updated to a newer version, restore only the DATA.** The PLATFORM copy is the old program: put it back only to return to exactly that version.

**Easiest: in the editor, Admin > Health > Restore the whole share from a backup.** Choose the **DATA** folder inside the dated folder (for example `C:\FPBackups\2026-12-04_0200\DATA`), or the `..._DATA.zip` from SharePoint; do not choose the dated folder itself. It shows what differs and keeps a copy of anything it replaces. By hand, if the editor cannot start: stop using the platform, copy the contents of `DATA\` over the shared folder (`DATA\DataForms` into its `DataForms`, `DATA\terminal-data` into its `terminal-data`), and let each PC reconnect. To go back to an older program version as well, copy `PLATFORM\` over it the same way. Practise this once on a spare folder.

## Things to remember

- The host PC must be on and awake at the scheduled time, and (for the user-account task) signed in.
- A backup on the same disk does not protect against that disk failing; the SharePoint zip is the off-site copy.
- Power Automate cannot see the host's disk. It can watch the SharePoint folder (a flow that mails you when a new zip arrives, and one that mails you when none arrived in 24 hours).
## Extra folders (added 13 Dec 2026)

`backup-settings.json` may list folders outside the shared folder, for example the live platform folder and a private repository:

```
"ExtraSources": [
  { "Name": "FormPlatform", "Path": "C:\\FormPlatform", "ExcludeFiles": [ "C:\\FormPlatform\\config\\device-config.js" ] },
  { "Name": "QcLibrary", "Path": "C:\\path\\to\\private\\repo", "ExcludeDirs": [ "__pycache__" ] }
]
```

Each one is copied into its own folder of the dated copy and zipped as `FormPlatform_<date>_<Name>.zip` next to the DATA and PLATFORM zips. `Name` may use letters, digits, `_` and `-`. A missing folder or a failed copy gives a warning for that folder; everything else still runs. `ExcludeFiles` takes full paths. Leave device sign-in files (`device-config.js`) out: they hold a device password and the zips go to SharePoint.

The upload folder must be the one **OneDrive syncs** (its path contains `OneDrive - <company>`). A plain folder with a similar name under the user folder is not synced, and the zips never leave the PC. Check in File Explorer that the new zip shows the green tick.

## Keep times (13 Dec 2026)

"KeepDays" (default 30) is how long zips stay in the upload folder (SharePoint). "LocalKeepDays" (default 7) is how long the dated copies stay on this PC. The local copies are full copies, so a short local keep time saves disk; the zips in SharePoint are the longer history.
