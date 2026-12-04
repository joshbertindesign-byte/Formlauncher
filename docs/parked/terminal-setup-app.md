> **PARKED (3 Dec 2026): not a plan.** Kept for reference only. No long-term roadmap until the one-terminal trial has run; the only plan is docs/roadmap/rescope-first-terminal.md. Features come back only when the trial needs them.

# Roadmap: Terminal setup app (a script run on every new terminal) and "create a terminal" in Admin

Status: **Reconciled with `docs/roadmap/terminal-setup.md` and `ops/terminal-setup/` (branch `terminal-setup`) on 1 Dec 2026. Not built in the platform.** Generic: no company names, drive names or credentials.

> **One plan, not two.** Another session built the setup script (`ops/terminal-setup/Setup-Terminal.ps1`) and its roadmap (`docs/roadmap/terminal-setup.md`, branch `terminal-setup`). That roadmap is the one to follow for the script and the PC records. **Decided with the owner on 1 Dec 2026:** there is **one terminal record**. An admin creates a **placeholder** in the app (a point on the map, with ID, name, site, group and a collection profile); a PC **registers itself** through the setup script; a registered PC is **mapped** to a placeholder (in the app, or by picking it from a list at the end of setup), and that is the only way a PC becomes a terminal. Mappings are permanent. Full table of states and rules: section 1c of that roadmap. This file keeps what is unique to it: the **collection profiles** and the constraints. Where section A or B below says an admin "creates a terminal before its PC exists" or that the script "claims" a pending terminal, read it as the placeholder and mapping above.

## Goal

Setting up a new terminal should be one guided step instead of a list of manual jobs. A script (PowerShell, Windows) is run once on each new terminal. It lets the person say **how data is collected from that terminal** (forms only, email with the name of an inbox, a file feed from another PC, a device), sets the PC up for the platform, and the terminal is **created in the Admin app** and linked to the PC.

## What happens today (checked against kernel 0.72.0)

- A new terminal is set up **on the terminal itself**: the person opens `launch.html` in Edge, chooses the data folder, **types a terminal ID** (for example T05) and **picks a site**. The terminal then writes its registry file `_terminals/<id>.json` on its first check-in.
- Settings per terminal (forms, home form, view, full screen, keyboard, sign-in, what it is for) are kept by terminal ID in the built-in `terminal-settings` structure, so an admin can already set them in Admin once a terminal exists in the map. **Admin cannot create a terminal ahead of time.**
- Everything else about a terminal PC is done by hand: map the drive, make the shortcut (with Edge flags), power and sleep settings, time sync.
- A terminal's site is chosen **once, on that terminal**, and never changed (F20 decision). A retired terminal's ID is never reused (0.67.0).
- **Email intake is specified in the Spec but not built**; there is no code that reads an inbox.
- Typing on a tablet is slow and error-prone (the owner has said so): typing an ID and picking a site on the terminal is a real pain.

## What is proposed

### A. In Admin: create a terminal (before the PC exists)
- **New terminal:** ID (checked against the registry, including retired IDs, which are refused), name, site (chosen here, once, as today), group (or its own settings), and a **collection profile** (below). Admin shows it as **pending** until a PC claims it, then **claimed** (machine name, setup script version, when), then the normal last-seen state.
- A short **setup code** (or just the pending list) lets the script find the right terminal. Nothing secret is in the code: it only names a pending terminal; the shared folder's own access rules still apply.
- Retire, reinstate and rename work as today.

### B. The setup script (run once on the new PC, as an administrator)
1. **Finds the data folder** (the mapped drive or share path), maps it if needed, and checks it can write.
2. **Shows the pending terminals** (read from the folder) and lets the person **pick one from a list**, or enter the setup code. No typing of IDs or sites.
3. **Sets up the PC** for the platform, each step optional and shown first: sleep and lid settings, Windows time sync, a desktop (and Startup) shortcut to Edge opening the right launcher (with the full-screen or kiosk flag if wanted), optional Edge settings.
4. **Applies the collection profile** (below): for a feed, installs the bridge scripts as scheduled tasks with their settings; credentials go into the Windows credential store, never into files or this repository.
5. **Claims the terminal:** writes a small claim file in the folder (machine name, script version, time) so Admin shows it as claimed.
6. **First launch:** the platform sees the claim and **skips asking for the ID and site** ("This terminal was set up as T07 at the site"). The browser's one folder-permission tap remains (a browser rule; the script cannot grant it).

### C. Collection profiles: how data is collected from a terminal
A terminal is one of these (or a mix, each marked on the terminal's record):
| Kind | What it means | Needs |
|---|---|---|
| **Forms only** | People fill in the platform's forms on this terminal (today's terminals). | Nothing beyond the launcher. |
| **Email, with the name of an inbox** | Records come from a mailbox through an intake rule (for example returns). The "terminal" is a source, not a device. | The email intake feature (specified, not built) and a mailbox name. |
| **File feed from another PC** | A PC writes CSVs the platform turns into records (the scan import, the ERP rack feed). | The shared CSV converter and a per-feed mapping (`docs/roadmap/scan-import.md`, `docs/roadmap/erp-rack-feed.md`), a scheduled task on that PC. |
| **A device** | A scanner or similar attached to a terminal. | To be defined. |
The profile is stored with the terminal's record, so the platform and Admin know where each terminal's data comes from, and the health check can say "no data from this source for N hours".

### D. Fit with the other plans
- The bridge scripts (scan export, ERP feed, the email sender) share one convention (a `heartbeat.json`, status files, job IDs) so the health check reads them the same way; this script installs and configures them.
- It writes only to the data folder and the PC; **no server software** is added.
- The scripts live in the repository (generic, `ops/terminal-setup/`); **settings and credentials come from the folder and the credential store, not from the repository.**

## Constraints and risks to settle with IT
- It needs an **administrator** on each new PC, and PowerShell scripts allowed (execution policy, and the vendor-managed firewall and security software the owner has mentioned).
- It maps a drive, changes power and time settings, creates scheduled tasks and may change Edge policy: all need IT's agreement. Each step is **optional and shown before it runs**, and nothing is changed without a confirmation.
- Keep the folder permission rules in mind: the setup account that claims terminals needs write access only to the terminals' area, not the whole data folder.
- Whether an Edge policy can keep the folder permission across restarts is to be investigated; it is not assumed.

## Build order (proposed)
1. **Admin: create a terminal** (pending and claimed states, the ID check, the claim file format as a written contract), and the gate that reads a claim and skips the ID and site questions. Tests on the fake folder.
2. **The setup script, core:** find and check the folder, list pending terminals, pick one, claim it, make the shortcut. A GitHub test runs its pure parts in PowerShell (the converter and claim writer on sample files).
3. **PC settings steps** (power, time sync, startup), each optional.
4. **Collection profiles:** the profile on the terminal record and in Admin; the feed installer once a feed exists.
5. **Email as a source,** when the email intake feature is built.

## Open questions for the owner
1. **Who runs the script** on a new terminal: you, IT, or a supervisor? Do those PCs let that person run an administrator PowerShell script?
2. **Is an email inbox a "terminal"** (a source listed in Admin next to the devices), or just a setting on the form that reads it?
3. **Which PC settings** should the script change (sleep, time sync, shortcut and kiosk flags, anything else)?
4. **One profile per terminal, or per group?** (For example every line terminal is "forms only".)
5. Should Admin also **generate the shortcut file** itself for download, for PCs where a script cannot be run?
