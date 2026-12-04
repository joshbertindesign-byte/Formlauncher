> **PARKED (3 Dec 2026): not a plan.** Kept for reference only. No long-term roadmap until the one-terminal trial has run; the only plan is docs/roadmap/rescope-first-terminal.md. Features come back only when the trial needs them.

# Roadmap: Wrapping the program in a shell (migration plan)

> **Step-by-step plan (terminal setup rework, updates by an app, order): `docs/roadmap/shell-rollout.md`.**
>
> **Owner decision, 2 Dec 2026 (later): the PowerShell collector kits are scrapped and run on no terminal, so the shell is built as a new system.** There is no parallel run, no matching against the old kits, and nothing to fall back to for collectors. Where the text below mentions a parallel run, the kits' output, or the PowerShell kits staying, read it as superseded by this note: collectors are verified against the sample data and the export contract (`ops/terminal-setup/scan-station/EXPORT-CONTRACT.md`) and the findings notes (`FINDINGS.md`), which stay as the record of what the plant's systems do.
>
> **Owner decisions, 2 Dec 2026:** the shell is **C#**, not VB. The first drafts of this plan said "VB"; the global rewrite to "C#" was done on 2 Dec and the body below now says C# throughout. **WebView2 is acceptable.** The WebView2 runtime is on no terminal today and will be **distributed from the share folder**. **One JavaScript entry-builder** for collectors. **Collectors move earlier** in the order (section 5). The scan test's design and results live in the terminal data folder just below the top-level BavarianApps share folder; that location is on the owner's share, not in this repository, so the gate criteria in 5.1 still need to be matched against it.

Status: **Plan for the owner's decision (2 Dec 2026). Nothing is built.** The owner decided to wrap the program in a "the shell" to give it broader access to local files and to native Windows scripting. The other agent's **scan data collector test** is the gate: the migration starts only if it succeeds (Phase 0). This document says what I understand by "the shell", how much of the program is better placed in it, and how to move it in steps that never leave the plant without a working terminal.

## 1. What I assume "the C# shell" is (please confirm)

**A small Windows desktop program written in C# (C#, .NET Framework 4.8, which ships with Windows 10 and 11, so nothing is installed for it) that opens one window and shows the platform's own pages inside it, using Microsoft's WebView2 (the same Edge engine the program runs in today).** It gives those pages a narrow, controlled set of Windows abilities the browser cannot have.

Not assumed: C#Script or an HTA. An HTA runs in the old Internet Explorer engine, which cannot run this program's modern JavaScript, and Microsoft is retiring it. If "the shell" meant something else, tell me before the gate.

**Where I differ from "rewrite the entire program to live in a shell", and why (the owner decides at the gate):** "living in the shell" should mean **the program runs inside the shell**, not **is rewritten in C#**. The program is about 27,000 lines of JavaScript in 36 modules, an editor, a form runtime, formulas, reports and 89 automated tests that drive the real pages. Almost none of it needs a native language. Only a thin layer touches the outside world (section 3). Rewriting the rest in C# would cost months, lose the test suite, and make a program the owner cannot read harder to maintain, for no new ability. The shell takes over everything a browser cannot do; the pages keep everything they already do well.

## 2. How much belongs in the shell (the answer, in short)

| | Share of the program |
|---|---|
| **Stays as web pages, unchanged** (forms, formulas, entries, library, editor, admin screens, alerts logic, reports engine, users and PINs, keyboard, theme, help) | **about 90 to 95 %** of the code (about 25,000 of 27,000 lines) |
| **Changes or gains a second implementation** (the data-folder layer, terminal identity, full screen, printing, camera permission) | about **5 %**: roughly 600 lines in `fp-core.js` plus a few calls in four other files |
| **New, lives only in the shell** (kiosk window, silent printing and PDF, background jobs on the host, collectors, setup wizard, diagnostics) | new code, mostly **replacing PowerShell scripts that already exist or are planned** |

The reason it is so small: the program was built with one folder layer (`FP.folder`, `FP.files`) that every other module goes through. A search of the kernel for browser features that reach outside the page finds only: the folder picker and stored folder handle (`fp-core.js`, `fp-admin.js` for restore), the camera (`fp-controls.js`), printing (`fp-forms.js`, `fp-reports.js`), and full screen (`fp-launcher.js`). Everything else (IndexedDB, `localStorage`, `crypto.subtle`, `BroadcastChannel`) works unchanged inside WebView2.

## 3. Placement, feature by feature

**Stay** = web only. **Shell** = moves to the shell. **Split** = the page decides, the shell does the native part.

### 3.1 What the shell does better than a browser (the reasons to do this)

| Feature today or planned | Place | Why the shell is better |
|---|---|---|
| **Data-folder access** (`FP.folder`, `FP.files`: the picker, the stored handle, "Choose data folder", "Change data folder", permission re-prompts) | **Shell** (the page keeps `FP.files` as the one interface; a second backend talks to the shell) | The browser refuses to pick a drive root, Desktop or Documents, asks permission again after restarts, needs a person to choose the folder on every PC, and lists folders slowly (one call per folder). The shell is told the path once (`\\host\share`), works on UNC paths with the share account, does a real atomic append instead of read-copy-swap, lists a whole tree in one call and can tell the page when files change. This is the single biggest field problem (the "Connect the data folder" screen on every PC). |
| **Terminal identity and settings** (terminal ID, site, per-PC options, today in the browser's IndexedDB) | **Shell** | A cleared browser profile loses the terminal's identity today. The shell keeps it in a file on the PC (`%ProgramData%\FormPlatform\terminal.json` (one for the PC, any Windows account; see `shell-rollout.md`)) written by setup, and the setup can map a PC to its placeholder terminal record (`docs/roadmap/terminal-setup-app.md`) without anyone typing it. |
| **Kiosk window** (full screen on the first tap, `--kiosk` shortcuts, `FULL-SCREEN.md`) | **Shell** | A page cannot start full screen without a tap. The shell opens borderless full screen on a chosen monitor (the schedule display on screen 2), blocks the browser's keys (F5, Ctrl+W, F11, pinch zoom, right-click), keeps the PC awake and restarts itself if it closes. The first-tap workaround stays only for the browser fallback. |
| **Printing and PDF** (print dialogs; the planned PDF channel of reports) | **Split** | The page lays the report out; the shell prints it silently to a named printer, or writes a PDF from it (WebView2 `PrintToPdfAsync`). This replaces the unproven "Edge headless on the host" idea in `docs/roadmap/reports.md` and works with no person present. |
| **Email sender** (planned host script, `docs/roadmap/responsibility-center-email.md`) | **Shell, host mode** | Reads `outbox/email/`, sends through the mail endpoint, writes status files. It was always going to be native; here it ships with the shell instead of as a separate script. |
| **Backup** (`ops/backup/backup-fp.ps1` and its scheduled task) | **Shell, host mode** | Same job, one program, one log, one heartbeat; also lets Admin > Health show "last backup" directly (the check in the roadmap it could not do). |
| **Scheduled duties and reports** (the weekly exceptions report at Monday 07:00) | **Split, host mode** | Today a duty runs only where a launcher happens to be open. In host mode the shell runs the platform in a hidden window on the host, runs the due reports, makes the PDF and queues the email, with no browser left open. The report engine stays in JavaScript: one implementation. |
| **Collectors** (scan station export, ERP rack logger, `docs/roadmap/bridge-kits.md`) | **Shell, jobs** | Reading the Access database, watching the ERP window and writing entries is native work already done in PowerShell. A shell job gets one install, one config, one log, credentials in the Windows store (DPAPI) and a health check shown in Admin. The PowerShell kits are scrapped; the shell versions are built new and checked against the sample data and the export contract (Phase 5). |
| **Terminal setup** (`Setup-Terminal.ps1`, "Terminal setup app") | **Shell, first-run wizard** | A real window with questions instead of a black console (the owner asked whether PowerShell could do a wizard: C# can, natively). It checks the share connection, registers the PC, creates the shortcut and the start-at-logon entry. |
| **Diagnostics** (the browser console nobody sees) | **Shell** | A log file per terminal and a crash note on the share (`_logs/<terminal>/`), a heartbeat, so a terminal that has gone wrong can be seen from Admin. |
| **System facts** (screens, printers, OS, adapters, clock sync) | **Shell** | The page cannot read them; Admin > Terminals and Health could show them. |
| **Non-keyboard devices** (serial scales, other readers) | **Shell** (when needed) | A barcode wedge already works as a keyboard. A serial or USB device can be read natively and handed to the page as an event. |

### 3.2 What stays a web page, and why

| Module or feature | Why it stays |
|---|---|
| Forms, controls, visuals, formulas, lookups, sources, kinds (`fp-forms`, `fp-controls`, `fp-visuals`, `fp-formula`, `fp-lookup`, `fp-sources`, `fp-kinds`) | This is the product. Pure page logic, fully covered by tests. |
| Library, structures, entries, current values, the tamper chain (`fp-defs`, `fp-entry`, `fp-current`) | One implementation that browser, shell and bridges must all agree on. |
| Editor, form editor, map, Admin, Help, theme, fonts, icons | Interface. A native version would be a rewrite with no gain. |
| People, PINs, sessions, sites, centers, alerts logic (`fp-users`, `fp-session`, `fp-sites`, `fp-due`) | Page logic; `crypto.subtle` works in WebView2. |
| On-screen keyboard (`fp-keyboard`) | Ours, laid out for the forms; Windows' touch keyboard is unreliable to drive. |
| Reports engine and the health check (`fp-reports`, `fp-health`) | They read and write through `FP.files`, so they work over either backend unchanged. Only Print/PDF and the schedule gain a shell part. |
| The release mechanism (`runtime/<ver>/`, Admin > Updates) | Still how the program updates. The shell only starts whatever release `releases.js` names. |
| Camera and signature capture | `getUserMedia` and canvas work in WebView2; the shell only auto-allows the permission for the app. |
| `kernel/` test suite (89 Playwright tests) | Keeps running on every push, unchanged. This is the main reason not to rewrite. |

### 3.3 Decisions inside "Split"

- **Entry building must stay in one place.** A collector in C# that writes entries must produce exactly what `FP.entry.build` produces (the hash chain, ID rules, `v` and `clockAt` fields). Two ways: **(a)** the shell job hands raw rows to a hidden page that uses the real JavaScript converter; or **(b)** a C# port checked against **golden files** made by the JavaScript. I recommend **(a)** while collectors are few: one implementation, nothing to drift.
- **The outbox** (entries waiting to save, in IndexedDB today) can move to a file on the PC, so a profile reset cannot lose them. Optional, Phase 3.
- **Reading files.** The shell maps the data folder to a private web address (`https://fp.local/`) so images and PDFs load straight from the share with no copying through the page. Writes go through the bridge.

## 4. The bridge: what the pages may ask the shell

One object, `window.FPShell`, present only inside the shell. The pages **detect it and adapt**; with no shell (plain Edge, tests, a spare PC) they behave exactly as today. Its first version:

```
FPShell.apiVersion                      a number; the pages refuse features the shell is too old for
FPShell.files    list, stat, read, write, append, remove, mkdir, exists     paths are relative to the data folder; nothing outside it
FPShell.watch    onChange(path)         the share changed (the 30-second stamp polling stays as the fallback)
FPShell.terminal get(), set()           the per-PC identity and options file
FPShell.window   fullscreen, monitor, keepAwake
FPShell.print    toPrinter(html, printer), toPdf(html, path)
FPShell.system   info(), printers(), idleSeconds()
FPShell.jobs     status(), list()       what the host-mode jobs last did (read only)
```

Rules for the bridge: **the page can only reach the data folder and the PC's own app folder** (every path is cleaned and checked, no `..`, no other drives); **no way to start any program or run a script from the page**; only the shell's own named jobs run, from a config the setup wrote; only pages from the app's own address may call it; every call is versioned and logged. The bridge is the trust boundary, so it stays small and is tested on its own.

## 5. Migration plan

Each phase ends in something that works on its own, is verified before the next starts, and can be undone by going back to Edge (the pages are unchanged and still run there).

| Phase | What | Verified by | Undo |
|---|---|---|---|
| **0. The gate** | The scan collector test succeeds **on the scan PC with its real constraints** (see 5.1). Plus five short spikes (5.2). | The other agent's test result; the spike results written to `docs/` | Nothing was changed |
| **1. The carrier** | The shell opens the program from the share in a window: kiosk, terminal config file, log, start at logon, one terminal only (the test terminal). No file bridge yet (it uses the browser's own folder picker inside WebView2 for the moment). | The same 89 tests in Edge; a manual checklist of the main forms in the shell | Open `launch.html` in Edge |
| **2. The file bridge** | `FP.files` gets its second backend (shell). A **contract test** runs every `FP.files` call against both backends (the in-memory fake folder, and a real folder through the shell) and they must agree. "Choose data folder" disappears when the shell is present; Admin > Health restore lists backups directly. | Contract tests in CI; `l194` and the pack tests run on both backends | Switch the terminal's config back to the browser backend |
| **3. Setup and print** | First-run wizard (replaces `Setup-Terminal.ps1`'s questions), mapping a PC to its placeholder terminal; silent print and PDF. | Wizard on a clean PC; a printed and a PDF report compared | Run the old script |
| **4. Host mode** | On the host: backup, the email sender, scheduled reports through a hidden page. | A scheduled report arrives as a PDF by email with nobody signed in; the backup matches the PowerShell one | The old backup script and task stay until it has run 30 nights clean |
| **1b. Collectors (moved up, owner decision)** | The scan station job first, right after the carrier, using the single JavaScript entry-builder; then the ERP rack logger. Built as a new system, no old kit to run beside it. | The export contract and sample data; a week on the real PC with the source untouched | Switch the job off (nothing else depends on it) |
| **5. Collectors (detail)** | The scan station job first (the test), then the ERP rack logger. Each is built new from the contract and the findings. | Output matches the contract on the sample data; a week on the real PC | Switch the job off |
| **6. Retire** | Remove what the shell replaced: the browser-only first-tap full screen on shell terminals, PowerShell kits, the old setup questions. | A release in which nothing depends on them | Previous release |

### 5.1 What the gate test must show (so the decision rests on evidence)

The scan collector must show, on the real scan PC and under the plant's real limits:

1. It reads the Access database through the installed driver (note **32-bit versus 64-bit**: the shell must be built to match the driver).
2. It writes to the share **by network path with the share account**, unattended, and reports a failure instead of hanging.
3. It runs at sign-in with **no administrator rights**, survives lock, sleep and a network drop, and catches up after a missed run.
4. It is **not blocked** by Windows or the antivirus (an unsigned program that reads a database and writes a share is exactly what they look at).
5. It never changes the source (read-only), as the kit rules say.
6. Its output matches the export contract (`EXPORT-CONTRACT.md`) on the sample data.

If any of 1 to 4 fails for a reason IT will not change, the shell approach stops there and we rethink (there are no old kits to fall back to). That is a cheap way to find out.

### 5.2 Phase 0 spikes (each a few hours, written up)

1. **WebView2 present and working** on every kind of terminal. It is **not installed on any terminal today**: the plan is to ship Microsoft's standalone runtime installer (or the fixed-version runtime, which needs no admin install) in the share under `terminal-setup/`, and have setup install it. Spike: confirm this works without administrator rights, or what IT must approve, including the ERP floor PC; loads `launch.html` from the share; IndexedDB survives a restart; camera and print work.
2. **UNC write and watch:** atomic append to the share from the shell, and whether `FileSystemWatcher` works over SMB here (it is unreliable on some shares, so polling stays as the fallback).
3. **Build and run:** build the C# program in CI (a Windows runner with the .NET SDK), run the unsigned result on a locked-down PC, note AppLocker, SmartScreen and antivirus behaviour. Ask IT about code signing.
4. **Touch and keyboard:** our on-screen keyboard, focus and scrolling (`fp-keyboard`) behave the same in WebView2 as in Edge on a real touch terminal.
5. **Local copy and update:** the shell runs from a local folder on the PC (`%ProgramData%\FormPlatform\`, see `shell-rollout.md`) (a program run straight from a network share meets extra Windows security prompts); how a terminal picks up a new shell version from the share.

## 6. How it is built, tested and shipped

- **Repository:** `shell/` (the C# solution), `shell/tests/` (unit tests of the bridge: path checks, atomic append, the allow-list). The web layer stays in `kernel/`.
- **CI:** a new Windows job builds the shell and runs its unit tests. The existing Linux regression keeps testing the pages. A **contract test** (section 5, Phase 2) ties the two together. Full UI of the shell is checked by a manual checklist on a real PC, because a hosted window cannot be driven reliably in CI.
- **What I can and cannot verify here:** this cloud session has no .NET and no Windows. I can write and review the C# code, run the page tests and the contract test against the fake folder, and build in CI; **I cannot run the shell itself**. Every release that includes the shell says plainly which checks ran on a Windows PC and which did not.
- **Shipping:** the share zip gets a `shell/` folder (the program and its config template) and the layout number goes up (`docs/SHARE-LAYOUT.md`); setup copies the program to each PC's own app folder; the web program keeps updating through Admin > Updates, and the shell updates by comparing its version with the one on the share (a handshake on `apiVersion`).
- **Staged rollout:** one terminal first, then the office PCs, then the floor. Edge stays a supported fallback for at least two releases after every terminal runs the shell.

## 7. Effect on decided and planned things

- **`CLAUDE.md`, `README.md`, `docs/DEPLOYMENT.md`, `docs/HOW-IT-WORKS.md`** were reworded on 2 Dec 2026 so that HTML, JavaScript, JSON, "browser-only" and "no third-party libraries" are current choices, not constraints. The text that follows was written before that and is kept as the first reading. They stay true (shared folder on an always-on host; no application server). They need one added line once the shell is approved: terminals run the shell, which still reads the share. "No server" still holds: host mode runs scheduled work; it does not serve anything.
- **Reports** (`reports.md`): the PDF channel becomes `PrintToPdf` in the shell (host mode), not Edge headless. The "run a report on a schedule" caller no longer needs an open browser.
- **Email** (`responsibility-center-email.md`): the sender is a host-mode job of the shell. Ownership question 5 stays (who maintains it).
- **Terminal setup app** and **bridge kits**: the first-run wizard and the collectors move into the shell as above; the kit rules (read-only in the ERP, no administrator rights, DPAPI credentials, idle-only clicks, anything that removes data keeps a copy) carry over unchanged.
- **Data health and restore** (0.73): the pickers become a listing of the backup folder; the rest is unchanged.
- **Full screen, keyboard, retiring terminals:** no change to the pages; the shell just starts them full screen.

## 8. Risks

| Risk | What I propose |
|---|---|
| **The shell becomes a single point of failure**: a bug in it affects every terminal | One terminal at a time; Edge fallback kept; the bridge small and unit-tested; the shell does **not** contain business rules |
| **IT blocks an unsigned program** | Settled in the gate and spike 3 before any real work; code signing if IT asks |
| **"No third-party libraries"**: WebView2 is Microsoft's component (a runtime that ships with Edge, plus two small DLLs in the shell) | The owner decides whether a first-party Microsoft component is acceptable (I recommend yes: it **is** the Edge engine the program already depends on) |
| **Drift between the C# converter and the JavaScript one** | Recommendation 3.3(a): one converter, in JavaScript, used by the shell jobs |
| **Maintenance by a non-programmer** | Keep the shell small and boring; plain-language runbooks; the shell has a self-test and a log you can read |
| **Access driver bitness, ERP automation fragility** | Both are already known from the PowerShell work (`FINDINGS.md`); taken from the findings notes, not from old code |
| **Security**: a page that can ask the shell for files is a larger target | The allow-list in section 4, review before each phase, and no way to start programs |
| **The host is a laptop that sleeps** (host mode depends on it being on) | Host mode needs the always-on host (already the plan); until then it should not be switched on |

## 9. Decisions I need

1. **Is "the shell" a C# program hosting the existing pages in WebView2**, as in section 1? And is "the program lives in the shell" meant as **runs inside it** (my recommendation) or **is rewritten in it**?
2. **Is Microsoft's WebView2 acceptable** as a platform component?
3. **IT:** will an unsigned (or signed) desktop program that is copied to the PC's own app folder be allowed to run, and is the WebView2 runtime on every terminal including the ERP PC?
4. **Entry conversion** for collectors: one JavaScript converter used by the shell (3.3 a), or a C# port with golden-file tests (3.3 b)?
5. **Order after the gate:** I propose carrier, file bridge, setup and print, host mode, collectors. Should collectors come earlier because the scan test is already running?
6. **The gate test:** can I read its design and results (where do they live) so Phase 0 criteria and the shell's collector job use the same ones?
