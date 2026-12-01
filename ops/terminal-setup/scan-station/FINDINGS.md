# Findings: the scan station, its database and its files

What was learned about the profile scanner PC from the owner's design handoff and a verified run of the export script on 25 Nov 2026. Part numbers, scanner names and plant file paths are left out on purpose. Counts are rounded.

## The database

- A local **Access database** (an older Jet format), about **180 MB** (far below the 2 GB limit). Dated copies of the file sit beside it: ignore them. It is read through the Access ODBC driver already on the PC, in **64-bit PowerShell**.
- Tables:
  | Table | Rows | What it holds |
  |---|---|---|
  | `Samples` | about 1.1 million | One row per **measurement**: part, tool, time, actual, nominal, delta, pass or fail, upper and lower limit |
  | `SamplesInfo` | about 55,000 | One row per **scan** (and per variant): part, time, scanner, a number called `Actual`, a free-text comment |
  | `Standards` | about 34 | One row per **part**, with a single tool; nominal, tolerances, a variant list (`SubPart`), running figures, a long note |
  | `StandardsInfo` | 1 | A single settings row |
  | `Options` | about 34 | Per part: which devices are used (scanner, scale, colorimeter, caliper, camera) |
- **Per-tool specs (nominal and limits) are not stored in `Standards`.** They appear only on each measurement row in `Samples`, so "spec records" are derived from the measurements (the first and last time a nominal and limits were seen).

## Data quality and volume

- Real scans start in **late 2023**. About thirty placeholder rows carry the date **2001-01-01** and must be skipped. There are **no weekend scans**.
- A weekday is **60 to 230 scans** (about 120 after variant duplicates are removed), roughly **2,400 measurement rows a day**. One scanner did about 97% of the last 30 days.
- **Every timestamp is the scan PC's local time, to the second, with no time zone.** The hour that repeats when clocks go back each autumn is ambiguous.
- **No serial or lot number exists anywhere in the database.** A scan is identified only by part and time. The comment is free text (a line code, a hand reading, a time, initials) and about **74% of scans have one**.
- **Variants:** part names with a suffix are alternative alignments listed per part in `Standards.SubPart`, with `Default` as the base. Of about 3,300 variant rows in 14 days, about 2,650 matched a base row exactly (same tool, same time, same value) and none differed in value; the other 620 had no base row, so dropping variants would lose data.
- **A row counts in pass-rate figures only when it is Pass or Fail.** `Invalid` rows (actual exactly 0: the software found no feature) and `Saved` rows (four overlay tools, all values 0, only on one part's two variants) must stay out of pass rates.
- The software's **delta** can differ from `actual - nominal` by about 0.001 (it computes it from a more precise reading than it stores): keep the software's delta.
- **Limits are absolute lower and upper values**, not plus and minus. Pass and Fail agreed with the limits in every one of 6,230 rows checked.
- Two scanner names (`+++` and `Change default...`) are placeholders: blank them.

## The export script (version 1, verified)

- Copies the database to a temporary file, reads only the copy, writes CSVs (`EXPORT-CONTRACT.md`).
- **Run twice on the real database.** First run: about 47,000 measurement rows read, about 43,000 written, about 4,400 duplicate variant rows skipped, about 2,200 scan rows, 36 files, **48 seconds**. The same row count exists in the database for the period. Second run (incremental, starting one day before the last time exported): about 2,600 read, 2,400 written, 200 skipped, 134 scans, 4 files, **2 seconds**. Two sample files had no duplicate IDs, no blank numbers and nothing over 5 decimals.
- Keeps `last-export.json`, `heartbeat.json` and `export.log` in a `_state` folder and updates the state only after the files are written. Exit code 1 on failure.
- **Run the saved script file with Task Scheduler, not by pasting it:** the cleanup step only works inside a script file. Command: `powershell.exe -NoProfile -ExecutionPolicy Bypass -File <path to script>`. Turn on "run as soon as possible after a missed start".

## Files beside the database

- **Scan images and companions:** one folder holds one **PNG** and one **companion file** (`.tls`) per scan. Name pattern: `{part name} {M-d-yyyy} {H,m,s}.png` (no zero padding), for example a scan at 11:05:26 on 25 Nov 2026 is `<part> 11-25-2026 11,5,26.png`. About **54,000 PNGs (5.5 GB, about 100 KB each, 45 to 167 KB)** and about **66,000 companion files (1.35 GB, about 12 KB each)**.
- The PNG is written about **one minute after** the scan time, so the overlap window picks up images that did not exist at the previous run.
- **The PNG shows** a raw flatbed scan: a white outline of the profile cross-section on black, with no overlay, deltas or markings, positioned differently on every scan.
- **The companion file is a proprietary binary file** with a version header. It stores the measurement tools applied to that scan (edges, fixtures, blobs, distances, groups, the measurements, overlay markers), the path of the part's overlay image, and apparently the tool positions as pixel coordinates. It is **not decoded and must be copied as-is.** There are about 12,000 more companion files than PNGs, close to the number of variant rows: **guess (unverified):** each variant has its own companion file and shares the base scan's image.
- **Nominal overlays:** about **55 small PNGs** (1.5 KB to 220 KB, about 1.6 MB in all), one per part or gauge; names do not map one to one onto database part names, and some contain commas, spaces or dashes: copy them with their **exact names**. Each companion file stores the full path of the overlay it used.
- The software's own folder also holds **tool sets** (master tool definitions, probably), **calibration** (probably the pixel scale), a **tolerances text file** (not yet read), a database-paths file, a config file, and **licence key files that must never be copied or shared**. A folder of 11 per-scan JSON summaries from one afternoon repeats what the database holds and is not used.
- **Not verified:** whether afternoon hours use 24-hour or 12-hour numbers in the file names; whether every scan has an image. A check script was provided and has not been run.

## What the overlay is (for later image work)

The overlay seen in the scanning software is **calculated on demand** from three stored things: the scan image, the part's nominal overlay image, and an alignment from the scan's own edges and fixtures (kept inside the companion file). It is not stored as a picture. A scan is about 1,450 by 2,000 pixels across a page, so a tolerance of 0.005 inch is under one pixel: image processing cannot decide pass or fail, which is why the first useful steps are a thumbnail beside the numbers and pins on the nominal outline coloured by the recorded result. Nothing here should be built now; the point of copying files unchanged is to keep what that work would need.

## Network

- The scan station is on the **same network as the host PC** that holds the platform's shared folder (owner, 25 Nov 2026). The ERP floor PC is on another subnet but reaches the share by IP address (`../FINDINGS.md`, `../SHARE-ACCESS.md`).
