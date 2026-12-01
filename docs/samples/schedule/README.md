# Schedule samples (the stop-gap schedule sheet)

The schedule is a stop-gap until the schedule builder exists in the platform (`docs/roadmap/schedule-and-goals.md`). These files are what the later import (Admin > Schedule import) is built against. **Both are kept here at the owner's request (1 Dec 2026).**

| File | What it is |
|---|---|
| `current-schedule-sample.xlsx` | **The schedule as it is typed today** (the owner's "safe copy", one week): a free-text grid, one row per line by weekday, a priority column and a notes row. It is the messy real input the import must cope with, or reject with a plain message. **Sanitized by Claude on 1 Dec 2026**: the author and last-editor names in the file properties, a first name in the notes row (now "maintenance is on call"), the printer settings and the SharePoint library metadata were removed; nothing else in the cells or layout was changed. |
| `uniform-sheet-draft-v4.xlsx` | **The draft of the uniform sheet** (draft v4): one row per need, with drop-down lists, a worked-out Need ID and check, and a printable week grid. Racks are the week's total; regrind or virgin is a source; weather stripping is its own choice. The lists hold the values from the one old week supplied and the owner's answers; in the real version they are generated from the platform. |
| `build_uniform_sheet.py` | Rebuilds the draft (`python3 build_uniform_sheet.py` writes `uniform-sheet-draft-v4.xlsx`; needs `openpyxl`). Change the lists and rows here, not in the workbook. |

## Where the sheet lives (decided 1 Dec 2026)

- **In the platform's data folder, in its own folder: `<data folder>\schedule\Production_Schedule.xlsx`** (for example `DataForms\schedule\`). It must be **inside the data folder the browser was given**: a file one level up (the top of the share) opens in Excel but the app can never read it. One file with a fixed name, replaced each week (the app keeps the history as entries when it imports).
- **Edited in desktop Excel** on the plant manager's PC through a shortcut to the file on the mapped share (Send to > Desktop, create shortcut). Excel locks the file, so one person edits at a time; it leaves a `~$` lock file while open. Keep the name and the `.xlsx` type.
- **Read by the app** with an **Import button in Admin** first (it shows the row problems to a person); automatic import on change is a later option. The app reads the input cells' values itself (an `.xlsx` is a zip of XML; the platform already unzips in the browser, no library). It retries if the file is mid-save.

## Rules for whoever builds the import

- **Tests use synthetic data**, not these files (production data stays out of tests; see `CLAUDE.md`). These are references for the shape of the input.
- The sheet's formulas (Need ID, check, the grid text) are for people; the import reads the **input cells** and recomputes.
- Needs are updated by **Need ID** on re-import, so a mid-week edit changes the same need with its history.
