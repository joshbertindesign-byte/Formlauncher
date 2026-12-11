# Staged forms: the foundation of the cloud form editor (draft, 11 Dec 2026)

Status: **Design plus a tested engine. Nothing is wired to a terminal yet.** Owner decisions behind it (11 Dec 2026): the Shift sheet is the first form and is built as the foundation of the editor; planner and admin publish forms; typed name plus PIN replaces signature capture; forms never create SQL tables; table rows are one entry per row.

## Why "staged"

The Shift sheet is not four forms. It is **one running record** (a "case") that is opened (Start shift), added to many times (Hourly check, Rack claims), changed in the middle (Changeover) and closed (End shift). Anything that works like that is a staged form: a shift, a changeover job, a batch, a maintenance ticket. A plain form (one screen, one save) is a staged form with one stage that opens and closes the case in the same save.

## The pieces

| Piece | What it is | Who writes it |
|---|---|---|
| **Definition** | One JSON document `form:<id>` in the `documents` table | Planner or admin, through the editor |
| **Case** | The open record. Found by a key (for the shift: the line) as "the last open entry with no close" | Derived from entries, never stored |
| **Stage** | One screen: fields, blocks, a Save button, and what a save does to the case (open, keep open, replace the run, close) | The definition |
| **Repeat** | A stage or field group that repeats once per row of a collection (dies A, B, C). One entry per row | The definition |
| **Block** | A ready-made live panel (dies of the run, racks feed, unclaimed-rack claims, parts left by the last shift). Placed by name, never edited by the form author | Code, reviewed |
| **Helper** | A named piece of code a definition may call (weight limits for a part, carry-over matching). No formula language and no code in definitions | Code, reviewed |
| **Entry** | One row in the `entries` table, `stream = 'shift'` for the Shift sheet (kept so reports keep working), the form's own stream for new forms | The engine |

The database is never changed by a form. Definitions go in `documents`; everything saved goes in `entries` (see section 6 of the catalogue for the table rule).

## Definition format v1 (`fp: "staged", v: 1`)

```
{ fp, v, id, title, stream,
  case:   { key: "line", openStage, closeStage, idPrefix },
  lookups: { name: { doc: "operators" | "config" | ... } },
  collections: { dies: { from: "helper:runDies" } },
  stages: [ { id, title, needs: "closed"|"open", fields: [...], blocks: [...],
              repeat: { over: "dies", fields: [...] },
              saves: [ { t, per?: "dies", map: { entryField: "path" } } ],
              effect: "open" | "keep" | "close" | "newrun", saveLabel } ] }
```

**Field types (all from the inventory Must list):** `text`, `longtext`, `number` (unit, min, max, step), `choice` (fixed list or a lookup), `yesno`, `status` (a choice shown as large buttons), `person` (badge scan or typed ID, resolves a name from the `operators` document, optional required role), `signoff` (a supervisor's typed ID plus PIN, only asked when a rule trips), `note` (fixed instruction text), `time`/`date`.

**Rules (declarative):** `required`, `when` (show only when), `limits` (min, max, or `helper:` for limits that come from data), and `signoffWhen` (a list of conditions; if any is true the stage needs a supervisor sign-off before Save).

**Paths** in `map`: `values.<field>`, `row.<field>` (inside a repeat), `case.<field>` (the opening entry), `ctx.now|term|person|run`, `const:<text>`. No arithmetic, no scripting.

## Compatibility rule

The Shift sheet's definition writes the **same entry shapes the current page writes** (`shift-start`, `hourly`, `run`, `run-summary`, `shift-end`, `partial`, `rack-claim`, `rack-dismiss`), so the Production report, Goal Tracker and any other reader keep working. Old and new pages can run side by side on the same data; this is how the switch will look seamless.

## What exists now (11 Dec 2026)

- `ops/forms/fp-staged.js` (+ `fp-staged.test.js`, 12 tests): the engine.
- `ops/forms/fp-shift-pure.js`: the Shift sheet's screen-free logic, GENERATED from the `==PURE==` block of `shift-sheet.html` by `make-shift-pure.js` (`--check` fails if they differ), so there is one implementation.
- `ops/forms/fp-shift-adapter.js` (+ `fp-shift-adapter.test.js`, 9 tests): the Shift-sheet rules that are code on purpose (dies of a run, carry-over, weight limits, supervisor PIN) and the context the engine needs. The tests play a whole shift: start, hourly with sign-off, changeover, end, next-shift carry-over, rack claims.
- `ops/forms/shift-sheet.form.json` (+ generated `.form.js` from `make-form-js.js --check`): the definition.
- `ops/forms/form-runner.html`: draws any staged definition (cover, stages, repeats, blocks, sign-off, badge scan). `form-runner-demo.js` gives it made-up data for `?demo=1` and is NOT in the release zip.
- Registered as page `shift-form` in `app-layouts.js` and listed in `ops/release/manifest.txt`, but **no PC profile offers it yet**: the old Shift sheet stays the floor page until the owner says otherwise.

Checked in the browser pane (demo data, 1366x768): the cover, start, hourly (with a failed check and an out-of-range weight blocking Save until a supervisor signs), changeover and end all work and write the same entry types as the old page. Not checked: a real cloud sign-in, a real terminal, a touch screen, 1920x1080 by eye.

## Next steps (in order)

1. Side-by-side replay: feed real shift entries (exported from the cloud, no plant names committed) through both pages and compare what each would write.
2. Number pad and the on-screen keyboard rules (`docs/KEYBOARD-AND-FOCUS.md`); test on a real touch terminal.
3. Editor: open a definition, change labels, order, required, limits, stage text; preview at 1920x1080 and 1366x768; Publish (needs SQL `0015`: planner and admin write `form:*` documents, terminals insert `form:*` streams).
4. Then the other forms (People, Settings, then new ones).
