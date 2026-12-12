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
- **Publish** writes the document `form:<id>` (revision number added); the runner already prefers a cloud copy over the shipped one. **Needs SQL `0016_form_publishing.sql` (draft, owner runs it):** planner and admin may write `form:` documents. Until then Publish says it is refused. The editor is in the page list (`form-editor`) but on no PC profile yet.
- **Not built:** adding or removing stages, editing sign-off rules, blocks and maps (by design: that is engine work, not form editing); a new form from scratch (needs a starting template); history of old revisions (only the latest is kept; "go back" = Export file); checked only in the browser pane with sample data, not on a real planner PC against the real database.

## New forms, People and Settings (11 Dec 2026)

One new page, `ops/forms/form-page.html` (page id `forms`, offered to line, planner, hub and hosthub profiles), opens every form that is not the Shift sheet. With no form named it lists them: the shipped ones, the ones published from the editor (document `form:index`, which the editor updates on Publish; 0016 already lets planner and admin write it) and the trial Shift sheet.

- **One-screen forms** (`kind: "record"`). The editor's **New form** button makes one from a template (Your ID, Notes) and the author adds, renames (the key, until first publish), moves and removes questions. A Save writes ONE entry `{t:<form id>, operatorId, operatorName, at, term, rev, x:{<answers>}}` in the stream `form:<id>`; no SQL table. The page lists the last 10 entries and downloads all of them as CSV. Reports for these forms do not exist yet.
- **Document forms** (`kind: "docs"`, stage `kind: "list"`): a screen that edits rows of ONE shared document and saves it whole (`ops/forms/fp-doclist.js`, 9 tests). Shapes: `map` (people; nominal weights; weight limits), `array` (shifts), `set` (lines being tested; all ticked = null = every line). Only the one key in the document is replaced; everything else in it is kept. Supervisor PINs are scrambled on the page with the same salt and hash as the Shift sheet, and the typed PIN is never stored. Shipped definitions: `people.form.json` (supervisor ID and PIN gate once any supervisor has a PIN, as on the old page) and `site-settings.form.json` (lines, shifts, nominals, limits). The service decides who may save (planner, hub, host).
- **Editor**: opens any form from a list, shows columns of a list screen like fields (label, hint, limits; the structure stays fixed), previews record and document forms in the same preview window.
- The old Site setup page stays in place until these are checked on a real planner PC.
- **Not built:** reports or charts of a new form's entries, retiring a published form, more than one screen for a new form, rules between questions (show only when), choosing a column's data source, history of old revisions.

## Linked data: the reader and the Look-up field (11 Dec 2026)

Forms must not record twice what already exists. A form now **reads** existing data through one reader and **saves only keys**.

- **Where data lives** (unchanged): racks = table `racks`, key `serial`, written only by the host (ERP feed), read by everyone; operator entries = table `entries` (`stream` + `kind`, payload has the rest; append-only); settings, people, schedule, forms = documents by name. Forms never create tables.
- **`ops/forms/fp-sources.js`** (14 tests): named, keyed, READ-ONLY sources. Built in: `racks`, `people` (the PIN is never exposed), `needs`, `parts`, `lines`, `shifts`. A form may declare more in `def.sources`: `entries` of any stream (`latest:true` = newest entry per key, which is how "where did the last step leave this rack" works on an append-only store) or a list inside a document. Calls: `rows` (filters, sort, limit), `get` (by key; case and a leading FP forgiven), `find` (key first, then every word). Never throws: an unreadable source returns an empty list and a sentence. A form cannot replace a built-in source.
- **Filters**: eq ne in nin gt gte lt lte contains starts empty notempty yes no. A value `$values.<field>` means "what the operator already answered on this screen" (no answer yet = no rows, unless `ifBlank:"skip"`).
- **Field type `lookup`**: `{source, where, show, keep, free}`. The operator scans/types the key or taps Pick (search, 7 rows a page, 48 px). Saved: `x.<field> = <key>` and, only if asked (`keep`), `x.<field>_<column>` as a frozen copy. Controls: `ops/forms/fp-lookup-ui.js`, used by `form-page.html` and `form-runner.html`.
- **Editor**: the Look-up field has a source list, "show details", "also keep a copy of", filters (typed value or "what is in field X"), "not in the list"; the Form panel has "Data from other forms" (adds the entries of another published form, with the key chosen from its answers). Lint checks source, filters, columns.
- **Writing**: a form never edits a rack row (the host owns the table). It saves its own entry that holds the rack serial, as the Shift sheet's rack-claim does. Writing back into the ERP is a separate, larger job.
- **Not built yet**: a lookup that fills other fields of the same form from the chosen record (pre-fill), several pick lists on one screen cross-filtering live, record-level history view, reports joining racks to a form's entries.

## Rules, calculations, pre-fill, history (11 Dec 2026)

- **Rules between questions.** Any field you add can have `when` (show only when; several conditions = all must hold) and `requiredWhen`. Tests: is, is not, is one of, is none of, above, at least, below, at most, contains, is filled in, is empty. A hidden question is not asked and not saved (a stale answer typed before it hid is dropped). Rules read people and looked-up records by their id / key, and several-choices answers as a list. Pages update in place while typing (`ops/forms/fp-form-live.js`).
- **Calculated field** (`type: "calc"`): a formula over the screen's number fields (+ - * / ( ) round() min() max() abs(); no eval). Blank input or division by zero gives no value; a calculated field can have lowest/highest allowed and blocks Save when out of range; the result is saved as a number in `x`.
- **New kinds**: Pass / Fail (a two-button choice), Several choices (`multi`, saved as a list).
- **Pre-fill**: a Look-up field can fill other answers from the chosen record (`fill: [{from, to}]`, targets are text/number/choice fields you added); the operator can still edit them.
- **History and retire**: every Publish also keeps a copy (`form:<id>@<rev>`, same SQL rule 0016); the editor's History opens an old revision (it goes live only when published again). Retire takes a form off the terminals' Forms list and blocks direct opening; Bring back reverses it. Saved entries are never touched.
- Not built yet: more than one screen for a new form, repeating rows in a new form, reports/charts of a new form's entries, per-terminal-type visibility of a form, a photo/scan-capture field.

## Several screens and a table of rows (11 Dec 2026)

- **Screens.** A new form can have several screens (Add a screen / move / remove in the editor). The operator steps through them (Back, Next; the step buttons jump) and saves once, on the last. Next is greyed until the current screen is valid; Save checks everything and jumps to the first screen with a problem. Field keys are unique across the whole form, so rules, calculations and pre-fill can look across screens.
- **Table of rows** (one per form, on any screen; `stage.rows = {title, addLabel, minRows, maxRows, fields}`). The operator adds rows (each row asks the table's questions again); blank rows are ignored. A submission saves ONE ENTRY PER ROW: the screens' answers plus that row's, with `row`, `rows` and a shared `sub` id, so a row that names a rack can be read back by rack (`entries` source, latest per key). With no rows the submission is one entry. Rows can use rules (`when`), look-ups and the other kinds, but not calculations.
- Engine: `checkRecord` / `buildRecord` in `fp-staged.js` (errors carry the screen and row); editor operations `addStage`, `moveStage`, `removeStage`, `addTable`, `updateTable`, `removeTable` in `fp-form-ops.js`. Single-screen forms made earlier keep working (same entry shape).
- CSV download gains a Row column. Not built: reports/charts of entries, a "show on" choice per terminal type, a photo/scan field, per-row pre-fill, calculations inside a table.

## Who sees a form, and reading its entries (11 Dec 2026)

- **Show on.** A form made in the editor can be offered only to some kinds of PC: Line terminals, Planner PCs, the hub (Form panel in the editor; saved as `showOn` on the form and in `form:index`). Nothing ticked (or all three) = every PC. The hub and host always see every form. This only decides what the Forms list OFFERS; it is not a security setting (a direct link still opens, the database rules decide who may read or write). The shipped People and Settings forms are unchanged (offered to every PC that has the Forms page).
- **All entries** (button on a form made in the editor; `ops/forms/fp-entries-view.js`, 5 tests): newest first, a search box (every word, across names, terminal and answers), a From / To day range, "newest per <answer>" (the latest entry for each rack, line, ...), 8 per page, and a CSV of exactly the list on screen. Works on this PC's copy of the form's entries.
- The Forms list also carries a "Shift sheet (trial)" tile. The trial Shift sheet (`shift-form`) now also has its own entry on the line, hub and host-hub menus (`app-layouts.js`).

## Table calculations, scan and photo fields, charts (11 Dec 2026)

- **Inside the table:** a Calculated field may now sit in the table of rows. Its formula can use the row's own numbers and the numbers on the other screens (for example weight / length); limits apply per row and an error names the row. A Look-up field in a row can fill other fields in the same row (for example the rack's colour). Each saved row entry holds the calculated number.
- **Scan a code** (new field type): a box a barcode scanner types into (Enter moves on). Optional "Expected format": a pattern the whole answer must match (for example `RK[0-9]{3}`) with your own message; Short text can use the same pattern.
- **Photo** (new field type, forms made in the editor only, not in repeating parts): the operator takes a picture (or picks a file); `fp-photo.js` shrinks it on the PC (default 40 KB, editor limit 10 to 150 KB). Each photo is saved as its own entry in the stream `form:<id>:photo`; the form's entry holds only that entry's id, so terminals filling forms in never download photos. The All entries list shows a View button that loads the photo. NOT tested on a real camera or a real database: only a picture picked as a file in the preview.
- **Charts** in All entries (List / Chart): any number or calculated field over time (lowest, average, highest, latest, how many outside the limits, limit lines, red dots outside), a count per answer (choice, rack, colour, yes/no, several choices ...), or entries per day. It follows the same search and date filters as the list.

## Next steps (in order)

1. Replay a real export from the cloud (owner makes it; nothing with plant names committed) and cover the paths listed above.
2. Number pad (the old page has one: `PAD` in `shift-sheet.html`) and the on-screen keyboard rules (`docs/KEYBOARD-AND-FOCUS.md`); test on a real touch terminal.
3. Editor: open a definition, change labels, order, required, limits, stage text; preview at 1920x1080 and 1366x768; Publish (needs SQL `0016`: planner and admin write `form:*` documents, terminals insert `form:*` streams).
4. Then the other forms (People, Settings, then new ones).
