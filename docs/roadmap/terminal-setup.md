# Roadmap: Terminal setup with PowerShell, the rack logger, and alerts by text and email

Status: **Agreed direction (Nov–Dec 2026). Partly built.** The scripts and what was learned live in `ops/terminal-setup/`. This page is the plan. Like `scan-import.md`, it is sanitised: no warehouse names or IDs, serial numbers, printer names or plant paths.

## Where things stand (1 Dec 2026)

| Piece | State |
|---|---|
| Rack logger (`ops/terminal-setup/rack-logger/`) | Logging on one ERP floor PC since 30 Nov 2026. Auto-restart of its hidden ERP copy worked on 1 Dec. Purge/restore with audit trail worked on 1 Dec. `-Setup` (warehouses by ID), the Finished Goods cross-check and the health log were written on 1 Dec and are **untested** |
| `Setup-Terminal.ps1` | **Draft 0.1**, not run on a real PC |
| Doomed reader (auto-tick Doomed in the Goal Tracker) | Waiting: the Doomed tab's columns are unknown until a real doomed rack shows on it |
| Text alerts, email sender, mail export, badges, site map | Planned below; nothing built |

## 1. Terminal setup and self-registration

Decided with the owner:

- **The admin sets up every terminal**, with scripts kept in the shared folder: quick for an admin, not a one-button install for operators.
- `Setup-Terminal.ps1` asks what the PC is for, copies that role's scripts onto the PC, runs the role's own setup, and **records the PC**: name, Windows user, screens and sizes, printers, network, whether the ERP, Excel and Edge are there. Every re-setup is kept (history file), never overwritten without a trace.
- **The app lists terminals that registered themselves.** No adding terminals by hand in the app. Admins name, group and move them. This matches the platform's own rules (terminals can be renamed and retired but never changed or deleted, `docs/RETIRING-TERMINALS-AND-SITES.md`).

Still to decide:

1. **Where the records go so the platform can read them.** The draft writes `registered\<PC>.json` next to the script. The platform reads its own `_terminals/` check-ins. Options: the platform reads the setup records as a read-only side file, or the setup record is linked by the platform terminal ID the admin types in (the draft already asks for it).
2. **The ERP floor PC can't reach the share** (it must be on a different network from the share's host). Its record, and anything it produces for the platform (rack serials, health log), needs another route: a USB copy for now; later perhaps a small file drop that the host collects, if IT allows one.
3. **Roles beyond the rack logger**: scan PC export (`docs/roadmap/scan-import.md`), Outlook mail export (section 4), text/email sender on the host (sections 3–4).

## 2. Rack logger: next steps

In order:

1. **Prove the new pieces** on a normal production day: `-Setup`, the Finished Goods list opening at restart, the first Finished Goods baseline, and the tab switch inside the hidden watcher.
2. **Doomed reader**: once a real doomed rack is on the Doomed tab, read its columns. Then the logger ticks **Doomed** on the matching Entry row by serial number (Doomed covers all sites, so match by serial only). It must survive the tab's date filter rolling over at midnight (re-open or refresh the tab daily).
3. **Shift filled in automatically** from a shift-times table on the Lists tab (normally 6 AM–6 PM and 6 PM–6 AM, but changeable).
4. **Doom reasons**: a drop-down list of reasons, and a nudge (highlight) when Doomed is ticked with no comment. The reasons list is needed from the owner.
5. **Bridge into the platform**: write each rack as a platform entry line, the same way `scan-import.md` decided for scans (the script writes entry lines itself, as its own terminal, to the written entry format, with a test that the platform's validator reads them). Blocked by the network gap in section 1 for the floor PC.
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
