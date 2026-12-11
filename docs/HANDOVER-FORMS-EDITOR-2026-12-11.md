# Handover: the forms editor (written 11 Dec 2026)

For a new agent (with git and local Windows access) who will work on the **forms editor**. Read this first, then `CLAUDE.md`, then `docs/HOW-IT-WORKS.md`, `docs/roadmap/form-builder-inventory.md` and `docs/roadmap/rescope-first-terminal.md`.
Plant-specific names (PC names, account names, web addresses, share paths) are deliberately NOT written here or anywhere in the repository (it is public). The owner types them; a local session can read them from the machine.

**Ask the owner what the task is before building anything.** This document records what exists and what the owner has said; the exact assignment for the editor was not written down when this was made (see section 4 for the likely one).

## 1. The owner, and how to work with them

- Not a programmer, on a deadline. Say what happened and what to do next, give exact steps, say WHERE to type each command (which window, elevated or not), and be honest about what is untested.
- One small, verified step at a time. A short honest state report and one next step beats a big plan.
- **Never claim a state you have not just read** (a run, a file, a process, a release).
- Do not reopen decided things (section 6).
- **Publishing a release and pushing the repo need the owner's explicit OK each time.** Never bypass the release guard (below).
- **Never ask for, accept or handle passwords, service keys, signing keys or tokens.** If something needs one, the owner runs it themselves or signs in themselves in the browser pane.
- Do not touch the live host PC's tasks or desktop while testing. Use throwaway folders and the test hooks in `ops/release/Setup.ps1` (`FP_TEST_NOSTOP`, `FP_DESKTOP`, `FP_SIZE`, ...).
- IT's security software (SentinelOne) once quarantined Claude itself and deleted uncommitted edits. IT has since allowed Claude. **Commit early; if files vanish, `git restore` them and tell the owner.** Do NOT build or install new compiled programs or Visual Studio projects until IT answers the owner's question about compiled programs.

## 2. There are two systems in this repository (this is the trap)

**A. The Form Platform kernel** (`kernel/`, about 200 KB per big module): the original forms and data platform. Everything is a **form** that saves **entries** into **structures**. It ran from a shared Windows folder. **The forms editor lives here**: `kernel/editor.html`, `kernel/fp-form-editor.js` (about 3,600 lines, the three-column visual editor), `kernel/fp-editor.js` (the map and structure editor), `kernel/fp-forms.js` (the form definition format: read its header comment), `kernel/fp-controls.js` (the controls), `kernel/fp-kinds.js`, `kernel/fp-formula.js` (about 60 formula names), `kernel/fp-lookup.js`. Version 0.74.0. Do not edit `Forms b/` (an old 0.60 test folder) or `dist/` by hand (it is built).

**B. The Supabase terminal platform** (`ops/`): what actually runs on the floor now. Hard-coded pages (`ops/goal-tracker/shift-sheet.html`, `enter-needs.html`, `production-report.html`, `profile-settings.html`, `operator-tags.html`, and the Goal Tracker and Schedule viewers) over a cloud database (Supabase), installed on each PC by `ops/release/Setup.ps1` (the "Config" window) from a public release zip. The shared folder is **retired** (owner, 9 Dec 2026): no folder-mode fallbacks in new work.

The kernel platform still assumes the shared folder; the floor pages in B do not use the kernel. **Nothing yet connects the editor to the cloud.** Which system the editor's output must serve is the central question for the new work (section 4).

## 3. What the cloud platform (B) gives a new editor

- **Shared data layer** `ops/data-layer/fp-data.js`: `getDoc(key)` / `putDoc(key, value)` (shared documents, changed-since reads), `addEntry(obj)` (local outbox first, idempotent send, so a retry never double-counts), `entries(stream)`, `heartbeat()`. Browser (IndexedDB) and node (memory store); tests: `node ops/data-layer/fp-data.test.js` (all pass).
- **The site clock** `ops/data-layer/fp-clock.js`: **load it FIRST in every page** (`<script src="fp-clock.js"></script>` right after `<meta charset>`). It replaces `Date` so "now" is the service's clock, not the PC's; a corner badge shows green (site clock) or orange (PC clock). Needs the service function `fp_now` (`ops/supabase-draft/0014_site_clock.sql`, already run by the owner).
- **Roles** (the account's `fp_role`, enforced by the service, not by the pages): `terminal`, `planner`, `host`, `admin`, `scanner`, `viewer`. Who may read or write which document is in `ops/supabase-draft/0001_core.sql` and later files (0005, 0007, 0008). **A planner may only write the documents named in its policy (`schedule`, `goals`, `profile-settings`, and the setup ones from 0008). A form editor that publishes new documents needs a new SQL file (next free number is 0015) with its own policy; the owner runs SQL in the Supabase dashboard themselves.** Write SQL re-runnable, in `ops/supabase-draft/`, never in a `supabase/` folder (nothing may auto-apply).
- **Which pages a PC gets** is data: `ops/data-layer/app-layouts.js` (page ids and per-PC-type profiles) and optionally a cloud document `app-layouts`. `ops/data-layer/app.html` is the single home page; `screen.html` shows the display pages. A published form would need a page id here or a generic form-runner page.
- **PC types** in `ops/release/Setup.ps1` `$Roles`: line terminal, Goal Tracker display, Schedule display, planner, scanner, hub, host, backup host. Setup copies pages listed in `ops/release/manifest.txt`; **a new page or script must be added there** or it is not in the zip.
- **Data budget** rules: `ops/supabase-draft/DATA-BUDGET.txt` (send only what changed; poll rarely).

## 4. The likely assignment, and the owner's words on it

- Owner (3 Dec 2026, `docs/roadmap/rescope-first-terminal.md`): "Needed: a form editor that creates data types and publishes forms to terminals." Cut list: versions/publishers/packs, escalation ladders, email/PDF, sites (entirely), the media library (but signature/drawing capture must stay), form map, schedule builder, wall display. Kept: all controls, layouts and visuals; the structure editor stays whole (it holds functions and hands out IDs); retiring forms (to confirm).
- `docs/roadmap/form-builder-inventory.md` (8 Dec) lists every control, setting and behaviour with a PROPOSED tier (Must / Should / Later / Cut). **It is a draft; the owner has not marked it.** A good first step is a short session where the owner ticks three to five real paper forms against that list.
- Since then the share was retired. So "publishes forms to terminals" now has to mean "saves form definitions to the cloud and terminals render them from there", and the data a form saves has to land in the cloud (entries or a new table) where the production report and trackers can read it. This is a design decision for the owner, not something to assume.
- Keep the floor rules: no-scroll screens (test at 1920x1080 and 1366x768), touch targets 48 px or more, colours only from `kernel/fp-theme.js` (`python3 kernel/dev/tools/tokenize.py check` must report 0), keyboard behaviour per `docs/KEYBOARD-AND-FOCUS.md`.

## 5. Tests and releases

- **Kernel (A):** regression suite in `kernel/dev/tests` (Playwright against a fake in-memory folder; see `docs/TESTING.md`). Run a single test with `cd kernel/dev/tests && TZ=America/Chicago ./regress.sh lNN` (never `node lNN.js`; wrong clock gives false failures). A new test MUST be added to `kernel/dev/tests/categories.json` or `python3 kernel/dev/tests/select-tests.py check` fails. The owner said the platform is not live; before a live change they will say so and the FULL regression (about 40 minutes) must pass. Say which tests a zip was verified with; never call a selected run a full regression. Version bump: `python3 kernel/dev/tools/bump.py kernel X.Y.Z`, rebuild `dist/` (`cd kernel && node dev/tools/build-package.js ../dist`).
- **Terminal platform (B):** version in `ops/release/VERSION` (now 0.1.39). Build the public zip with `ops/release/Make-Release.ps1`: it **refuses to build if any file mentions plant details**, using a private forbidden-words list the owner keeps OUTSIDE the repo. Never weaken or work around that guard. Publishing means copying the zip, `LATEST.txt` (version, SHA-256, file name) and `Get-FormPlatform.cmd` into the separate public release repository, pushing, and verifying the download hash; **do this only when the owner says "publish"**.
- Before shipping any page change, test it in the built zip unpacked to a throwaway folder, served locally, in the browser pane. Setup self-test: `Setup.ps1 -Root <throwaway> -Kind <kind> -SelfTest -NoUpdate` (0 layout problems at 1120x780 and 900x560 except one known cosmetic path clip on the Manage tab).

## 6. Decisions already made (do not reopen)

- Cloud (Supabase) is the live store; the shared folder is retired. The kernel's "shared folder on an always-on host" decision is superseded for the floor pages.
- One main host per site plus optional backup hosts that take over after 5 minutes of silence (`ops/supabase-draft/0009_host_lease.sql`); all clocks from the service.
- One install root `C:\FormPlatform`, no administrator rights, one visual setup window, installed from the public zip. No code-signing certificate (too expensive for now).
- Terminals do not identify themselves in forms; who did it = a name or badge in the form. Terminal scanners are 1D (Code 128 badges).
- Plain language for the owner; small steps.

## 7. Where things are

- Repo: this one (branch `main`). Public release repo: separate, code only. Cloud project: Supabase, SQL files in `ops/supabase-draft/` (0001 to 0014). The owner's memory notes (`project-*.md`) are in the assistant's memory folder, not in the repo.
- Files NOT yours: `ops/scan-qc/` and its explorer belong to the scanner investigation session; keep them out of your commits. Untracked leftovers (`ops/health/mock/`, `ops/scan-qc/nul`) must not be added (`nul` is a Windows reserved name: always `git add` files explicitly).

## 8. Things that will bite

- **PowerShell 5.1:** no `&&`; scripts ASCII only; a one-item array from `$(if ...)` collapses to a string (wrap in `@()` before splatting); `"$var:"` is a parse error (write `${var}:`); relative paths in tool calls may resolve to the wrong folder (use full paths); never name a helper `R`.
- A downloaded zip is marked by Windows (Smart App Control / SentinelOne). Files copied from elsewhere may be quarantined; commit often.
- The public repo must contain no plant names, no PC names, no keys.
- Edit tool vs CRLF: files mix line endings; prefer small anchored replaces and re-read.
- Measure before claiming: run the page in the browser pane and read the console; do not assume it works.

## 9. First steps, in order

1. Ask the owner what the editor assignment is, in one sentence (is it the cloud form builder, a fix to the existing editor, or the Must list from the inventory?).
2. Read the three docs named at the top and the header of `kernel/fp-forms.js`. Run the existing editor tests for the part you will touch.
3. Agree with the owner where a published form is stored and which role may write it; draft the SQL as 0015; do not run it yourself.
4. Build one small vertical slice (one real paper form, end to end: edit, publish, fill in on a terminal, see the data) and show it before widening.
