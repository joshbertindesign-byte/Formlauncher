Set up any PC (start here)
==========================
  1. Download the zip in Edge and choose Keep when it asks. Right-click it, Extract All (any folder on the LOCAL disk).
  2. Double-click Config.cmd. (It runs Setup.ps1 for this one run only, so PCs that block .ps1 files still work. Same thing by hand:  powershell -ExecutionPolicy Bypass -File Setup.ps1)
  3. Choose what this PC is (line terminal, display screen, planner, hub, host, or host and hub).
  4. Work down the list on the left. Each step says what it does, asks only what it needs, checks itself, and ticks off.
  You can run it again at any time: finished steps show as done. It needs no administrator rights and the zip holds no plant data;
  the account email and password for each PC come from the plant manager. Everything is installed under C:\FormPlatform by default.
  The rest of this file describes the individual tools, which Setup.ps1 runs for you.

Terminal programs (code only)
=============================
This zip holds the pages and tools for the line terminals. It contains no plant data:
no part lists, customers, weights, people, passwords or keys. Those come from the plant's own data after install.

Install (on the terminal):
  1. Download the zip in Edge and choose Keep when it asks.
  2. Right-click the zip, Extract All, to a folder on the LOCAL disk (for example C:\FpApps).
  3. Open hub\Launch-HubTest.cmd to try the hub window, or open a page in pages\ with Edge.
     The hub looks for pages\ (and, for the data buttons, a backup-data\ folder) next to hub\ or inside it.
     This zip has no data: Pull data and the page loaders need a backup-data\ folder you add yourself.

Supabase device test (tools\Test-SupabaseDevice.ps1), from PowerShell:
  powershell -ExecutionPolicy Bypass -File tools\Test-SupabaseDevice.ps1
It asks for this device's email and password (typed hidden), checks what the device may and may not do,
and saves its result in your temp folder.

Data layer test (needs the device's Supabase account):
  1. powershell -ExecutionPolicy Bypass -File tools\Set-DeviceConfig.ps1   (once; asks for the device email and password, hidden;
     saves config\device-config.js, readable only by this Windows user)
  2. Open pages\data-layer-test.html in Edge and press 'Run all checks'.

Shift sheet in cloud mode: with config\device-config.js (from Set-DeviceConfig.ps1) and pages\fp-data.js beside it, pages\shift-sheet.html reads the plant data from the cloud service,
keeps every entry on this PC first and sends it in the background, and shows 'N waiting to send' while offline. Without those two files it works from the shared folder as before.

Check the download: the file FILES.sha256 inside the zip lists a fingerprint for each file, and the release page
shows the fingerprint of the whole zip.

