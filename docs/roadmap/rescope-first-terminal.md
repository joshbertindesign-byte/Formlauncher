# Rescope: prove the thesis with one finished terminal (owner, 3 Dec 2026)

Status: **Agreed direction, plan not started. Written from the roadmap pages, not from a fresh test of the live share.** Generic: no company names, part numbers or plant geometry.

## The thesis

"Can we collect from terminals the data the floor records on paper now?" It is answered by **one deployed, tested terminal at the end of a production line** that does three things:

1. **Takes a needs-based plan.** The needs (racks of a profile and colour for a week, per `docs/parked/schedule-and-goals.md`) are in the platform, shown on the line's terminal.
2. **Records run data.** The operator records the run against the need (start of shift, racks, partial racks, changeover, comments), through the pilot's production forms.
3. **Shows the racks made, from the ERP** (needs the owner's read-only login to the ERP's SQL database), and **produces a report that does the job of the production report that is made by hand today**.

Done means: the terminal is in use at the line, the data matches the paper for the same shifts, and the report replaces the hand-made one for the same period.

## In scope (and what already exists)

| Piece | State (from the roadmap pages; to be checked on the live share) |
|---|---|
| Needs structure, needs board, change need | exists from the production pilot |
| Start-shift, production, partial racks, changeover forms | exists from the pilot; fields to compare against the paper |
| Reports (definition kind, Admin > Reports, print) | built in 0.74.0; **the live share is still 0.73.1** |
| Plan entry | by hand on the needs form first; the schedule-sheet import is not built |
| Racks made, from the ERP | not built; see the ERP section |
| The production report that mimics the paper one | not built; **needs the owner's sample of the paper report** |

## The ERP read

The existing rack logger reads the ERP screen through Windows accessibility. A **read-only SQL login replaces that with a query**, which is steadier. A browser page cannot query a database, so something small must run a query and write a file into the share (rack serial, profile, colour, time, status). That is the same shape as the logger's feed, so the platform side stays a **file reader**: `docs/parked/erp-rack-feed.md` already describes it. The query itself runs outside the browser, so it needs IT's agreement together with the login. A scheduled PowerShell script is the lightest candidate; it is untested here and endpoint security may still object.

## The scanner data: keep what already works (owner, 3 Dec 2026)

The existing scanner script group stays as it is, on the scan PC, writing to `terminal-data\Scanner` (the old export script plus the scan copier, which write `_state\heartbeat.json` and `_state\scanner-copy.json`). No move to `inbox\` and `scans\`, no setup program for it. The platform may read that data later; it is not needed for the thesis terminal. The host's health check watches the two status files and the age of the newest file. On 3 Dec 2026 at 21:41 both status files were last written at about 10:30 and 10:26, and nothing was copied since 09:52: not yet known whether that is an idle or switched-off scan PC or a stopped copier.

## Host scripts (minimum)

Backup (exists), host health check (writes a status file the platform can show, red when the file itself is stale), ERP read (waits on the login and on whether the host can reach the SQL server), and one job installer that registers the scheduled tasks. Also: host never sleeps, restarts after power loss.

## Paused (kept in the repository, not deleted)

The setup program and its roles, the shell and updater, placeholder terminal matching, the host role, and any database move. They return only if the terminal proves the thesis and IT has answered the SentinelOne questions. Nothing here needs a new program on the line terminal: it runs the browser and the share as today.

## Order of work

1. Collect: a sanitised sample of the paper production report and the paper run sheet; which PC is the line terminal and which account it signs in with; when the ERP login is expected.
2. Check the live share and the line terminal against what exists (version, which pilot forms are installed).
3. Install 0.74.0 through Admin > Updates if the report step needs it.
4. Put a real week's needs in; run the terminal alongside the paper for a few shifts; fix the form fields where they differ.
5. Build the production report to match the paper one; compare on the same shifts.
6. When the login arrives: the query, the rack file, the racks board against needs.

## Trim plan (owner decision, 3 Dec 2026)

**Decision:** no app that is only useful in June. **No long-term roadmap until a working trial exists**; after it, features earn their place from what the trial's users actually needed. This page is the only plan.

**Rule for scope:** a feature enters only when the trial cannot run without it, or a trial user asked for it, written here with a name and date. "It will be needed at scale" does not count.

**Trimming is not deleting.** The kernel works and 89 tests protect it. Deleting modules that other modules call risks breaking it for no trial benefit. So: stop building, park the documents, hide what the trial does not need, and delete code only after the trial, when the evidence says it was never missed.

Steps, each small and checked before the next:
1. **Snapshot:** a tag on the current commit (for example `pre-trim-2026-12`), so everything parked can be found again.
2. **Park the documents:** move every page in `docs/roadmap/` except this one into `docs/parked/`, with a line at the top saying "parked, not a plan". No new roadmap pages until the trial ends.
3. **Park the code that only served the paused work:** `ops/setup/` and its workflow, the shell material, the scan-station setup role. Keep the scan copier and the backup (both in use).
4. **Classify the kernel modules** (first read from names and the roadmap, not from reading the code; to be corrected by the owner):
   - Needed for the trial: core, config, session, identity, users, launcher, forms, form editor and editor, entry, controls, keyboard, formula, lookup, definitions, kinds, current, theme, fonts, icons, clock, reports, updates, health, admin.
   - Probably not needed for the trial (hide, do not delete): email, sites and site map, map (process layout), visuals, due (duties and escalation), media, help, sources, stress (a test tool).
   - Unsure, to check: visuals, map, sources, current, help, media.
5. **Hide, do not remove:** the launcher and Admin stop showing features the trial does not use, where that is a one-line setting; where it is not, leave the feature visible but unused.
6. **Run the trial** (the plan above).
7. **After the trial:** write the roadmap from evidence; remove code nothing used.

## Cut for the trial (owner decisions, 3 Dec 2026)

- **Versions, publishers and packs:** not needed. The folder structure is the pack: a data type is a folder, and the folder names are the contract between forms.
- **What is needed:** a form editor that can create the data types the forms need and publish a form to terminals.
- **Terminals do not identify themselves.** A terminal runs a form, and the form decides how it works. Several terminals can record for one form; each running copy of a form (an instance) writes its own files. Who entered the data is a person's name in the form, as on paper.
- **Escalation ladders:** not needed (no such rule exists on paper; the person is responsible for entering the data).
- **Email and PDF channels:** not needed.
- **Shell and setup programs:** not needed.
- **Schedule builder and wall display:** just forms.
- **Site maps:** parked.

Existing starting point, not yet tested without a registered terminal: `launch.html?form=NAME` (and saved shortcuts) already open one form with no home screen (`kernel/fp-launcher.js`). A standalone one-file page per form is new work and must first be tested for writing to the share (each page needs folder permission; untested). **Update (owner, 3 Dec 2026): launch and terminal identity already work and stay exactly as they are; nothing to change there.** What is still open is how terminals get to the editor.

## Terminals and the editor (owner flow, 3 Dec 2026)

Flow: terminals create themselves; the editor does not create terminals; the editor is made aware of them (it reads `_terminals\<ID>.json`); an admin apportions forms to each terminal (terminal groups and per-terminal settings, which exist); a terminal's home screen shows the forms apportioned to it that the signed-in person's permissions allow; terminals are not part of any pack.

Found in the code (3 Dec 2026): self-registration at the start-up gate, the registry, group and per-terminal form lists, and the kiosk home screen already exist. Not yet verified: that the home screen filters by the signed-in person's permissions, and what, if anything, the Test pack defines for terminals (it mentions terminals in its text).

**Gap: the ID is not permanent.** It is kept in the browser's storage on that PC, so clearing browser data, a new browser profile, a new Windows account or a replaced PC makes the terminal ask again, and anyone can type an unused ID. Wanted: once a terminal is T03 it stays T03 until someone deliberately changes it. Options: (A) the desktop shortcut carries the ID, `launch.html?terminal=T03`; (B) a terminal that has lost its ID asks which registered terminal it is, and an admin approves the claim; (C) a browser profile that is never cleared. Not decided.

## Open questions

- What exactly is on the paper run sheet and the paper production report?
- Which line first?
- Is the line terminal on the same subnet as the host, or does it use the host's IP like the ERP PC?
- Who maintains the plan (needs) during the trial?
