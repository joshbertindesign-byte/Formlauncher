> **PARKED (3 Dec 2026): not a plan.** Kept for reference only. No long-term roadmap until the one-terminal trial has run; the only plan is docs/roadmap/rescope-first-terminal.md. Features come back only when the trial needs them.

# Step-by-step plan: the shell on every terminal, terminal setup, and updates

Status: **APPROVED by the owner on 3 Dec 2026** (shell language **C#**; automatic updates in rings; one-time administrator setup per PC; the scan collector has run on the real scanning PC, the README saying otherwise is stale). **Step 1 started 3 Dec: the manifest and the builder's check are built (see "Step 1 progress"); the shell itself is not built.** Owner answer to decision 1 (3 Dec): two small programs on each PC (the stub plus a folder per shell version) are acceptable **as long as they live at the top level of the share and can be copied to the terminal.** That is now a design rule (see "Portable program" below). This turns `docs/roadmap/shell.md` (what belongs in the shell, and why) into ordered steps. It covers the two things the owner raised: **terminal setup must be reworked because every terminal now installs the application**, and **updates must be installed by an app, because a master zip can no longer be unzipped over the share while terminal data has to survive.**

## Gate: endpoint security must agree before any C# program is deployed (added 3 Dec 2026)

**What happened.** The first real program from this plan, the setup program (`ops/setup`, scan-station role), builds and passes its tests on a clean Windows machine in CI, but **SentinelOne removes it on the owner's host PC and on the scanning PC** as soon as it is written to disk (its quarantine folder on the host held matching files; a copy written by other means could not be launched: "Access is denied"). Small C# test programs, the C scan copier and the old PowerShell scripts have all run at the plant, so the cause is not "C#" or "unsigned" by itself, and it is **not known**: the detection reason has been asked of IT (3 Dec) and not yet answered. The earlier statement "unsigned programs are not a problem on the managed terminals" came from small test programs and does not hold for this one.

**The rule.** No C# program from this plan (the setup program, the updater and stub, the shell, the collectors) is installed on a real PC (operator terminal, scan PC, admin terminal or host) until IT has agreed a **standing** way to allow our builds, not one approval per file, because every build has a new hash. In order of preference: (1) a code-signing certificate that IT allows once (self-signed or from IT's own authority; a public authority is not needed for an internal tool), (2) an excluded folder (one on the share and one on each PC), (3) IT deploys the program with their own tools. IT also tells us the detection reason, which may show something we can change legitimately. **Nothing is changed in the code just to avoid a detection.**

**What carries on.** Building and testing in CI (`.github/workflows/setup-windows.yml`, a clean Windows machine), design, the web layer and its tests, and PowerShell scripts that already run at the plant (the backup script). Real-PC trials of any new C# build wait for the gate. Steps 2, 3 and 5 below (updater, setup, collectors) are built and CI-tested but **not deployed** until it is open.

**If IT declines.** The alternatives are the technologies already proven at the plant: PowerShell for setup, native C for programs, and Edge's own kiosk or app mode for the operator screen. Each loses something (no wrapper means no folder-prompt removal, native file bridge, printing or self-update), and a short comparison of what survives on the owner's PC has been proposed but **deliberately not run** (the owner chose to wait for IT; it would raise more alerts). Choosing a different technology to get past a control is a decision to take with IT, not around them.

**Signing key.** If a certificate is agreed, its private key is held by the owner or IT, kept outside the repository, and if CI signs builds it lives in GitHub's secret store; who holds it is decided with IT.

## 1. The problem in one picture

Today there are two kinds of things in the share, and one zip carries both:

- **Program** (can be replaced): `launch.html`, `runtime/<ver>/`, `updates/`, `packs/`, `terminal-setup/`, `host-tools/`, `docs/`.
- **Data** (must never be replaced): `data/`, `library/`, `users/`, `sites/`, `media/`, `outbox/`, `status/`, `schedule/`, `_stats/`, `_clock/`, `_changes/`, `_terminals/`, `terminal-setup/registered/`.

With the shell there is a **third place: each PC.** It holds the installed shell, its WebView2 runtime, and data that belongs to that PC only.

| Place | Holds | Replaced by an update? |
|---|---|---|
| **The share** | The web program (`runtime/`), the shell's release files (new: `shell/`), the WebView2 installer (new: `webview2/`), docs, and all the data containers | Program parts yes, data parts never |
| **Each PC** (`%ProgramData%\FormPlatform\`, shared by every Windows account; was `%LOCALAPPDATA%`) | The installed shell (one folder per version), `terminal.json` (this PC's identity and options), a local outbox, logs, credentials (Windows-encrypted) | The shell's version folders yes; `terminal.json`, outbox, logs and credentials never |
| **The host PC** | Everything on the share plus the host-mode jobs (backup, email sender, scheduled reports), which are the same shell program running in host mode | Same as a terminal |

**The rule that fixes the update problem: an update may only add or replace files in the program list. It can never write, delete or overwrite anything in the data list or the PC's own data, and the updater enforces that, so a bad zip cannot damage data.** The master zip then has one job: the first install of a new share (and rebuilding a lost one). It is never the way to update.

## Any Windows account on a terminal (owner requirement, 3 Dec 2026)

**Any Windows account of the client's may use any terminal.** Two terminals tested so far have different Windows users and one has a profile folder that does not match its user name, which is exactly why nothing may depend on one account's folder. So everything that belongs to the **PC** (not to a person) goes in one machine-wide place, and the Windows account is only "who is sitting there": the platform's own people and PINs decide who does what.

| What | Where | Why |
|---|---|---|
| Stub, shell versions, WebView2 fixed-runtime fallback | `%ProgramData%\FormPlatform\` (one folder, same for every account) | One copy, one update, whoever signs in |
| `terminal.json` (identity, site, group, share path), local outbox, logs | `%ProgramData%\FormPlatform\` | A PC's identity and unsaved entries must not vanish or split when a different account signs in. This also means they must **not** live in the browser's storage (IndexedDB), which is per account |
| WebView2 working data (cache, cookies) | Each account's own `%LOCALAPPDATA%` (WebView2 does this by itself) | Throw-away; the platform keeps nothing important there |
| Start-at-sign-in entry | The all-users Startup folder | Starts for every account |
| Credentials (mail, databases) | Windows-encrypted for the **machine**, or only on the host under a dedicated account | A per-account key would make one account's saved password unreadable to another |

**What this changes in the plan:**
1. **Setup needs an administrator once per PC** (to create `%ProgramData%\FormPlatform\`, give every account permission to use it, and add the all-users startup entry). Using the shell, and updating it, still need **no** administrator: the tests so far show a normal account can run a program and open a WebView2 window with no administrator rights. This replaces the earlier "setup never needs administrator rights" idea; the owner or IT runs setup once per terminal, like mapping the drive.
2. **The shell folder must be writable by normal accounts so the updater can work without an administrator.** Risk to decide with IT: a program folder that any account can change means any account could replace the program. Mitigation: the updater checks every file against the share's checksums before it switches, the shell refuses to start a version whose checksums do not match `shell/releases.json`, and the PCs are terminals on a closed share, not general-purpose machines. The stricter alternative, an update service that runs with higher rights, is more to build and to maintain, and is left out unless IT requires it.
3. **The check scripts must be re-run as a different account** on one terminal, to show the shared folder works for both (Step 3 test).
4. **Setup and the shell never assume `C:\Users\<name>`**: they ask Windows for the folder (found on the second terminal, where the Desktop was not under the profile name).


## Update rings (chosen 3 Dec 2026)

The owner asked me to choose a ring structure that suits the size of the deployment: a single plant with a handful of terminals (the tests so far touched three terminals and the host). Many rings would just slow every update, so **three rings**, assigned in Admin by terminal or terminal group:

| Ring | Who | Gets a new shell version | Why |
|---|---|---|---|
| **0 Test** | The one test terminal (today the first terminal tested) | Immediately when released | A place to see it fail first, on purpose |
| **1 Office** | Terminals where a hiccup does not stop production (quality control, office, any spare) | After **1 working day** with Ring 0 healthy | Real use, low cost of a mistake |
| **2 Floor** | Production terminals, the ERP floor PC, the scan PC | After **3 more working days** with Ring 1 healthy | These must not go down mid-shift, so they go last |

Rules for all rings:
- **Healthy** means every terminal in the earlier ring reported in on the new version (heartbeat), had no crash note, and nobody pressed **Hold**. A ring never gets a version while the one before it is unhealthy; the owner is told in Admin which terminal and why.
- **Hold** stops the rollout where it is; terminals already on the new version can be sent back to the previous one (each PC keeps it).
- **Lock** pins any single terminal to its current version (for example during a long run).
- **Quiet window:** an update starts only when the terminal is idle (no unsaved form, no one signed in for a few minutes) and, for Ring 2, inside a window the owner sets (default outside shifts). A terminal that never goes idle is updated at its next restart.
- **The host PC** is in Ring 2 but with its own quiet window, because when it restarts it pauses backups, email and reports for everyone.
- Wait times and ring membership are settings in Admin, not code, so they can be changed as the plant grows (add a ring, change a wait) without a release.
- A **web-program** update (Admin > Updates, as today) is separate: it is picked up by every terminal the moment it is installed, as now. Only the **shell** version moves in rings.

## Step 1 progress (3 Dec 2026)

Built: `docs/share-manifest.json` (every path of the share is **program** or **data**; longest match wins; root folders starting with `_` are data) and its copy at the share root; `build-share.py` now refuses a zip in which a path is not listed, in which anything is in a DATA folder, or whose manifest layout differs from `docs/share-layout.json` (checked both ways by hand: removing `docs/` from the manifest, and marking `docs/roadmap/` as data, each stopped the build with a clear message). Share layout is **4**. Not yet built: `fp-health` reading the manifest (Admin > Health reporting an incomplete or old layout), the `shell/`, `webview2/` and `FormPlatform.exe` items themselves (they exist in the manifest so the first release can add them without another layout change).

## 2. What stays, what changes

- **Web program updates already work without unzipping.** Admin > Updates installs `kernel-X.Y.Z.zip` into its own `runtime/<ver>/` folder, checks every file against its checksum, and switches `releases.js` last; running terminals reload when safe, and three releases are kept for falling back. This stays as it is.
- **What is missing is the same thing for the shell, the share's program files, and each PC.** That is Steps 2 to 4 below.
- **`Setup-Terminal.ps1` and the `terminal-setup/` folder** were written for PowerShell and for the rack logger. They are reworked in Step 3.

## 3. The steps

Each step says what is built, how it is checked, what the owner does, and how to undo it. Steps 1 to 4 are the foundation; nothing after them should start before they are done, because they are what make a second terminal possible.

### Step 0. Gate (the scan data collector test, and five spikes)
- **Built:** nothing for the platform. The other agent's scan test result is read against the gate criteria in `shell.md` section 5.1, and the five spikes in 5.2 are done.
- **Added by this plan, two more spikes:**
  - **Install without administrator rights:** can the shell and the WebView2 runtime install per user (the "fixed version" runtime and the shell in `%LOCALAPPDATA%` need no administrator), or does IT need to approve something?
  - **Update while running:** a running program cannot be replaced; confirm the "versions in separate folders" way in Step 2 works on a locked-down PC.
- **Owner does:** hands over the scan test's design and results (they live in terminal data just below the top-level BavarianApps share folder; this repository has none of it), and asks IT the two questions: unsigned or signed program, and the WebView2 runtime.
- **Done when:** the gate is met or the approach is rethought. **Undo:** nothing was changed.

### Step 1. Share layout 4 (making room, no behaviour change)
- **Built:** `docs/share-layout.json` goes to 4 (3 was used on 3 Dec for the WebView2 check folder). New top-level items on the share: `FormPlatform.exe` (the stub), `shell/` (releases of the shell), `webview2/` (Microsoft's runtime, as a copyable folder), and the setup program (Step 3), all at the top level so a PC can be set up by copying them. A `share-manifest.json` is added at the share root; it lists every path as **program** or **data** (the list in section 1), and is the one source the updater and the health check use. `fp-health` learns the manifest, so Admin > Health reports a share whose layout is old or incomplete.
- **Checked by:** `build-share.py` refuses a zip that puts anything from the data list into a program folder (and the reverse); a test for the manifest; the existing health tests; the full share zip is built and opened.
- **Owner does:** nothing yet. Layout 4 arrives with the first complete zip after the shell exists; until then layout 3 stays.
- **Undo:** layout 3 remains valid; the manifest only adds information.

**Portable program (rule from the owner, 3 Dec 2026).** The stub and every shell version are plain files that sit at the top level of the share (`FormPlatform.exe`, `shell\<ver>\`) and work after being **copied** to a PC: no installer, no registry entries, no administrator rights, no files outside the PC's own program folder. Copying the folder by hand (File Explorer or USB) is a supported way to set up or repair a PC, and the setup wizard does exactly that copy. Anything the program needs from outside (the WebView2 runtime) is also a plain folder on the share (`webview2\`, the fixed-version runtime, which is copied the same way). The share path is read from `terminal.json` or the setup wizard, never baked into the program.

### Step 2. The updater (before any second terminal runs the shell)
This is the first piece of real shell code, because every later step depends on being able to update PCs without visiting each one.

- **Two small programs, so the running one is never overwritten:**
  - **The stub** (`FormPlatform.exe`): about 100 lines. It reads `current.txt`, starts that version's shell from its own folder, and checks the share for a newer one. It almost never changes.
  - **The shell** (`shell\<ver>\FormPlatformShell.exe`): the program from `shell.md`. Each version has its own folder on the PC. The PC keeps the current and the previous version so it can go back.
- **How a PC updates:** the share's `shell/releases.json` names the current shell version and lists every file with its SHA-256 checksum (the same idea as `release.json` for the web program). On start and about every 30 minutes the stub compares; if the share has a newer version **that this PC's group is allowed to have**, it copies it into a new version folder on the PC, checks every checksum, switches `current.txt`, and starts the new version at a safe moment (the form is empty or the screen is idle). If anything fails it stays on the old version and logs why.
- **How a new shell version gets onto the share:** Admin > Updates gains a second kind of update file, **a program update** (`FormPlatform-Update-<ver>.zip`). It holds only program paths. The installer (the existing code in `fp-updates.js`, extended) reads the zip, refuses any path in the data list or outside the manifest, checks every checksum, writes the files, and switches the release files last. **This replaces unzipping the master zip.**
- **Rollout control (so a bad shell cannot take down every terminal at once):** `releases.json` can name a **ring**: the test terminal first, then the office PCs, then the floor, per terminal group. The owner sets which ring is allowed which version in Admin. A shell and the web program agree on a version number for the bridge (`apiVersion`); a page refuses a feature a too-old shell does not have, and the shell tells the owner in Admin when a terminal is behind.
- **Checked by:** unit tests of the checksum and the data-list refusal (these run in CI on Windows); a manual update on the test PC, including a deliberately broken update (wrong checksum, missing file, a data path in the zip) that must be refused with the old version still running; going back to the previous version.
- **Owner does:** on the test PC only, watch one update and one refused update. Later, set rings in Admin.
- **Undo:** the PC keeps the previous version folder; the stub can be told to use it. The share's web program is untouched.

### Step 3. Terminal setup, reworked
- **The idea:** a PC is set up by running **one program from the share**, not a script and a list of manual jobs. The shell itself has a setup mode (this is the wizard from `shell.md`).
- **What `terminal-setup/` becomes:** a short folder holding `READ ME.txt` (one page), `FormPlatformSetup.exe` (the stub plus the setup wizard), the WebView2 installer (from `webview2/`), and `SHARE-ACCESS.md` (still needed to connect a PC to the share). The old per-role scripts are gone. The notes that are findings and not setup (`FINDINGS.md`, the scan station notes and contract) move to `docs/terminals/`, which also goes in the zip.
- **What the wizard does on a new PC (no administrator rights; each step is shown first):**
  1. Checks it can reach the share (by mapped drive or by network path and the share account), and writes to it.
  2. Installs the WebView2 runtime for this user if it is missing (from the share), and the shell into `%ProgramData%\FormPlatform\` (one copy for every Windows account; this is the one step that needs an administrator, once per PC, see "Any Windows account").
  3. **Shows the pending terminals** (created beforehand in Admin) and lets the person pick one, so no ID or site is typed. This is the "create a terminal in Admin" idea from `docs/roadmap/terminal-setup-app.md`, which is built here, together with the claim file that lets Admin show a terminal as claimed. **Changed by the owner, 3 Dec 2026: setup creates the terminal's identity itself, and Admin can add placeholder terminals in advance; see "Setup by roles" below.**
  4. Writes `terminal.json` on the PC (terminal ID, site, group, share path, the screen to use, whether this PC runs jobs) and the claim file on the share.
  5. Makes the shortcut and the start-at-sign-in entry, sets power and sleep options, and checks the Windows clock.
  6. Opens the program full screen. The browser's folder prompt never appears.
- **What the setup does not do:** it never copies or changes anything in the data list on the share, and re-running it on a PC keeps that PC's `terminal.json`, outbox and credentials (it asks before changing identity).
- **`Setup-Terminal.ps1`** stays until the wizard has set up a real PC, then is removed (it will not run on terminals that have the shell). Its record in `registered\<PC>.json` is replaced by the claim file plus the PC list in Admin.
- **Checked by:** the wizard on a clean Windows PC, then a repeat run on the same PC to prove nothing is lost; a PC with the share unreachable; a PC with no WebView2.
- **Owner does:** the first install on one real PC, following `READ ME.txt` exactly, and reports every place it was confusing.
- **Undo:** uninstall removes the PC's program folder, shortcut and startup entry, and leaves `terminal.json`, the outbox and the share alone (a "remove everything" choice is separate and asks twice).

**Scope raised by the owner, 3 Dec 2026: setup must also set up the admin terminal, not only operator terminals.** Read as: the PC where people use the editor and Admin (build forms, create terminals, set rings, install updates, run Health and restore). So setup asks **what kind of PC this is** (a first screen, one choice):

| Kind | What setup does beyond the common steps (share check, runtime check, shell copy, claim, shortcut, startup) |
|---|---|
| **Operator terminal** | Opens the platform full screen in the shell, kiosk options, screen choice. As described above |
| **Admin terminal** | Opens the editor and Admin (not kiosk, normal window, can run beside other programs); lists the Admin-only tools (**Install program update**, rings, Health and restore, create terminal) and checks that this PC's share account may **write the program folders** of the share (`runtime/`, `shell/`, `updates/`), which the update installer needs. Offers to create the other terminals' pending records. Can be the same PC as an operator terminal (two shortcuts) |
| **Host** (the always-on PC) | Not a terminal: checks the share is local, power and sleep settings, the always-on conditions in `docs/DEPLOYMENT.md`, and switches on the host-mode jobs (backup, email sender, scheduled reports) when those exist |

#### Setup by roles (owner, 3 Dec 2026, later in the day): replaces the three-kind table above where they differ

**The rule: one program, one process, for every PC, the host included.** A future administrator does the same thing every time: run setup from the share, say what this PC is, read the checks it shows, finish. There is no separate hand procedure for the host: no copying scripts, no editing files, no typed `schtasks` or `icacls` lines. If something has to be done on a PC, setup does it, shows it first, and proves it worked.

- **Roles can be combined on one PC.** The choices are **Kiosk** (operator screen), **Admin** (editor and Admin), **Scan station**, **ERP rack logger** and **Host**. Examples: a kiosk with a scan station; the admin terminal on the host. Each role adds its own steps to the common ones (share check, runtime check, shell copy, identity, shortcut and startup).
- **Identity: setup creates it.** On first run setup registers this PC itself (a record on the share plus the claim file) and it shows in Admin as a new, unmatched terminal. **Admin can also add placeholder terminals beforehand** (name, site, group). **A placeholder must be matched to a real registered terminal before it can be used.** **Decided by the owner, 3 Dec 2026: a registered terminal that has not been matched to a placeholder must wait.** It shows a plain "waiting for an administrator" screen (with its own name, so the administrator can find it in Admin), records nothing, and starts working as soon as it is matched. Admin lists the unmatched terminals, with the matching placeholders offered beside each.
- **Scan station role.** Setup puts the scan copier (`fp-scan-copy.exe`, from the share's program folder) on the PC, writes its settings so the scanner files go to `scans/` and the CSVs to `inbox/` inside the data folder (share layout 5), keeps the copier's state under the PC-wide folder, saves the share sign-in in the Windows credential store, installs the local pieces needed to read the scan files (which database drivers are needed, and whether the PC already has them, is a gate to settle first), starts it at sign-in, and proves it with the copier's own `--status`. The scanning PC uses the **same operator share account** as the terminals (owner, 3 Dec: no separate account).
- **Host role: how the backup gets installed.** This is the same wizard on the host, run once as an administrator. It does these steps itself:
  1. Checks the share is local, power and sleep are right, and compares the folders with `share-manifest.json`: it **creates any missing data folder and applies the permission table** (what the owner types by hand today from `docs/SHARE-PERMISSIONS.md`).
  2. Installs the backup: puts `backup-fp.ps1` in a local program folder (not in the share, so a terminal can never change it), writes `backup-settings.json` from two plain questions (where the copies go, default shown; whether to also send a zip off-site, offering the OneDrive-synced folders it finds, or "no"), and **registers the nightly task**. It explains in one sentence which Windows account the task runs as and why (a per-user OneDrive folder is only reachable by that user).
  3. **Runs the backup once** and reads `backup-status.json` back, then tells the person in plain words: "backup worked", "worked, but the off-site copy did not (the local copy is safe)" or "failed, and why".
  4. Switches on the host's health report: a small status file written into the share's `_health/` so **Admin > Health shows the last backup and warns when it is older than about a day or its status is warning or error**.
  5. Looks for the older hand-made scripts (`Update-Share.cmd`, `Update-FromZip.ps1`, a hand-copied `backup-fp.ps1`) and offers to move them aside.
  - **Re-running is safe**: setup never overwrites `backup-settings.json` or the identity; a new backup script arrives with the normal update and keeps the settings. **Undo**: "remove the host role" deletes the task and the program folder and leaves the backups and the settings alone.
- **What already exists for this (3 Dec 2026):** `ops/backup/backup-fp.ps1` version 3 (local copy first, off-site upload best effort, warning instead of failure, settings in `backup-settings.json`, `backup-status.json`, exit codes 0/2/1), tested on Windows PowerShell 5.1 and installed by hand on the real host; its first scheduled night run is not yet read. Not built: the wizard, the task registration, the `_health/` status file and the Admin > Health display.
- **Checked by (for this part):** the wizard on a spare PC in the host role, with the off-site folder present, then absent (the run must end as a warning, not a failure), then a repeat run proving nothing was overwritten; the scheduled task's first night run read from `backup-history.txt`.

A consequence worth deciding with IT (proposed, not done): **only the admin terminal's share account gets write access to the program folders**; operator terminals' accounts write only the data folders. A mistake or a bad update at a floor terminal then cannot change the program. The manifest (`docs/share-manifest.json`) already says which is which, so setup can check the permissions against it.

### Step 4. First complete zip and the update path in practice
- **Built:** a complete share zip at layout 4, containing the web program, the shell, the setup program, the WebView2 installer and an empty set of data containers. A first **program update zip** is built from the same files.
- **Owner does, with the existing share:** do **not** unzip over it. Open Admin > Updates and install the program update zip. Then run setup on the test PC. (For a brand-new share, unzip the complete zip once, as today.)
- **Checked by:** installing the program update zip on a copy of the live share with data in it and comparing every data file before and after (the Health check already does this kind of comparison); the full regression before the owner says go (`CLAUDE.md`).
- **Undo:** the update installer keeps the previous program files the way `runtime/` keeps releases, so Admin can go back.

### Step 5. Collectors (moved up by the owner)
> **Update, 3 Dec 2026 (read from `origin/main`, merged PR #2 by the other session):** the scan collector is **already built, as a native C program**: `ops/scan-copier/fp-scan-copy.exe` (copies new scanner files to the share, exports the measurements to CSV through ODBC, one instance at a time, a `--status` JSON and fixed exit codes, written contract in `ops/scan-copier/CONTRACT.md`). Its README says it is a test build **not yet run on the real scanning PC**; the merge is not the gate result. So Step 5 for the scan station changes from "rewrite the collector in the shell" to **"the shell installs, starts, watches and reports on `fp-scan-copy.exe`"** (using its contract: `--watch`, `--status`, exit codes 0-4), and the shell does not reimplement the ODBC reading. The "one JavaScript entry-builder" decision still holds: the copier writes CSV, the platform's converter builds entries. **Conflict to resolve:** the copier keeps its state under `%LOCALAPPDATA%\FpScanCopy` and says "always run as the same Windows user"; the any-account rule needs `state=` pointed at `%ProgramData%\FormPlatform\` (the setting exists). Install-permission tests by the same session (`ops/install-test/`: an empty C program and a per-user NSIS installer, plus two read-only diagnostics) are in the repository; their results are not.

> **Language, to confirm:** the owner wrote "VB is old, it should be C". This plan assumed **C#**. The other session builds in **plain C** (cross-checked on Linux, compiled for Windows). If plain C or C++ is meant for the shell too, say so: WebView2 is a COM component, easy from C# and workable but laborious from C/C++; the trade is that C/C++ can be built and unit-tested in the cloud session as the copier is, and C# cannot (no .NET here).

- Built new in the shell, no old kits (`shell.md` 5.1 and Phase 5). The scan station job first, using the single JavaScript entry builder, then the ERP rack logger. Each is switched on by the terminal's record, set in Admin, so no per-role scripts. Verified against the export contract and the sample data, then a week on the real PC.

### Step 6. The file bridge
- The second `FP.files` backend with the contract test, "Choose data folder" gone on shell terminals, Admin > Health restore listing the backup folder directly (`shell.md` Phase 2).

### Step 7. Print, PDF and host mode
- Silent print and PDF; backup, the email sender and scheduled reports as host-mode jobs; the first report arriving as a PDF by email with nobody signed in (`shell.md` Phases 3 and 4).

### Step 8. Retire
- Remove the first-tap full screen on shell terminals, the old setup script, the old backup script and task once host mode has run clean (`shell.md` Phase 6).

## 4. Order and dependencies

```
0 gate -> 1 layout 4 -> 2 updater -> 3 setup -> 4 first full zip -> 5 collectors -> 6 file bridge -> 7 print/PDF/host -> 8 retire
```

Step 2 comes before Step 3 on purpose: the first PC that is set up should already be able to update itself. Step 5 (collectors) may run beside Step 6 if the scan test shows the collector can write through the current folder backend; if not, 6 comes first.

## 5. What changes in the repository

- New: `shell/` (the C# solution and its tests), `docs/roadmap/shell-rollout.md` (this), `share-manifest.json` source, `shell/releases.json` format, `docs/terminals/` (the findings moved out of `terminal-setup/`).
- Changed: `kernel/fp-updates.js` (program updates), `kernel/fp-health.js` (manifest check), `build-share.py` (manifest, `shell/`, `webview2/`, a program-update zip), `docs/SHARE-LAYOUT.md`, `docs/share-layout.json`, the READ ME in the zip, and `CLAUDE.md` (the update rule: **never unzip a share zip over a live share; install a program update from Admin**).
- CI: a Windows job builds the shell and runs its unit tests (checksums, data-list refusal, path checks); the Linux regression keeps testing the pages. I cannot run the shell here (no .NET, no Windows), so every release says which checks ran on a real PC.

## 6. Decisions

Answered by the owner on 3 Dec 2026:

1. **Two small programs on each PC (stub plus a folder per shell version):** yes, if both live at the top level of the share and can be copied to a terminal (Portable program, Step 2).
2. **Updates apply automatically**, at a safe moment, with a lock that holds a terminal on its version.
3. **Extra Windows security steps** when the setup program is started from the share are acceptable.
4. **An unsigned program will be allowed** (so code signing is not needed for now; AppLocker and antivirus behaviour are still checked in the spike).
5. **Scan test notes:** coming soon from the owner.

Still open:

- ~~CI Windows job~~ **Accepted by the owner, 3 Dec 2026:** a second GitHub Actions workflow on a Windows runner builds the shell and runs its unit tests, beside the page tests. ~~Ring names~~ **Test, Office, Floor** confirmed.
- ~~Admin terminal in setup~~ **Added to Step 3.** ~~Host set up by the same program~~ **Yes (owner, 3 Dec 2026: "as it will eventually be an always on pc").** ~~Operator terminals lose write access to the program folders~~ **Yes (owner, 3 Dec 2026): `runtime`, `shell` and `updates` (and the rest of the program list) become read-only for operator accounts; only the admin terminal's account writes them.** The exact table for IT is `docs/SHARE-PERMISSIONS.md` (a request, not yet applied). The owner believes they can create the second account and set the permissions on the host themselves; the exact steps are now in that document ("How to do it on the host"). Setup tests the permission on the PC it is run on.

- **RESULT, 3 Dec 2026, WebView2 check Part A on a managed terminal (terminal 1, Windows 11 build 26200, not an administrator, full PowerShell):** the **WebView2 runtime is already installed for the whole PC** (158.0.4370.45, same as Edge), no update policy blocks it, **no AppLocker rules**, and **a program runs from the user\'s own folder**. So on this terminal the shell needs no runtime install at all. The owner had expected the runtime on no terminal; Windows 11 and Edge bring it. Consequences: setup should **check first and install only if missing** (fixed-version copy from `webview2/`, per user); every terminal model (and the ERP PC, and any Windows 10 PC) still has to be checked with Part A. **Part C passed on the same terminal (3 Dec 2026, 16:53): a WebView2 window opened as a normal user using the installed runtime and ran a page ("webview2 ok").** **Second terminal (3 Dec 2026, Windows 11 build 26200): Parts A and C passed too** (runtime 158.0.4370.45 installed, window opened, page ran, program runs from the user folder). Differences worth keeping: AppLocker could not be read there (so "no rules" is not proven for that PC, though a program ran fine), Edge itself is 158.0.4370.33 (older than the runtime, harmless), and the Desktop folder was **not** at `%USERPROFILE%\Desktop` (the profile folder name differs from the user name, so the report could not be saved there): **the shell and setup must find folders through Windows (known folders), never by building `C:\Users\<name>\Desktop`.** **Third terminal (3 Dec 2026, Windows 11 build 26200): Parts A and C passed** (same runtime 158.0.4370.45, Edge 158.0.4370.45, no AppLocker rules, full PowerShell, window opened and ran the page). Its Desktop was also not under `C:\Users\Production1\Desktop`, so on **2 of 3 terminals the Desktop is elsewhere**. Three PCs, three different accounts, all pass; this shows the result does not depend on the account, but it is **not** the same-PC two-account test, which is still to do. Open question for the owner: how many Windows accounts sign in on a terminal? The shell's per-PC files live under the signed-in user's `%LOCALAPPDATA%`, so a second account on the same PC would get its own copy. **Started from the share (3 Dec 2026, 17:21, terminal 1): `Run-Part-A.bat` and `Run-Part-C.bat` run straight from the share drive passed too** (same results as the local copies; the report saved to the Desktop this time). So a batch file and a PowerShell script started from the share run without a block on a managed terminal. **Compiled program from the share (owner, 3 Dec 2026): the other session's `FpInstallTest` ran from inside the shared folder and reported "Network (UNC) path: no", i.e. the share was reached through a mapped drive letter (as `docs/DEPLOYMENT.md` intends), and an unsigned compiled program started from it and ran.** Not shown: a program started from a true `\\host\share` path (not how terminals reach the share), and the same test under a second Windows account on one PC. Not yet shown: the fixed-version runtime without an installed one (Part B), the other terminal models (the ERP floor PC, any Windows 10 PC), storage (IndexedDB) and the touch keyboard in the window (spike 4), and that a program started from the share behaves the same.

- **FINDING, 3 Dec 2026 (corrected): the first PC tried has Smart App Control on, and it is the only one: every other managed terminal has it off, so this is not a plan risk.** The message seen ("This file was blocked because files of this type from the internet can be dangerous") is Windows' mark on files that came from a download; it was put on the check zip when it was downloaded. Fix: unblock the zip (right-click, Properties, tick Unblock, OK) before unzipping. Files copied from the share by setup do not carry that mark. Decision: do not turn Smart App Control off; run the check on a terminal where it is already off, so the result matches the other terminals. Signing stays a separate option for later, not needed now. Clarified by the owner: this PC is their own, bought new and set up by them, so it came with Smart App Control on; it is not an IT-managed terminal and is not a test of one. **Lesson for setup (Step 3):** a brand-new PC set up from scratch, not by IT's process, will have Smart App Control on and will refuse an unsigned shell. The setup wizard should check for it and say so plainly, and `terminal-setup/READ ME.txt` must say that a new terminal needs IT's managed setup (or signing, if that is ever chosen) first.

- ~~Rings~~ **Decided 3 Dec: the three-ring structure above** (the owner delegated the choice).
- **WebView2 runtime without administrator rights:** the owner has said an unsigned program is allowed. A test is ready: `ops/terminal-setup/WebView2-Check/` (in the share as `terminal-setup/WebView2-Check/`). Not yet run on a real PC.
