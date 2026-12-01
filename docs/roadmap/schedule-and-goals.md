# Roadmap: Goals now, the schedule builder later

Status: **Proposed (owner, 1 Dec 2026). Nothing is built.** Generic: no company names, part numbers or plant geometry.

## What exists today (Goal Tracker workbook, a stop-gap)

- The Goal Tracker **counts racks against goals** that supervisors type on a Goals tab.
- Each goal has a **start date, and the newest start date overrides the older ones** (so a goal stays in force until a newer one takes over).
- The goals are typed by hand. **Eventually they flow from the schedule builder.**

## The plan

### 1. Goals in the platform (replaces the Goals tab)
- A **goals form** for supervisors: what is being counted (to confirm: per line, per profile, per shift, or per day), the target, and a **start date**. An entry never overwrites an older one; **the goal in force on a date is the one with the latest start date on or before it** (the platform already keeps changes as entries and reads "as of" a date, so this is natural).
- A **racks board**: racks made so far (from the ERP feed, `docs/roadmap/erp-rack-feed.md`) against the goal in force, per line and shift once the line is known (`docs/roadmap/rack-line-assignment.md`).
- Goals stay a form that supervisors can edit even after the schedule builder exists (an override, with a reason).

### 2. The schedule builder (later)
- **A tool, used in the Office,** that plans what each line makes and when (profile, colour, quantity, start and end, by shift). On the site map: **the schedule comes from the Office and is shown on the schedule display in the QC lab.**
- **What it feeds:** the **goals** (the plan's quantities become the goals in force, replacing hand-typed ones), the **schedule display** (a wall display mode, see the UI "later" list), the **line terminals** (what to run next), and the **rack-to-line suggestion** (planned runs as the source).
- **Open design questions:** is it built in the platform (a form and a board), or kept in a spreadsheet the platform reads? What shape is a schedule (line by shift by profile and colour by quantity, dates, changeovers)? Who edits it, and how are last-minute changes handled?

## Data flow (for the site map)
Office: schedule builder, then goals and schedule, then the schedule display in the QC lab, the line terminals and the racks board.

## Open questions
1. What exactly is a goal today: a number of racks per **line**, per **profile**, per **shift**, per **day**? Is there one per line or one overall?
2. How is the schedule made today (a spreadsheet, paper, in the ERP), and who makes it? How far ahead, and how often does it change?
3. Should the schedule builder live in the platform, or should the platform **read** a schedule made elsewhere for now?
4. What should the schedule display show (today's plan per line, what is running, how many racks against goal)?

## Build order (proposed)
1. The goals form and the effective-date rule, with the racks board (after the rack feed exists).
2. A schedule structure and a form to enter a schedule by hand; goals read from it.
3. The wall schedule display mode.
4. The schedule builder tool, if it is to live in the platform.
