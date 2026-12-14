-- 0020_scan_read.sql  -  Scan Watch on every PC: line terminals and planner PCs may READ the scan data. RE-RUNNABLE.
-- Run AFTER 0004, 0006 and 0017. Three read rules are replaced by wider ones; no write rule changes and nothing is removed.
--
--   * scan_files (the list of scanner files) and the 'scanner' storage bucket (the files): read was host, admin, scanner;
--     it is now host, admin, scanner, terminal, planner. Writing stays host, admin, scanner.
--     (Display screens sign in with the terminal role too, so they could read as well; they have no Scan Watch icon.)
--   * documents: the scanner account could read 'multiscan-library' (0017); it may now also read 'scanqc-library',
--     the part library the "Drift and history" tab needs. Nothing else.
-- The viewer (phone) account gets nothing here.
-- TO UNDO: run the same three "create policy" statements with the old role lists (0006 and 0017 have them).

drop policy if exists scan_files_read on public.scan_files;
create policy scan_files_read on public.scan_files for select to authenticated
  using (public.fp_role() in ('host', 'admin', 'scanner', 'terminal', 'planner'));

drop policy if exists scanner_read on storage.objects;
create policy scanner_read on storage.objects for select to authenticated
  using (bucket_id = 'scanner' and public.fp_role() in ('host', 'admin', 'scanner', 'terminal', 'planner'));

drop policy if exists documents_scanner_read on public.documents;
create policy documents_scanner_read on public.documents for select to authenticated
  using (public.fp_role() = 'scanner' and key in ('multiscan-library', 'scanqc-library'));

-- check: the three rules
select tablename, policyname, cmd from pg_policies where policyname in ('scan_files_read', 'scanner_read', 'documents_scanner_read') order by 1;
