THE SHARE FOLDER: READ ME FIRST
===============================

This zip IS the whole shared folder: the platform, its empty data containers, the terminal set-up kit, the host's backup
scripts, the bridge kits and the documentation. Unzip it and you have the share. There is nothing else to fetch.

  FIRST INSTALL (a new, empty share)
   1. On the host PC, make the folder that will be shared (for example D:\FormShare) and share it (docs\DEPLOYMENT.md and
      terminal-setup\SHARE-ACCESS.md, Part 1, say how).
   2. Unzip this file. Copy EVERYTHING inside the FormShare folder into the shared folder, so launch.html sits at the top of the
      share. (Or share the unzipped FormShare folder itself. Do not add another folder level.)
   3. Set up each terminal: open the folder  terminal-setup  and read its README.md. It walks you through connecting the PC to
      the share and running Setup-Terminal.ps1.
   4. On a terminal, open launch.html in Edge and choose the share as the data folder (it asks once per terminal; give the terminal an ID and a site, then create the first admin).
   5. On the host, set up the nightly backup: host-tools\backup\README.md. To put a backup back: Admin > Health in the editor.

  WHAT IS IN HERE
   launch.html            the page every terminal opens
   runtime\               the platform (one folder per release; releases.js says which one runs)
   updates\               kernel-X.Y.Z.zip, the same release as an update file for Admin > Updates
   packs\                 the Test pack (made-up data, for a TEST folder only)
   terminal-setup\        START HERE for setting up a PC: README.md, Setup-Terminal.ps1, rack logger, scan station, tools
   host-tools\backup\     the nightly backup scripts for the host PC
   host-tools\bridges\    the plan and README template for the bridge kits (scan, ERP)
   docs\                  how it works, deployment, testing, roadmaps, change notes
   samples\               sanitized samples (the schedule sheet and its draft)
   data\ library\ users\ sites\ media\ outbox\ status\ schedule\ _stats\ _clock\ _changes\
                          the data containers: EMPTY on purpose. The platform fills them. Never unzip over a share in use.

  UPDATING A SHARE THAT IS ALREADY IN USE
   Do NOT unzip this whole zip over a live share: it holds empty data folders and the platform would not be affected, but
   the scripts in terminal-setup and host-tools may hold settings you changed. Instead:
    * a new platform version: put updates\kernel-X.Y.Z.zip in the share's updates folder and install it in Admin > Updates
      (your data, people and forms are never touched);
    * a changed script or document: copy only that file or folder (terminal-setup, host-tools, docs).
   Whenever the SHAPE of the share changes (a new folder, a moved script) a new complete share zip is made and its
   SHARE-VERSION.json says what changed.

  SHARE-VERSION.json   says which platform release and which build of the share this is.

TRYING IT OUT: THE TEST PACK
 packs/Test pack.json is a complete example with made-up data: profiles, lines, needs, shifts, runs, hour checks,
 racks, partial racks, the needs board, trace and production report, two terminal groups, four responsibility
 centers with an escalation ladder, two instruction files in the media library, and a sample report (Admin > Reports: Weekly production).
 1. Use a TEST folder only (Admin > Test folder marks one; it lets the pack add six test people).
 2. In the editor open Admin > Packs, choose "Test pack.json" and install. Installing again changes nothing.
 3. Test people (PIN): Sam Supervisor 135790, Quinn Quality 975310, Mo Manager 579135, Olive Operator 246802,
    Omar Operator 357913, Pat Packer 468024. Terminal T01 is the line terminal, T02 the QC office.
 Never install the Test pack on a folder with real data or real people.

TROUBLESHOOTING
 - A red "Problem found" bar at the top: a file could not be read (a copy still being written, or the folder is not reachable). Wait and reload; check the host PC is on and the drive is connected.
 - "The data folder is not there any more": the host or the drive is off, or the folder moved. Reconnect it, or choose the folder again.
 - "This browser cannot unzip files": use Microsoft Edge.
 - Never edit the files in runtime/ by hand. Updates replace them.
