> **PARKED (3 Dec 2026): not a plan.** Kept for reference only. No long-term roadmap until the one-terminal trial has run; the only plan is docs/roadmap/rescope-first-terminal.md. Features come back only when the trial needs them.

# Roadmap: Process layout overlay (walking distance against ideal pathways)

Status: **UNDER INVESTIGATION. Do not build the in-application mapper.** On 30 Nov 2026 the owner questioned whether a site mapper belongs in the application at all. Assessment: walking distance is mostly a one-time improvement study, not production data. Options: (A) a one-off study outside the platform, (B) record a from-zone and to-zone on forms people already fill in, with a small table of distances between areas measured once from the map, (C) the full mapper described below (not recommended unless walking studies become routine). No option is chosen yet. The decisions below are kept for the case where C is ever wanted. The site map itself (and any coordinates, scale or measured distances) is the company's layout and is **kept out of this public repository**; this document is generic.

## Goal

Know **how far people walk** to do the work, compared with **ideal pathways**, so layout and process changes can be judged by data. The site map is a plan of the plant (storage, nine lines, end staging, partial racks, QC staging, warehouse, shipping staging and returns, loading dock, QC office and lab, with flow arrows). The process layout is built **as an overlay on that map**.

## The tool this is: a spaghetti diagram

Every actual path is drawn over the plan; long, tangled or repeated paths show waste. Standard measures: **actual distance against ideal distance for the same trip** (a ratio), distance per task, per person, per line and per shift, and a heat picture of where paths pile up.

## Facts about the starting material

- The map is an SVG (vector) with its text converted to shapes, about 950 by 690 units, with named areas and flow arrows. It has **no real-world scale** yet, and **no terminals exist on the floor** except the two in the QC office (a colour-scan and profile-scanning terminal, and an ERP and label-printing terminal); none are deployed.

## What is proposed

### A. A layout (set up once, in the editor)
- The map is stored as a **media file** in the data folder (so it stays on the host, not in this repository) and shown as an **image** under an interactive layer, so a scriptable SVG never runs inside the page.
- **Scale:** one known real distance (for example the length of a line, or the width of a bay) turns map units into feet or metres. Stored with the layout.
- **Zones:** named areas on the map (storage, each line, End staging, ...), with the zone each point falls in worked out from coordinates.
- **Waypoints and aisles:** a graph of points joined by walkable edges, and **ideal pathways** between zone pairs (the intended route, or the shortest route along the aisles). The shortest-route search is a few lines of ordinary code (no library).

### B. Capturing paths (no terminals on the floor needed at first)
- **Walk study:** an observer with a tablet or laptop opens a form that shows the map, picks who and which task, and **taps the points a person walks through** (or draws the route); each tap is timestamped. One entry per walk: person, task, start and end zone, the list of points with times, and a note. This works from day one on any PC.
- **Later, from the work itself:** forms people already fill in (a rack built at End staging, a rack moved to QC staging or the warehouse, a sample taken to the lab) can record a **zone-to-zone move**. The ideal length for that move is known from the layout; the actual walk comes from a walk study or a standard route. Zone check-ins on terminals, once terminals are deployed, are the next step.
- **Automatic tracking (badges, beacons) is outside the platform.** It would arrive as data files, like the scanner import, and use the same layout.

### C. Seeing it
- **Spaghetti view:** all walks (filtered by task, person, line, shift, date) drawn over the map, thicker where more walks pass.
- **Numbers:** actual against ideal distance per trip, with the ratio; distance per task, per person, per line; the worst trips.
- **Ideal overlay:** the ideal pathways drawn in a second layer for comparison.

## Fit with the platform

- A **layout** definition (map media, scale, zones, waypoints, ideal routes) edited in the editor; a **`walks` structure** with one item per walk holding its points; **functions** for path length, zone of a point and shortest route; a **new form control** (a tap-the-map control) and a **new visual** (the spaghetti view). All with no third-party libraries and nothing that needs a server.
- Entries stay small: a walk is tens of points, a few hundred bytes to a few KB.
- The map is business-confidential and sits on the host in the data folder; it is not in the public repository, and the platform's media sandboxing stays in force.

## Build order (proposed)

1. **Layout:** store the map as media, show it under an interactive layer, set the scale, define zones, waypoints and ideal routes (editor).
2. **Path functions:** path length from points and scale; zone of a point; shortest ideal route between zones; tests with a synthetic layout (no real plant geometry in tests).
3. **The tap-the-map control and the `walks` structure and form** for the observer.
4. **The spaghetti visual and the actual-against-ideal numbers.**
5. Later: zone-to-zone moves from existing forms; zone check-ins on deployed terminals; a data-file path for automatic tracking.

## Decisions (owner, 30 Nov 2026)

1. **Measured: people walking** (operators, QC) to start. Material and cart moves are a later, separate measure.
2. **Capture: an observer's walk study with taps** on a tablet or laptop, from day one. Zone check-ins on terminals come once terminals are deployed.
3. **"Ideal" is the shortest route along the aisles**, worked out from the walkable aisles drawn on the map. (A separately drawn intended route is not part of the first build.)

## Open questions left

- **The scale:** one real distance on the map (the length of a line or a bay, in feet or metres). Needed to turn map units into distance; it is entered in the layout, so building does not wait for it.
- **What decisions will the data drive** (moving a staging area, changing where racks are built), so the numbers shown are the ones that matter.
- Where the map file lives: uploaded by the owner into the platform's media library on the host (not in this repository).
