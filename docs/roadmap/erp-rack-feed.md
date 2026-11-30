# Roadmap: Rack records from the ERP label step

Status: **Proposed (owner's news and answers, 30 Nov 2026; the line link and the CSV layout are open). Not built.** Generic: no company names, part numbers or plant geometry.

## What changed

The ERP terminal collects and feeds the label data when rack labels are created, so **racks no longer have to be created at a platform terminal as well.** One creation, in the ERP, instead of two.

## Facts (from the owner)

1. The ERP label data is **read and uploaded into a CSV**. It is not on the shared drive yet; moving it there is "a very simple fix".
2. A label carries **very little: the part, the colour and the length.** It does **not** carry a piece count. The ERP presumes a **standard piece count per rack** and uses it anyway.
3. A rack is **labelled at End staging**: the label is printed, then **scanned at the ERP terminal**. That scan is the rack-created event.
4. **Only some profiles are weighed.** For those, the ERP generates a **nominal weight**.
5. Whether line terminals still need any rack entry: not decided (the first pass says no).

## What the platform does with it

- **The rack's source changes** from a form at the line terminals to a **feed**: a script on the ERP PC (or on the host) reads the CSV and writes platform records (one `racks` entry per scan) into the shared folder as a terminal of its own (for example `ERP`), the same way as the scan import (`docs/roadmap/scan-import.md`): no importer page, the record format as a written contract, a test on GitHub that runs the converter on sample CSVs and has the platform read the output.
- **One shared, tested converter for every CSV feed** (the scan data and the ERP racks), each with its own small column-mapping file, so the entry format lives in one place and cannot drift.
- **The rack ID is the label's ID**, so the production report, trace and partial-rack records keep one number for a rack. Repeated rows (a re-read file, a re-scan) are ignored by rack ID; a re-scan or void is a correction entry (the platform already supports corrections).
- **Presumed values are marked as presumed.** The piece count and, for weighed profiles, the nominal weight are looked up from the platform's own part table (which already holds pieces per rack and a nominal weight) and shown as "presumed", never as counted. If the ERP's standard and the platform's table disagree, the platform shows a warning.
- **The rack form at the line terminals** is removed from the production pack, or becomes a small "correct a rack" form. Partial racks and changeovers stay: they are a line event, not a label event.

## The gap: which line (and which run) made the rack?

The old line-terminal form told the platform the line and the run. The ERP scan happens at End staging and says nothing about the line. Without a link the platform cannot say how many racks a line made in a shift, or tie a rack to its production run. Options:

1. **Put the line on the label** (in its number or text), so the CSV carries it. Cleanest, if the ERP can.
2. **Match by part, colour and length against the runs in progress.** Automatic when only one line is running that part; ambiguous (flagged for a person) when two are.
3. **A tiny tap at the line** ("rack made") only to count racks per run; no data entry. Brings back a form at the line.

**Open:** which option; whether the ERP can add the line to the label.

## Open questions

- The CSV's **columns, timestamp and encoding**, one file per day or one growing file; whether a rack is ever **re-scanned, reprinted or voided**, and what the CSV shows then.
- Does a rack **change after the label** (reweighed, rejected, moved to partial racks), and where is that recorded?
- **Where the host PC sits** in the plant (for the data-flow map).
- Do any reports need racks **per line or per run** (that decides how much the line link matters)?

## Build order (proposed)

1. Settle the line link and the CSV layout.
2. The shared CSV-to-entries converter, with a per-feed column mapping, and a GitHub test with synthetic CSVs.
3. The `racks` feed from the ERP CSV, and the presumed piece count and weight from the part table.
4. Update the production pack: remove or reduce the line rack form; keep partial racks and changeover.
5. Health checks: "no rack scanned for N hours", "rack with no matching part".
