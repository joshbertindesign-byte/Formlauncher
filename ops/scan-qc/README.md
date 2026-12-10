# ScanQC

One page that reads the scanner's data folder (`terminal-data\Scanner`: `samples-*.csv`, `scans-*.csv`, scan PNGs) and gives:

- **Trends** - every measurement over time against its limits, scanner values and our own independent measurement side by side.
- **Scan report** - one-page conformance report for any scan (drawing outline over the real scan, limit bars, verdict). Printable.
- **Average overlay** - every scan stacked in the part's own frame against the drawing; where the extrusion wanders.
- **Drift watch** - plain-language notes: steps, creeping, scatter, failing since, lines compared, our check vs scanner.

Read-only: the page only reads the folder (File System Access API, Edge/Chrome). Analysis results are cached in the browser (IndexedDB), nothing is written to the share.

## Build
`node build.js [outfile]` inlines `src/*` into one `ScanQC.html` (default: next to this file).

## Parts
Parts with a drawing outline (V819 with full measurements; V816B, P014067, 500, 502, 803, 817, 818B, P014134 outline-only, from `src/outlines/*.json`) get the report overlay, the average overlay and our fit score. Hollow profiles are compared as filled silhouettes. Every other part still gets scanner-data trends, reports and drift watch. To add a part: extract the outline and limits from its inspection-sheet PDF and add an entry.

## Engine (`src/engine.js`)
Fits the outline to the scan picture (fixed 600 dpi scale, rotation + translation, maximising overlap), then measures edges in the part's own frame from the median of each face. Verified against the scanner for Dim01/02/03/05 and average wall; Dim04, Dim06 and the scanner's wall-station positions are not reproduced (Dim06 is marked unverified).

## Face-pair dimensions for outline-only parts (`tools/infer-dims.js`)
For each scanner `DimNN` the tool lists pairs of straight faces on the part outline whose spacing equals the scanner's nominal, measures every pair on ~40 real scans (median edge position at each face) and keeps the pair that follows the scanner (`src/outlines/PART.dims.json`). `build.js` keeps `tracks` (|mean diff| <= 0.012 in, scatter <= 0.006, r >= 0.7: counts in our verdict) and `approx` (same average, scatter not proven: shown with ~, not counted). Anything else stays scanner-only. Walls are not measured (chambers are invisible in a silhouette). Re-run per part: `node tools/infer-dims.js PART 40 src/outlines/PART.dims.json`.

## Hollow chambers (`tools/addholes.py`, `tools/chambers.py`)
The chambers are the inner loops of the part's drawing, moved into the fitted outline's frame (`holes` in `src/outlines/PART.json`). Sources: library DXF loops (500, 502, 803, 817); the owner's clean PDF for P014067 (`tools/pdfloops.py`); for DXFs whose chamber lines have small gaps (818B, P014134) `tools/chambers.py` finds them by drawing the lines on a raster, closing the gaps and tracing the enclosed regions. Check: chambers cover the same share of the silhouette as the scans show (e.g. P014134 68.0% vs 68.8%) and 85-100% of each chamber's area is empty in real scans.
