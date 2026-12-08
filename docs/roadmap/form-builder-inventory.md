# Small form builder: what has to be in it (inventory, 8 Dec 2026)

Status: **Draft for the owner to mark.** Nothing is built. This lists what the current platform (0.74.0) already has and proposes a tier for each item. "Must" = the small builder cannot ship without it. "Should" = add once Must works. "Later" = only if a real form asks for it. The proposed tier is mine, not a decision; change any line.

Sources: `kernel/fp-forms.js` (form definition format), `kernel/fp-controls.js`, `kernel/fp-keyboard.js`, `docs/KEYBOARD-AND-FOCUS.md`, `docs/TRIM-SHEET.md` (the 3 Dec owner decisions), and what the floor pages built since (Needs Suite, Goal Tracker, needs form).

**How to decide what really matters:** take three to five real paper forms the floor fills in today and tick every field on them against the lists below. Whatever no paper form needs is Later. The first three forms should be the ones the owner would most like gone from paper.

## A. Controls (what a person fills in)

| Control | Today | Proposed | Why |
|---|---|---|---|
| Short text | yes | Must | Names, comments, serials |
| Long text (notes) | yes | Must | Comments |
| Number (unit, decimals, min/max limits) | yes | Must | Measurements, counts; limits catch typos |
| Choice (one of a list) | yes | Must | Line, shift, reason |
| Yes / No | yes | Must | Checks |
| Date, time, date and time (default now) | yes | Must | Start and finish |
| Signature / drawing pad | yes | Must | Owner: cannot do without. Saved as an image beside the record |
| Photo / file | yes | Should | Defects. Camera on terminals that have one |
| Pick an existing item (type, scan or choose: a rack, a part) | yes | Must | Needs and racks; fills other fields from the item |
| Who did it (tap a name on a shared terminal, PIN where needed) | yes | Must | Responsibility sits with the person entering |
| Table (a grid or add-row list of small fields) | yes | Should | Run sheets with repeated rows |
| Sub-form (a form repeated inside a form) | yes | Later | Racks per run; a table may be enough |
| Several choices at once (chips) | yes | Should | Defect types |
| Tally (a counter with - and +) | yes | Should | Counting on a touchscreen without typing |
| Timer (start, stop) | yes | Later | Cycle times |
| Slider, rating | yes | Later | Rarely matches paper |
| Read-only value / pass-fail badge from a formula | yes | Should | In-spec check shown beside a measurement |
| Heading and fixed text (a note on the form) | **missing** (TRIM-SHEET found no plain text control) | Must | Instructions on a form |

## B. Settings on a field

| Setting | Today | Proposed | Note |
|---|---|---|---|
| Label, hint text | yes | Must | |
| Required | yes | Must | Save stays greyed until complete |
| Limits (min, max) and unit | yes | Must | Warn or block, to be chosen per form |
| Default value; "keep last value" for the next record | yes | Must | Line and shift stay put between records |
| Show only when (another field has a value) | yes | Should | "If fail, say why" |
| Capitals only | yes | Must | Rack and part codes |
| **Enter moves to the next field** (suits a bar code scanner, which types then presses Enter) | yes | Must | |
| **Which keyboard**: numbers, text, or none (a scanned field) | yes | Must | Decides what pops up on a touchscreen |
| Width on the row (small, medium, large, full) | yes | Must | |
| Calculated field (a formula) | yes (about 60 formula names) | Should, a very small set | Sum, difference, in-spec check. No general formula language at first |
| Lookup from a list the ERP feed writes (parts, lines, operators) | yes | Must | Choice lists come from files on the share, not typed into the form |
| Who may see or edit a field | no | Later | |

## C. Settings on a form

| Setting | Today | Proposed | Note |
|---|---|---|---|
| Title, which terminals show it | yes | Must | Via the Needs Suite style per-terminal cover |
| Keyboard mode: auto (only when the screen is touched), always, never | yes, per terminal and per form | Must | Terminals with a keyboard or scanner use auto |
| After Save: clear for the next record, go home, or stay | yes | Must | |
| Draft autosave; work kept if the share is unreachable and sent later | yes | Must | Floor terminals lose the share now and then |
| "Someone changed this" warning | yes | Should | Two terminals editing one record |
| Print a filled record; print a blank form for paper backup | yes | Should | Useful while paper and screen overlap |
| Layout: rows and boxed sections | yes | Must | |
| Layout: tabs, steps, side-by-side panels | yes | Later | One screen, no scrolling first |
| Several buttons with their own scope, forms that open forms | yes | Later | |
| Must-read acknowledgements, supervisor approval, due schedules, responsibility rules, email | yes | **Cut** (3 Dec decision) | |
| Form versions, packs, sites | yes | **Cut** | Folder structure is the pack |
| History and restore of a form definition | yes | Should | Undo for the form author |

## D. Touchscreen and keyboard behaviour (what makes a form usable on the floor)

| Behaviour | Today | Proposed |
|---|---|---|
| Large touch targets (at least 44 px) | yes | Must |
| Number pad along the bottom (7 8 9 / 4 5 6 / 1 2 3 0, Next) | yes, 250 px tall | Must |
| Full on-screen keyboard for text fields | yes, 344 px | Must |
| The field being typed in is never hidden behind the keyboard (scrolled into the free area; a typing card shows the value if it still would be) | yes | Must |
| Real keys tuck the on-screen keyboard away; scanner input never raises it | yes | Must |
| Works with the Windows touch keyboard on a terminal with no keyboard | partly tested | Must, **test on a real terminal first** |
| Fits one screen without scrolling at 1920 x 1080 and 1366 x 768 | owner rule since 7 Dec | Must |
| Design target 1200 x 800 landscape; phones are not a target | yes | Keep |

## E. Styles (what "apply styles" should mean)

The old platform had fonts, visuals and a theme system (about 200 KB). Proposal for the small builder: **a style is a named set kept in one file**, and a form picks one.

| Item | Proposed |
|---|---|
| Colours: an accent colour, light and dark (night) mode | Must |
| Text size: normal, large, extra large (for gloves and distance) | Must |
| Field look: boxed or underlined; label above or beside | Should |
| Section boxes: heading style, background | Should |
| Per-form accent colour (so a line's forms are recognisable) | Should |
| Per-field emphasis (big number, warning colour) | Should |
| Fonts: one system font, no embedded font data | Must (drops about 130 KB) |
| Logo and header on printed pages | Later |

## F. Saving and data

| Item | Proposed |
|---|---|
| One line per record in a file on the share (who, when, terminal, the values); never edited in place | Must |
| A correction is a new line that points at the old one, with a reason | Must |
| Signatures and photos saved as image files named after the record | Must |
| The same file format the Goal Tracker and needs form already use (JSON on the share, written by the page) | Must |
| Data can be read by reports and by the ERP-feed pages with no extra converter | Must |

## G. Admin side (moves to the health area)

Person list with name, role and PIN; terminals (screen, keyboard mode, which forms); terminal groups; health check and restore; updates. Everything else on the old Admin page is cut (see `docs/TRIM-SHEET.md`).

## Open questions for the owner

1. Which three to five paper forms first? (A photo or scan of each is enough.)
2. Signatures: a finger or stylus drawing on screen is assumed. Is a typed name plus PIN ever enough?
3. Do any forms need to look up a rack from the ERP feed? (The Goal Tracker already has the racks; the picker can read the same file.)
4. Styles: is "light, dark and three text sizes plus an accent colour per form" enough?
5. Offline: keep "work kept if the share is unreachable"? It adds code but protects floor data.
6. Do forms need to be printable on paper at the start, or only later?

## H. Data sets: how admins create them and link forms without coding (proposal, 8 Dec 2026)

**Keep the data layer, simplify what the admin sees.** The kernel's storage is the strong part and stays as it is: entries are only ever added, never edited; each terminal writes its own file per day; the current value of an item is worked out by folding its entries; monthly checkpoints; data health check, backup and whole-share restore. None of that changes. What changes is how an admin creates and links things on top of it.

Words (old name in brackets): **data set** (structure), **item** (item), **entry** (entry), **form** (form).

1. **Create a data set from a template, not from scratch.** The kernel already has six kinds that bring their own status and "open" rule: list, orders, runs, inventory, cases, records. The admin picks a template, names the set, and adds fields. The roles and status rules come with the template and are never edited by the admin.
   - Proposed first templates: **List** (parts, lines, operators, customers), **Records** (a check or log; a new item each save), **Orders** (needs: wanted and done). Runs, Inventory and Cases only when a real form needs them.
2. **A field is one of a handful of types:** text, long text, number (unit), yes/no, date or time, choice (one fixed list), **pick from another data set** (this is the link), signature or photo. No other types.
3. **A form is made from a data set.** "New form for this data set" starts with its fields already on the page, and every field saves into the matching field of the set automatically (no "writes" setting to type). The author then reorders, resizes, marks required, sets limits and picks a style.
4. **A link is a field of type "pick from another data set".** The admin chooses the other set, which of its fields to show in the picker, and which of its fields to copy into this form when one is picked (for example, pick a rack: copy its part, length and colour). That is the whole linking feature. Items of the picked set are stored by ID, so renaming a part never breaks old records.
5. **A form can save into several data sets in one save (owner, 8 Dec 2026: the immediate need requires it).** The form has a main data set. Any field, section or table can choose "Saves into" another data set from a short list. One Save is all-or-nothing (the kernel already does this) and writes one entry per data set it touched, all carrying the same submission ID. A table or add-row section saves one entry per row into its own data set, each row carrying the ID of the main item. Example: a run sheet saves one run (Runs) and one entry per rack made (Racks, each pointing at the run). Linking sets to each other is only ever through "pick from another data set" fields, so there is one idea to learn.
6. **Changing a process later is safe.** Adding a field: old entries simply have it blank. Renaming a field: the old name stays as an alias, so history still reads. Removing a field: it is hidden, never deleted. A choice list may add and retire values; old entries keep what they said. Nothing destroys data.
7. **Lists can come from files.** The ERP feed already writes parts, lines, racks and operators as files. A data set can be marked "kept in a file, read only": forms can pick from it and copy from it, but never write it. This is how a form picks a rack or a part without anyone typing the list in.
8. **Users and terminals are ordinary lists** (name, role, PIN hash; terminal, screen, keyboard mode, forms). The admin page and any program read the same files. Nothing in the health program today reads user data, so nothing has to change there for pages to read it.
9. **Calculated values are menu picks, not formulas:** sum of, difference, count, in-range pass or fail. A general formula language is Later.

Questions for the owner:
1. (Answered 8 Dec 2026: no. A form may save into several data sets in one save; see item 5.)
2. Which templates do you actually need first: List, Records, Orders, or more?
3. Which lists must come from the ERP feed (parts, lines, racks, operators)?
4. Should an admin be able to rename or hide a field later without a developer? (assumed yes)

## I. Predefined data sets (the data we already collect)

These exist as soon as the platform is installed. Each has an owner (what writes it), a template, and whether forms may write to it. Admins can add fields to the writable ones; the read-only ones are fixed by the program that writes them. Names are suggestions.

| Data set | Template | Written by | Forms may | What it holds (today's field names) | File today |
|---|---|---|---|---|---|
| **ERP racks** | Inventory (read only) | the tracker feed, every 10 seconds | pick, copy from | serial, part (number), length, colour, pieces, first scanned (at), location, tab (production, fg, unassigned, doomed), counted, doomed and reason, line, W/S and its status, reprint of, scanned | `GoalTracker\erp-feed.json` (`racks`); plus the ledger below |
| **Rack ledger** | Inventory (read only) | the feed | nothing (kept so shipped racks still count) | serial, part, length, colour, pieces, first counted, reprint of, last seen | `GoalTracker\rack-ledger.json` |
| **ERP profiles (parts)** | List (read only) | Make-ProfileList.ps1 / ERP snapshot | pick, copy from | part number, name, active, pieces per rack, lengths, colours | `GoalTracker\profile-list.json` |
| **Profile settings** | List (admin writes through its page) | the profile settings page | pick, copy from | part, how colour is read (plain, black cap, bronze cap, solid black, solid bronze), W/S choice, base part, note, when | `GoalTracker\profile-settings.json` |
| **W/S catalogue** | List (read only) | the W/S watcher | pick, copy from | part, kind (W/S, no W/S), type, status | `GoalTracker\ws-catalogue.json` |
| **Scans** | Records (read only) | the scan copier | pick, copy from | scan ID, part, variant, time, scanner, operator comment, image file, TLS file | `terminal-data\Scanner` CSV pairs and PNG/TLS files |
| **Scan measurements** | Records (read only) | the scan copier | pick, copy from | row ID, scan ID, part, tool (Dim01..), time, actual, nominal, delta, lower and upper limit, pass or fail, counted in stats | `terminal-data\Scanner` CSV |
| **Needs (the plan)** | Orders | the needs form (a form) | write | priority, line, part, length, colour, days, material, CPVC, cap, cuts, into, strip, alias, cut-to length, target (goals); wanted and done come from racks | `GoalTracker\schedule.json`, `goals.json` (history in `schedule-history`) |
| **Rack notes** | Records | the Goal Tracker (a form) | write | rack serial, operator, line, notes, exclude and reason, doom reprint link, time | `DataForms\data\rack-notes` |
| **Part times (planned)** | List | Import-PartTimes.ps1 | pick, copy from | part, optional length, minutes per rack | `GoalTracker\part-times.json` |
| **Lines** | List | admin form | write | line name, order, active | `DataForms\data\lines` |
| **Users** | List | admin page | write | name, role, PIN hash, active | `DataForms\data\users` |
| **Terminals and terminal groups** | List | the terminal itself and the admin page | write | terminal ID, name, screen, keyboard mode, form list, home form; group of terminals sharing a form list; the Needs Suite use per terminal | `DataForms\_terminals`, `data\terminal-groups`, `GoalTracker\needs-suite-terminals.json` |
| **Sign-ins** | Records | the platform | none (log) | who, terminal, time | `DataForms\data\sign-ins` |
| **Form submissions** | Records | any form | write | submission ID, form, who, terminal, time, values, the data sets it touched | `DataForms\data\submissions` |
| **Reports** | read only outputs | the feed and report pages | none | week reports, comparison reports | `GoalTracker\week-reports`, `erp-feed.json` |

Notes
- "Read only" sets are what lets forms use ERP and scan data with no coding: a field of type "pick from ERP racks" can copy part, length and colour into the form.
- Two sets are really one thing seen twice (Needs and goals; ERP racks and the ledger). They should be one set with a "counted" field each, decided before building.
- Everything the platform itself keeps for health (checkpoints, changes, stats, clock) stays internal and is not shown as a data set.