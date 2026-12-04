> **PARKED (3 Dec 2026): not a plan.** Kept for reference only. No long-term roadmap until the one-terminal trial has run; the only plan is docs/roadmap/rescope-first-terminal.md. Features come back only when the trial needs them.

# Roadmap: Reports (a report definition that can view, make a PDF, send an email, and later send a text)

Status: **Build step 1 done in 0.74.0** (the `report` definition kind, `report-runs`, Admin > Reports: list, make, run with a week or date, print, history; a sample report in the Test pack). Steps 2 onward (email, callers, PDF, text) not built. Agreed direction (owner, 2 Dec 2026). Decided: a report is a library definition; sections can be an existing display form or a table straight from a structure; any form may run a report on save; PDF by the host with Edge headless (to test); the weekly report is Monday 07:00 to start and is adjustable because it is a definition. Still open: recipients (question 4). Replaces the idea that the weekly schedule report is special: it is one report among many.

## What the owner asked for

A **report type** in the platform. A report can produce a PDF, send an email and, in future, send a text. **Responsibilities (centers) can call a report, and so can form elements, for example on save.** The weekly exceptions report to admins (`docs/roadmap/schedule-and-goals.md`, "Weekly exceptions") is the first report; its content is pack content, not code.

## The idea in one picture

```
 a caller                       a report (a definition, delivered by a pack)          a channel
 ---------                      -------------------------------------------           ---------
 a center's duty (weekly)  -->  what it shows (sections), its parameters,        -->   view / print on screen
 a form: on save, or a button   who gets it (center members, roles, people,      -->   PDF file
 Admin > Reports: Run now       approved-domain addresses), its subject            -->   email (outbox/email, exists since 0.70)
 (later) a script or bridge     and wording                                        -->   text (later)
                                          |
                                          +--> every run is recorded (report-runs): who or what called it, the parameters, when, what was made, what was queued
```

## Decisions proposed

1. **A new definition kind, `report`**, in the library, like forms, structures and functions: versioned, published by a publisher, retired, delivered in packs, with Find, drafts and an editor pane. (The approved-domain list was a built-in structure because it is one list; a report is real content that packs must carry, so it is a definition.)
2. **Two kinds of section (owner: both).** A report is a list of **sections**. (a) A **display section** shows an existing read-only form or board (the pilot's production report and needs board already are), given the report's parameters (week, line, profile, ...). (b) A **table section** reads a structure directly: structure, window (this week, last 7 days, a shift...), filter, optional group-by, columns and totals, with formula columns using the platform's own formulas. A table section is small and fixed (no free query language); anything it cannot say is built as a display form.
3. **Channels are separate from content.** The same report goes to any of its channels: **view** (on screen, print), **PDF**, **email**, **text** (later). Each channel is a job file in `outbox/<channel>/` with the same shape as the email job (written whole, picked up by the host, status file back), so the host's sender grows into one **dispatcher**.
4. **Every run is an entry** in a built-in structure `report-runs` (report and version, parameters, caller, time, the jobs it queued, their states). It gives history, "did the Monday report go?", and de-duplication.
5. **A run has a key** (report + parameters + period, for example `weekly-exceptions:2026-W49`). A second call with the same key does nothing: several open terminals can all try on Monday morning and one report goes out.
6. **Who may call a report is set by the report** (a center, a role, "any form that names it") and **who may receive it is set by the report's recipients** (members of a center, roles, people, extra addresses in an approved domain). Recipients are checked when the job is queued, not when the report is written.

## Callers

| Caller | How |
|---|---|
| **A center's duty** | A duty gains an optional **schedule** (weekly day and time, or daily) and a **runs: report**. When it falls due, a launcher that is open runs it (the key stops duplicates). If nobody is shown the result or it fails, the center's escalation ladder applies as for any missed duty. Works on the always-on schedule-display terminal. |
| **A form element** | A **Run report** element on a form: **on save** (after the entry is saved, with the saved record's values as parameters) or **a button**. Examples: a quality hold form emails the hold report; an end-of-shift form prints the shift sheet. |
| **Admin > Reports** | Run now, preview, last runs, and who received what. |
| **Later: a host script or bridge** | Through the shared converter and the same job files. |

## Guard rails

- Email only to **approved domains**, one sender mailbox (existing rules, `docs/EMAIL-GROUNDWORK.md`).
- **No loops:** a report run never triggers another report, and a form that runs a report on save cannot be saved by a report.
- **Limits:** a report has a daily maximum number of runs and recipients (a mistake cannot mail hundreds of people); attachments are size-limited.
- **A report cannot show what its caller cannot see** where a form already restricts it; a run made on schedule uses the report's own role, stated in the report.
- Failure is visible: the run is recorded as failed with the reason, and the duty is not met.

## PDF

The browser can print a page to PDF only through its print dialog, which a scheduled run cannot press, and the platform may not use a PDF library. Options, in order of preference:

1. **The host makes it.** The platform writes the finished report as one self-contained HTML file in `outbox/pdf/`; the host's dispatcher turns it into a PDF with Edge in headless mode (`msedge --headless --print-to-pdf`, Edge is already on every PC) and attaches it to the email job. **To verify on the real host before this is committed to.**
2. A small PDF writer in the platform for plain tables and text only (no library): possible, but each layout is more work.
3. On screen: the person prints to PDF themselves (works today for any board).

## Text messages (later)

The channel is reserved (`outbox/text/`, the same job contract). No service is chosen; likely options are an email-to-text gateway or a company messaging service, to be decided with IT. Nothing here depends on it.

## Build order

1. The `report` kind, `report-runs`, the Admin > Reports pane (preview, run now, history). Channel: **view and print**. A test report in the Test pack.
2. The **email channel** for reports (uses `FP.email.queue`; the HTML body from the sections). Delivery waits on the host sender script (`responsibility-center-email.md`, step 3, decision 5).
3. **Callers:** the center duty schedule, then the form element (on save, button).
4. The **PDF channel** (host dispatcher), after the Edge headless test.
5. **Text**, when a service is chosen.
6. Then the **weekly exceptions report** itself as pack content in the schedule pack (`schedule-and-goals.md`).

## Owner's answers (2 Dec 2026)

- **Any form** may run a report on save (the form's builder chooses). Decided.
- **PDF by the host with Edge headless: yes**, to be tested on the real host. Decided.
- **A report is a library definition.** Decided.
- **Sections: both kinds** (display form, and table straight from a structure). Decided.
- **The weekly report (the plant manager's weekly report in `schedule-and-goals.md`): Monday 07:00 to start**, chosen by me for the owner; it is a field of the definition and can be changed whenever needed.
- Still open: recipients.

## Open questions for the owner

1. **A report is a library definition** (versioned, in packs), not a built-in list. Agreed?
2. **Sections are existing display forms/boards**, so reports look like the screens people already know. Is that enough, or should a report be able to pull its own table straight from a structure?
3. **A form that runs a report on save:** may any form do this (the form's builder chooses), or only forms a publisher approves for it?
4. **Recipients:** center members plus fixed addresses in approved domains; is a person's own email enough, or must a center hold a shared mailbox address as well?
5. **The weekly report's day and time**, and whether admins also want it on screen on the schedule display.
6. **PDF:** may the host run Edge headless to make PDFs (to be tested on the host)?

## Built in 0.74.0 (step 1)

- `kernel/fp-reports.js`: `FP.reports.check, list, resolveParams, run, render, print, runs`. A report definition (`kind: 'report'`, `sites` like every definition) has `params` (week, date, text, number; defaults `thisWeek`, `lastWeek`, `today`, `yesterday`), `sections` (a table from a structure, or a form) and room for `recipients`, `schedule`, `channels` (shape-checked only).
- A table section: `structure`, `source` (`items` or `entries`), `window` (`week` by the week parameter, `days`, or `all`; by `lastAt`/`writtenAt` or a named date value), `filter` (a formula), `group`, `columns` (a value name or a formula, with a total: sum, count, avg, min, max), `sort`, `limit`.
- A form section shows the form read-only. **Not yet:** passing the report's week to a form section; a form section in email or print output is as rendered on screen.
- A section that fails says why; the other sections still run. Every run is an entry of the built-in structure `report-runs` (report, version, key, parameters, caller, state, problems). `run(id, params, { once: true })` does nothing if the same key already ran.
- A structure read only by a report is not offered for retiring in Admin > Clean-up; a report using a retired structure is refused at publish.
- Admin > Reports: list, **New report** and **Edit** (a structured editor), **Run** with parameters, **Print**, **Retire**, and the recent runs. Reports are not on the editor's map yet (Find, drafts).
