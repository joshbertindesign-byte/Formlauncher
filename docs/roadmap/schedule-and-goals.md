# Roadmap: Goals, the uniform schedule sheet, the schedule display, and the schedule builder later

Status: **Direction agreed and refined (owner, 1 Dec 2026): needs carry the quantity and the separate goal is retired. Details open. Nothing is built.** Generic: no company names, part numbers or plant geometry.

## What exists today

- The **Goal Tracker workbook** (a stop-gap) counts racks against goals that supervisors type on a Goals tab. Each goal has a **start date; the newest start date overrides the older ones.**
- **A goal is a rack count, first per line, then per profile and colour** (owner, 1 Dec 2026). **The owner wants to retire the separate goal**: see the decisions below.
- The **schedule is a hand-typed spreadsheet with severe data inconsistency** (spellings, formats, missing values).
- The platform already has most of the pieces from the production pilot: a **`needs` structure** (kind: orders; fields line, profile, part, customer, colour, racks), the forms **needs**, **change need** and **needs board**, a **line board**, the **start-shift** form (who is on a line), duties and alerts for **late responsibilities**, and the part table (profiles).

## The plan

### 1. Needs carry the quantity; the separate goal is retired (decided 1 Dec 2026)
- A **need** is a quantity of racks of a profile and colour for a week. It is **theoretically based on a customer order, but it is something someone schedules by hand with orders in mind**: the platform does not link it to order records.
- A need may carry a **suggested line**. **Otherwise the supervisors dictate the assignment on Monday, when the lines go live.**
- **A need can be split across lines** (a share of its racks to each). The line **queue need not be in order**.
- **The week starts on Monday.** **The plant manager fills in the schedule once a week and sometimes edits it mid-week** (an edit is a new entry on the same need, so the history shows what changed and when).
- There is **no separate goals form or start-date override**: progress is racks made against the **need** (and, summed, against the week). The Goal Tracker's start-date rule goes away with the goal.
- A **racks board**: racks made this week (from the ERP feed, `docs/roadmap/erp-rack-feed.md`) against each need, per line once the line is known (`docs/roadmap/rack-line-assignment.md`).

### 2. The stopgap: one uniform schedule sheet
The schedule builder will eventually be built into the platform. Until then a **single standard Excel sheet** replaces the free-form spreadsheets, so the data is clean when it arrives:
- **One template, locked headers, one row per need** (a stable **need ID**, week start (a Monday), profile, colour, **racks**, an optional **suggested line**, a note). **Re-importing the same sheet updates a need by its ID instead of duplicating it**, so the plant manager's mid-week edits arrive as changes with their history. **Drop-down lists** for line, profile and colour, **generated from the platform's own tables** so the lists never drift; dates and quantities validated in the sheet.
- **Import into the platform** (Admin > Schedule import): the browser reads the `.xlsx` itself (it is a zip of XML; the platform already unzips files in the browser, no library) or a CSV, **checks every row** and reports each problem in plain words (unknown colour, line not recognised, quantity not a number) before anything is saved; good rows become needs as entries, with history. The **assignment of a need to lines** (and the split of its racks) is done by the supervisors in the platform on Monday, on the needs board.
- A person (or a script, later, through the shared converter, `docs/roadmap/bridge-kits.md`) puts the file in front of the platform; **no one retypes it**.
- **To confirm:** the columns, and whether the Office PC can reach the shared folder.

### 3. The schedule display (the wall monitor in the QC lab)
A read-only wall display of the shared plant status. It shows, **in this order of importance** (owner's list):
1. **Active needs.**
2. **What each need is assigned to** (its line), if assigned.
3. **Progress to the goal** (racks made this week against the weekly goal).
4. **The next need for each production line.** The queue need not be in order, so "next" needs a rule (open question 2); **when a line has none the display says "No next need"** (owner).
5. **Who is on each line**, according to the terminal (the start-shift and sign-in records).
6. **Profile details** (the part table: pieces per rack, length, weight and so on) for what is running.
7. **Responsibilities that are late** (missed duties and open alerts, from the existing due and alert layers).
It needs a **wall display mode** (already on the UI "later" list): read-only, no sign-in and no keyboard, large type, refreshes by itself when the data changes, day or night, and full screen (the full-screen setting is built). A display shows only the data on its list, never records people can edit.

### 4. The schedule builder (later, in the platform)
A form and board in the Office for planning what each line makes and when (profile, colour, racks, start and end, by shift), producing the goals, the line queues and the display. **Planned runs also strengthen the rack-to-line suggestion** (`docs/roadmap/rack-line-assignment.md`).

## Data flow (for the site map)
Office: the schedule sheet (then the schedule builder), then needs and goals in the platform, then the schedule display in the QC lab, the line terminals and the racks board. Racks come from the ERP; who is on a line comes from the terminals.

## Decisions on needs and racks (owner, 1 Dec 2026)

3. **A rack counts against the earliest matching open need** (same profile and colour). Proposed detail, to confirm: prefer needs allocated to the rack's line that still have share left, then any open need for that profile and colour; "earliest" is the need entered first.
4. **Mid-week edits:** racks already made **stay**; only the target changes.
5. **Two things are logged for the manager in a weekly report:**
   - **Orphaned racks:** racks made beyond the new or updated needs, or that match no open need.
   - **Under-met needs that disappeared:** a need that was removed (or cut below what was already made) before it was met, with how many racks were made against it.
   An unmet need does **not carry over by itself** (interpretation of the owner's answer, to confirm): it appears in the report, and the manager decides whether to schedule it again.

### The weekly report for the plant manager (proposed contents)
Racks per line and per need against the target; **orphaned racks** (with profile, colour, line and time); **removed or cut needs that were under-met**; needs unmet at week end; racks whose line was never confirmed; edits made mid-week (what changed, when, by whom). A board and a printable report in the platform; mailing it comes with the email sender.

## Open questions
0. **Confirm:** an unmet need does not carry over by itself (it is reported), and the counting detail in decision 3.
1. **Goal's scope:** is the weekly goal per line, per profile, per need, or one overall? Does a need have its own weekly quantity, or is the goal a separate figure?
2. **A need:** is it the same thing as a customer order line? Can a need be split across lines? Is a line's queue strictly ordered?
3. **The week:** which day does it start, and does a week's goal carry over if it isn't met?
4. **The sheet's columns,** and what the Office needs in it. Who fills it, how often, and from what (the ERP, orders, a planner's judgement)?
5. **The Office PC:** can it reach the shared folder, or should the sheet be imported from Admin by someone?
6. **The display:** the layout (one screen or several panels), how many lines at once, and whether a person sees it signed in or not.

## Build order (proposed)
1. **The uniform sheet template and the import** (validation, plain error report, update by need ID), then needs as entries.
2. **The needs board with assignment and split on Monday, and the racks board** (needs the rack feed).
3. **The wall display mode,** then the schedule display itself from the parts above.
4. **The schedule builder** in the platform, if it is to live there.
