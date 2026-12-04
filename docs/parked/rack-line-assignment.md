> **PARKED (3 Dec 2026): not a plan.** Kept for reference only. No long-term roadmap until the one-terminal trial has run; the only plan is docs/roadmap/rescope-first-terminal.md. Features come back only when the trial needs them.

# Roadmap: Which line made a rack (assigning a line to each ERP rack)

Status: **Option A is accepted for now (owner, 1 Dec 2026: "for now it is acceptable") and alternatives are still being explored. Nothing is built.** Generic: no company names, part numbers or plant geometry.

## The problem

Racks reach the platform from the ERP (`docs/roadmap/erp-rack-feed.md`): serial, profile, colour, time, ERP article. **The ERP does not say which line made the rack.** Today operators type Line, Shift and Operator into the Goal Tracker workbook after each rack appears. The workbook is a stop-gap; the platform replaces it, and shift and operator come from **who is on shift at the line**. Everything therefore depends on knowing the **line**: it gives the shift, the operator, the run, and so traceability and racks-per-line reports.

## Option A (provisional): suggest the line from the runs in progress, confirm with one tap

- The app compares the rack's profile and colour with what each line is running (the open run on each line, from the platform's shift and run records).
- A list of new racks at End staging shows each rack with its **suggested line**. The operator **confirms with one tap**, or **picks the line** when two lines run the same profile and colour.
- Shift and operator then fill in from that line's current shift; the rack is tied to its run.
- **Needs:** runs recorded accurately at the lines (start, changeover, end), a list of new racks somewhere operators look. **Burden:** one tap per rack. **Weak when:** two lines run the same profile and colour at once; runs are not recorded; the rack leaves the line well after the run changed.

## Alternatives to compare (brainstorm, not decisions)

| # | Idea | Operator effort | Accuracy | Where it breaks |
|---|---|---|---|---|
| B | **Put the line into a field the ERP already keeps.** The warehouse lists have a **Description** column. If the label-creation step lets the operator type or pick something that ends up there (a line number), the logger reads it with the rack. | One field at label time (replaces typing it later in the workbook) | Exact, if people fill it in | Depends on what the ERP's label screen allows; unfilled or mistyped values |
| C | **Time-window matching.** A rack made at time T belongs to the line whose run for that profile and colour was open shortly before T (allowing for the walk to End staging). No tap unless ambiguous. | None normally | Good when runs are clean and two lines rarely run the same product | Concurrent runs of the same product; gaps in the run records |
| D | **Capability table.** Each profile normally runs on certain lines only; a table narrows the candidates, and A or C picks among those. | None (a table kept once) | Raises A and C a lot, cheaply | The table goes stale; a profile run on an unusual line |
| E | **Scan a line card first.** A QR card per line at End staging: scan the line's card, then the rack label; the platform ties the rack to the line just scanned (within some minutes). | One extra scan per batch of racks from one line | Exact when done | The ERP PC's scanner types into whatever window is focused (the ERP); a second input path is needed; forgotten scans |
| F | **Hand-off record at the line.** When product leaves a line for End staging, a one-tap "bundle sent" at the line terminal records line, run and time; racks at End staging are matched to bundles first-in first-out by profile and colour. | A tap at the line per hand-off | High | Brings back a step at the line; FIFO breaks when bundles are mixed |
| G | **Paper slip travels with the product.** The line attaches a slip (line, run); End staging reads it when building the rack. | A slip per hand-off | Exact when present | Paper that gets lost; still a tap at End staging |
| H | **Accept "unassigned".** Report racks per profile per day without a line; assign a line only when it can be inferred; trace to the run only for those. | None | Honest but incomplete | Racks-per-line and traceability reports have holes |
| I | **Counts from the line.** If a line has a counter, a production count per run could bound which racks came from it. | None | Medium | Needs data from the lines; probably not available |

**When the schedule builder exists** (`docs/roadmap/schedule-and-goals.md`), the **planned run** for each line (what profile and colour it is scheduled to make, and when) is another, better source than a table: it supplies the capability and the intended assignment with no one maintaining a separate list, which strengthens options A, C and D.

**The needs themselves are a source too** (owner, 1 Dec 2026): each Monday the supervisors assign the week's needs to lines (a need may carry a suggested line and may be split across lines). That says which lines are expected to make which profile and colour this week, which narrows the candidates for a rack with no table to keep, and strengthens options A, C and D.

Ideas to **combine** are likely better than any one: for example D + C with A as the confirmation for the ambiguous cases, and B if the ERP allows it.

## How to decide with data, not opinion

- **The Goal Tracker workbook already holds the answer for past racks:** each Entry row has profile, colour, time **and the Line an operator typed**. Exported (with scrambled values, kept out of the repository), it lets us **back-test** options C and D offline: how often is a profile and colour on more than one line at once, and how often would each rule have picked the line the operators recorded?
- **Find out what the ERP's label screen allows** (free text? a lot or description field? a choice list?) and **what fills the Description column** in the warehouse lists. This decides whether option B is possible.
- **Are racks ever made from product of two lines?** If never, one line per rack is a safe rule.

## Open questions

1. Which alternatives to explore first (suggested: B, then C with D, with A as the fallback).
2. The Entry sheet history (scrambled) and the answers about the ERP label screen.
3. Where the list of new racks lives (a board at End staging, or the QC terminal).
4. How runs are recorded in the production pack (start, changeover, end), since A, C and F all lean on them.
