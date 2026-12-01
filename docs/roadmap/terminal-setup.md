# Roadmap: Terminal setup with PowerShell, the rack logger, and alerts by text and email

Status: **Agreed direction (Nov–Dec 2026). Partly built.** The scripts and what was learned live in `ops/terminal-setup/`. This page is the plan. Like `scan-import.md`, it is sanitised: no warehouse names or IDs, serial numbers, printer names or plant paths.

## Where things stand (1 Dec 2026)

| Piece | State |
|---|---|
| Rack logger (`ops/terminal-setup/rack-logger/`) | Logging on one ERP floor PC since 30 Nov 2026. Auto-restart of its hidden ERP copy worked on 1 Dec. Purge/restore with audit trail worked on 1 Dec. `-Setup` (warehouses by ID), the Finished Goods cross-check and the health log were written on 1 Dec and are **untested** |
| ERP floor PC ↔ shared folder | **Connected 1 Dec 2026** by IP address, as a standard-user share account; read, write, reconnect at login and a hidden login script tested (`ops/terminal-setup/SHARE-ACCESS.md`). Host's fixed address is a hand-set stopgap until IT adds a reservation |
| Goal Tracker opens maximized | Written 1 Dec 2026 (taskbar launcher and logger start-up), **untested** |
| `Setup-Terminal.ps1` | **Draft 0.2**, not run on a real PC. Now run from the share: it checks the share (445, read, write), points the PC at it, puts the start-up stub on the PC's drive, records the PC to the share |
| Scripts run from the share, data written to it (1 Dec 2026) | **Written, untested.** Scripts and shared helpers (`lib\`) on the share; start-up items cordoned in `LOCAL-DRIVE-ONLY\` and copied to each PC's drive; rack history, health log, audit trail, workbook copies, settings, heartbeat and log copy go to the share through a local outbox; the ERP login and per-PC working state stay local. See `ops/terminal-setup/README.md` |
| Doomed reader (auto-tick Doomed in the Goal Tracker) | Waiting: the Doomed tab's columns are unknown until a real doomed rack shows on it |
| Text alerts, email sender, mail export, badges, site map | Planned below; nothing built |

## 1. Terminal setup and self-registration

Decided with the owner:

- **The admin sets up every terminal**, with scripts kept in the shared folder: quick for an admin, not a one-button install for operators.
- `Setup-Terminal.ps1` asks what the PC is for, copies that role's scripts onto the PC, runs the role's own setup, and **records the PC**: name, Windows user, screens and sizes, printers, network, whether the ERP, Excel and Edge are there. Every re-setup is kept (history file), never overwritten without a trace.
- **One terminal record, two ways in that meet in the middle (decided with the owner, 1 Dec 2026).** A PC **registers itself** through `Setup-Terminal.ps1`. An admin can also **create a placeholder** for a terminal that is planned but has no PC yet. A placeholder is a point on the map until it is **mapped to a real registered PC**. There is no other way to end up with a terminal, so the two cannot drift apart (section 1c). Terminals can be renamed and retired but never changed or deleted (`docs/RETIRING-TERMINALS-AND-SITES.md`).

Still to decide:

1. **Where the records go so the platform can read them.** The draft writes `registered\<PC>.json` next to the script. The platform reads its own `_terminals/` check-ins. **Direction chosen 1 Dec 2026 (section 1c):** the platform reads the setup records as a read-only side file (the list of registered PCs), and the mapping of a registered PC to a placeholder is what links a PC to a terminal ID. The detailed file formats are still to be written.
2. ~~**The ERP floor PC can't reach the share.**~~ **Resolved 1 Dec 2026:** it stays on its own subnet, but the subnets are routed and it reaches the share by the host's IP address (see section 1b and `ops/terminal-setup/SHARE-ACCESS.md`). Its record and output can go to the share directly; no USB copy needed.
3. **Roles beyond the rack logger**: scan PC export (`docs/roadmap/scan-import.md`), Outlook mail export (section 4), text/email sender on the host (sections 3–4).

## 1c. Terminal records: placeholders and mapping (decided 1 Dec 2026)

Creating terminals only by hand, or only by self-registration, would leave two lists to keep in step. So there is **one terminal record** with a state:

| State | What it is |
|---|---|
| **Placeholder** | Created by an admin in the app: terminal ID, name, site, group, and how its data is collected (forms only, email inbox, file feed, device; see `docs/roadmap/terminal-setup-app.md`). It shows **as a point on the map** with no PC behind it. |
| **Registered PC** (unmapped) | A PC that has run `Setup-Terminal.ps1`: its record (name, screens, printers, network, what is installed) is listed in the app under **PCs not yet mapped**. It is not a terminal yet. |
| **Mapped** | An admin has linked a registered PC to a placeholder (from the app, or by picking the placeholder from a list at the end of the setup script, with no typing). This is the only way a PC becomes a terminal. |
| **Active** | The mapped PC is checking in. |
| **Retired** | As today: the record stays, the ID is never reused. |

Rules:
- A registered PC with no placeholder can be turned into one in a click (a placeholder pre-filled from the PC, then mapped), so nothing is typed twice.
- **A mapping is permanent**, like a terminal's ID and site (`docs/DEPLOYMENT.md`, F20): to replace a PC, retire the terminal and create or map a new one.
- The terminal ID is checked against every ID ever used, retired ones included, when the placeholder is created. The site is chosen then, once.
- A placeholder that was never mapped can be retired like any terminal.

## 1b. Terminal connection and hosting: open items (from 1 Dec 2026)

Found while connecting the ERP floor PC to the share. In rough order:

1. **Fixed host address (IT).** The host's IP is set by hand, inside the router's automatic range. Ask IT for a DHCP reservation (or an address outside the range). Once the reservation exists, switch the host back to automatic. If the address ever changes, every terminal's mapping and saved login must change with it.
2. **Wired host.** The host is on Wi-Fi. Move it to a cable (`docs/DEPLOYMENT.md`); the reservation then has to be for the wired adapter.
3. ~~**Move the floor scripts out of OneDrive.**~~ **Written 1 Dec 2026, untested:** the scripts run from the share, and the Goal Tracker workbook defaults to the share (`terminal-data\goal-tracker\`). The only things on the PC are the start-up stub (`%LOCALAPPDATA%\FormPlatform\startup\`, not redirected by OneDrive), the ERP login and working state. The existing floor PC moves over with `-Migrate` (`ops/terminal-setup/rack-logger/README.md`). Still to prove on the real PC.
4. ~~**Decide where the Goal Tracker lives.**~~ **Decided 1 Dec 2026:** the Goal Tracker workbook is a **stop-gap**. It is replaced by a **form and board in the platform**, and each rack's shift and operator come from **who is on shift at the line** (`docs/roadmap/erp-rack-feed.md`). Until then the workbook stays where operators open it, and the logger's history CSV on the share is the copy the platform reads.
5. ~~**Logger reaches the share by full path with a network wait**~~ **Written 1 Dec 2026, untested:** the share path is one setting in the PC's pointer file (`terminal.json`), set by Setup; the start-up stub waits for the network; scripts never freeze on a dead share; data goes through an outbox. Rules in `SHARE-ACCESS.md`.
6. **Replace the `.vbs` launchers** (logger start-up, Goal Tracker taskbar icon) with Scheduled Tasks at "Limited" run level, which also run hidden and never elevated. Microsoft is retiring VBScript; it is still on by default, so not urgent.
7. **`Setup-Terminal.ps1` does the share connection**: **done by the connect pack (1 Dec 2026, untested):** `Make-ConnectPack.ps1` (on the host) makes `<share>\terminal-connect\`; each terminal double-clicks `Connect-Share.cmd`, which tests port 445, saves the share login with `cmdkey`, maps a drive, runs the write test and offers Setup. `Setup-Terminal.ps1` itself also tests the share and saves the PC record there. The share account's password is typed by the admin on each terminal, never stored in a script or the pack.
8. **Tidy the host's shares and accounts.** Share logins must be standard users, never administrators, and only folders the platform needs should be shared. Review any older shares and accounts on the host before going live.

## 2. Rack logger: next steps

In order:

1. **Prove the new pieces** on a normal production day: `-Setup`, the Finished Goods list opening at restart, the first Finished Goods baseline, and the tab switch inside the hidden watcher.
2. **Doomed reader**: **the columns are now known (1 Dec 2026, `ops/terminal-setup/FINDINGS.md`)**: a doomed rack is a row on the Doomed list keyed by `Serial Nr`, with a free-text `Doomed reason` and a `Change date`. **Designed and written 1 Dec 2026, not yet run:** the ERP ignores tab switching from scripts (`MdiTest`, `TabPressTest`), but **Ctrl+Tab cycles the sub-tabs of Warehouse Management** (Warehouses, Unconfirmed, Delivered, **Doomed**, Diagram), so the logger runs **one hidden ERP copy per list** (Production, Finished Goods, Doomed), each staying on its list. The Doomed copy presses Ctrl+Tab until the list with a `Doomed reason` column shows. Doomed racks this terminal has seen become `Doomed` event rows and tick **Doomed** on the Entry row by serial. Then the logger records each new doomed rack as a `Doomed` event row (serial, reason, change date) and ticks **Doomed** on the matching Entry row by serial number. **Decided 1 Dec 2026: Doomed is set only from the ERP.** A tick in the spreadsheet can't doom the rack in the ERP, so the Doomed column is locked for operators (sheet protection); only the logger (which unlocks the sheet to write) or a supervisor with the sheet password can tick it. Until the reader is built, a doomed rack still counts toward its goal unless a supervisor ticks it (Doomed covers all sites, so match by serial only). It must survive the tab's date filter rolling over at midnight (re-open or refresh the tab daily).
3. **Shift filled in automatically** from a shift-times table on the Lists tab (normally 6 AM–6 PM and 6 PM–6 AM, but changeable).
4. **Doom reasons**: a drop-down list of reasons, and a nudge (highlight) when the logger ticks Doomed and the row has no comment, so the operator adds the reason in Comments (still editable). The reasons list is needed from the owner.
5. **Bridge into the platform**: write each rack as a platform entry line, the same way `scan-import.md` decided for scans (the script writes entry lines itself, as its own terminal, to the written entry format, with a test that the platform's validator reads them). No longer blocked: the floor PC reaches the share (section 1b).
6. **Paper barcode badges** in badge holders, so operators sign in to a line by scanning. They are for **identifying** people only, never for authorising anything. Tell operators what is recorded, and get HR's agreement first.
7. **Rack ID barcode on the tag** (findings: blocked on the ERP vendor and IT), which would let a scanner read the rack ID directly.

## 3. Text alerts (planned)

- **Paid service (Twilio)**, sending from the platform's alerts, to **supervisors and maintenance only, never operators**.
- Built the same way as email (`docs/EMAIL-GROUNDWORK.md`): the platform only **writes a job file** to an outbox folder. A sender script on the always-on host (PowerShell, one of the setup roles) sends it and writes a status file back. No browser page holds the account keys.
- Keys stored with Windows encryption on the host only (like the ERP login), never in the share or the repository.
- To decide: who gets which alerts (likely through the existing escalation ladder: a text is one more "way of telling" on a ladder level), opt-in and opt-out per person, quiet hours, a monthly spend cap, and approved phone numbers (like approved email domains).

## 4. Email (planned)

- **Sending**: steps 1–2 are built (`docs/EMAIL-GROUNDWORK.md`). The sender script on the host is the next piece (`docs/roadmap/responsibility-center-email.md`). It becomes a setup role.
- **Mailbox export** (idea): a PowerShell script any admin could run on their own PC to copy mail from folders with a given name (for example "Quality") in their own Outlook into the shared folder, for the platform to read. **Opt-in only**: people can say no, and it says plainly what it copies. Could be started from a button in the app ("make this PC an Outlook reader").

## 5. Later

- **Site map**: a floor plan per site (editable, or at least importable per site) with layers: where terminals are, data flowing between them, tracked items and where they came in, line status, and who is on each line (from badge sign-in).
- **Logins**: Microsoft 365 accounts are out (not every employee can have one). The app keeps its own logins. Third-party sign-in helpers are being looked at, assuming no help from IT.
