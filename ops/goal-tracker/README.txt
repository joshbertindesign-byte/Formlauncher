GOAL TRACKERS (proof of concept, Dec 2026)

Two live screens fed by one read-only ERP query on the host PC. They run on different terminals; the host only runs the feed.
  Goal Tracker     (tracker-goals.html)    the operator's list. At the top, the CURRENT RACK (scanned in the last 20 minutes; Operator,
                                           Line and Notes are typed there). Below, tabs: Production (racks now in the production location),
                                           Doomed, Unassigned (label printed, not scanned into a warehouse yet), Finished Goods, Goals.
                                           Every rack row has a progress bar and count toward its goal (part + length + colour).
                                           Old racks are read-only; the Edit button opens one for 5 minutes.
  Weekly Schedule  (tracker-schedule.html) a WALL-TV display (7 Dec 2026): fixed to the screen, no scrolling or clicking, scales with the screen height (built for 16:9 1080p). Header: title, week, racks vs plan, lines running, needs finished, big clock. A 3 x 3 grid with one card per line: status (Running / Made today / Scheduled today), what is running with its W/S and cuts set-up, racks made today in big digits, week progress bar, and Next up. Footer: racks made per day and any racks that are on no need. Idle lines are dimmed. Open it full-screen (F11) on the TV PC.

HOW IT WORKS
  Update-Trackers.ps1 asks the ERP (one SELECT every 10 s, saved read-only login of the Windows user) for racks first scanned into the
  production or finished-goods location since the start of the week, plus unassigned labels, then writes into the DATA folder (C:\BavarianApps\GoalTracker):
      erp-feed.json  the racks (anything else, such as a form, can read it)      feed-status.json  ok / error / times
      tracker-goals.html, tracker-schedule.html  the two screens (numbers are inside; they reload every 10 s)      feed-log.txt
  If the script stops, each screen shows a warning after 1 minute (red after 3).
  COUNTING: a rack counts once, when it is first scanned into Production or Finished Goods, as long as it is not doomed. A rack that has since
  moved to Finished Goods still counts. Unassigned labels and doomed racks never count.
  Unassigned: the ERP does not say which plant a pending label belongs to, so the list is the pending labels made by ERP users who scanned into
  Production lately (a user working at both plants shows both).
  Rack -> line: the line typed on the rack wins; otherwise matched by profile + length + colour to the week's schedule.
  Server times are UTC; the screens use Central time.

OPERATOR / LINE / NOTES (typed on the Goal Tracker)
  The page writes one platform-format entry per change into <DataForms>\data\rack-notes\<date>\TRK-xxxx.jsonl (File System Access API; the first
  time a terminal asks you to choose the DataForms folder, then once per launch it may ask to allow saving). The host merges the newest entry per
  rack on the next cycle. Entries not yet saved stay queued on that terminal. This is the same format the platform uses, so it can migrate.

FILES IN THE DATA FOLDER YOU EDIT (plant data: never in the repository)
  goals.json     title, sample flag, currentMinutes (optional, default 20), goals: number, length (optional), colour (name), racksTarget, countFrom (optional yyyy-mm-dd), note
  schedule.json  weekStart (a Monday), needs: priority, line ("Line 4"), number, length, colour, racks (week total), days ["Mon",...], trial, note
  ErpSnapshot\erp-profiles.json  frozen profile list (Export-Profiles.ps1)
  "sample": true shows a "SAMPLE ... DEMONSTRATION" tag on the screen: set it to false when the data is real.

ENTERING THE NEEDS (enter-needs.html, 7 Dec 2026)
  The real needs schedule still lives on paper/Excel, so the owner copies it in by hand with a small form instead of editing schedule.json:
  open C:\BavarianApps\GoalTracker\enter-needs.html in Edge (file:///C:/BavarianApps/GoalTracker/enter-needs.html on the host), choose the GoalTracker
  folder once, enter this week and next week. Part number, length and colour are picked from profile-list.json (made from the frozen ERP snapshot by
  Make-ProfileList.ps1; plant data, not committed), so they match what the racks carry. Hard errors block Save (empty field, racks not a whole
  number, no day, duplicate row, week not a Monday); a part/length/colour not in the ERP list is a warning (racks will not match it). Save keeps the
  old file in schedule-history\ first, writes schedule.json with "sample": false, and reads it back. The trackers pick it up within 10 seconds.
  A TEST row (Test box ticked, saved as "trial": true) may be a part the ERP does not know yet: part, length and colour are typed freely and not checked.
  On the needs form, needs on the same line are grouped under a coloured header that can be collapsed (display only).
  DISPLAY ONLY: a need can carry "displayName" (what the floor calls the part, e.g. V819 for ERP V081905) and "cutTo" (the length it is really cut to, e.g. 196" when the ERP says 192"). The schedule shows them instead of the ERP part and length (the ERP values are in the tooltip); matching racks to needs always uses the ERP part, length and colour.
  CONCURRENT NEEDS: a line can run several profiles at once (several cuts on one die, or several dies; up to 6). Needs on the same line with the SAME Order number run together; Order 1 runs first, 2 next. "Next up" on the schedule shows the whole next set. The form warns above 6 in one set. (The PowerShell engine does not show display names, cut lengths or sets; only the compiled feed does.)
  An ONGOING need or goal (no end count) is entered by leaving Racks empty: the racks are counted and shown as "ongoing", with no progress bar and no "to go".
  GOALS (no goals form): the Goal Tracker builds one goal per part/length/colour from THIS week's needs, so there is nothing separate to enter. The same part on several lines adds up (racks summed; if any of them is ongoing the goal is ongoing); display name, cut-to, Test and the lines it runs on are carried over. goals.json is no longer needed for goals (its goal list is ignored); it may still hold "title", "site" and "currentMinutes". SAMPLE tag follows schedule.json "sample". When next week's start date arrives, nextWeek becomes this week automatically.
  WEEK REPORT (written from the host): Write-WeekReport.ps1 runs every 5 minutes from the watchdog task (Check-TrackerFeed.ps1), so the report does not depend on the feed window or the feed being up at the end of the week. A week runs from Sunday 18:00 to the next Sunday 18:00 (night shift to Saturday morning stays in the week; racks booked from Sunday 18:00 count toward the next week; the day grid shows them under Monday). It writes week-reports\week-YYYY-MM-DD.json: goals with an end count that are still open (made / needed / still to make, with the set-up), ongoing parts, and orphaned racks (made in the week but on no need). While the week runs it is "final": false and refreshed; after Sunday 18:00, once the racks the feed saved (erp-feed.json now keeps one extra week back) cover the whole week, it is written one last time with "final": true and left alone. If the feed was down and racks are missing it says so in "warning". The needs form shows the latest finished week in a red box when opened. nextWeek becomes this week at Sunday 18:00.
  NEW NEED FORM (top of the needs form): pick the line, Order (filled with the next free one for that line) and days; 1. RACKS TO MAKE ON THIS LINE: a number (any number) = how many racks fill at the same time on this run, drawn as boxes Rack 1, Rack 2 ... 2. WHAT EACH DIE MAKES: one row per die (+ Add die; each new die starts on its own rack): part, display name, length, cut to, colour, racks of that part for the week (counted once), the number of cuts, and a drop-down per cut, "To this rack", that picks one of the racks. A rack holds one profile: two different parts to one rack is blocked; a rack nothing goes to is flagged. Press Add and the need lands under its line. Saved per die: cuts, rackSlots (racks on the line) and toRack (rack per cut), plus into (racks this die fills) for the trackers; older rows without racks get one rack per die when opened. One need = one run on one line; its dies and cuts count once. Each line shows a header with its number of needs and dies, also when collapsed, with the racks and what feeds them, and a count per line sits above the list.
  WEATHERSTRIP TYPE (7 Dec 2026): tracked here, not from the ERP. The ERP has no weatherstrip field: W/S appears only inside some part numbers (803-GRY W/S, 818-GRY W/S, and the "NO WS" variants) and as generic "Weatherstripping" items, so it is unreliable. Each need (run) carries one type from a fixed list, "White W/S", "Gray W/S" or "Black W/S" (a drop-down in the New need box and on any row of the run; the dies of a run share it; blank = not set). Saved as "weatherstrip" on each die of the run; shown as a tag on the Weekly Schedule, the Goal Tracker row, the form headers and the week report. Racks are still matched on part, length and colour only. To change the list edit WS_TYPES in enter-needs.html.
  DIES AND CUTS (real-life rules, 7 Dec 2026): a line runs up to 3 DIES at once; each die is one profile and has 1 or 2 CUTS; all dies on a line run the same colour (each die can have its own cut length). So a run (one line + one Order) is up to 3 need rows, one per die; the form blocks more than 3 dies, cuts other than 1 or 2, and racks-at-once above the cuts, and warns when the dies of a run differ in colour. A new row starts as another die of the previous row's run (same line, order, colour, days).
  SET-UP (cuts and racks at once): a need can say how many CUTS of the part run at once and how many RACKS those cuts fill at once (needs form, second row: "Cuts [2] fill [1] rack at once"; saved as "cuts" and "into", default 1 and 1). Two cuts of V816 into one rack = 2 and 1; two cuts into two racks = 2 and 2; V819 beside it with 1 and 1. Needs on one line with the same Order run together; the form header, the Weekly Schedule ("Next up", "Running today": "2 cuts -> 1 rack", "Fills N racks at once"), the Goal Tracker and the report show the set-up. The racks target of a need is still racks of that part; the set-up is what the planner intends the floor to set up, it does not change counting.

W/S WATCHER (7 Dec 2026): the ERP has no usable weatherstripping field, only part NAMES (803-GRY W/S, 818-GRY W/S, 806-NO-WS, P0126xx-WH-NO WS, RV0150x-02-WS). Watch-WsParts.ps1 (hourly, from the 5-minute watchdog, read-only on the ERP) lists every ERP part whose name says W/S or NO W/S and keeps GoalTracker\ws-catalogue.json (plant data). It only ADDS candidates and refreshes ERP facts; owner decisions are never overwritten. Each part: kind (ws / no-ws / item), suggested type from the name (GRY = Gray W/S), plain = the part without the W/S wording, status candidate / confirmed / rejected, type (White W/S, Gray W/S, Black W/S, or None = explicitly no W/S), appliesToPast (null = not asked yet). Record a decision: Watch-WsParts.ps1 -Decide "803-GRY W/S" -Type "Gray W/S" -Past yes   (or -Reject). 803-GRY W/S and 818-GRY W/S are confirmed Gray W/S (owner, 7 Dec 2026). "bifurcate" lists each base part with its W/S-named variants: the base part (803) says nothing about W/S, so every matcher, printer or scraper must look a part up here and treat the W/S variants separately. ws-watch-status.json shows when it last ran and how many candidates wait for the owner.
  WEEK MAP (7 Dec 2026): the needs form opens with a calendar map: lines 1-9 down, Monday-Sunday across, one block per need (a run). Click a block to open its editor in a pop-up (Esc or Close to leave); right-click a block for Edit, Duplicate, Copy or Move to the other week, Clear days, Delete (right-click an empty day: New need here). The New need box sits at the top and is kept slim; problems show on one line (hover for all). drag it to another day or line (all its dies move together; if the target line already has that Order it gets the next free one); drag either end to change the days; click an empty day to start a New need on that line and day. Two needs on one line on the same day are stacked and the day is hatched red. Blocks show Order, display name(s), racks, W/S and a colour dot; a red outline means the need has an error. 'Show every need as a list' keeps the old list view. Needs with no day ticked are listed under the map.
  W/S ON NEEDS (7 Dec 2026): the form reads ws-catalogue.json. Choosing a part that is confirmed W/S sets the Weatherstrip choice to its type; choosing a NO WS part sets it to none (No W/S = no selection); a mismatch is an error; a base part (803) with a W/S type chosen warns to use the W/S part (803-GRY W/S). The feed stamps each rack with the part's W/S type (erp-feed.json 'ws', Goal Tracker chip) only for owner-confirmed parts; racks booked before the owner's decision are stamped only when appliesToPast is yes. The week report uses the same fallback.
  REPRINTS (7 Dec 2026): the ERP never ties a doom to a reprint, and a rack can be doomed hours or days after it was made, so a reprint would count when it was reprinted instead of when it was made. The feed looks for the pattern: a doomed rack (doomed in the last 4 days) that was really scanned into production, with a label/print/part-type reason (part, label, print, form, wrong, incorrect, reprint, twice, duplicate, colour...), and a new rack of the same part family (803 / 803-GRY W/S), length and colour printed within 24 h of the doom and after the original was made. One clear candidate (a different part, or the word reprint/replace in the reason) links by itself: the new rack then counts, in the feed, the day report and the schedule, at the time the ORIGINAL was first scanned (erp-feed.json shows reprintOf, reprintState auto/confirmed, scanned = the real scan time; last-rack-booked still uses the real scan). Unsure cases appear on the Goal Tracker under Reprints with a Yes/No tap (at most 48 h after the doom, at most 4 look-alikes). Each answer is a platform-format entry rack-notes.reprint (item = the new rack's serial, of = the doomed serial or none; for No on a suggestion item = the doomed serial, of = none) that always wins; Undo and Link a reprint by hand use the same entry. Linked reprints are listed with the original's serial and time.
RUN
  powershell -NoProfile -ExecutionPolicy Bypass -File .\Update-Trackers.ps1                 build once, open both windows
  powershell -NoProfile -ExecutionPolicy Bypass -File .\Update-Trackers.ps1 -Watch          rebuild every 10 s (one copy per data folder and Windows user)
  ... -Open Goals | Schedule | None          which windows to open   -EverySeconds 10   -ActiveHours 4 (a line is "Running" if a rack was booked within this)   -CurrentMinutes 20
  Install-TrackerFeed.ps1 [-Status | -Remove]   keep the feed running (sign-in task + 5-minute watchdog; per user, no admin rights)
Needs the saved ERP connection (ERP-Explorer.ps1 option 1) for the same Windows user on the same PC.

SCHEDULE: TODAY SECTION
  The Weekly Schedule opens with "Today": per line, what is actually running today (racks made today, newest first). If it matches one of the line's
  needs it shows a progress bar (made this week of needed); if not, only the count and "not on this line's schedule". "Next up" is the line's next
  unfinished need (by priority, scheduled today or later); if the running part matches nothing it is the first need. When nothing is left this week
  it shows "Next up for next week". Next week's needs go in schedule.json as "nextWeek": { "weekStart": "yyyy-mm-dd", "needs": [ same fields as needs ] }.
  Racks with no line (none typed, not on any schedule) are listed under "Made today, no line known".

WHY THE FEED USED TO STALL (4 Dec 2026)
  Scheduled tasks created from PowerShell default to priority 7 (below normal, low I/O priority). On a memory-starved host that left the feed
  paged out for minutes at start and stalled it later. Install-TrackerFeed.ps1 now sets priority 4. Check-TrackerFeed.ps1 (the 5-minute watchdog)
  restarts a feed that is gone or has not written for 3 minutes.

OUTAGES (compiled feed, 7 Dec 2026)
  When the ERP cannot be reached the feed writes ONE log line ("ERP UNREACHABLE since hh:mm:ss"), not one per cycle, and one line when it is back
  ("RECOVERED after n min"). Every outage is also appended to outage-history.jsonl in the data folder (start, end, minutes, failed cycles, kind,
  error; the last 2000 are kept; an outage still open when the feed exits is recorded with end null). During an outage both screens show a red
  banner: "The ERP could not be reached since hh:mm. These numbers are the last good ones...". feed-status.json gets outageSince and failedCycles.
  The PowerShell engine (Update-Trackers.ps1) does not do this: it logs every failed cycle.

COMPILED FEED (optional, tested 4 Dec 2026)
  csharp\FpTrackerFeed.cs is a port of Update-Trackers.ps1 -Watch that uses ~20-40 MB instead of ~100 MB and a 1-2 s cycle. Same inputs, same output files.
  Build: csharp\build.ps1 (the C# compiler that ships with Windows). Install it with: Install-TrackerFeed.ps1 -UseExe (the exe sits beside the scripts).
  New unsigned exes may be quarantined by SentinelOne and IT's C# approval scope is unconfirmed: ask IT before using it for real.

GOAL TRACKER VIEWS (Dec 7)
One page, three modes (buttons at the top, remembered per terminal): Operator = racks made today/this week, current rack entry, reprint questions, goals still to run by line (pick a line); Supervisor = KPIs, every goal by line with a pace tick (where the week is) and status, rack lists; Admin = printable reports: Made today (pick day and start hour) and Weekly goals. Orphaned (previous week) and Comparative (stock at week start vs now) are next. Print with the Print button.
Admin reports now also: Orphaned racks, previous week (from the host's saved week report) and Comparative (Finished Goods stock at Sunday 18:00 rebuilt from the ERP movement history vs now, next to racks made and goals). The comparative stock read takes ~15 s and is refreshed on a worker thread at most every 10 minutes.
TV schedule themes: light 'day' theme between 6 AM and 6 PM, dark otherwise. Force one by adding ?theme=day or ?theme=night to the address (the page reloads itself, the setting stays).

NEEDS SUITE (8 Dec 2026)
  needs-suite.html is the one page to open on a needs terminal. First time on a terminal it shows a cover: tick any of Enter and edit needs, Goal Tracker (and its starting view) and Weekly Schedule display (and its colours), optionally name the terminal, Save and open. The first one ticked opens first; with two or more, small tabs in the top corner of each page switch between them.
  The choice is recorded on the share (GoalTracker\needs-suite-terminals.json, one line per terminal id) and in this terminal's browser. Every later launch of needs-suite.html on that terminal opens straight into the chosen page.
  Reset: the small tabs in the top corner of each page end with a reset arrow (and a button on the cover). It forgets the choice and shows the cover again. needs-suite.html?setup shows the cover without forgetting.

PROFILE SETTINGS AT HOME (8 Dec 2026)
  On profile-settings.html press Make a home copy: it saves one HTML file with all ERP profiles, the W/S catalogue and the decisions so far inside it. Open that file in Edge or Chrome on any computer (no share needed). Decisions are kept in that browser as you save. Press Download my decisions when done, bring the file to work, open profile-settings.html and press Load a home file. Newer decisions win (by time saved); nothing newer here is overwritten; the previous file goes to profile-settings-history.

RACK LEDGER AND PART TIMES (8 Dec 2026)
  rack-ledger.json (in the GoalTracker folder, written by the feed): every counted rack is remembered. If the ERP stops showing a rack (shipped, invoiced, cleaned up) it still counts towards its goal for 21 days, shown nowhere in the tab lists. A rack doomed later is removed from the ledger. A rack first scanned before the week window (old stock re-scanned by shipping) is no longer counted as made.
  part-times.json: minutes one rack of a part normally takes. Make it with Import-PartTimes.ps1 -Csv file.csv (columns part, minutes, optional length). An ongoing goal shows as running while its last rack is newer than twice that time (at least 30 min); parts not listed use 6 hours.
  A reprint named in a doomed rack's note only counts if that rack's label was printed after the doomed rack's.

SHIFT SHEET (8 Dec 2026)
  shift-sheet.html (also a choice in the Needs Suite). Floor tab opens on a COVER PAGE: one card per line (all lines in the needs). A running line shows crew, dies, operator, last hourly check, and Open sheet / Changeover / End shift; an idle line has Start shift. Clicking into a line gives its sheet; "All lines" returns to the cover. Start shift (crew, order, badge ID, caliper; offers the parts the last shift left over; no machine hours at start), hourly checks per die (status chosen by hand, colour/length/gauge OK or Fail, weights per cut; out-of-range or failed needs a supervisor ID), live racks from the ERP feed, Changeover (counts leftovers, kept as partial racks), End shift (counts parts left for the next rack).
  Dies A, B, C = the needs of one line with the same priority, in the order listed. Report tab prints the paper-style production report per run. People tab: badge IDs (operator, trainee, supervisor). Settings tab: shifts (names and times), nominal lb/ft by hand, weight limits per part.
  WEIGHTS: nominal lb/ft per part comes from GoalTracker\profile-weights.json (raw data from the AAMA profile list: TX/Abilene first, TN/Dickson second; kept on the share, not in the repo). Allowed range = nominal -10% to +10% (policy). A nominal or limits set by hand in Settings win. A part with no nominal is not checked. Entries are lb per ft.
  Data: GoalTracker\shift-data\ (one .jsonl per terminal per month, only ever appended; operators.json; config.json). Built for a small touchscreen tablet: big touch targets, one die at a time with die tabs, hour arrows, and its own number pad for numbers and ID boxes (no Windows keyboard). Not yet tried on a real terminal.

ALWAYS-ON MODE (8 Dec 2026)
  Set-AlwaysOn.cmd: copy to any terminal and double-click. Screen and PC stay on until 150 minutes (2.5 h) without use, then sleep. No admin, nothing left running. 'Set-AlwaysOn.cmd undo' restores Windows defaults. A company power policy can override it; the script prints the values now in force.

CLOCK SYNC (8 Dec 2026)
  Sync-Clock.cmd: double-click as the normal user (not as administrator). It reads the host's clock with the signed-in user's access, then asks Windows for an administrator only to set this PC's clock to that time (an admin window alone gets system error 5 on the host). Needs admin rights and the host reachable. Read step tested on the host; set step not yet tested on a terminal.

BADGES, PINS AND SCANNING (8 Dec 2026)
  operator-tags.html: prints a Code 128 bar code card per person (code = FP + ID) from the shift sheet's People list. Print one test card first and scan it on a terminal. A scan: on the shift sheet fills the badge box (or opens the person's open line from the cover page, or fills the supervisor ID of a sign-off); on the Goal Tracker fills Operator and Line of the newest current rack from the person's open shift (one line: filled; several: a pick list; none: operator only). The Goal Tracker reads shift-data through the GoalTracker folder the shift sheet was given on that terminal.
  Supervisor PIN: set under People (4 to 8 digits, stored scrambled in operators.json). Out-of-range sign-off needs supervisor ID + PIN; once any supervisor has a PIN the People page needs one too. Settings > Reset test data moves all shift/run files into shift-data\archive-<date> (supervisor ID + PIN).

CLAIMING RACKS (8 Dec 2026)
  On the shift sheet's hourly screen, racks of the run's parts (counted, made since the run started) that have no typed line in the Goal Tracker's rack notes are offered as 'Yours?': Mine writes the same rack-notes entry as typing Operator and Line in the Goal Tracker (operator = the shift's operator, line = this line; existing notes kept) plus a rack-claim entry in shift-data; Not mine writes a rack-dismiss entry for that line only: other lines still get the offer. Needs the DataForms folder (data\rack-notes): taken from the Goal Tracker's saved folder on this terminal, else asked once.
