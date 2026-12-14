# Multiscan (packaging for the platform)

One scan of several cut samples: each sample is separated, named from the profile library, compared with its drawing
and its spec items read. The program itself is developed in the ScanQC2 project (branch `multiscan`); this folder
only packages it so the Scanner PC kind can install it. Nothing here is compiled.

## What ships, and what does not

| File | What it is |
|---|---|
| `Multiscan-Server.ps1` | Small helper that serves the page on this PC only (localhost) and lets it use the Windows scanner interface. |
| `ScanWatch.cmd` | Starts the helper in a minimised window (when scanning is set up on this PC) and opens the Scan Watch window, `pages\scanwatch.html`, where this program is the tab "New scan". |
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
- `multiscan.ini`: `feed=` the scan copier's outbox (the CSV files the scanner software exports), `people=` the synced people folder, optional `alias=`, optional `area=` (how much of the glass to scan, inches from the top-left corner, for example `area=6.54x9.01`; without it the whole glass is scanned, which takes longer). A line you add yourself is kept by updates. Since 0.1.64 the Scan button normally starts the scanner's own program (`scanprogram=`, chosen in the page from a list of Start menu entries, or `direct` for the old way where the helper drives the scanner through Windows) and picks up the newest picture that program saves into `scanfolder=` (default `multiscan\scans\inbox`); the page writes both lines. `area=` only applies to `direct`. Each picked-up picture is noted in `multiscan\scans\scan-log.txt`. A helper started while an older one is still running closes the older one and takes over.
- A desktop icon "Scan Watch" that runs `ScanWatch.cmd`.
- Scans, saved results and Multiscan's own readings live in `multiscan\scans\`; updates never touch that folder, the library or the ini.

## Known limits (as of the 0.7 build)

- No real scan has been made through it yet (the Canon on the host was offline; the Epson on the scan PC was never tried).
- On a PC with a scan copier (the Scanner PC) the history comes from that PC's own outbox, which is complete; on others it comes from the server copy in scans\remote. A planner account cannot read scanner files, so its history stays empty.
- The scan copier's file names follow ops/scan-copier/CONTRACT.md (samples-<day>-<stamp>.csv, scans-...), which is what the helper reads; checked on paper only, no real file seen yet.
- Part-name aliases between the library and the scanner software (`alias=`) are plant details; they are typed in the step, never shipped.
