# Trim sheet: what a person sees today, and what the trial keeps

Written 3 Dec 2026 from a read of the Admin page, the editor and the form builder (three read-only inventories). **"Mine" is my suggestion, not a decision.** KEEP = the line-end trial needs it. CUT = take it out of the trial build. ASK = I can't tell; your call. Change any line you disagree with. Nothing has been removed.

The test for KEEP: **can the trial run for four weeks without it?** If yes it is CUT, unless you can name a person who asked for it.

---

## Owner's decisions (3 Dec 2026): these override the "Mine" column

Everything marked CUT in "Mine" is cut, and every KEEP is kept, except:

- **Sites: removed entirely.** The shared folder on the local network already implies the site.
- **Media library: removed, but signatures (and the drawing pad) must still be captured.** Photo and file capture is not mentioned; treated as part of keeping the controls.
- **Retiring a form stays** (the owner wrote "returning"; read as retiring: to be confirmed).
- **Purge all data: cut.**
- **Form map: cut.**
- **All form controls stay** (chips, tally, timer, slider, rating, photo and the rest), **all layouts stay** (panels, tabs, steps), and the extra visuals are read as staying too (to be confirmed).
- **The structure editor stays whole.** It holds the functions and hands out IDs; free-form structures written by admins would invite data problems.
- Everything else: agreed.

---

## A. Admin page (13 tabs)

| # | Tab | What it does | Mine | Why |
|---|---|---|---|---|
| 1 | Launchers | Makes `launch.html` and one-form shortcuts | KEEP | How a terminal opens a form. Cut the "pinned to a version" shortcuts and the "To tidy" repairs for pre-0.48 files. |
| 2 | Updates | Installs a new release from a zip; go back to an older one | KEEP | The only way to update the share. |
| 3 | Records | Find a saved record; print it; correct it with a reason | KEEP | Corrections are how a wrong entry is fixed. |
| 4 | Responsibility | Duties, missed duties, excuses | CUT | No such rule on paper. |
| 5 | Email | Approved domains, a queue that never sends | CUT | Nothing sends. |
| 6 | Speed | Shared clock for all terminals; per-terminal timing figures | KEEP clock / CUT figures | Saved times depend on the clock. |
| 7 | Packs | Install or make a pack | CUT | The folder structure is the pack. |
| 8 | Clean-up | Upgrades old forms; leftovers of removed "sessions" | CUT | A fresh trial has no old forms. |
| 9 | Health | Check the data folder; restore from a backup | KEEP | The safety net. |
| 10 | Reports | Define, run and print reports | KEEP | Thesis item 3. |
| 11 | Test folder | Mark a folder as a test folder; "rehearsal" clock tool | KEEP mark / CUT rehearsal | Rehearsal exists for responsibility duties. |
| 12 | Stress test | Runs test suites on a test folder | CUT | A developer tool. |
| 13 | Purge all data | Deletes all data in a test folder (type PURGE) | ASK | Useful to reset the trial; guarded to test folders. |

## B. Panels that open from the map (in Admin's code)

| Panel | What it does | Mine | Why |
|---|---|---|---|
| People (person page) | Name, role, PIN; email, away dates, centers, retire | KEEP name/role/PIN, CUT the rest | Sign-in needs the first three. |
| Responsibility centers (and duties, ladders) | Teams, duties, escalation levels | CUT | No such rule on paper. |
| Sites | Facility codes; every terminal sits at one | ASK | Terminals need one site today; could be hidden as a single fixed site. |
| Terminal groups | Several terminals sharing one form list | KEEP | Your flow: the admin apportions forms. Cut "make a group like this" and "break up". |
| Terminal page | Screen, keyboard, form list, home form, retire | KEEP | Cut group moves and "Simulate". |
| Media library | Files with tags, versions, "read again" | ASK | Needed only if forms show documents or pictures. |

## C. Editor frame (what the author sees around a form)

| Item | Mine | Why |
|---|---|---|
| Map on the left (search, Plant, Data, Forms, People headings) | KEEP, simplified | Reduce to Forms, Data (structures), Terminals. |
| "Show retired" and the Retired shelves | CUT | Retiring is a governance feature. |
| Drafts (auto-saved) | KEEP | Protects an author's work. |
| Publish | KEEP | |
| Publish as trial / Promote | CUT | Version pinning. |
| History and Restore | KEEP | Undo a mistake. |
| Retire dialog (blockers, replaced by) | ASK | It is how a form is removed. |
| Duplicate as new form | KEEP | |
| "Used at" site chips | CUT with sites (ASK) | |
| + Add menu: form, structure, function, person | KEEP | |
| + Add menu: terminal group | KEEP | |
| + Add menu: responsibility center | CUT | |
| + Add menu: site | ASK | |
| Help reference (chapters, search) | KEEP | |
| Help "What changed" (hand-written release notes) | CUT | Needs hand-updating each release. |
| Night/Day, sign-in, update banner | KEEP | |
| Map of one form ("what it reads, saves, calls") | ASK | Nice, 36 KB. |

## D. Form builder: what a form can contain

| Item | Mine | Why |
|---|---|---|
| Text, long text, number, choice, yes/no, date, time, date and time | KEEP | The paper replacement. |
| Item picker (choose or scan an existing item) | KEEP | Needs-based plan. |
| Table (grid, list of rows, repeat cards) | KEEP | Run sheets. |
| Sub-forms (a form inside a form, repeated) | KEEP | Racks per run. |
| Who did it (tap a name on a shared terminal) | KEEP | "Responsibility is on the person entering." |
| File or photo; drawing pad (signature) | ASK | |
| Chips, slider, tally, timer, rating | ASK | Cheap controls; the timer could suit cycle time. |
| Visuals: records table, summary table, status board, KPI | KEEP | Racks board and report. |
| Visuals: gauge, control chart, pareto, trace tree, chart | ASK / lean CUT | 74 KB module. |
| Buttons from a list | KEEP | Needs board. |
| Layout: row, section | KEEP | |
| Layout: panels, tabs, steps | ASK | |
| Read first (must-read acknowledgements) | CUT | Governance. |
| "Needs a supervisor's approval" and the approvals queue | CUT | |
| Due schedules on a form | CUT | |
| Used-at sites on a form | CUT with sites | |
| Print: a filled record, or a blank form for paper | KEEP | Useful during the paper-to-terminal switch. |
| Offline outbox; "someone changed this" dialog; saved drafts | KEEP | |
| Older settings kept only so old forms open (Apply, Open, home-screen older, name of saves) | CUT | |
| Structure editor: kinds, values, summary rules | KEEP | These are the data types. |
| Structure editor: live window, still open while, loading, sessions, status rules | ASK / lean CUT | |
| Function editor (calculation or lookup) | KEEP | Needed for lookups and reports. |
| Formula language (about 60 names: IF, SUM, FILTER, DATEDIFF ...) | KEEP | One module; reports use it. |

## E. Modules and files

| Module | Size | Mine | Note |
|---|---|---|---|
| fp-admin.js | 234 KB | trim | Nothing else depends on it. About 40% of its lines sit in tabs and panels marked CUT above (my estimate from the line ranges). |
| fp-email.js | 17 KB | CUT | Used by Admin and users only. |
| fp-stress.js | 63 KB | CUT | Not loaded by terminals. |
| fp-help.js | 37 KB | KEEP | Nothing depends on it; cut "What changed". |
| fp-due.js | 52 KB | CUT | Six modules mention it, so removal needs care. |
| fp-media.js | 31 KB | ASK | Seven modules mention it. |
| fp-map.js | 36 KB | ASK | |
| fp-visuals.js | 74 KB | trim | |
| fp-sites.js | 18 KB | KEEP | Eleven modules mention it; groups live here. |
| fp-fonts.js | 132 KB | KEEP | The Inter typeface as data, for the same look with no download. |
| fp-current, fp-defs, fp-forms, fp-form-editor, fp-controls, fp-formula, fp-core, fp-entry | | KEEP | The core. |

## What this tells us

- **The easy cuts are the visible ones.** Admin has nothing depending on it, and email, stress and help are close to free to remove.
- **The tangled ones are fp-due (6 modules), fp-media (7) and fp-sites (11).** Cutting those needs care, so they are the first test of "trim or rewrite".
- **Possible gap found:** the form builder seems to have no plain text or heading control (a note on a form). Needs checking.
