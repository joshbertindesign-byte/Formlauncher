> **PARKED (3 Dec 2026): not a plan.** Kept for reference only. No long-term roadmap until the one-terminal trial has run; the only plan is docs/roadmap/rescope-first-terminal.md. Features come back only when the trial needs them.

# Roadmap: Rack records from the ERP (rewritten around the rack logger's findings)

Status: **Direction clear, details open (30 Nov to 1 Dec 2026). Not built in the platform.** Generic: no company names, part numbers, warehouse names or plant geometry. **Rewritten 1 Dec 2026** after another session built and ran the rack logger on the ERP floor PC (`ops/terminal-setup/rack-logger/`, findings in `ops/terminal-setup/FINDINGS.md`); the first version of this page assumed an ERP-written CSV and a label-based rack ID, which the findings show is not how the ERP works.

## What changed

The ERP terminal collecting the label data means **racks no longer have to be created at a platform terminal as well**: one creation, in the ERP. How the platform learns of a rack is now clear.

## Facts (from the rack logger and the owner)

1. **The rack tag's QR code and barcode do not hold the rack's serial number**: they hold a record pointer into the ERP's database. So a scanner cannot give the platform the rack ID from the tag.
2. **The floor workflow:** the operator creates and prints the label at End staging, then **scans it on the ERP's "Warehouse move objects" screen**, which moves the rack into the Production warehouse. **The rack gets its serial number when it enters the warehouse**, and the only place that number shows is the warehouse's list in Warehouse Management.
3. **The rack logger reads that list** (a hidden second copy of the ERP, through Windows accessibility, read-only) every few seconds and writes each new rack to the **Goal Tracker workbook** (Entry sheet: serial, profile, colour, time, ERP article) and to a history CSV. The profile and colour come from tables in the workbook. **Line, shift, operator and comments are filled in by the operator in the workbook**; **Doomed comes only from the ERP** (the column is locked). The logger also reads the **Finished Goods** list and writes any rack that arrives there without ever showing in Production to a health log.
4. **Only some profiles are weighed**, and for those the ERP generates a nominal weight. The ERP uses a **presumed piece count per rack**; it is not on the label.
5. **Network:** the ERP floor PC stays on its own subnet but reaches the shared folder by the host's IP address (`ops/terminal-setup/SHARE-ACCESS.md`, 1 Dec 2026). So **what the logger produces can go straight to the shared folder.**
6. The "CSV" the owner described (the ERP's data "read and uploaded into a CSV") is the logger's history CSV.

## What the platform should do with it

- **The rack's ID is the ERP serial number** (from the warehouse list), not the label. Repeated rows are ignored by serial; a rack that disappears, is doomed or moves is a correction or status entry (the platform supports both).
- **A feed, not a form.** A script (the rack logger itself, or a step after it) writes one platform entry per new rack into the shared folder as a terminal of its own, to the written entry format, through the shared converter (`docs/roadmap/bridge-kits.md`); a GitHub test proves the platform reads what it writes. No importer page. Until then the logger's history CSV on the share is a safe copy of the same facts.
- **Presumed values are marked presumed:** the piece count and, for weighed profiles, the nominal weight come from the platform's own part table and are shown as "presumed", never as counted; a warning if they differ from what the ERP uses.
- **The Goal Tracker is a stop-gap (owner, 1 Dec 2026).** The workbook is replaced by **a form and a board in the app**. Racks arrive from the ERP feed; **the shift and the operator come from who is on shift at the line** (the platform's shift and sign-in records: the start-shift form today, badge sign-in later, `docs/roadmap/terminal-setup.md`). Until the app replaces it, the logger keeps feeding the workbook and the platform reads the same racks from the logger's history CSV; nothing in the platform reads the workbook's typed columns.
- **Which line made a rack** is the one thing the ERP does not say. Proposed: the app **suggests the line from the runs in progress** (the rack's profile and colour against what each line is running; automatic when only one line runs it) and shows the new racks on a list at End staging where the operator **confirms with one tap, or picks the line when two lines run the same profile**. Shift and operator then fill in from that line's current shift, and the rack is tied to its run for traceability. (Alternatives: a line on the label; a tap at the line.)
- **Doomed** and the **Finished Goods cross-check** flow into the platform's status and health checks the same way.
- The rack form at the line terminals goes from the production pack (or becomes a small "correct a rack" form). **Partial racks and changeovers stay**: they are a line event, not a label or warehouse event.

## Open questions

- **Which line made the rack:** is "suggest from the runs in progress, confirm with one tap" acceptable? Where does the list of new racks live (a board at End staging, or on the QC terminal)?
- **What the Goal Tracker does** (owner, 1 Dec 2026): it **counts racks against goals** that supervisors enter on its Goals tab, each with a **start date, the newest start date overriding the older ones**. Eventually the goals **flow from the schedule builder** (`docs/roadmap/schedule-and-goals.md`). The app's racks board must show racks against the goal in force for the date, and the goals form must keep the start-date rule. Still to confirm: anything else people rely on (charts, the Lists tab).
- **Where the logger's output goes first:** its history CSV on the share, platform entry lines directly, or both.
- **Re-scans, voids and moves:** how a rack that is re-scanned, returned or moved to another warehouse shows in the warehouse lists, and what the logger writes then.
- **Does a rack change after it appears** (reweighed, rejected, moved to partial racks), and where is that recorded?
- **The part table:** the platform's pieces per rack and nominal weights must match the ERP's; who keeps them in step?
- **Colour spellings:** the ERP spells a colour several ways in article codes (for example three spellings of white); the platform's mapping must normalise them (`FINDINGS.md`).

## Build order (proposed)

1. Settle the line confirmation and what else the Goal Tracker holds, and where the logger's output goes first.
2. The shared converter and a per-feed column mapping; a GitHub test with synthetic rows.
3. The rack feed into the platform's `racks` structure, with the presumed piece count and weight from the part table.
4. **The Goal Tracker replacement:** a form for new racks (line confirmation, shift and operator from the line's shift) and a board of racks against goals; then retire the workbook. Update the production pack: remove or reduce the line rack form; keep partial racks and changeover.
5. Health checks: "no rack logged for N hours", "rack in Finished Goods never in Production", "rack with an unknown profile".
