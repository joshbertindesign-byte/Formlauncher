# Production report and shift log: derive the paper report (8 Dec 2026)

Status: **Plan for the owner to mark. Nothing is built.** Source: the owner's current paper report workbook ("NEW production report 2025": nine sheets). Owner's direction: the several line-layout sheets can now be **derived from the needs and goals**; the other thing to track is **when operators start and end their shifts**.

## What the paper report is

One sheet per run per shift (a 12-hour crew, day or night). Sheets in the workbook: `Reg` (one die), `A-B`, `A-C L3`, `L3 A-B-C`, `L3 A-B-C 812`, a second `L3 A-B-C`, `Training`, plus two empty ones. They differ only in how many dies ran together (A, B, C) and, for part 812, two weight columns per die. That difference is exactly what the needs already say (the line's order holds up to 3 dies).

Content of every sheet:

| Block | Fields on the paper |
|---|---|
| Header | date, line, crew (day or night), part number, average lbs per foot, colour, source (virgin or regrind), length, pieces per rack, operator |
| Caliper sign-off | operator confirms the caliper is present when coming on and when leaving the line; "op on shift and off"; "op coming on" |
| Hourly grid (13 hourly columns, 6:00 to 6:00) | run rate; status each hour (idle/down, start up, running, scrapping); colour check; length check; weight check; gauge check; supervisor sign-off. With several dies, run rate, weight and supervisor sign-off are per die (A, B, C; 812 has two weights per die) |
| Counts | starting and ending rack count, starting and ending pieces (per die), total racks, average run rate, total running hours, starting and ending machine hours |
| Label | a printed production label is stuck on the sheet |
| Weatherstripping | yes or no, number of strands, colour (white or gray), size |

## Where each value comes from (proposal)

| Value | Source | Typed by a person? |
|---|---|---|
| Date, line, part, length, colour, pieces per rack, source (virgin or regrind), CPVC, cap | the needs (run = a line's order) and the ERP profile list | no |
| Which dies ran (A, B, C) and the page layout | the needs in that run: one die per need; layout is built from the count | no, but see question 1 |
| W/S yes or no, strands, colour | profile settings and W/S catalogue; the need's own strip/cap choice | no |
| Average lbs per foot | not in our data today (may be in the ERP) | see question 2 |
| Racks made per die per hour, total racks, starting and ending rack count, starting and ending pieces | ERP racks matched to the need by part, length and colour, grouped by first-scan time; pieces = racks x pieces per rack | no |
| Run rate | racks (or pieces) per running hour, worked out | no |
| Crew, operator, shift start and end, who came on | **shift log** (below) | yes, one tap with a name or PIN |
| Caliper present at coming on and leaving | shift log | yes, yes/no |
| Hourly status (idle/down, start up, running, scrapping) | typed hourly; the page may pre-fill "Running" for an hour in which racks were made | yes |
| Colour, length, weight, gauge checks and supervisor sign-off | hourly check form | yes (weight is a number per die) |
| Starting and ending machine hours | the machine's own meter | yes |
| Total running hours | from the hourly statuses (or from machine hours) | no |

So the person on the line enters only what a machine cannot know: who, when, the hourly status and checks, the machine hours. Everything else is derived and printed on the report.

## Data sets (use the proposal in `form-builder-inventory.md`, sections H and I)

| Data set | Template | Written by | Fields |
|---|---|---|---|
| **Shift log** | Runs | the Start shift and End shift forms | line, crew (day or night), operator, started, ended, caliper present on coming on (yes/no), caliper present on leaving (yes/no), machine hours start and end, handed over to (operator) |
| **Hourly checks** | Records | the Hourly check form (one entry per die per hour) | shift (link), hour, die, status, colour check, length check, weight (per die; two for 812), gauge check, supervisor who signed |
| Needs, ERP racks, profile list, profile settings | existing | see I | read to derive the report |

The Start and End shift forms each save into two data sets in one save (shift log and the sign-in), and the Hourly check form saves one entry per die into Hourly checks: this is the "several data sets in one save" rule.

## The shift tracking the owner asked for

- Start shift: pick the line, crew, tap your name (or scan an operator tag, see `docs/parked/operator-barcode-tags.md`), answer "caliper present?", enter the machine hours. Saves a shift-log entry with the start time.
- End shift: the same screen closes the entry: end time, caliper present on leaving, ending machine hours, optionally "handed over to".
- One open shift per line and operator at a time; a second start closes the first with a note, so a forgotten end never blocks the next shift.
- Reports and the Goal Tracker can then show who was on a line and for how long (hours on shift per operator and line, shifts with no end recorded).

## The derived report page

- A page like the Weekly Schedule: pick line and date (and crew), it finds the shift log and the run's needs, and lays out the sheet: header, one block per die, the hourly grid filled with the derived rack counts and the checks typed on the floor, the counts and the W/S block.
- Prints on one letter page, landscape, like the paper sheet. No "affix label" box: the rack labels are already data.
- One layout generator replaces the six sheets: 1, 2 or 3 dies; a per-part option for 2 weight columns (812).

## Open questions for the owner

1. **Die letters.** Are A, B and C simply the needs of one line's order in priority order, or does the needs form need a "die" field? (The needs today carry line, priority and cuts, but no die letter.)
2. **Average lbs per foot.** Where does it come from today: a number printed on the part's run sheet, the ERP, or the operator weighing? Can it become a field on the profile settings page?
3. **Weights.** Is the weight check a number (and what limits), or a pass or fail tick? Why does 812 have two weights per die?
4. **Hourly status.** Is typing it every hour acceptable on the terminal, or should "Running" be pre-filled whenever racks were made and the operator only changes the exceptions?
5. **Crew and hours.** Day crew 6:00 to 18:00 and night 18:00 to 6:00? Are there other shift times?
6. **Starting and ending rack count.** Is this the count of racks already made for the order before the shift and after it, or a counter on the line?
7. **What is "L3"?** Line 3 appears in sheet names; does it differ beyond having three dies?
8. **Training sheet.** Is it the same form for trainees, or does a trainee's shift need its own marking in the shift log?
9. **Who signs off.** Is the supervisor sign-off a name plus PIN per hour, or once per shift?
10. **Order of work.** Start with the shift log and its on-screen report, or with the hourly checks?
