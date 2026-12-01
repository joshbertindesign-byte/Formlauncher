# Terminal setup (PowerShell)

Everything for setting up floor PCs with PowerShell: one setup script per PC, the scripts each kind of PC runs, the tools used to work out how the ERP behaves, what was learned, and the plans. Nothing here is part of the kernel. It is for whoever sets up the terminals.

Production data and plant-specific names stay out of this folder (see `CLAUDE.md`): no warehouse names or IDs, serial numbers, printer names or file paths from the plant. Each PC's own values are typed in once, on that PC, and saved in a settings file **on that PC**, never in the repository.

> This folder travels inside the share zip as `terminal-setup/` (see `docs/SHARE-LAYOUT.md`). Open it from the shared drive and start here.

## What's here

| Path | What it is | State |
|---|---|---|
| `Setup-Terminal.ps1` | Run once on each PC: records what the PC is (screens, printers, network, ERP/Excel/Edge), asks what the PC does, sets up each job, and saves a record in `registered\<PC name>.json` | **Draft, not yet run on a real PC** |
| `rack-logger/` | The rack logger: reads new rack serials off the ERP's Production warehouse list and writes them into the Goal Tracker workbook. Includes purge/restore with an audit trail, a Finished Goods cross-check and a health log. See `rack-logger/README.md` | Running on one floor PC since 30 Nov 2026. Setup, Finished Goods check and health log are new (1 Dec 2026) and **untested** |
| `scan-station/` | The scan station role: exports the profile scanner's database and files to the platform. Findings, the export contract (what the script writes, what the converter must read) and open questions. The verified export script still has to be copied in | **Documented, script not in the repo yet** |
| `tools/ErpMap.ps1` | Read-only: writes down what the ERP's main window shows to Windows accessibility (used to teach the logger to log in and open lists) | Used |
| `tools/TabTest.ps1` | Read-only (presses Refresh only): checks whether a list can be read while its tab is behind another tab | Used, 1 Dec 2026 |
| `SHARE-ACCESS.md` | Connecting a PC to the shared folder: preparing the host (share account, permissions, fixed IP), connecting a terminal, proving hidden scripts reach the share at login, and every error met on the way | ERP floor PC connected, 1 Dec 2026 |
| `FINDINGS.md` | What was learned about the ERP, its rack tags (the QR code and barcode scans), printing and the floor workflow, including what did not work | Kept up to date |
| `docs/roadmap/terminal-setup.md` | The plan: terminal self-registration, rack logger next steps, text alerts, email, badges, site map | Agreed direction, not built |

## Setting up a PC (admin)

1. **Connect the PC to the shared folder first**, by hand for now: `SHARE-ACCESS.md`, Part 2. The ERP floor PC is on a different subnet from the host but can reach it **by IP address** (not by name).
2. Copy this whole folder onto the shared drive (or a USB stick, for a PC that can't reach the share).
3. On the PC, open a **normal** PowerShell window (not "Run as administrator") and type:
   `powershell -ExecutionPolicy Bypass -File "<where the folder is>\Setup-Terminal.ps1"`
4. Answer the questions. For a rack logger PC it walks you through the ERP login, picking the warehouses, and installing.
5. If it says the record was saved to Documents instead, copy that file into the `registered` folder on the shared drive.

To refresh a PC's record without changing anything: add `-RecordOnly` to the line in step 3.

The open setup work (fixed host address, moving scripts out of OneDrive, launchers, automating the share connection) is listed in `docs/roadmap/terminal-setup.md`, section 1b.

## Rules every script here follows

- **Read-only in the ERP.** Scripts read lists and press Refresh. They never edit, move or post anything in the ERP.
- **No Administrator rights**, and nothing that goes around IT (no font installs, no policy changes).
- **Passwords** are stored with Windows encryption for that user on that PC (`Export-Clixml`), never in a script, the repository or the shared drive.
- **Clicks only when the PC is idle** (2 seconds without keyboard or mouse use), and the mouse is put back afterwards.
- **Anything that removes data keeps a copy and a record** (who, when, why) and can be undone.
- **Reach the share by its full path** (`\\<host IP>\<share>\...`), never a drive letter, and **wait for the network** at start (`SHARE-ACCESS.md`).
