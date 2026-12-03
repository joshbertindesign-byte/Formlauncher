# fp-scan-copy 0.3: contract

What other software (the terminal-setup program, the C# shell, a monitor) may rely on. Names of plants, shares and
passwords are never in this repository; they live in `fp-scan-copy.ini` on the terminal.

## Command line
| Option | What it does |
|---|---|
| (none) / `--dry-run` | Reports what would be copied. Changes nothing. |
| `--init` | Records the baseline (now). Needed once before `--copy` / `--watch`. Running it again changes nothing. |
| `--copy` | One pass: copies new scanner files, writes the status. |
| `--watch` | Loop: a pass every `interval_seconds`, delivers waiting CSVs, runs the export every `export_interval_minutes`. |
| `--export` | One real export (also delivers the CSVs). |
| `--export-test` | Export from `export_start` into `export-test\`; no state, no ledger, nothing delivered. |
| `--status` | Prints ONE JSON document and nothing else. |
| `--compare A B` | Compares two folders of CSVs. |

## Exit codes
`0` fine. `1` problems (some file failed, a conflict, or `--status` found something to look at). `2` not set up or bad
settings (no baseline, no `dest`, source missing, bad `export_start`). `3` another copy is already running.
`4` the share is unreachable (nothing lost; files wait).

## Single instance
`--copy`, `--watch` and `--export` take a named mutex `Global\FpScanCopy_<hash of the state folder>` (falls back to
`Local\...` if Global is refused). A second copy exits with code 3.

## Settings (`fp-scan-copy.ini`, `key=value`, `;` starts a comment)
`source`, `dest`, `state`, `extensions` (default `png,tls`), `stable_seconds` (60), `interval_seconds` (60),
`mdb`, `csv_dest` (default = `dest`), `export_start` (a date; leave out to switch the export off),
`export_interval_minutes` (15), `overlap_days` (1), `round_digits` (5), `file_columns` (1).

## State folder (`state=`, default `%LOCALAPPDATA%\FpScanCopy`), always run as the same Windows user
| File | Content |
|---|---|
| `baseline.txt` | One number: the baseline time (Windows file time). Never edited by the program once written. |
| `copied.txt` | One line per scanner file already copied (relative path, size, time). |
| `last-export.json` | `{"lastTimestamp": "yyyy-mm-ddThh:mm:ss", "lastRun": "..."}`. The export reads from `max(export_start, lastTimestamp - overlap_days)`. |
| `exported-rows.txt` | The ledger: one line per exported row, `key<TAB>16 hex digits` (a hash of the exact CSV row). Key is `S|<rowId>` or `C|<scanId>`. Keys older than (read-from day minus 1) are dropped. |
| `heartbeat.json` | Export status: `time`, `status` (`ok`/`error`), `message`, `readFrom`, `sampleRowsRead`, `sampleRowsWritten`, `alreadyExportedSkipped`, `duplicateVariantRowsSkipped`, `scanRowsWritten`, `filesWritten`, `lastTimestamp`. |
| `copier-status.json` | Scanner-copy status: `version`, `time`, `status` (`ok`/`warning`/`error`), `shareReachable`, `copied`, `failed`, `conflicts`, `waitingTooNew`, `lastCopyAt`, `message`. Rewritten after every pass. |
| `csv-outbox\` | CSVs written but not yet delivered. |
| `log.txt` | Plain-language log. |

## Share layout
`dest\` gets the scanner files (same relative paths as the source). `csv_dest\` gets the CSVs, and
`csv_dest\_state\heartbeat.json` and `csv_dest\_state\scanner-copy.json` (best effort copies of the two status files).
A scanner file is written as `NAME.part`, size-checked, renamed. A same-name different-size file already on the share is
a conflict: left alone, reported once per run.

## CSV rules
One file per data day: `samples-<day>-<yyyymmdd-hhmmss>.csv` and `scans-<day>-<stamp>.csv`. Every field quoted, CRLF.
- samples header: `rowId, scanId, part, variant, tool, timestamp, actual, nominal, delta, lowerLimit, upperLimit, passFail, countInStats`
- scans header: `scanId, part, variant, timestamp, scanner, infoActual, comment, imageFile, tlsFile` (last two omitted when `file_columns=0`)
- `rowId = part|tool|timestamp` (part and variant as in the database); `scanId = part|timestamp`. Link samples to scans by `scanId`.
- variants: a part name matching `^(.+?)\s+(Dat\w+)$` (case-insensitive) is base + variant; a variant row is dropped only when its Actual is within 0.00001 of the base row.
- numbers rounded to `round_digits` (half to even), trailing zeros trimmed, blank when null. `countInStats` is 1 only for Pass/Fail.
- scanner `+++` and `Change default...` are blank; comments: line breaks become ` / `.
- `imageFile` / `tlsFile` = `<full part name> <M-d-yyyy> <H,m,s>.png` / `.tls` (no zero padding): the scanner's own file names for that scan, in `dest`.
- A row is written only if its key is new or its row hash changed since it was exported. Consumers must still treat repeated keys as "latest wins".

## `--status` JSON
`version`, `running`, `setupDone`, `scannerCopy` (the status file or null), `scannerCopyAgeMinutes`, `export` (the
heartbeat or null), `exportAgeMinutes`, `csvFilesWaiting`, `problems` (list of plain sentences). Exit 0 healthy, 1 look at
`problems`, 2 not set up. "Healthy" means: running, copier status ok and fresh (under 10 minutes), export ok and fresh
(under 3 intervals + 5 minutes), no CSVs waiting.

## Not covered by tests (Windows only, verified by running on a terminal)
The ODBC reading, share sign-in, UNC paths, and the real named mutex. The pure export logic and the copy logic are tested
on Linux (`test/export-core-test.c`, `test/copier-test.sh`).
