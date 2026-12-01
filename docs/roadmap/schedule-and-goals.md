# Roadmap: Goals, the uniform schedule sheet, the schedule display, and the schedule builder later

Status: **Direction agreed (owner, 1 Dec 2026); details open. Nothing is built.** Generic: no company names, part numbers or plant geometry.

## What exists today

- The **Goal Tracker workbook** (a stop-gap) counts racks against goals that supervisors type on a Goals tab. Each goal has a **start date; the newest start date overrides the older ones.**
- **A goal is racks per week** (owner, 1 Dec 2026).
- The **schedule is a hand-typed spreadsheet with severe data inconsistency** (spellings, formats, missing values).
- The platform already has most of the pieces from the production pilot: a **`needs` structure** (kind: orders; fields line, profile, part, customer, colour, racks), the forms **needs**, **change need** and **needs board**, a **line board**, the **start-shift** form (who is on a line), duties and alerts for **late responsibilities**, and the part table (profiles).

## The plan

### 1. Goals in the platform (replaces the Goals tab)
- A **goals form** for supervisors: what the goal is for (a need, a line, a profile: to confirm), the **racks per week**, and a **start date**. An entry never overwrites an older one; **the goal in force on a date is the one with the latest start date on or before it** (the platform keeps changes as entries and reads "as of" a date, so the rule is natural).
- A **racks board**: racks made this week (from the ERP feed, `docs/roadmap/erp-rack-feed.md`) against the goal in force, per line once the line is known (`docs/roadmap/rack-line-assignment.md`).

### 2. The stopgap: one uniform schedule sheet
The schedule builder will eventually be built into the platform. Until then a **single standard Excel sheet** replaces the free-form spreadsheets, so the data is clean when it arrives:
- **One template, locked headers, one row per need** (week start, line, profile, colour, racks per week, order in the line's queue, a note). **Drop-down lists** for line, profile and colour, **generated from the platform's own tables** so the lists never drift; dates and quantities validated in the sheet.
- **Import into the platform** (Admin > Schedule import): the browser reads the `.xlsx` itself (it is a zip of XML; the platform already unzips files in the browser, no library) or a CSV, **checks every row** and reports each problem in plain words (unknown colour, line not recognised, quantity not a number) before anything is saved; good rows become needs and goals as entries, with history. A newer start date overrides an older one.
- A person (or a script, later, through the shared converter, `docs/roadmap/bridge-kits.md`) puts the file in front of the platform; **no one retypes it**.
- **To confirm:** the columns, and whether the Office PC can reach the shared folder.

### 3. The schedule display (the wall monitor in the QC lab)
A read-only wall display of the shared plant status. It shows, **in this order of importance** (owner's list):
1. **Active needs.**
2. **What each need is assigned to** (its line), if assigned.
3. **Progress to the goal** (racks made this week against the weekly goal).
4. **The next goal in line for each production line** (the next need in that line's queue).
5. **Who is on each line**, according to the terminal (the start-shift and sign-in records).
6. **Profile details** (the part table: pieces per rack, length, weight and so on) for what is running.
7. **Responsibilities that are late** (missed duties and open alerts, from the existing due and alert layers).
It needs a **wall display mode** (already on the UI "later" list): read-only, no sign-in and no keyboard, large type, refreshes by itself when the data changes, day or night, and full screen (the full-screen setting is built). A display shows only the data on its list, never records people can edit.

### 4. The schedule builder (later, in the platform)
A form and board in the Office for planning what each line makes and when (profile, colour, racks, start and end, by shift), producing the goals, the line queues and the display. **Planned runs also strengthen the rack-to-line suggestion** (`docs/roadmap/rack-line-assignment.md`).

## Data flow (for the site map)
Office: the schedule sheet (then the schedule builder), then needs and goals in the platform, then the schedule display in the QC lab, the line terminals and the racks board. Racks come from the ERP; who is on a line comes from the terminals.

## Open questions
1. **Goal's scope:** is the weekly goal per line, per profile, per need, or one overall? Does a need have its own weekly quantity, or is the goal a separate figure?
2. **A need:** is it the same thing as a customer order line? Can a need be split across lines? Is a line's queue strictly ordered?
3. **The week:** which day does it start, and does a week's goal carry over if it isn't met?
4. **The sheet's columns,** and what the Office needs in it. Who fills it, how often, and from what (the ERP, orders, a planner's judgement)?
5. **The Office PC:** can it reach the shared folder, or should the sheet be imported from Admin by someone?
6. **The display:** the layout (one screen or several panels), how many lines at once, what "next goal in line" shows when a line has none, and whether a person sees it signed in or not.

## Build order (proposed)
1. **The uniform sheet template and the import** (validation, plain error report), then needs and goals as entries.
2. **The goals form and the racks board** (needs the rack feed).
3. **The wall display mode,** then the schedule display itself from the parts above.
4. **The schedule builder** in the platform, if it is to live there.
