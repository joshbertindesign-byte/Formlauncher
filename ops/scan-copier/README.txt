FORM PLATFORM SCAN COPIER 0.2 (test build, not yet run on the real scanning PC)

What it does
  1. Copies NEW scanner files (.png and .tls) from DOC\Samples to the shared folder. Copy only: it never moves, changes or
     deletes anything in DOC\Samples. Files that exist when you do step 1 are never copied (no backlog).
  2. Exports the measurements to CSV files (one pair per data day, same format and rules as the old PowerShell script),
     reading a TEMPORARY COPY of DOC.mdb (never the original), and puts them on the share.
  The export is a port of the old script. It was checked by rebuilding a real exported file from its own rows: identical to
  the byte. The database reading and the share are not checked until you run it, so steps 5 and 6 below compare it with the
  old script before you rely on it.

One-time, on the scanning PC, signed in as the user who runs the scanner software
  Save the share password in Windows (type in Command Prompt, replacing the two placeholders; do not send me the password):
      cmdkey /add:SERVER /user:SHAREUSER /pass:SHAREPASSWORD

Scanner files: double-click these in order
  1  Set-Starting-Point-RUN-ONCE   Marks "now" as the starting line. Run it ONCE. Running again changes nothing.
  2  Check-Only-Copies-Nothing     Says whether the share can be reached and how many files WOULD be copied.
                                   (Before step 1 that number is huge: expected. After step 1 it should be small.)
  3  Copy-New-Files-Once           Copies what is waiting, then stops.
  4  Keep-Copying-Leave-Window-Open  Every minute: copies new scanner files. If export_start is set in the settings it
                                   also runs the export every 15 minutes. Closing the window stops it.

CSV export: check it against the old script BEFORE you switch over
  5  Export-Test-Changes-Nothing   Writes CSV files to %LOCALAPPDATA%\FpScanCopy\export-test, starting at export_start.
                                   Changes no records, sends nothing to the share.
  6  Compare-With-Old-Script       Compares those files with the old script's. To get comparable files, run the OLD script
                                   once into an EMPTY folder (set its $outDir to a new empty folder and its $startDate to
                                   the same date as export_start, ideally two or three days ago). It then says, day by day,
                                   "identical", "same rows in a different order", or "DIFFERENT".
                                   The newest day may differ slightly if scanning went on between the two runs: that is normal.
                                   Send me anything that says DIFFERENT.
  7  Export-Once                   The real thing, once: writes the CSV files, remembers how far it got, sends them to the share.

  8  Status                        Prints the health of everything (see CONTRACT.md). Nothing is changed.

What is new in 0.3
  - The export no longer saves the same data again. It remembers every row it exported (exported-rows.txt in the notes
    folder) and writes only rows that are new or whose content changed. The FIRST run after upgrading re-sends one
    overlap day once, because it has nothing remembered yet; after that, quiet runs write no files at all.
  - The scans CSV has two more columns at the end: imageFile and tlsFile, the scanner's file names for that scan.
  - Only one copy of the program runs at a time. A second one says so and stops (exit code 3).
  - The scanner copy reports its health in copier-status.json (also copied to the share, in _state\scanner-copy.json).
  - The written contract (settings, file formats, exit codes) is in CONTRACT.md.

Switching over from the old script (only after step 6 looks right)
  - To carry on exactly where the old script stopped, copy its file  ...\_state\last-export.json  into
    %LOCALAPPDATA%\FpScanCopy\  before the first real export. Without it, the export starts at export_start.
  - Then switch the old scheduled task OFF. Only one of them should write the CSV files.

Safety
  A scanner file is copied only after it has not changed for 60 seconds. Each file is copied under a temporary name,
  size-checked, then renamed. If the share is off nothing is lost: scanner files stay where they are, CSV files wait in
  %LOCALAPPDATA%\FpScanCopy\csv-outbox, and everything is sent when the share is back.
  A file with the same name but a different size already on the share is NOT overwritten; it is reported once per run.
  Without step 1, steps 3 and 4 refuse to run, so the old 7 GB can never be sent by accident.
  Licence key files and the scanner software's settings are never copied: only .png and .tls files are.

Where it keeps its notes (always run it as the same Windows user)
  %LOCALAPPDATA%\FpScanCopy\   log.txt, copied.txt, baseline.txt, last-export.json, heartbeat.json, exported-rows.txt, copier-status.json, csv-outbox, export-test
  The export's heartbeat is also copied to the share, in a _state folder beside the CSV files, like the old script's.
  To start over, delete that folder (then do step 1 again).

Settings: fp-scan-copy.ini, next to the program. See fp-scan-copy.ini.example.


BACKGROUND TEST (Dec 2026)
  fp-scan-copy-BACKGROUND-TEST.exe is the same program with no window at all: with no option it keeps copying, like --watch.
  9-TEST-Start-Invisible.bat starts it, 9b-TEST-Stop-Invisible.bat stops it, 8-Status.bat shows how it is doing; its notes go to log.txt in the state folder.
  Only one copy may run: close the 4-Keep-Copying window first. It uses the same fp-scan-copy.ini and baseline as the normal program.


SCAN COPIER WINDOW (prototype, Dec 2026)
  Scan-Copier-Window.bat opens a small window: a green / amber / red light in plain words, a RESTART button, and Send help info.
  It restarts the ordinary fp-scan-copy.exe --watch with no window, as the Windows user who opens it (use the same user every time).
  Send help info writes one file (status, settings, the end of the log) to the share's _state folder, so support can read it without asking you to describe anything.
  Closing the window does not stop the copier. Needs FP-Scan-Copier-Window.ps1 in the same folder.


RESTART / POWER-CUT GUARD (Dec 2026)
  Install-Autostart.ps1 makes Windows start the copier by itself: 45 seconds after this user signs in (it also opens the status window),
  and every 5 minutes it checks the copier is running and starts it if not. It starts only fp-scan-copy.exe --watch; it never stops or touches scans.
  Run it ONCE on the scan PC, from the LOCAL copy of this folder (not from the share), as the same Windows user that runs the copier:
      powershell -NoProfile -ExecutionPolicy Bypass -File .\Install-Autostart.ps1
  Check it:   ...\Install-Autostart.ps1 -Status      Remove it:   ...\Install-Autostart.ps1 -Remove
  What the guard did is in guard-log.txt in %LOCALAPPDATA%\FpScanCopy. Needs FP-Scan-Copier-Guard.ps1 in the same folder.
  After a power cut the PC must sign this user in again (the guard cannot run before sign-in): automatic sign-in is a Windows / IT setting.