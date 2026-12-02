# Findings: the ERP, its rack tags, and the floor PC

What was learned between 29 Nov and 1 Dec 2026 while building the rack logger, including what did **not** work, so nobody repeats it. Serial numbers, record codes, warehouse names and IDs are left out on purpose.

## The rack tag (QR code and barcode scans)

- The tag's **QR code and its Code 128 barcode hold the same thing: a record pointer**, not the rack's serial number. It is a 16-byte ID (a GUID, stored in .NET's byte order) written in Base64, which the ERP looks up in its database. It is not encrypted, but on its own it means nothing outside the ERP.
- So a scanner can't give us the rack ID from the existing tag.
- **Idea: add a small barcode with the rack ID** using the ERP's tag print builder. Blocked for now: the builder's barcode element has **no data-source setting** (the existing barcode's source is fixed), and a barcode font can't be installed on the floor PC without IT. Waiting on the ERP vendor and IT. The demo layout (`samplelabel1`) is not the production layout.

## Printing and files

- A tag print shows up in the Windows print queue on the label printer with the document name `Label`, and **nothing else**: no serial number, no readable data. It is still useful as a "a rack is coming" signal.
- The ERP leaves **no temp files** for prints. The ERP folder on the desktop is old (not modified since 2023) and isn't where live data is.

## The floor workflow (why the logger watches a warehouse list)

1. The operator **creates and prints** the rack's label.
2. The operator **scans** that label on the ERP's "Warehouse move objects" screen, which moves the rack into the Production warehouse.

The rack gets its serial when it **enters** the warehouse, and no screen the operators use ever shows it. The only place it appears is the warehouse's list in Warehouse Management, which operators don't open. Two different screens are involved, so watching for the print alone can't catch the ID.

## Reading the ERP with Windows accessibility (UI Automation and MSAA)

- The ERP is a Windows Forms program (DotNetBar controls). The rack list is a grid. Rows are named `Row N` and cells `<column> Row N, Not sorted.` with readable values. Columns include Description, Serial Nr, Article Number, Articlename and Entrance Time.
- The **Warehouses list is laid out exactly like a rack list**: the same grid with the same columns (Amount, Article Number, Articlename, Change date, Description, Entrance Time, Location, Notice, Serial Nr, Unit, Username, Variants). Each warehouse has a numeric ID in Serial Nr, the Article Number cells are filled, and the one list holds the warehouses of **every site** (so several Production and Finished Goods warehouses). **Corrected 1 Dec 2026, twice:** an earlier note said warehouse rows have no article number and used that to tell the lists apart; on the QC terminal's ERP that was wrong, and so was the next idea (telling them apart by the Entrance Time / Articlename columns, which the Warehouses list also has). Neither the columns nor the cells reliably distinguish them, so `-Setup` now **shows the rows it found and asks the person** to confirm they are warehouse names, and the person picks this PC's Production and Finished Goods by ID. (Reading the wrong tab once logged warehouse IDs as "racks"; the logger still refuses more than a handful of "new" racks at once, which would catch a 11-row warehouse list read by mistake.)
- **Only the tab in front is reported.** But a tab behind it can still be read through its grid's window handle. That was tested 1 Dec 2026: the Production and Finished Goods lists both read while another tab was in front.
- The list's **Refresh** button can be pressed through MSAA (`accDoDefaultAction` on the `customBar1` toolbar) **even while the window is minimized or off-screen**. F5 does nothing. On one list (Finished Goods) the button wasn't found by name; that still needs checking.
- A freshly started ERP copy **answers nothing to automation until its window has been in front** (or clicked once). The restart brings it forward and, if needed, clicks its title bar.
- Login window fields: `txtUserName`, `pbPassword`, `btnOK` (automation IDs). After logging in, the ERP opens on Warehouse Management > Warehouses. A warehouse opens as its own tab by double-clicking its row, with the toolbar's "Open warehouses in new window" option on.
- The **Doomed** list on Warehouse Management covers all sites and has a date filter that defaults to today (it showed nothing on the first day of the month). **Read for the first time on 1 Dec 2026** (`tools/DoomedTest.ps1`, QC ERP terminal, 128 rows):
  - **What the full ERP map (`tools/ErpTree.ps1`, run with the Doomed list in front, 1 Dec 2026) did establish:** (1) the older accessibility interface (MSAA) lists the **main tab strip** ("DotNetBar Bar") with every tab as an item whose default action is **Press** (Start Page, Warehouse Management, Production order instant entry, Warehouse move objects, the Production and Finished Goods list tabs, and a second Warehouse Management), while UI Automation reports **0 tab items**: the tabs are visible to MSAA only. The logger's standard "activate window" message did nothing (1 Dec 2026), because these are DotNetBar tabs. Two tabs share the name "Warehouse Management". (2) The word "Doomed" appears **nowhere** in the Windows window tree, the UI Automation tree or the main-window MSAA tree (the labels are not exposed there). (3) The panel in front, titled **Warehouses**, held the 128-row grid read as the Doomed list; its toolbar has a **Month** filter (it said "November 2026") with an **Apply filter** button, a **Max. Records** box and a record counter. So the date filter is a month, not a day. (4) Two more hidden panels sit beside it in the same container, one with its own "December 2026" filter; what they hold is not known. (5) The sub-tab strips (windows titled `tabStrip1`) were not opened in that run: the main-window MSAA walk does not reach them. Still open: what "Doomed" is inside this screen (a sub-tab, a toolbar menu or a view switch). `tools/TabPressTest.ps1` presses the main tabs through MSAA and reads the sub-tab strips from their own handles.
  - **Pressing the main tabs through MSAA did not switch them (`tools/TabPressTest.ps1`, 1 Dec 2026):** the press call went through with no error, Windows accessibility reported no change in 6 s on any of the five tabs tried (the two "worked" lines were the tab already in front), and the five `tabStrip1` sub-tab strips gave 0 accessible items from their own handles. So neither the standard activate message nor MSAA Press switched tabs here (whether the screen visibly changed was not checked automatically). Open: keyboard cycling, a mouse click, one ERP copy per list, or reaching Doomed through a toolbar.
  - **How to reach it (hand tests, 1 Dec 2026):** with the ERP in front, **Ctrl+Tab cycles the sub-tabs of Warehouse Management** in this order: **Warehouses, Unconfirmed, Delivered, Doomed, Diagram**. So the Doomed list is three presses from Warehouses, where a fresh login lands. Ctrl+F6 did nothing and Ctrl+Page Down only moves to the last row of the list. The list defaults to the **current month**. A hidden ERP copy uses about 0.5-0.65 GB; four copies ran side by side on the same login without complaint (QC terminal, 31.8 GB of memory).
  - **Where it sits in the ERP's structure is NOT established.** While the Doomed list was in front, Windows accessibility reported a window called "Warehouse Management" and no window titled "Doomed" was found among the ERP's child windows. That is only silence, not a finding: a tab's label is usually painted by the tab control rather than stored as a window title, so a missing title proves nothing. (An earlier version of this note said it was "a sub-tab inside Warehouse Management"; that was a guess and is withdrawn.) The structure has to be mapped, not assumed: `tools/ErpTree.ps1`.
  - Columns: Amount, Article Number, Articlename, **Bar Code ID**, **Best-before date**, Change date, Description, **Doomed reason**, Entrance Time, Location, Notice, Serial Nr, Unit, Username, Variants (the Warehouses list has the same minus the three in bold).
  - **A doomed rack is a row, identified by `Serial Nr`** (the same serial the logger records). There is no tick box: being on the list is what doomed means. All cells have a readable text value.
  - `Doomed reason` is free text typed by a person (often blank-ish or terse). `Change date` looks like the time it was doomed (in one row, minutes after `Entrance Time`; two rows seen, so a guess). `Username` shows the ERP login and the person's name. `Location` can still show a normal warehouse, Production included, so a doomed rack can still be on a watched list for a while.
  - The date filter is **not** visible to accessibility (the edit boxes found belong to other controls), so a script can't set it. The list showed about five weeks, so the filter was wider than "today"; what the person had set is not recorded.
- **Two copies of the ERP run fine on one seat**, which is what makes the hidden watcher possible.

## Ideas found while looking for a sturdier way to read the ERP (2 Dec 2026, logged only, nothing built)

Background: hidden ERP copies (one per list) proved fragile: a copy the logger starts opens tiny (about 282x182) and some stay grey and blank; windows in front can cover the row to click. So other routes into the same data are being looked for.

- **The ERP has a central Warehouse Search** (main tab "Warehouse Search", opened from the Search group in the left menu; screenshot from the QC terminal, 2 Dec 2026). It is a form, not a list tab. **Search Criteria > Common:** Scan, Serial Nr, Warehouse name; a "Stored in warehouse" group with "No storage area", "Scan Warehouse or Article" and **"or choose Warehouse"** (a drop-down; it showed "Finished Goods Abilene"); **Type** boxes (Warehouse, Collection Warehouse, Article); state boxes (Movable, Delivered, **Doomed**, Used, Stop storage, Stop removal, **Active**, ticked in the shot). A second sub-tab is **Articles**. A **Search** button fills **Search Results** below: a paged list ("1 of 17897" records, first/previous/next/last, a refresh icon, Quick Search, filter, column chooser and sort icons), columns Description, **Location**, **Serial Nr**, Article Number, Variants, Articlename, Article Number (second), Amount and more. **OK** and **Cancel** buttons at the bottom.
- **Why it matters (unverified, not built):** it reaches any warehouse by choosing it, and the state boxes include Doomed, so one screen might read Finished Goods, Doomed racks and Production without a copy per list or any tab switching. Open questions: whether the result grid is exposed to Windows accessibility like the Warehouses list, whether the drop-down and tick boxes can be set from a script, whether Doomed means "doomed ones only" when ticked, how a result is paged (17897 records), and whether the screen has an export.
- Still unchecked: any Export, Excel, Print or Report entry on the lists and menus; copying rows with Ctrl+A / Ctrl+C; a read-only database login from the ERP vendor or IT (the most robust route).

## Windows and Office details that bit us

- Excel can only be reached from a PowerShell window at the **same level**: an "Run as administrator" window can't see the user's Excel (`MK_E_UNAVAILABLE`). The logger is started through Explorer and a small `.vbs` file so it never runs elevated.
- Downloaded scripts must be unblocked (`Unblock-File`). The execution policy for the user is `RemoteSigned`.
- `schtasks` breaks on a OneDrive path with spaces. `Register-ScheduledTask` works.
- In Windows PowerShell 5.1 an `Add-Type` type lasts for the whole session, so a changed helper needs a new type name, or a fresh window.
- The display scaling must be the same for automation and the mouse (`SetProcessDPIAware`), or clicks land in the wrong place.
- Windows blocks a background program from bringing a window to the front. Borrowing the foreground window's input (`AttachThreadInput`) and tapping Alt gets around it.
- The ERP once crashed overnight with an unhandled .NET error, probably from refreshing and reading too fast. Polling was slowed and the restart added.
- The ERP spells colors several ways in article codes (for example W, WH and WHITE for the same color).

## Network

- The ERP floor PC must stay on its own network (subnet), different from the PC hosting the platform's shared folder. It was first assumed this meant the share couldn't be mapped on it. **Tested 1 Dec 2026: the two subnets are routed and file sharing (port 445) gets through.** The floor PC maps the share by the host's **IP address**; the host's **name** can't be looked up from the floor PC's network. Setup and every error met: `SHARE-ACCESS.md`.
- Because the floor PC depends on the host's IP address, the host needs a fixed address (a router reservation). Until IT sets one, it is set by hand on the host.
- Both the floor PC and the current host are on **Wi-Fi**. A wired host is more reliable (`docs/DEPLOYMENT.md`).

## Windows file sharing details that bit us (1 Dec 2026)

- A share open to **Everyone** still asks for a login: "Everyone" means any account the host knows, and the floor PC's own user is unknown to the host. Terminals log in as one standard-user account made on the host.
- The share permission and the folder (NTFS) permission are separate gates and the stricter wins. Sharing a folder defaults to **Everyone: Read**, so writes fail until the account gets **Change** on the share as well as **Modify** on the folder.
- An admin account in a normal PowerShell window gets "Access is denied" making accounts. The window must be elevated.
- A `.ps1` in the Startup folder doesn't run (Windows opens it in Notepad). Startup items here are `.vbs` launchers or shortcuts to them.
- Excel opened by a hidden script (`Start-Process` from a `-WindowStyle Hidden` PowerShell) can come up minimized. The launchers now maximize its window explicitly.
