# Scan export contract

What the export script writes and what the platform's converter must read. Version 1. This is the one place the two agree; change it here first.

## Files written

One pair per **data day** and run, in an output folder:

- `samples-{date}-{runstamp}.csv` (measurements)
- `scans-{date}-{runstamp}.csv` (scans)

UTF-8 **without** a byte-order mark. Written under a temporary name and **renamed when complete** (send only complete files). Numbers rounded to **5 decimals**; line breaks inside comments become `/`.

## Columns

**Measurements:** `rowId`, `scanId`, `part`, `variant`, `tool`, `timestamp`, `actual`, `nominal`, `delta`, `lowerLimit`, `upperLimit`, `passFail`, `countInStats`.

**Scans:** `scanId`, `part`, `variant`, `timestamp`, `scanner`, `infoActual`, `comment`.

## Keys

- `rowId` is `<part name with variant>|<tool name>|<timestamp>` (ISO time to the second), using the original part name (variant included). All existing measurement rows are unique on it (checked in the database).
- `scanId` is `<base part>|<timestamp>`. A scan is identified only by part and time.

## Rules the converter must follow

1. **Ignore a `rowId` already seen.** Runs overlap on purpose (each starts one day before the last time exported), so rows repeat in later files.
2. **A repeated scan** (same `scanId`) whose comment changed later arrives with different text: the version from the **newest file wins** (recorded as a correction entry).
3. **Variants:** the export splits the part into `part` and `variant`, keeps every variant row, and skips only variant rows that exactly duplicate a base row (same tool, same time, same value).
4. `countInStats` is **1 only for Pass and Fail.** `Invalid` and `Saved` rows are 0 and stay out of pass-rate figures.
5. Keep the software's `delta` as given.
6. Limits are **absolute** lower and upper values.
7. The scanner placeholders (`+++`, `Change default...`) are already blanked by the export. Comments are free text, imported raw (a line code may be read out of them by a pattern in the feed's mapping, best-effort).
8. Timestamps are the scan PC's **local time with no time zone**.

## How the platform will use it (`docs/roadmap/scan-import.md`)

- **One platform entry per scan**, carrying its measurements as a list inside it, plus the scan's part, variant, scanner, scan time (as a value, not the entry time), comment, the manifest entry (image and companion file names and sizes) and the import batch. The raw CSVs stay as read-only files for reports.
- A shared converter writes the entry lines (as its own terminal), with the optional tamper-chain hash, and a test on GitHub runs it on made-up CSVs and has the platform read the output.
- Health checks: no scan data for yesterday, export silent (the heartbeat), rows with `countInStats` 0, Pass or Fail that disagrees with the limits.

## State and heartbeat

`_state/last-export.json` (the newest time exported), `_state/heartbeat.json` (`status` of `ok` or `error`, the row counts, the newest time seen) and `export.log`. The heartbeat convention is shared by every feed (`docs/roadmap/bridge-kits.md`).

## Scan files and overlays (not yet scripted)

- Copy a PNG and its companion file only for scans in the export window, and only if the destination does not already have that file with the same size. **Never rename on copy.** Keep a small manifest (CSV) per run: `scanId`, PNG file name and size, companion file name and size, copied or not.
- Start from **1 Nov 2026** (about 18 working days, roughly 2,200 images and 230 MB). Older history is deliberately left out; the old image archive stays where it is.
- The overlays (about 55 small PNGs) are re-sent only when new or changed.
