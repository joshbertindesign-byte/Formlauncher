GOAL TRACKERS (proof of concept, Dec 2026)

Two live screens fed by one read-only ERP query on the host PC:
  Goal Tracker     (tracker-goals.html)    goals made vs. quantity, what was doomed (with reasons), latest racks. Like the Goal Tracker workbook.
  Weekly Schedule  (tracker-schedule.html) Lines 1-9 by weekday, racks made against the plan, which lines are running now.

HOW IT WORKS
  Update-Trackers.ps1 asks the ERP (one SELECT, saved read-only login of the Windows user) for racks first scanned into the production
  location since the start of the week, then writes into the DATA folder (C:\BavarianApps\GoalTracker):
      erp-feed.json  the racks (anything else, such as a form, can read it)      feed-status.json  ok / error and when
      tracker-goals.html, tracker-schedule.html  the two screens (numbers are inside; they reload every 30 s)      feed-log.txt
  If the script stops, each screen shows "These numbers are N minutes old" after 3 minutes (red after 10).
  A rack counts once, when it is first scanned into the location. Voided ("doomed") racks are listed but never counted.
  Rack -> line: matched by profile + length + colour to the week's schedule (the ERP does not know the line). Operator, shift
  and line typed by operators today are NOT in the ERP; the terminal will record them later.
  Server times are UTC; the screens use Central time.

FILES IN THE DATA FOLDER YOU EDIT (plant data: never in the repository)
  goals.json     title, sample flag, goals: number, length (optional), colour (name), racksTarget, countFrom (optional yyyy-mm-dd), note
  schedule.json  weekStart (a Monday), needs: priority, line ("Line 4"), number, length, colour, racks (week total), days ["Mon",...], trial, note
  ErpSnapshot\erp-profiles.json  frozen profile list (Export-Profiles.ps1)
  "sample": true shows a "SAMPLE ... DEMONSTRATION" tag on the screen: set it to false when the data is real.

RUN
  powershell -NoProfile -ExecutionPolicy Bypass -File .\Update-Trackers.ps1                 build once, open both windows
  powershell -NoProfile -ExecutionPolicy Bypass -File .\Update-Trackers.ps1 -Watch          rebuild every 30 s (one copy per Windows user)
  ... -Open Goals | Schedule | None          which windows to open   -EverySeconds 30   -ActiveHours 4 (a line is "Running" if a rack was booked within this)
  Install-TrackerFeed.ps1 [-Status | -Remove]   keep the feed running (sign-in task + 5-minute watchdog; per user, no admin rights)
Needs the saved ERP connection (ERP-Explorer.ps1 option 1) for the same Windows user on the same PC.
