# Handover: forms editor, form engine and everything built on it (written 13 Dec 2026)

Written by the agent that built this work, for the main agent (terminal deployment and health). **That agent will not pick this work up again.** Assume you know nothing about it. Everything below was read from the repository and from tests run on 11 Dec 2026; where something could not be checked, it says so in plain words.

This is NOT the same as `docs/HANDOVER-FORMS-EDITOR-2026-12-11.md`. That older document is about the old `kernel/` editor and the state at 0.1.39 (it says SQL 0001 to 0014); it is out of date for the cloud forms work described here. Nothing in `kernel/` was touched by this work.

Plant-specific names (PC names, accounts, addresses, share paths) are not written here: the repository is public.

---

## 0. The whole thing in twelve lines

1. Forms on the floor terminals now come from a **form engine**: a form is a JSON **definition** stored as a cloud document `form:<id>`; terminals render it and save **entries** into a stream. One engine file (`ops/forms/fp-staged.js`) holds the rules for all of it.
2. A **planner** (or admin) builds and publishes forms in the **form editor** (`ops/forms/form-editor.html`). Published forms are listed for terminals in the Forms page (`ops/forms/form-page.html`) from the cloud document `form:index`.
3. The editor can now: add fields of 15 kinds, add several screens, add a table of rows, link to existing data (racks, people, needs, parts, lines, shifts, other forms' entries), show or require fields by rule, calculate numbers with limits, scan with a format check, take photos, restrict which kinds of PC offer a form, keep revision history, retire a form.
4. Operators get an **All entries** view per form: search, date range, newest-per-answer, CSV, and charts.
5. A trial copy of the **Shift sheet** runs on the same engine (`form-runner.html`, page id `shift-form`). The real Shift sheet page (`ops/goal-tracker/shift-sheet.html`) is untouched and is still what the floor uses.
6. Every line of this is on `main`, last commit of my work `0f0cd3f`. The `ops/release/VERSION` file is now 0.1.50 and every release tree from 0.1.47 up contains all of my work. **I cannot see from here which release zips were actually built and published; you can.**
7. **Nothing has ever been run on a real terminal, a real planner PC, a real database, a real camera, a real barcode scanner or a real touch screen.** All checks were: unit tests in node, and the editor's preview on a local test server with a **demo data layer** (made-up racks 501 to 509). The owner did confirm one thing: after 0.1.46 the publisher on a real planner PC published a form and it appeared on a terminal's Forms page ("it worked", 11 Dec).
8. SQL: `0016_form_publishing.sql` (planner/admin may write `form:%` documents) is the only SQL this work needs. The owner ran it (publishing worked afterwards). **The next free SQL number is now 0018** (0017 is Multiscan, yours).
9. The biggest open risks, in order: (a) photos are pulled by the whole stream, not one at a time (section 12, item A1); (b) nothing verified on real hardware (A2 to A6); (c) two planners can overwrite each other's publish (B1); (d) screen-fit (no-scroll) is not enforced for forms that authors build (B2).
10. Not built, the owner already knows: signature/drawing capture, writing back into other data (forms only write their own entries), sign-off by a second person, correcting a saved entry, per-form fill permissions, print/PDF.
11. All unit tests pass (counts in section 11). One pre-existing check, `node ops/forms/make-form-js.js --check`, reports three `.form.js` files "out of step"; it is line endings only (identical data), it was the same on a clean tree before my changes, and I did not fix it.
12. The owner is not a programmer and is on a deadline. Plain words, small verified steps, say what is untested. Ask before pushing or releasing.

---

## 1. Release and git state (read this before telling the owner anything is "live")

| What | State |
|---|---|
| Branch | `main` of the public repo. My clone was `C:\BavarianApps\FormlauncherWork` (repo-local git identity `Claude <noreply@anthropic.com>`). |
| My commits, in order | `552aa57` People and Settings as forms; `ff9bef3` data reader + Look-up field; `5eb1572` rules, calculations, pre-fill, history, retire; `12306ca` several screens + table of rows; `264517d` show-on + All entries; `0f0cd3f` table calculations/pre-fill, scan and photo fields, charts, menu entry for the trial Shift sheet. All pushed. |
| Releases that contain them | 0.1.46 contains `552aa57` only (People, Settings). Every release tree from **0.1.47** (commit `9bb8e5c`, message "Release 0.1.47") up to **0.1.50** (`d13662e`) contains all six. I checked this with `git merge-base --is-ancestor` on the trees; I did not check whether each zip was built or published. |
| New files that must be in the zip | `ops/release/manifest.txt` already lists every forms file: `form-runner.html`, `fp-staged.js`, `fp-shift-pure.js`, `fp-shift-adapter.js`, `shift-sheet.form.js`, `fp-numpad.js`, `fp-form-ops.js`, `form-editor.html`, `form-page.html`, `fp-doclist.js`, `fp-sources.js`, `fp-lookup-ui.js`, `fp-form-live.js`, `fp-photo.js`, `fp-entries-view.js`, `people.form.js`, `site-settings.form.js`. **Any new script added to a page in `ops/forms/` must also be added to the manifest or it is not in the zip.** I forgot this once and fixed it before the commit. |
| Not shipped (by design) | `ops/forms/form-runner-demo.js` (sample data for local testing), all `*.test.js`, `compare-entries.js`, `replay.js`, `make-*.js`. |
| Menu entry added in `0f0cd3f` | `ops/data-layer/app-layouts.js`: page id `shift-form` ("Shift sheet (form engine, trial)") is now on the **line**, **hub** and **hosthub** profiles. Planner is NOT given it. If the owner has a stored cloud document `app-layouts`, that replaces the file and the entry will not show until the document is changed too. |

**What the terminals only get through a release:** the page files. **What they get without a release:** form definitions (cloud documents) the planner publishes.

---

## 2. How the pieces fit (architecture in one page)

```
 PLANNER PC                                   CLOUD (Supabase)                         TERMINAL / HUB
 form-editor.html  --putDoc-->  documents: form:<id>  (the definition, rev, history, retired)
   (fp-form-ops.js edits,                     form:<id>@<rev>   (snapshot of each revision)
    lints, previews)                          form:index        ({version:1, forms:[{id,title,kind,rev,showOn?}]})
                                                   |
                                                   v   getDoc on page open
                                              form-page.html  (lists forms; renders docs forms and record forms)
                                              form-runner.html (the trial Shift sheet only)
                                                   |  fp-staged.js = the rules (checks, calculations, building entries)
                                                   |  fp-sources.js = the data reader (racks, people, needs, parts, lines, shifts, other forms' entries, documents)
                                                   |  fp-lookup-ui.js = the Look-up control
                                                   |  fp-form-live.js = show/hide/required-when/calculated display in the page
                                                   |  fp-photo.js = shrink a picture
                                                   |  fp-entries-view.js = search/filter/summarise for the All entries view
                                                   v  addEntry(obj, stream)  -> PC outbox -> batched send
                                              entries: stream "form:<id>"  (one row per saved entry; one row per table row)
                                                       stream "form:<id>:photo"  (one row per photo)
```

* **One implementation of each rule.** `fp-staged.js` is a UMD file loaded by the editor (for preview and lint), the terminal pages and node tests. Do not copy rules into pages.
* **Forms never create SQL tables** (owner's rule). A form's data is `entries` rows in its own stream; its definition is a `documents` row.
* `ops/data-layer/fp-data.js` is the only thing that talks to the database. The forms pages call: `getDoc`, `putDoc`, `addEntry(obj, stream)`, `entries(stream)`, `pull(stream)`, `pullRacks`, `getRacks`. `fp-clock.js` is loaded first on every page (site clock).
* **Three kinds of definition** (field `kind`): `record` (made in the editor, this is the main case), `docs` (a list of rows kept in one document: People, Settings), and the Shift sheet (the original staged form, shipped as `shift-sheet.form.js`).
* The editor can edit all three kinds but only `record` forms get screens, tables, sources, Show on and photos. The Shift sheet is "tunable" (labels, hints, limits, extra fields) but its structure and what it feeds to reports are locked (`lock: fixed|tunable|custom`, see `lockOf` in `fp-form-ops.js`).

---

## 3. Data formats you will need

### 3.1 A record definition (`kind: "record"`), shape

```
{ fp:"staged", v:1, id:"rack-weigh", kind:"record", title:"Rack weigh", stream:"form:rack-weigh",
  rev: 3, publishedAt:"...", history:[{rev,at,note?}, ... max 30], retired?: true, showOn?: ["line","hub"],
  sources?: [ {name, type:"entries", stream, entryKind, key, latest} | {name, type:"doc", ...} ],
  stages: [ { id:"main", title, needs:"any", effect:"keep", saveLabel:"Save",
              fields:[ {name,type,label,hint?,required?,custom?:true,lock,...type options} ],
              rows?: { minRows, maxRows, fields:[...] },       // the table; allowed on ONE screen per form
              saves:[ {t:"rack-weigh", primary:true, map:{...}} ]   // only the first screen saves
          }, ...more screens (custom:true) ] }
```

* The first screen is fixed (cannot be removed or moved). Added screens have `custom: true`.
* Field `name` is the key under which an answer is saved. Editor-added fields get names like `x_text_2`, `x_lookup_1` (type + counter). **The name is the permanent column name in saved entries; see item B4 about renaming.**
* Field types the editor can add (`FIELD_TYPES` in `fp-form-ops.js`): `text`, `longtext`, `number`, `choice`, `yesno`, `passfail` (a Choice preset: Pass/Fail), `multi` (several choices), `calc` (calculated), `date`, `time`, `person` (badge/ID), `lookup`, `scan`, `photo`, `note` (fixed text). `status`, `hour`, `pin` exist only on the Shift sheet.
* Field options that exist (`KEYS.custom`): label, hint, required, `name`, options, min, max, `source`, `where`, `show`, `keep`, `free`, `fill`, `formula`, `decimals`, `when`, `requiredWhen`, `pattern`, `patternHint`, `maxKB`.
* Rules (`when`, `requiredWhen`) are one condition or an array (= all must hold). Operators: `eq ne in notIn gt gte lt lte contains blank filled`; values may be arrays. They compare people and Look-up records by id/key, not by object.

### 3.2 A saved entry (what the reports/readers see)

One entry per save of a plain form; **one entry per filled table row** for a form with a table. Built by `buildRecord(def, input)` in `fp-staged.js`. Shape of the stored row: `entries(stream="form:<id>", kind=<save's t>, at, term, payload)`, payload =

```
{ operatorId, operatorName, t:"rack-weigh", at:"2026-12-11T14:25:00" (site-local, no zone),
  sub:"<one id shared by all rows of one save>", term,
  x:{ <fieldName>: value, ... },          // custom answers; numbers stay numbers; lookup = the key; multi = array
  row:1, rows:2 }                          // only for table forms; row is 1-based, rows is how many rows were saved
```

* A Look-up answer is saved as `x.<field> = key` plus `x.<field>_<col>` for every column in the field's `keep` list (so the report does not have to join). `free` allows a typed value that is not found (saved as typed).
* Fields hidden by a rule are **not saved** (a stale hidden answer is dropped).
* Calculated fields are saved as numbers, rounded to `decimals` (default 3).
* A photo field saves the **id of a photo entry** (see 3.3), not the picture.

### 3.3 Photos

* Shrunk on the PC by `fp-photo.js` (`FpPhoto.shrink(file, {maxKB})`): longest side 640 px, JPEG quality lowered from 0.7 to 0.3, then the size reduced, until it fits `maxKB` (default 40; the editor allows 10 to 150). In the one test a 1200x900 picture came out at 36 KB.
* On Save, `uploadPhotos()` in `form-page.html` writes each photo as its own entry `{t:"photo", form, data:"data:image/jpeg;base64,...", term, at}` into stream `form:<id>:photo` (via `addEntry(obj, stream)`, so it goes through the PC outbox like everything else), and puts the new entry id into the answer.
* The All entries list shows a **View** button; `showPhoto(id)` calls `L.pull(stream)` and then reads the entry from the PC store. See item A1 for why this is a problem at volume.

### 3.4 Documents (all in `public.documents`)

| key | content | who writes |
|---|---|---|
| `form:<id>` | the live definition, with `rev`, `publishedAt`, `history`, maybe `retired` | planner/admin (policy from 0016), host/admin already could |
| `form:<id>@<rev>` | snapshot of that revision (no history) | same |
| `form:index` | `{version:1, forms:[{id,title,kind,rev,showOn?}]}`, sorted by title; a retired form is removed | same |

The shipped forms (`shift-sheet`, `people`, `site-settings`) are NOT in `form:index`: the page adds them itself (People and Settings tiles, plus "Shift sheet (trial)"). A published `form:people` document would override the shipped definition of the same id.

---

## 4. The data reader (`ops/forms/fp-sources.js`) and the Look-up field

This is what the owner asked for most ("link to existing data so we are not re-recording racks or anything else twice").

* **Read-only, keyed sources.** Built in: `racks` (key: serial; a rack row is written only by the host/ERP feed, so a form can look a rack up but never change it), `people` (the PIN is never exposed; a whitelist of fields), `needs` (key: line + priority), `parts`, `lines`, `shifts`. A form can declare its own `sources` in the definition: type `entries` (another form's stream, with `entryKind`, a `key` field and `latest: true` to keep only the newest entry per key) or type `doc`. A form cannot redefine a built-in source name.
* API: `FpSources.create(L, {sources, maxAgeMs})` returns `{names, describe, rows, get, find, keyOf, refresh}`; helpers `catalogue()`, `entriesSourceOf(formDef,{key})`, `test/matches/resolveWhere/sortRows`, `OPS`, `OP_TEXT`, `BUILTIN`, `keyOfRow`.
* Filters (`where`): `eq ne in nin gt gte lt lte contains starts empty notempty yes no`. A value `$values.<field>` means "the operator's answer in that field"; if it is blank the filter matches nothing unless `ifBlank:"skip"`. The reader never throws: it returns `{rows|row, error}`.
* Refresh limits: racks via `L.pullRacks()` at most every 20 s (4 s timeout); entries sources via `L.pull(stream)` at most every 15 s.
* The **Look-up field** (`type:"lookup"`): `{source, where, show, keep, free, fill:[{from,to}]}`. UI in `fp-lookup-ui.js`: a scan/type box, a "Pick..." overlay (7 rows a page, a search box), a Clear button. Typing or scanning a key resolves it against the filtered rows; a key that is on another line or already counted is refused (this was tested with sample racks).
* **Pre-fill** (`fill`): picking a rack copies chosen columns into other fields on the same screen, or in the same table row (new in `0f0cd3f`; code in the `onSet` handler of `form-page.html`).
* The editor has a "Data from other forms" panel (`sourcesPanel`) to add another published form's entries as a source (choose the key field).

---

## 5. Rules, calculations, screens, tables (engine behaviour)

* **Show when / required when** (`when`, `requiredWhen`). Live in the page via `fp-form-live.js`: `apply()` toggles `[data-fld]`, `[data-star]`, `[data-calc]`.
* **Calculated fields**: formula language is `+ - * / ( )`, numbers, other numeric fields by name, and `round`, `min`, `max`, `abs`. A blank input or a division by zero gives "no value" (shown as a dash, never an error). Limits (`min`/`max`) apply to the result. Lint rejects an unknown field, a non-numeric field, or a loop. In a **table row** the formula may use the row's own fields and the answers on the other screens (`rowCalcs` in `fp-staged.js`). A calculated field is NOT allowed inside a "repeating part" (a different construct that only the Shift sheet uses).
* **Several screens**: Add a screen / move up / move down / Remove in the editor; the runner shows Back/Next/Save; Next is disabled until the screen's required fields pass; only the last screen has Save; one save writes everything. The draft survives Back.
* **Table of rows**: one table per form, on one screen, `minRows`/`maxRows`; rows are added and removed with 48 px buttons; blank rows are ignored; limits and rules work per row; errors name the row; each row is saved as its own entry with the shared header answers (that makes every row a full record for the reports).
* **Lint** (`lint(def)` in `fp-form-ops.js`) runs live in the editor and blocks Publish: lookup (source exists, where/show/keep/fill columns exist, fill targets are in the same group), calc, rules (a rule may only point at an earlier or same-screen field in the right group), multi options, unique field keys across the whole form, one table per form, only the first screen saves, photo only in record forms (10 to 150 KB), scan/text pattern must be a valid regular expression.

---

## 6. The editor (`ops/forms/form-editor.html`)

Three columns: screens, fields, properties. Header: form picker, New form, title, Undo/Redo, Preview, Export file, Back to published, History, Retire, Publish.

* **New form** creates a record form with a "who" field (badge/ID, required) and a Notes field, saved to a **local draft** in the browser (`localStorage` key `fp-form-draft:<id>`; see B5).
* **Preview** runs the real `form-page.html` in an iframe with the demo data layer (`?demo=1&preview=1`; stage changes by `postMessage`). It has 1366x768 and 1920x1080 size buttons. Nothing is saved in preview.
* **Publish** writes `form:<id>@<rev>`, `form:<id>` and `form:index` in that order (not one transaction; see B1), rev = published rev + 1, history trimmed to 30.
* **History** lists revisions; "Open in the editor" loads an old snapshot as the new draft (you must Publish to make it live).
* **Retire** sets `retired:true` and removes the form from the index; the form is still reachable by direct link and shows "It has been retired." Bring back reverses it (a new revision).
* **Form panel** (nothing selected): settings, who can change what (lock rules), **Show on** (Line terminals, Planner PCs, The hub; nothing or all ticked = every PC), Data from other forms.

---

## 7. The Forms page (`ops/forms/form-page.html`)

* Home: tiles for People, Settings, "Shift sheet (trial)" (opens `form-runner.html`) and every form in `form:index`, filtered by **Show on** (`forMe()`): the PC's profile is `window.FP_DEVICE.profile`, split on `+`; `host`, `hosthub` and `admin` count as hub; the hub sees everything; a form with no Show on is for every PC. **This only changes what is offered, not who may open or fill it** (direct link works; the database rules decide real access).
* A record form shows: the fields (per screen), a Save bar, "Recent entries" (this PC's copy), **All entries...** and **Download all as CSV**.
* **All entries** (`fp-entries-view.js`): newest first, 8 per page; search (every word, across names, terminal and answers including lists); From/To day; "newest per <answer>" (latest entry for each rack, etc.); a CSV of exactly the list on screen; a **List / Chart** switch. Chart: for a number or calculated field a line over time with min/average/max/latest, limit lines and red dots outside the limits; for a choice/lookup/text/yes-no/multi/scan/person field a count per answer (top 9 plus "others"); with nothing chosen, entries per day (last 14 days with entries).
* CSV: a BOM, one line per entry, columns When / By ID / By / Terminal / Row / then every field.
* Everything on this page reads **this PC's copy** of the stream (after a throttled `pull`).

---

## 8. Where each thing is (file map)

| File | Lines (approx., files have very long lines) | Job |
|---|---|---|
| `ops/forms/fp-staged.js` | 251 | engine: `holds` (rules), `evalFormula`, `calcsOf`, `rowCalcs`, `valuesWithCalcs`, `checkRecord`, `buildRecord`, `liveRows`, plus the original Shift sheet functions `check/build/resolve/openCase/stageAllowed` |
| `ops/forms/fp-form-ops.js` | 215 | editor operations and lint (pure functions, no screen code) |
| `ops/forms/fp-sources.js` | 188 | the data reader |
| `ops/forms/fp-lookup-ui.js` | 88 | Look-up control |
| `ops/forms/fp-form-live.js` | 32 | live show/hide/required/calc in a page |
| `ops/forms/fp-photo.js` | 26 | picture shrinking (browser only) |
| `ops/forms/fp-entries-view.js` | 45 | All entries rules: select, csv, summarize |
| `ops/forms/fp-doclist.js` | 85 | the People/Settings list forms |
| `ops/forms/fp-numpad.js` | 55 | number pad |
| `ops/forms/fp-shift-pure.js`, `fp-shift-adapter.js` | 104, 78 | the Shift sheet's pure logic, **generated** from `ops/goal-tracker/shift-sheet.html` by `make-shift-pure.js` (`--check` compares) |
| `ops/forms/form-editor.html` | 345 | the editor |
| `ops/forms/form-page.html` | 291 | Forms page, record forms, All entries |
| `ops/forms/form-runner.html` | 276 | the trial Shift sheet |
| `ops/forms/*.form.json` / `.form.js` | | shipped definitions; `make-form-js.js` makes the `.js` from the `.json` |
| `ops/forms/form-runner-demo.js` | 19 | demo data layer (racks 501 to 509, etc.), not shipped |
| `ops/forms/replay.js`, `compare-entries.js` | | replay a real export through the engine and compare with the old page's output (see A7) |
| `ops/supabase-draft/0016_form_publishing.sql` | | the only SQL for this |
| `docs/roadmap/staged-forms.md` | | the design record; sections for every feature (dated 11 Dec). **Its "Next steps" list at the end is stale** (see 12-C). |
| `docs/roadmap/form-builder-inventory.md` | | the owner's must/should/later list for the builder; a draft the owner has not marked |

---

## 9. How to run, test and look at it

All from the repo root in git-bash or PowerShell. **Python is not installed on the dev PC: use node for scripts.**

Unit tests (all pass as of `0f0cd3f`):

```
node ops/forms/fp-staged.test.js         18 passed
node ops/forms/fp-form-ops.test.js       23 passed
node ops/forms/fp-doclist.test.js         9 passed
node ops/forms/fp-sources.test.js        14 passed
node ops/forms/fp-entries-view.test.js    6 passed
node ops/forms/fp-numpad.test.js          6 passed
node ops/forms/fp-shift-adapter.test.js   9 passed
node ops/data-layer/fp-data.test.js       ALL PASSED
```

There is no unit test for the pages themselves (`form-page.html`, `form-editor.html`, `form-runner.html`) or for `fp-lookup-ui.js`, `fp-form-live.js`, `fp-photo.js`: those were checked only by hand in the browser (section 10).

Looking at it in a browser (what I did): serve `ops/forms` with any tiny static server on 127.0.0.1 (I used a 20-line node file; no server code is in the repo), then open:

* `form-editor.html?demo=1` : the editor with the demo layer (sample racks 501 to 509, sample people 1001/1002, needs, parts). "New form..." reloads the page into the new draft; give it about two seconds before scripting it (if `S.def` is undefined the page is still loading).
* `form-page.html?demo=1` : the Forms home.
* `form-page.html?form=<id>&demo=1` : one form.
* `form-runner.html?demo=1` : the trial Shift sheet.

Console 404s for `config/device-config.js` and `assets/bavarian-loader.js` are expected on the local server and are not errors.

**Page scripts you will want:** the editor exposes globals `S` (state, `S.def` is the form), `O` (`fp-form-ops`), `afterChange(true)`, `commit(result)`; the preview iframe is `#pvf` (its `contentWindow` has `L`, `DEF`, `state`). I built forms for tests by calling `O.addField/updateField/addStage/addTable` on `S.def` and then `afterChange(true)`.

Editing gotchas on this repo: many files use CRLF and a few mix; the Edit tool can fail on them. I patched with small node scripts that read, normalise to LF, replace exact strings, and convert back. Git prints "LF will be replaced by CRLF" for new files (autocrlf); harmless.

---

## 10. What was verified, and how (honest status)

| Thing | How it was checked | Not checked |
|---|---|---|
| Engine rules, formula, lint, reader, entries view, numpad, Shift adapter | node unit tests (above) | |
| Look-up with filters (racks counted or on another line refused, pick list filtered, save stores key + kept columns) | editor preview, demo layer, by clicking | real racks feed, real scanner |
| Pre-fill, show/require rules, calculation with limits, several-choices | preview, QC-check sample form | touch |
| Publish twice (rev 1 and 2), snapshots, History, Retire/Bring back, index updates | preview with the demo layer's `putDoc` (an in-memory fake) | **the real database**; the owner separately saw a real publish of People/Settings work after 0.1.46 |
| Several screens + table of 3 rows: Next gating, Back keeps rows, blank row ignored, 2 entries saved with shared `sub` | preview | real terminal |
| Show on filter (`forMe()` for line/planner/hub/hosthub/combined/none/no device) | called the function in the page with fake `FP_DEVICE` values | real devices' profile values |
| All entries: search, dates, newest-per, paging, CSV | preview with 4 saved sample entries | volumes; real data |
| Table calculation per row (0.03 ok; 0.042 refused with row named), per-row pre-fill (Colour = Black / White) | preview | |
| Scan field pattern (`RK12` refused with the author's message; `RK123` accepted) | preview | **a real barcode scanner** (does it send Enter or Tab as the suffix? my handler moves focus to the next field on Enter) |
| Photo: choose a file, shrink to 36 KB, save as its own entry, View button shown, list shows it | preview, picture supplied as a file | **a real camera**, the real database, the View button's pull (A1) |
| Charts: number-over-time with limits, counts per answer, per-day bars | preview, one screenshot at small size | other sizes, many points |
| Regression: People and Settings pages, Shift sheet editor view (no screen/table controls) | looked at after the changes | |

Never checked by eye: any of this at 1920x1080 or 1366x768 as a real operator screen (the preview has size buttons; I used the default view and one screenshot). Touch target size of the new small buttons (View, Retake, Remove, List/Chart, paging) was not measured; the global CSS gives every `button` `min-height:48px` and I did not find a smaller override, but I did not confirm in the browser.

---

## 11. Decisions already made (do not reopen without the owner)

* Forms never create SQL tables. A form's data = entries in its own stream; its definition = one document.
* Read many data types through the reader (read-only); the form writes only its own entries.
* Show on only controls what is offered. It is not a security setting.
* One table per form; only the first screen saves; every table row is its own entry with the header answers copied.
* Photos are separate entries; the form's entry holds only the id.
* SQL scripts are run by the owner (not by an agent). I wrote 0016 only.
* Do not build or publish releases from the forms editor session: the main agent releases. Push to `main` only on the owner's explicit "Push to main" (the owner said it each time for each push).
* No-scroll screens, 48 px touch targets, colours from CSS variables (see section 14).

---

## 12. OPEN ITEMS (the part that matters)

Priority key: **A** = verify or fix before anyone depends on it; **B** = known defect or risk with a clear fix; **C** = not built; **D** = needs an owner decision; **E** = housekeeping.

### A. Verify or fix before relying on it

**A1. Photos: viewing one downloads all of them (design risk, not yet a problem).**
`showPhoto(id)` in `form-page.html` calls `L.pull("form:<id>:photo")`. `pull()` in `ops/data-layer/fp-data.js` fetches **every entry in that stream received in the last 45 days** (first pull) or since the last cursor, 1000 at a time, and stores them on that PC. A photo is up to 40 KB (the editor lets an author raise it to 150 KB). Fifty photos a day is about 2 MB a day into the database and, once someone clicks View, into that PC's disk. `ops/supabase-draft/DATA-BUDGET.txt` was written assuming entries of about 0.35 KB and its rule 6 (entries older than 90 days exported and removed) was not written with photos in mind.
Fix options: (a) add `getEntry(stream, id)` to `fp-data.js` that does `GET /rest/v1/entries?id=eq.<id>&select=payload` and caches it, and use that in `showPhoto`; (b) put photos in file storage (rule 5 in the data budget: big files stay out of the database) and keep only a path in the entry; (c) cap photos per form. I would do (a) first, then ask the owner about (b). Also check retention: if old entries are exported and deleted, old photos will vanish from "View".

**A2. Nothing has run on a real database for the new features.** The demo layer's `putDoc/getDoc/addEntry/entries/pull` are fakes written for the tests. Real checks to do on a planner PC and a terminal, in this order: publish a new record form -> see it on a terminal's Forms page -> fill it -> see the entry in the `entries` table with stream `form:<id>` and the payload shape in 3.2 -> open All entries on a second PC.

**A3. Entry visibility.** `entries_read` (0001) allows terminal, planner, host and admin to read ALL entries, so every terminal can read every form's entries and photos, and a `viewer` account cannot. That matches the reader and All entries working on a terminal, but the owner should know a terminal can read every form's data (including anything a person form stores). If some forms must be private to the planner/hub, a stream-based policy would be needed (new SQL, 0018 or later).

**A4. Real scanner behaviour for the Scan field.** Barcode scanners send characters then a suffix (Enter, Tab, or none). The Scan field and the Look-up box handle Enter. Test with the actual 1D scanner and set the scanner's suffix to Enter if needed. If operators' scanners send Tab, add a Tab case in the `keydown` handler in `form-page.html` (search for `data-scan`).

**A5. Camera.** `form-page.html` uses `<input type="file" accept="image/*" capture="environment">`. Whether terminals have a camera at all is unknown to me, and so is the behaviour inside the shell's WebView2 window (file pickers, permissions). On a PC without a camera the operator gets a file chooser (it still works as "attach a picture"). Ask the owner which terminals have cameras before telling anyone photos are ready.

**A6. No-scroll and touch size on the real screens.** Open a record form, a multi-screen form and the table screen at 1366x768 and 1920x1080 on a real terminal and look. The page layout is a flex column with `main{overflow:auto}`, so a screen with too many fields simply scrolls (see B2).

**A7. The Shift sheet on the new engine (the trial) was never compared with real data.** The plan in `docs/roadmap/staged-forms.md` ("Next steps" 1) was to replay a real export of shift entries through `fp-staged.js` / `fp-shift-adapter.js` with `ops/forms/replay.js` and `compare-entries.js`, and compare against what the old page produced. That needs an export the owner makes (nothing with plant names may be committed). Until that is done, `shift-form` is a trial and the old page stays the floor's Shift sheet. Exposing the trial on the line menu was done only so the owner can test it on a terminal; the owner said that was fine "for now".

**A8. Number pad and the on-screen keyboard on a real touch terminal** (Next step 2 in the roadmap doc): `fp-numpad.js` exists and passes its tests, but the keyboard rules in `docs/KEYBOARD-AND-FOCUS.md` were not tested on a touch device. The record-form inputs in `form-page.html` use ordinary inputs (number fields use the browser's own keyboard on touch).

### B. Known defects and risks (with the fix)

**B1. Two people publishing the same form overwrite each other.** Publish computes `rev = (published rev the editor loaded) + 1` and writes three documents one after another with no check that the live revision is still the one it started from. If planner X and planner Y both open rev 3, both publish rev 4: the second one silently replaces the first, `form:<id>@4` is overwritten, and the history list shows rev 4 twice. If the publish fails half-way (network), the index can name a revision whose document is older. Fix: before writing, re-read `form:<id>` with `L.getDoc(key,{maxAgeMs:1})` and refuse (with a plain message) if `rev` changed; write the snapshot and the definition first and the index last (the current order is already that). Code: `form-editor.html`, the function that handles Publish (search for `out.rev = ((S.published`) and the one for Retire.

**B2. Nothing stops an author building a form that does not fit the screen.** No lint on the number of fields per screen or the height of a table. The runner scrolls instead of paginating. Fix: a lint warning (not an error) such as "more than N fields on a screen" (N from a real look at 1366x768), and show the editor's preview at the smaller size by default.

**B3. All entries and Recent entries show only what this PC has pulled.** A terminal that has never opened the form pulls the last 45 days of the stream at first open; entries older than that, or entries made while the PC was offline elsewhere, are not in its view, and **the CSV is only that local list**. For a proper full export of a form's data a planner/hub page should query the server directly (paged), which does not exist. The `report` page does not know about record forms at all.

**B4. Renaming a field after publishing breaks history.** `updateField` in `fp-form-ops.js` accepts a new `name` (I used it that way in tests); I did NOT check whether the properties panel offers the name box to an author or whether the editor's `S.known` set (names that existed when the form was opened) guards against it. If a published field is renamed, old entries keep the old key, All entries shows two columns (each empty for one period), and any report built on the old key stops matching. Check the panel first; fix: once a form is published, lock `name` (allow label and hint only), and let "Remove" hide a field instead of dropping its name from the CSV columns.

**B5. Drafts live in one browser only.** The editor keeps the working copy in `localStorage` (`fp-form-draft:<id>`), per PC and per browser profile, not in the cloud. If a planner closes the window without publishing and uses another PC, the draft is not there. There is no "save draft to the cloud". It is also the reason the "New form..." flow reloads the page.

**B6. Retired forms are still reachable by link and still accept entries** (the page shows "It has been retired."; I did not check what happens to the Save button, and the database does not enforce it either way). Same for "Show on".

**B7. `form-runner.html` is only the Shift sheet.** A record form built in the editor never runs through `form-runner.html`; it runs through `form-page.html`. The two pages share the engine but not the screen code, so a future change to field rendering has to be made in both (the Look-up control and the live rules are shared modules; the field HTML is not).

**B8. Colour literal.** The photo viewer overlay in `form-page.html` uses a literal `#000b`, and the existing `form-page.html` header uses a few literal hex colours in its CSS (`#9fb0c3`, `#b6c1ce`, `#fff`, `#ffffff14`). The kernel's `tokenize.py check` applies to `kernel/` only, so nothing fails, but the repo rule is "colours from CSS variables". The chart uses `var(--brand)`, `var(--bad)`, `var(--ok)`, `var(--ink)`, `var(--mute)`, `var(--line)`, all defined in `form-page.html`.

**B9. Dates in All entries.** The From/To filter compares `at.slice(0,10)`; `at` is the site-clock local time as a string, so this is right; do not "fix" it with `toISOString` (the clock rules in `docs/UNIVERSAL-CLOCK.md`). Publish stamps `publishedAt` with `new Date().toISOString()`; `fp-clock.js` makes `Date` the service clock, so that is a UTC ISO string from the site clock. Fine, but it is the one place the editor writes a UTC string.

**B10. Pre-existing and not fixed:** `make-form-js.js --check` says the people, shift-sheet and site-settings `.form.js` files are "out of step" with their `.json` (line endings only; verified identical on a clean tree). Fix by running `node ops/forms/make-form-js.js` (without `--check`) and committing, or by normalising line endings. In the editor, "Add" with no form open throws a harmless `selStage` null error (edge case, not fixed).

### C. Not built (the owner has seen this list; none of it was started)

1. **Signature and drawing capture.** The owner's 3 Dec cut list says these "must stay". The kernel had them; the cloud editor does not.
2. **Writing into other data types.** The owner's original wish was "read and write to many types of data". The reader is read-only by design (racks are written only by the host feed; entries are append-only). A form can only create its own entries. A form that must change something else (close a need, mark a rack counted) needs a decision on what "write" means for that data, and server rules for it.
3. **Sign-off / second signature / approval flow** (an entry that needs a supervisor to confirm).
4. **Correcting a saved entry.** Entries are append-only. A "correction" has to be a new entry that points at the old one; there is no UI or convention for it.
5. **Who may fill which form** (per-form permission by person/role). Show on is only what is offered.
6. **Per-row show/hide of a whole row, per-row required-when across rows, totals over the table** (e.g. a sum of a column): only per-field rules and per-row calculations exist.
7. **Several tables on one form; nested tables; a table on more than one screen.**
8. **Print / PDF of a form, email, escalation** (cut from the first terminal by the owner's rescope).
9. **Report integration.** The production report and trackers do not read record-form streams. The CSV and the All entries view are the only readers today.
10. **Duplicate guard across entries** (e.g. "this rack was already weighed today") apart from what a Look-up `where` on an `entries` source can express.
11. **Date/time fields have no range rules** beyond required.
12. **Per-field help text beyond `hint`; translations; large print.**

### D. Owner decisions needed

1. Which terminals have cameras (A5) and what to do about photo size and storage (A1).
2. Should terminals be able to read every form's entries (A3), or are some forms private?
3. When does the trial Shift sheet replace the old one? (Needs A7.) Until then both exist.
4. Whether the Forms page should be reached from the planner menu as well as the form editor (it already is on planner and hub profiles; the line profile has it too).
5. The inventory in `docs/roadmap/form-builder-inventory.md` has never been marked by the owner; a short session ticking real paper forms against it would settle what C should be built first.

### E. Housekeeping

* `docs/roadmap/staged-forms.md`: the "Next steps (in order)" list at the end is the old 11 Dec morning list (replay a real export; number pad; editor; other forms). Items 3 and 4 are done; items 1 and 2 are A7 and A8 here. Update it from this section.
* SQL numbering: 0015 `release_policy` (main agent), 0016 `form_publishing` (me), 0017 `multiscan` (main agent). Next is **0018**.
* The memory notes in the owner's assistant memory folder (`project-forms-editor-state.md`) describe this state; the main agent has its own memory.
* Release checklist for the forms work: run the unit tests above; `node ops/forms/make-shift-pure.js --check`; `Make-Release.ps1` (its forbidden-words guard stays on); confirm every script a page loads is in `ops/release/manifest.txt`; unzip to a throwaway folder and open `pages/form-editor.html?demo=1` and `pages/form-page.html?demo=1` from there before publishing.

---

## 13. Working with the owner (carry this on)

* Not a programmer, on a deadline. Plain language. One small verified step at a time. Say what you did and what is untested. They get confused between "terminal" (only fills forms in) and "publisher" (planner/hub, makes and publishes forms): a terminal never publishes; it fetches `form:<id>` documents when a page opens. The Forms page is a menu entry in the desktop shortcut app on the terminal, listing published forms.
* Never claim a state you have not just read (a release, a run, a file).
* Commit early. Push to `main` only when the owner says so. Never push tags, never open PRs unless asked, never build or publish a release for the forms work yourself.
* The owner runs all SQL. Give them the exact file name and say what it does and how to undo it.
* No-scroll rule: every operator screen must fit 1920x1080 and 1366x768 before scrolling (my memory note `feedback-no-scroll-rule`); touch targets 48 px; colours from CSS variables.
* Clock rule from the main agent: never `toISOString().slice(0,10)` as a day, never `Date.UTC`/`getUTC*` for a shift or day; `fp-clock.js` makes the local-time functions answer in the site's time zone.
* Never ask for or handle passwords, keys or tokens.

## 14. Environment gotchas that cost me time

* No Python. Use node for scripts.
* In node code a path like `/tmp/x.js` does not resolve; use `C:/Users/<name>/AppData/Local/Temp/x.js` or a relative path.
* Git-bash `/tmp` is a different place from node's idea of it. Kill a local test server by finding the PID with `netstat -ano | grep 127.0.0.1:<port>` and `taskkill //PID <n> //F` (only ones you started).
* The browser pane's `javascript_tool` is cut off if the page navigates during the script (e.g. "New form..." reloads the page): do the click in one call and script the next page in a later call after waiting about two seconds.
* A global-scope `const` in a page (like `cellHtml`) collides with another of the same name declared elsewhere in the page as a function; the whole script then fails to load ("Identifier ... has already been declared") and the page sits at "Loading...". If a page is stuck at Loading, read the console.
* The editor's test form drafts persist in the preview browser's `localStorage`; use a new form id per test run or clear the key.

## 15. Appendix: what each of my commits changed (for `git show`)

* `ff9bef3` fp-sources.js (+14 tests), fp-lookup-ui.js, `lookup` field type, editor lookup/source panels, runner changes (scan resolves lookups).
* `5eb1572` rules (`when`/`requiredWhen`), `calc`, `passfail`, `multi`, `fill`, live module `fp-form-live.js`, revision history, retire, `form:<id>@<rev>` snapshots, lint extensions.
* `12306ca` screens (`addStage/removeStage/moveStage`), table (`addTable/removeTable/updateTable`, `checkRecord/buildRecord`, `liveRows`, `rowStageOf`), record-form rewrite of `form-page.html`, CSV with a Row column.
* `264517d` `showOn` (`updateForm`, `SHOW_ON`, editor panel, `updateIndex`, `forMe()`), `fp-entries-view.js` and the All entries view.
* `0f0cd3f` `rowCalcs`, row-level pre-fill, `scan` and `photo` field types with pattern/maxKB, `fp-photo.js`, `uploadPhotos`/`showPhoto`, charts (`summarize`, `chartSvg`, `summaryHtml`), `shift-form` on the line/hub/hosthub menus.
* Earlier in the same workstream (before this summary): `552aa57` People and Settings as forms (`fp-doclist.js`, `people.form.json`, `site-settings.form.json`, the Forms page), the editor itself, the runner, the number pad and the Shift sheet adapter; those are described in `docs/roadmap/staged-forms.md` sections "What exists now", "Replay results", "Number pad", "Form editor", "New forms, People and Settings".
