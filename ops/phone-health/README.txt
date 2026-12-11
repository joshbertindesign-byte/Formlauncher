Phone health page (read-only view of the heartbeats table)

index.html  one static file. No project URL, key or password is in it: on first open it asks for the project URL, the
            publishable (anon) key and the viewer e-mail/password, and keeps them in the phone's own storage only.
Needs       ops/supabase-draft/0010_viewer.sql run once, and a Supabase user with app_metadata fp_role = viewer.
            The viewer can read heartbeats and nothing else (cannot write, cannot read documents/entries/operators).

Activity    second tab: racks made and scan files per hour (last 24 h), totals today, time since the last rack / scan file.
            Needs ops/supabase-draft/0011_viewer_stats.sql. One small request (~2-3 KB of counts) per refresh, only while the tab is
            open. No pictures and no file names are read: the function counts rows of scan_files and racks only.
            'Today' uses the phone's time zone (TZ at the top of the script; set it to the plant's zone if needed).

Hosting    GitHub Pages serves static files only and is public, so only this file goes there (a repo that holds no secrets).
            Repo Settings > Pages > Deploy from branch > /(root) or /docs; open https://<owner>.github.io/<repo>/ on the phone,
            then Share > Add to Home Screen. The URL is public, but without the viewer sign-in it shows nothing.

Thresholds  WARN_MIN / BAD_MIN at the top of the script. Devices report on change or every 10-15 minutes, so
            quiet > 20 min = CHECK, > 45 min = DOWN. Tap a card to see its raw status.
Not yet     CPU / RAM / disk / process list: the heartbeats only carry what each program puts in status today.
            Adding them means extending HeartbeatPass in ops/data-layer/Publish-Docs.ps1 (a release change).

One-tap setup link
  Signed in on any device, tap "Link" (top right). It copies <page address>#u=<project URL>&k=<publishable key>.
  Send that to another phone (note to self, message) and open it there: the URL and key fields are filled in and the
  address bar is cleared at once. The password is never in the link; type it (or let the phone autofill it) once.
  The URL and publishable key are public by design; anyone with the link still cannot read anything without the viewer password.

Hosts and the lease (needs 0013_viewer_lease.sql, after 0009_host_lease.sql)
  Health groups the host PCs first, labels each (main host / backup host) and says which one has the lease right now.
  A host that is not holding the lease and has gone quiet shows "Standby" (grey), not "Down": that is normal when a backup has taken over.
  The page only turns red for the lease itself if the PC holding it has not reported for 10 minutes (amber after 3 minutes).
  Without 0013 the page behaves as before (it spots host PCs from their heartbeat's "functions" field).
