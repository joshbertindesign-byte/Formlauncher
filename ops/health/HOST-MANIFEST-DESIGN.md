# Host manifest: one description of "what a host does" (design for review, nothing coded yet)

## Why
FpHealth's Set up / Reset tabs work, but their knowledge of the host is written into the program (paths, task names, the btomme account, the repo clone). To set up ANY machine as the host, or take over from an existing host, that knowledge must live in one file, `host-manifest.json`, that both Setup and the Status dashboard read. Then "what the host should be doing" and "is it doing it" cannot disagree.

## What the manifest holds (see host-manifest.example.json)
| Section | Says | Setup does | Status row |
|---|---|---|---|
| `roots` | share root, data folders, where the kit comes from, backup folder | creates folders | share readable |
| `share` | Windows share name, who may read/write | creates the share and folder permissions (admin, shows commands first) | share reachable |
| `files` | files that belong on the host, source (kit folder or repo), destination | copies, saving old copies | matches kit (hash) |
| `tasks` | name, program, arguments, trigger, priority, account placeholder `{HOSTUSER}` | creates/repairs; restores from saved XML | task state, last run |
| `processes` | what must be running | (started by tasks) | process + status file age |
| `power` | never sleep, never hibernate, no lock-out sign-in | shows, then sets with confirm | uptime, sleeps seen |
| `secrets` | ERP login: where it lives, "entered by hand on this host" | opens the entry step, never copies, never displays | "present / not present" only |
| `backup` | schedule, folders, upload folder | creates backup task from kit script | backup-status.json age |
| `data` | folders that hold plant data (never reset) | migrates from an old host (read-only on the old side, hash-verified) | folder present |
| `health` | status file, key, green/amber/red ages for each duty | none | the dashboard rows |
| `cutover` | ordered steps to move duties from host A to host B | guided checklist | before/after comparison |

## Taking over from an existing host (cutover rehearsal first)
1. On the OLD host: FpHealth exports its manifest-relevant state (tasks as XML, file hashes, list of data folders and sizes). Read-only.
2. On the NEW host: Setup shows "what would change" from the manifest, with the account placeholder filled in.
3. Data copy (robocopy to new, read-only on old), then hash and count check, shown side by side.
4. Quiet moment: Reset on old (saves XML), Setup on new, health checks all green, repoint terminals (address/name change shown as a list of what each terminal must change).
5. Old host stays untouched except for stopped tasks until the owner says it can be wiped.

## What I will not pretend
- The ERP login cannot move between machines or accounts; it is entered by hand on the new host.
- Terminals find the host by address; the cutover can only tell you which terminals to change, not change them.
- Real proof needs a second machine (or VM). Rehearsal order: (a) scratch root `D:\TestShare` and a different account on this PC, (b) a spare PC or VM, (c) production.
- IT items stay IT's: endpoint-security allowlisting, a static ERP SQL port.

## Build order (each step tested before the next, owner-watched)
1. Manifest file + reader; Status rows and Setup plan come from it (this host must show the same results as today).
2. Task templates with `{HOSTUSER}`; Setup/Reset/Restore use them.
3. Power and secrets steps.
4. Share creation and permissions (admin commands shown first).
5. Data migration and the cutover checklist.
6. Rehearsal on a scratch root, then a second machine.

## Test of 7 Dec 12:53-12:59 (the mechanism, this host only)
Reset (typed RESET, backup task excluded): 2 tasks exported to `host\health\reset-backup\20261207-125347\`, tasks ended and deleted, feed PID 14780 stopped. Setup step 4 recreated the tasks; the watchdog started the feed at 12:58:05; feed status ok at 12:59:17 (ERP 266 ms). Restore then recreated both tasks from the XML; priority 4 kept; actions match. Feed running (PID 18088).
