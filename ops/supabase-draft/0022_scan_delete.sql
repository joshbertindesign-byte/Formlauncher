-- 0022_scan_delete.sql  -  Scan Watch "Delete" in the scan history works from scanner and planner PCs too. RE-RUNNABLE. Run AFTER 0018.
-- APPLIED 14 Dec 2026 (owner: "go ahead and make the change").
--
-- Until now only the host and hub accounts could delete a saved scan on the service (0018), so a scan deleted on a scanner PC or
-- planner PC stayed on the service and in every other PC's history.
--
-- What changes: the planner and scanner accounts may now delete
--   * rows in scans and scan_readings, but only Scan Watch's own saved scans (source = 'multiscan');
--   * files in the private 'scanner' store, but only Scan Watch's saved-scan files (names starting saved__, or <site>__saved__).
-- What does NOT change: the scanner's own pictures and data files in that store, and their list (scan_files), can still be deleted
-- only by host and hub. Line terminals and the phone account can delete nothing. Host and hub keep everything they had.
-- TO UNDO: run part 3 and part 5's two delete rules of 0018 again.

drop policy if exists scans_delete on public.scans;
create policy scans_delete on public.scans for delete to authenticated
  using (public.fp_role() in ('host', 'admin') or (public.fp_role() in ('planner', 'scanner') and source = 'multiscan'));

drop policy if exists scan_readings_delete on public.scan_readings;
create policy scan_readings_delete on public.scan_readings for delete to authenticated
  using (public.fp_role() in ('host', 'admin') or (public.fp_role() in ('planner', 'scanner') and source = 'multiscan'));

drop policy if exists scanner_delete on storage.objects;
create policy scanner_delete on storage.objects for delete to authenticated
  using (bucket_id = 'scanner' and (public.fp_role() in ('host', 'admin')
    or (public.fp_role() in ('planner', 'scanner') and (name like 'saved\_\_%' or name like '%\_\_saved\_\_%'))));

-- check: the three rules
select tablename, policyname, cmd, qual from pg_policies where policyname in ('scans_delete', 'scan_readings_delete', 'scanner_delete') order by 1;
