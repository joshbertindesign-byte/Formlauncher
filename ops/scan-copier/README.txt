FORM PLATFORM SCAN COPIER 0.1 (test build, not yet run on the real scanning PC)

What it does
  Copies NEW scanner files (.png and .tls) from the scanning PC's DOC\Samples folder to the shared folder.
  It only COPIES. It never moves, changes or deletes anything in DOC\Samples, and it never touches DOC.mdb.
  Files that already exist when you do step 1 are NEVER copied (no backlog). Only files that appear after.

One-time, on the scanning PC, signed in as the user who runs the scanner software
  Save the share password in Windows (type in Command Prompt, replacing the two placeholders; do not send me the password):
      cmdkey /add:SERVER /user:SHAREUSER /pass:SHAREPASSWORD

Steps (double-click each file, in this order)
  Step 2 is safe at any time: it copies nothing, and it tells you whether the share folder can be reached.
  1  Set-Starting-Point-RUN-ONCE   Marks "now" as the starting line. Run it ONCE. Running again changes nothing.
  2  Check-Only-Copies-Nothing     Reports how many files WOULD be copied. After step 1 this should be a small number.
  3  Copy-New-Files-Once           Copies what is waiting, then stops.
  4  Keep-Copying-Leave-Window-Open  Checks every minute. Closing the window stops it. (Scheduling it comes later.)

Safety
  A file is copied only after it has not changed for 60 seconds (the scanner may still be writing it).
  Each file is copied under a temporary name, size-checked, then renamed. A half-copied file never appears under its real name.
  If the share is off, nothing is lost: the files stay where they are and go across when the share is back.
  If a file with the same name but a different size is already on the share, it is NOT overwritten; it is reported once.
  Without step 1, steps 3 and 4 refuse to run, so the old 7 GB can never be sent by accident.

Where it keeps its notes
  %LOCALAPPDATA%\FpScanCopy\   log.txt (what it did), copied.txt (what it has sent), baseline.txt (the starting line).
  Always run it as the same Windows user. To start over, delete that folder (then do step 1 again).

Settings: fp-scan-copy.ini, next to the program. See fp-scan-copy.ini.example.
