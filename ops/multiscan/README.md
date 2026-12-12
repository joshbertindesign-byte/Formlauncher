# Multiscan (packaging for the platform)

One scan of several cut samples: each sample is separated, named from the profile library, compared with its drawing
and its spec items read. The program itself is developed in the ScanQC2 project (branch `multiscan`); this folder
only packages it so the Scanner PC kind can install it. Nothing here is compiled.

## What ships, and what does not

| File | What it is |
|---|---|
| `Multiscan-Server.ps1` | Small helper that serves the page on this PC only (localhost) and lets it use the Windows scanner interface. |
| `Multiscan.cmd` | Starts the helper in a minimised window; the helper opens the program window. |
| `index.html` | The program, built from the ScanQC2 sources **without** a library inside. |

The release carries no plant data: no part names, drawings, specs, weights or people. The profile library
(`library\outlines.json` and `library\parts.json`) is put on the PC by the Config step "Set up Multiscan", from a
folder the person doing the setup names. Until a library is there the page shows 0 profiles and says so.

## Rebuilding index.html

Source: ScanQC2, branch `multiscan`, folder `multiscan/` (this copy: commit 561a573, version 0.7).

    git -C <ScanQC2> archive --format=tar -o ms.tar multiscan multiscan      (then unpack)
    node multiscan/build-app.js multiscan/app-template.html multiscan/engine.js empty.json empty.json index.html

where both `empty.json` files contain just `{}`. Never build this copy with the real library files: the guard in
Make-Release only knows the words on the owner's private list.

## Server: what is read and what is written

Multiscan works from the server, through one quiet background task, `FP Multiscan Sync` (`tools\Sync-Multiscan.ps1`).
The helper and the page are unchanged; they keep reading and writing the local files, and the sync keeps those files in step.

| Direction | What | How |
|---|---|---|
| Read | Profile library -> `library\outlines.json` and `library\parts.json` | Cloud document `multiscan-library`. Downloaded only when it changed, both parts checked whole before either file is replaced. |
| Read | People list (names, shifts, lines; never PINs) -> `people\operators.json`, `people\config.json` | Function `fp_multiscan_people()`, refreshed every 10 minutes. |
| Write | Multiscan's own readings (`multiscan\scans\feed\samples-*.csv`, `scans-*.csv`) | Sent once each to the `scanner` bucket and the `scan_files` list, the same route the scanner uploader uses, so ScanQC sees them. Accounts that may not send (planner) skip this. |

| Read | Other PCs' reading files (scanner exports and Multiscan readings) -> `scans\remote` | Only on a PC with no scan copier (Setup then sets `feed=` to that folder). Files listed in `scan_files`, last 60 days on first run, then only new ones; this PC's own files are skipped. Needs an account that may read scanner files (hub, host, admin); a planner account skips it. |

If the server cannot be reached, the copies already on the PC keep working and the sync tries again a minute later.
Saved scans, references and pictures stay on the PC (too large, and nothing reads them elsewhere).

Not offered on Line terminals, Goal Tracker displays or Schedule displays (they have no Multiscan step and no access to any of this).
Offered on Scanner, Planner, Hub, Host and Backup host PCs.

### Publishing the library (host, by hand, whenever it changes)

    powershell -ExecutionPolicy Bypass -File Make-LibraryDoc.ps1 -Library <folder with outlines.json and parts.json> -Out C:\FormPlatform\data\GoalTracker\multiscan-library.json

The host publisher sends that file within a minute as the document `multiscan-library` (key added in `Publish-Docs.ps1`).
It holds plant drawings: it stays in the data folder and is never put in the repository or the release.

### One-time database change

`ops/supabase-draft/0017_multiscan.sql` (owner runs it in the Supabase SQL editor): lets the scanner account read that one document
and call `fp_multiscan_people()`. Until it is run, the sync logs "problem: Library ... (403)" and the PC keeps its local copy.
## What the Config step writes on the Scanner PC (inside the install folder, under `multiscan\`)

- `library\outlines.json`, `library\parts.json`: fetched from the server by the sync; the step's optional folder box only seeds a PC that is offline or before the library is published.
- `multiscan.ini`: `feed=` the scan copier's outbox (the CSV files the scanner software exports), `people=` the synced people folder, optional `alias=`.
- A desktop icon "Multiscan" that runs `Multiscan.cmd`.
- Scans, saved results and Multiscan's own readings live in `multiscan\scans\`; updates never touch that folder, the library or the ini.

## Shared scans (saved scans visible on other terminals)

Owner decision 12 Dec 2026: saved scans are too big for the server and live in a separate, **writable** SharePoint library for scans
(`Library-Scans`; the main Library stays read-only), next to the evidence data. Each PC syncs that library with OneDrive.
The step's "Shared scans folder" box takes the synced folder on that PC. Setup then makes `multiscan\scans\saved` a junction
(folder shortcut, no admin rights) to `<shared>\saved`, so the page and helper are unchanged and every terminal sees the same saved scans.
Scans already saved on the PC are copied across (never overwriting) and the old folder is kept beside it as `saved.before-share`.
Repeating the step with the box empty keeps the junction; naming another folder re-points it (only the shortcut is removed, never files).
Limits: a scan shows on another PC only after OneDrive has synced it; pictures and `references.json` stay local (one shared file would be overwritten by whichever PC saves last).
The library, its permissions and the sync on each PC are the owner's to create; until then the box stays empty.

## Known limits (as of the 0.7 build)

- No real scan has been made through it yet (the Canon on the host was offline; the Epson on the scan PC was never tried).
- On a PC with a scan copier (the Scanner PC) the history comes from that PC's own outbox, which is complete; on others it comes from the server copy in scans\remote. A planner account cannot read scanner files, so its history stays empty.
- The scan copier's file names follow ops/scan-copier/CONTRACT.md (samples-<day>-<stamp>.csv, scans-...), which is what the helper reads; checked on paper only, no real file seen yet.
- Part-name aliases between the library and the scanner software (`alias=`) are plant details; they are typed in the step, never shipped.
