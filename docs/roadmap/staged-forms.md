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

## Replay results (11 Dec 2026)

Tools: `ops/forms/replay.js` (rebuilds what a person typed from RECORDED entries and checks the engine writes the same entry; prints counts and field names only, so real data stays out of the repository) and `ops/forms/compare-entries.js` (compares two entry lists, ignoring ids and times).

1. **Recorded entries** (the only real shift data on the owner's PC: test entries from 8 Dec 2026): 3 shift-start, 3 hourly, 3 shift-end, all replayed the same. This found one real difference, now fixed: counts (`pieces`) are saved as numbers by the old page, as text by the first version of the engine (`"store": "number"` in the definition).
2. **Old page against new runner, same inputs, driven in the browser pane with made-up demo data:** a full shift on a line with two dies (one with two cuts): start, hourly with a failed gauge check and an out-of-range weight signed off by a supervisor, a second hour with idle and start-up dies, a rack claim, changeover to another order with partial racks, end of shift with a hand-over, and a next shift whose carried-over parts do not fit (orphaned as a partial rack). **13 of 13 entries identical**; a deliberately altered copy was caught, so the comparison does detect differences.
3. Real data showed three shift-end entries within 3 seconds and doubled hourly entries (a double tap saved twice). The runner cannot do that: a save in progress ignores a second tap, and once a shift is closed the End stage is no longer offered.

Not covered yet: the "start with the parts left by the last shift" (adopt) path, supervisor with a PIN set, a trainee badge on the hourly stage, more than 3 dies, and real cloud entries from the floor (they live in the cloud database; replaying them needs an export the owner makes, with no keys shared). 

## Number pad (11 Dec 2026)

`ops/forms/fp-numpad.js` (+ `fp-numpad.test.js`, 6 tests on the key rules) is the old page's pad, same keys (`7 8 9 back Clear / 4 5 6 . Next / 1 2 3 0 Done`), as a shared module. A box asks for it with `data-pad="1"` (+ `inputmode="none"`); number, ID, supervisor ID and PIN boxes do. It sits along the bottom, scrolls the box into the free area, `Next` goes to the next pad box (it reached the supervisor box that appears when a weight is out of range), `Done` closes it, tapping a normal button closes it, a real key (keyboard or bar code scanner) tucks it away and tapping the box brings it back. Number boxes are now text boxes with no Windows keyboard (as on the old page), so range checks are done by the engine, not the browser. Checked in the browser pane at 1366x768 with real taps; the full-shift replay still gives 13 of 13 identical entries. **Not checked: a real touch screen, 1920x1080 by eye, night mode.** The text keyboard for plain text boxes is not built (the shift form has none).

## Form editor (11 Dec 2026)

`ops/forms/form-editor.html` (+ `fp-form-ops.js`, 13 tests) edits a staged definition. Three columns: stages, fields of the picked stage, settings of the picked field; a problems strip at the bottom; Undo / Redo; Preview; Export file; Back to published; Publish.

- **Three kinds of field.** *fixed* (reports depend on it): label and hint only. *adjustable*: also required, limits, unit. *yours* (added in the editor): anything, can be removed. Locks are marked `lock` in the definition; added fields carry `custom:true`.
- **Where a custom field's answer goes:** inside the entry, as `x: { fieldName: value }` on the stage's main entry (`primary:true` save; per die for "for each die" fields). No reader changes, no SQL table: the owner's rule that forms never create tables holds. Numbers are stored as numbers.
- **Field kinds a form author can add:** short text, long text, number (limits, unit), choice (typed list), yes/no, date, time, who (badge/ID), fixed text.
- **Checks before Publish** (button stays grey while any fails): unique ids, labels present, limits sane, choices have 2+ different options, and compared with the shipped definition: no fixed field or stage removed, none retyped, none made optional.
- **Preview** is the real runner in an inner window with sample data, fed the working definition, at 1366x768 or 1920x1080, any stage. Nothing is saved to the cloud.
- **Publish** writes the document `form:<id>` (revision number added); the runner already prefers a cloud copy over the shipped one. **Needs SQL `0015_form_publishing.sql` (draft, owner runs it):** planner and admin may write `form:` documents. Until then Publish says it is refused. The editor is in the page list (`form-editor`) but on no PC profile yet.
- **Not built:** adding or removing stages, editing sign-off rules, blocks and maps (by design: that is engine work, not form editing); a new form from scratch (needs a starting template); history of old revisions (only the latest is kept; "go back" = Export file); checked only in the browser pane with sample data, not on a real planner PC against the real database.

## Next steps (in order)

1. Replay a real export from the cloud (owner makes it; nothing with plant names committed) and cover the paths listed above.
2. Number pad (the old page has one: `PAD` in `shift-sheet.html`) and the on-screen keyboard rules (`docs/KEYBOARD-AND-FOCUS.md`); test on a real touch terminal.
3. Editor: open a definition, change labels, order, required, limits, stage text; preview at 1920x1080 and 1366x768; Publish (needs SQL `0015`: planner and admin write `form:*` documents, terminals insert `form:*` streams).
4. Then the other forms (People, Settings, then new ones).
