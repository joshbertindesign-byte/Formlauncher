# Form Platform

> **Read this first (December 2026).** The table below describes the first design (shared folder, `kernel/`, `dist/`), which is retired. The system in use is under `ops/`: pages and a data layer over a cloud database, set up on each PC by `ops/release/Setup.ps1` from the public release zip (`ops/release/README-RELEASE.txt`).

A forms and data platform that runs from a shared Windows folder on an always-on host PC (see `docs/DEPLOYMENT.md`) with no application server. Today it is HTML and JavaScript in Edge; it is moving into a C# desktop shell that hosts it in WebView2 (`docs/roadmap/shell.md`). The web technology is a current choice, not a rule.

| Folder | What it is |
|---|---|
| `kernel/` | **The source** (`fp-*.js`, `launcher.html`, `editor.html`) plus `dev/tests` (regression suite) and `dev/tools` (`release.py`). Work here. |
| `dist/` | **The download.** `FormPlatform-0.72.0.zip` for a first install, `kernel-0.72.0.zip` to update a folder in use, and the unzipped folder with a `READ ME FIRST.txt` and the Test pack. |
| `Forms b/` | **What is deployed** to the SharePoint folder: `runtime/<version>/`, the Spec and User Guide PDFs, and the WIP zip. |
| `docs/` | Review, fix list, how it works, how to test. Start with `docs/HOW-IT-WORKS.md`. |
| `.github/` | Publishes `kernel-X.Y.Z.zip` as a GitHub Release when you push a `vX.Y.Z` tag. |

- Run the tests: `kernel/dev/tests/regress.sh` (see `docs/TESTING.md`).
- What to fix next: `docs/FIX-LIST.md`. What was found and why: `docs/REVIEW-0.60-0.62.md`.
- Current version **0.72.0**: a universal clock (`docs/UNIVERSAL-CLOCK.md`), on top of the number pad at the bottom and a typing card (0.71.0, `docs/KEYBOARD-AND-FOCUS.md`), email groundwork (0.70.0, `docs/EMAIL-GROUNDWORK.md`), full screen (0.69.0, `docs/FULL-SCREEN.md`), change the data folder (0.68.0, `docs/CHANGE-DATA-FOLDER.md`), retiring terminals and sites (0.67.0), the new look (0.66.0), retiring definitions (0.65.0), night mode (0.64.0) and the 0.63 fix pass. `Forms b/runtime/0.60.0/` is the previous stable release.
- What changed: `docs/FIX-REPORT-0.63.0.md` (the fix pass) and `docs/UI-REFRESH-RELEASE-A.md` (night mode, 0.64.0) and `docs/RETIRING-DEFINITIONS.md` (0.65.0) and `docs/UI-REFRESH-RELEASE-B.md` (0.66.0, the new look) and `docs/RETIRING-TERMINALS-AND-SITES.md` (0.67.0).
- Try it: copy `dist/0.72.0/` into a *test* folder, then install `packs/Test pack.json` from the editor's Admin > Packs.
