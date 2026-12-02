# Text to add to the User Guide and the Architecture Spec

The two PDFs in `Forms b/` can't be edited from this repo, so here is the wording to add when you next revise them. It covers 0.64 to 0.74. Section
names are suggestions.

## Glossary (new terms)

- **Night mode:** a darker look of every screen, chosen per terminal with the Night / Day button in the header. It is saved on that terminal and does not follow the person.
  Printing always uses the day look.
- **Retired:** a form, structure, function or lookup taken out of use without deleting it. Retired things leave the terminals and the pickers, keep their history, and can be
  reinstated by an admin. A retired structure takes no new entries; its records stay readable.
- **Replaced by:** the form that takes over from a retired form; opening the old one goes to the new one.
- **Kind colour:** the colour that shows the kind of data a form makes: Runs green, Inventory amber, Records blue, Cases red, Orders violet, Lists grey.
- **Tile:** the small shape holding a glyph: a rounded square for a form, a hexagon for a structure, a circle for a function.

## User Guide: Terminals and screens

- *Night and day.* Tap **Night** in the header to switch a terminal to the dark look and **Day** to switch back. The choice stays on that terminal. A terminal that can't save its
  preferences starts in Day.
- *Saving.* After a save the screen says what was saved, for example "Saved · Rack R-1042". If something can't be saved it says why and what to do.
- *Touch.* Buttons and fields on the terminals are at least 48 px, the Save button 56 px and entered text 17 px.

## User Guide: The editor

- *Reading the map.* Colour shows the kind of data; the shape shows the kind of thing (see Glossary). A form is coloured by the record it mainly makes.
- *Reading a form's fields.* A filled tile writes data; a dashed tile only shows it. The chip at the right says which structure it writes to (arrow down) or reads from (eye).
- *Checks.* A field row is quiet when it is right and speaks (red, with the fix) only when something is wrong. **Show all checks** shows a tick on every row that passes.
- *Retiring.* In a form, structure or function pane choose **Retire**. The dialog lists what still uses it and how to fix that; when nothing does, you can retire what only it uses
  at the same time and name the form that replaces it. Admins can **Reinstate**. **Show retired** (above Find) lists retired things in Find and in the pickers.
- *Duplicate as new form.* Copies a form under a new id; for each structure and function choose Share (usual) or Copy.
- *Unused finder.* Admin > Clean-up lists forms, structures and formulas nothing active uses, each with a Retire button.

## Architecture Spec

- **Storage and entries:** unchanged.
- **Definitions (Library):** a definition's `retired` status is a new version, never a deletion; `supersededBy` (forms) is stored on the retired version. Retiring is global (no per-site
  retirement; narrow `sites` instead). Publishers retire; admins reinstate.
- **Structures:** a retired structure refuses new entries ("X is retired: it takes no new entries") but is registered read-only so history, as-of reads and lookups keep working; its id and
  storage folder are never reused. Reports keep retired structures, flagged `retired`.
- **Runtime and releases:** new modules `fp-theme.js` (tokens, `FP.theme`), `fp-fonts.js` (Inter, embedded), `fp-icons.js` (glyphs, tile and chip) load right after `fp-config`.
  No colour is written in code outside `fp-theme.js`. The release is checked by `dev/tools/release.py` (no `eval`, a counted number of HTML-from-string assignments).
- **Look:** UI semantic palette (`--bg --surface --line --fg --muted --accent --head`, the six kind colours), day, night and print values; the screens never name a colour.
- **Build plan:** steps 17, 20 and 27 are no longer "Built, testing"; script (0.57), library (0.48), sessions (0.36) and the old media library (0.42) are removed; see `docs/FIX-LIST.md` for the full list of text that no longer matches the code.

## Terminals and sites (decision on F20)

- **Spec:** remove the statement that an admin can move a terminal to another site from the Admin page. A terminal's site is chosen once, on that terminal's own launcher at set-up, and does not change afterwards. A terminal can be **renamed**; it is not moved. Its past entries keep the terminal ID and site they were made under.
- **Guide:** say the same in the terminals chapter. A terminal placed wrongly is set up again as a new terminal, not moved.
- **Retiring terminals and sites (0.67.0):** an admin can **Retire** a terminal or a site instead of removing it. Its record stays (who, when, a note) and its past entries keep naming it; it leaves the lists and pickers and sits on the map's **Retired** shelf until an admin **Reinstates** it. A retired terminal's ID is never reused; a retired terminal that is switched on shows a plain "retired" card and no forms. A site can be retired only when no active terminal or group is at it. Spec: the terminal registry file gains `retired: { at, by, note }`; `FP.identity.retire`, `reinstate`, `isRetired`; check-in preserves the mark. The old "Take it off the list" (which deleted the registry file) is no longer offered.

## Changing the data folder (0.68.0)

- **Guide, set-up and troubleshooting:** if the data folder moves or is renamed, choose it again: on the launcher, a supervisor or above taps **Change data folder**; in the editor an admin uses **Admin > Test folder > Data folder > Choose a different folder**; a terminal that cannot start has **Choose a different data folder** on its start screen. Choose the same data in its new place so the terminal keeps its ID and site.
- **Spec:** `FP.folder.check()` and `FP.folder.change()`; the stored folder handle is the only thing replaced; the offline copies of users, sites and definitions are dropped with it.

## Full screen (0.69.0)

- **Guide, Admin and terminals:** a terminal or group can be set to **Full screen on the first tap** (Admin, next to View). The first tap on the launcher fills the screen; Esc or F11 leaves it and the next tap goes back in. Every launcher has a **Full screen / Exit full screen** button. A page cannot start full screen with no tap; for a kiosk with no tap, start Edge from a shortcut with `--kiosk` (see `docs/FULL-SCREEN.md`).
- **Spec:** terminal and group settings gain `fullscreen` (boolean, default false, resolved like `view`).

## Where the data folder lives (decision, see `docs/DEPLOYMENT.md`)

- **Spec, "Storage" and "Open questions":** replace "Today the data folder is a OneDrive-synced SharePoint folder; a shared Windows folder is being considered" with: the data folder is a shared Windows folder on an always-on host PC, mapped as a drive on every terminal; SharePoint holds the nightly backup zip. Remove the open question "Move the data folder to a shared Windows folder?" (answered: yes; backups are the scripts in `ops/backup/`; the path must be the same on every terminal).
- **Spec, overview:** "No server, no third-party libraries" means no application server software; a host PC with a file share is expected. Add (2 Dec 2026): HTML, JavaScript and JSON are the current build, not requirements; the program is planned to move into a C# desktop shell using Microsoft WebView2, which is acceptable. Wherever the Spec or Guide says the platform is "browser-only", "runs in Edge" or "only HTML and JSON", reword it as the current state.
- **Spec, Power Automate section:** the flows need their folders to be reachable from the cloud; with the data on a host PC they work only through a one-way copy to SharePoint or a data gateway.
- **Guide, set-up and troubleshooting:** replace "make the data folder in the team's SharePoint library, synced with OneDrive" with sharing a folder on the host PC and mapping it as a drive; remove the OneDrive sync status (green tick, Always keep on this device) advice; add nightly backup and "the host must be on".

## Email groundwork (0.70.0)

- **Guide, Admin:** a new **Email** tab: the approved domains (admins only, with history) and a read-only list of email jobs. A person can have an email address (Admin > People), which must be in an approved domain. Nothing is sent yet.
- **Spec, Automation dispatcher:** the email job file is version 1: `version, action:'email', jobId, createdAt, mailbox, to, cc, subject, bodyHtml, bodyText, attachments, runAfter, source`, written to `outbox/email/<jobId>.json`; states move through `outbox/processing`, `outbox/done`, `outbox/failed`, and `status/<jobId>.json` reports `sent`, `failed` or `rejected`. Approved domains are a built-in structure `approved-domains`.

## Keyboard at the bottom and focus mode (0.71.0)

- **Guide, terminals and typing:** the number pad now comes up along the bottom, like the text keyboard, in three rows (7 8 9, 4 5 6, 1 2 3 0 with Backspace, Clear, plus or minus, the point and Next). The form scrolls the box you are typing in to the middle of the space above the keyboard. If the box is still hidden, the top of the keyboard becomes a typing card showing its name, what you have typed in large letters, its unit and message, with Back and Next; it disappears when the box is in view. A form set to always show the keyboard keeps a thin bar at the bottom until a box is tapped.
- **Spec, on-screen keyboard:** remove the number pad docked at the right and its reserved place (`--fp-kb-right` is 0); add `FP.keyboard.hidden(field)` and the typing card; the keyboard keeps the page room through `--fp-kb-bottom`.

## Universal clock (0.72.0)

- **Spec, Clocks:** replace "terminal clocks should agree (Windows time sync)" with: terminals follow the host's clock, measured through a probe file in `_clock/` (the host stamps its modified time), median of three, offsets within 2 s ignored, re-measured at start-up, every 5 minutes and when the window returns; on by default, admin-switchable; a terminal whose own clock is over a minute off still saves, its entries carry `clockWarn`, and an admin alert is raised once per episode. Windows time sync on the host is still required. Not applied on a test folder that is using the test clock.
- **Guide, Admin > Speed > Clock:** the switch, this PC's difference from the host, and the table of terminals with off clocks flagged.

## Data health check and restore (0.73.0)

- **Guide, Admin > Health:** **Check the data folder** reads every file and reports Good, Warning or Problem (empty or unreadable files, changed entries, a release that does not match its install, conflict copies, future-dated files, no admin); it writes only `_health/last-check.json`. **Restore the whole share from a backup:** choose a dated backup folder or the zip; the page compares it with the share; then **Fill the gaps** (adds missing, replaces only damaged files), **Replace from the backup** (type RESTORE; replaces every file that differs) or **Restore into a new empty folder** (then Change data folder on each terminal). Admins only; close launchers elsewhere first.
- **Spec:** new editor module `fp-health.js` (`FP.health.check, fromDir, fromZip, compare, restore, damage`). A restore never deletes: a replaced file is first copied to `_before-restore-<time>/`, every written file is read back and compared, and a report goes to `_health/restore-<time>.json`. Files only in the share are left alone. The share's own `_before-restore-*` and `_health` folders are never compared or restored.

## Reports (0.74.0)

- **Guide, Admin > Reports:** a report is a set of sections (a table read from a structure: its rows, a week or last days, a filter, grouping, totals; or a form or board) that asks for a week or date. **New report** and **Edit** make one (publisher or above); **Run…** asks for the week and shows it; **Print**; every run is recorded under **Recent runs**. A report is published, versioned and retired like a form. The Test pack includes "Weekly production" to try.
- **Spec:** new definition kind `report` (library/report/<id>/…), with `params`, `sections`, and reserved `recipients`, `schedule`, `channels`; new built-in structure `report-runs`; new kernel module `fp-reports.js` (`FP.reports`). Reports count as users of the structures and forms they name (Clean-up, retire checks). Email, PDF, text, center-duty and form-element callers are planned: `docs/roadmap/reports.md`.
