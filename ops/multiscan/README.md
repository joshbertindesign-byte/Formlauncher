# Multiscan (packaging for the platform)

One scan of several cut samples: each sample is separated, named from the profile library, compared with its drawing
and its spec items read. The program itself is developed in the ScanQC2 project (branch `multiscan`); this folder
only packages it so the Scanner PC kind can install it. Nothing here is compiled.

## What ships, and what does not

| File | What it is |
|---|---|
| `Multiscan-Server.ps1` | Small helper that serves the page on this PC only (localhost) and lets it use the Windows scanner interface. |
| `Multiscan.cmd` | Starts the helper in a minimised window; the helper opens the program window. |
| `index.html` | The program, built from the ScanQC2 sources **without** a library inside. |

The release carries no plant data: no part names, drawings, specs, weights or people. The profile library
(`library\outlines.json` and `library\parts.json`) is put on the PC by the Config step "Set up Multiscan", from a
folder the person doing the setup names. Until a library is there the page shows 0 profiles and says so.

## Rebuilding index.html

Source: ScanQC2, branch `multiscan`, folder `multiscan/` (this copy: commit 561a573, version 0.7).

    git -C <ScanQC2> archive --format=tar -o ms.tar multiscan multiscan      (then unpack)
    node multiscan/build-app.js multiscan/app-template.html multiscan/engine.js empty.json empty.json index.html

where both `empty.json` files contain just `{}`. Never build this copy with the real library files: the guard in
Make-Release only knows the words on the owner's private list.

## What the Config step writes on the Scanner PC (inside the install folder, under `multiscan\`)

- `library\outlines.json`, `library\parts.json`: copied from the folder named in the step (kept when the step is repeated with that box empty).
- `multiscan.ini`: `feed=` the scan copier's outbox (the CSV files the scanner software exports), optional `alias=`.
- A desktop icon "Multiscan" that runs `Multiscan.cmd`.
- Scans, saved results and Multiscan's own readings live in `multiscan\scans\`; updates never touch that folder, the library or the ini.

## Known limits (as of the 0.7 build)

- No real scan has been made through it yet (the Canon on the host was offline; the Epson on the scan PC was never tried).
- The operator list (`people=` in the ini) is left empty on a Scanner PC: the shift sheet's people live on the host.
- Part-name aliases between the library and the scanner software (`alias=`) are plant details; they are typed in the step, never shipped.
