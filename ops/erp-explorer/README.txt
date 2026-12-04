ERP EXPLORER (Dec 2026) - look around the ERP's SQL database, read-only

Purpose: learn what the ERP's tables and columns mean, and find where rack status lives, so the terminal can show racks.
It is one PowerShell script, ERP-Explorer.ps1 (nothing to install, no compiled program).

RUN IT ON THE ERP PC (the PC that can reach the SQL server), as the Windows user who will keep using it:
    powershell -NoProfile -ExecutionPolicy Bypass -File .\ERP-Explorer.ps1
Copy the folder to that PC's local disk first (copy, not move). A numbered menu appears:
    1 set up the connection (once)      2 test it      3 list tables      4 find a word      5 columns of a table
    6 peek at a table's first rows      7 run my own SELECT      8 list the databases this login can see
    Do not know the database name? Leave it blank in step 1, then use 8 to see which databases the login can open, and set up again with the right one.

SAFETY
  - Use the SELECT-only login you were given. Option 2 checks the login is in no role that can write and warns in red if it is.
  - It refuses anything but a single SELECT (no INSERT/UPDATE/DELETE/EXEC/SELECT INTO), caps rows (50 by default) and stops a query after 30 seconds.
  - The server name, database, login and password are typed in option 1 and saved only in %LOCALAPPDATA%\FpErp\connection.xml for this
    Windows user on this PC (the password is encrypted by Windows). They are never written into this folder, the repository or the share.
    Do not paste the password anywhere (chat, files, email).
  - Results are saved in %LOCALAPPDATA%\FpErp\out\ (text; add -Csv for a spreadsheet file). They can contain plant data: keep them out of the repository.

A GOOD FIRST SESSION
  2 (test) -> 3 (tables, biggest first) -> 4 with "rack" -> 5 on the table that looks right -> 6 on the same table.
  To share a result with support, copy the .txt file from the out folder to the share's _state folder (or paste its text).

ONE STEP AT A TIME (no menu):  -Setup | -Test | -Tables | -Find rack | -Columns schema.table | -Peek schema.table | -Query "SELECT ..."  [-Rows 100] [-Csv]
