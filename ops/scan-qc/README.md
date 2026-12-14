# Scan Watch: "Drift and history" page

`ScanQC.html` in this folder is the BUILT page that the release ships as `pages/ScanQC.html`
(see `ops/release/manifest.txt`). It holds the program only, no part data.

**Its source is not here.** The one home of the source, the build script, the part library and the
tools is the private library repository (`qc-library`: `src/`, `build.js`, `library/`, `specs/`, `tools/`).
Do not edit `ScanQC.html` by hand.

To change the page: edit the source in `qc-library`, then from the `qc-library` folder run

    node build.js <path to this folder>\ScanQC.html scanqc-library.json

The second argument keeps the part library file inside `qc-library`. Without it the build would
write the part library next to `ScanQC.html`, into this public repository, where it must never be.

The page is shown as the tab "Drift and history" of Scan Watch (`ops/data-layer/scanwatch.html`).
