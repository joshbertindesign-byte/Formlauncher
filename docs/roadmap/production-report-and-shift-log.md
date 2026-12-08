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
| Which dies ran (A, B, C) and the page layout | the needs in that run, each with a die feed (A, B or C); layout is built from the feeds in use | no, once the die feed is on the need (see Owner answers) |
| W/S yes or no, strands, colour | profile settings and W/S catalogue; the need's own strip/cap choice | no |
| Average lbs per foot | typed by the operator from the scale | yes |
| Racks made per die per hour, total racks, starting and ending rack count, starting and ending pieces | ERP racks matched to the need by part, length and colour, grouped by first-scan time; pieces = racks x pieces per rack | no |
| Run rate | racks (or pieces) per running hour, worked out | no |
| Crew, operator, shift start and end, who came on | **shift log** (below) | yes, one tap with a name or PIN |
| Caliper present at coming on and leaving | shift log | yes, yes/no |
| Hourly status (idle/down, start up, running, scrapping) | typed hourly, never pre-filled; the form shows a live feed of racks made for the run beside it | yes |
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

## Owner's answers (8 Dec 2026)

- **A, B and C are the die feeds on a line, in order** (the physical positions), not the needs' priority. So the needs need a way to say which feed a die runs on (a "die feed" choice, A, B or C, on each need of a run). The report layout is then built from which feeds are in use: one, A and B, A and C, or A, B and C.
- **Average lbs per foot is entered by the operator from the scale.** It is a typed number on the shift or hourly form, not derived.
- **Hourly status is never pre-filled.** The operator picks the status each hour. The form instead shows a **live feed of the racks being made** for the run (from the ERP racks matched to the run's needs), beside the hourly entry, so the operator sees what the line has produced while choosing.
- **"L3" is not special.** Line 3 can run 3 dies and someone made a form just for it. The generator ignores the sheet name and builds from the feeds in use.
- **Two weights per die (the 812 sheet) is just the number of cuts.** 812 can run up to three dies, each cut in two, so each die has two pieces to weigh (A-1, A-2 and so on). It follows from the need's existing "cuts" setting: weight columns per die = cuts of that need (1 or 2). No special case, no per-part setting, and any other part run with two cuts gets two weights too.

## Where the 812 sheet shows two weights per die (answered)

In the workbook, sheet `L3 A-B-C 812`: the weight check header row reads A-1, A-2, B-1, B-2, C-1, C-2 (six columns). The same sheet also has the run rate row twice (A, B, C on two rows). The other sheets (`L3 A-B-C`, `A-B`, `A-C L3`) have one weight column per die (A, B, C). The sheet gives no reason for it. Likely guesses, none confirmed: the 812 part is a two-piece or two-strand profile weighed in two parts; or two weights are taken per die per hour for this part.

## Owner's answers, round 2 (8 Dec 2026): decisions

1. **Weight out of range: warn.** Limits per part (min and max per piece); no limits set means no warning.
2. **Shifts are a data type** (a "run" kind) so their names and times can be adjusted without a developer; day and night are the first two entries (6:00 to 18:00 and 18:00 to 6:00 are the starting values).
3. **Counts.** The **ending count** is the pieces an operator has left at the end of the shift for the next rack; they must count and enter it. The **starting count adopts the last shift's ending count**: the form asks the operator to accept it. If they refuse, or the line is changed over to a new need, the orphaned pieces are recorded as a **partial rack** in an inventory item (part, length, colour, pieces, line, when, why).
4. **Trainees are designated by their ID number**; badging in marks the shift automatically.
5. **Supervisor sign-off only on a discrepancy** that QC would otherwise not allow (a failed check or an out-of-range weight). Otherwise no sign-off.
6. **Build the shift log and the hourly checks together.**
7. **Die order is assumed: first A, then B, then C**, in the order of the needs in the run. Nothing is added to the needs form.
## Still open

1. Weight limits: does the form need to warn when a weight is out of range, and where do the limits come from?
2. Crew times: day 6:00 to 18:00 and night 18:00 to 6:00? Any other shift?
3. Starting and ending rack count: racks already made on the order before the shift and after it, or a counter on the line?
4. Training sheet: does a trainee's shift need its own marking in the shift log?
5. Supervisor sign-off: a name and PIN per hour, or once per shift?
6. Which first: the shift log with its on-screen report, or the hourly checks?
7. The die feed on the needs: added to the needs form as a choice (A, B, C) per need, or set only when the run is started on the floor?
