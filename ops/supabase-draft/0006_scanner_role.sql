-- 0006_scanner_role.sql  -  the scanner PC gets its own narrow account type, 'scanner': it may add scan files (bucket 'scanner' + the scan_files list)
-- and report its own heartbeat, and nothing else (it cannot read plant documents, racks or entries). Safe to run more than once.
-- Run 0004 first. Create the user first (Authentication > Users, Auto Confirm) if scanner-1 does not exist yet.

update auth.users set raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb) || jsonb_build_object('fp_role', 'scanner') where email = 'scanner-1@fp-devices.example';

drop policy if exists scan_files_read on public.scan_files;
create policy scan_files_read on public.scan_files for select to authenticated using (public.fp_role() in ('host', 'admin', 'scanner'));
drop policy if exists scan_files_insert on public.scan_files;
create policy scan_files_insert on public.scan_files for insert to authenticated with check (public.fp_role() in ('host', 'admin', 'scanner'));
drop policy if exists scan_files_update on public.scan_files;
create policy scan_files_update on public.scan_files for update to authenticated using (public.fp_role() in ('host', 'admin', 'scanner')) with check (public.fp_role() in ('host', 'admin', 'scanner'));

drop policy if exists scanner_read on storage.objects;
create policy scanner_read on storage.objects for select to authenticated using (bucket_id = 'scanner' and public.fp_role() in ('host', 'admin', 'scanner'));
drop policy if exists scanner_insert on storage.objects;
create policy scanner_insert on storage.objects for insert to authenticated with check (bucket_id = 'scanner' and public.fp_role() in ('host', 'admin', 'scanner'));
drop policy if exists scanner_update on storage.objects;
create policy scanner_update on storage.objects for update to authenticated using (bucket_id = 'scanner' and public.fp_role() in ('host', 'admin', 'scanner')) with check (bucket_id = 'scanner' and public.fp_role() in ('host', 'admin', 'scanner'));

drop policy if exists heartbeats_read on public.heartbeats;
create policy heartbeats_read on public.heartbeats for select to authenticated using (public.fp_role() in ('terminal', 'planner', 'host', 'admin', 'scanner'));
drop policy if exists heartbeats_write on public.heartbeats;
create policy heartbeats_write on public.heartbeats for insert to authenticated with check (public.fp_role() in ('terminal', 'planner', 'host', 'admin', 'scanner'));
drop policy if exists heartbeats_update on public.heartbeats;
create policy heartbeats_update on public.heartbeats for update to authenticated using (public.fp_role() in ('terminal', 'planner', 'host', 'admin', 'scanner')) with check (public.fp_role() in ('terminal', 'planner', 'host', 'admin', 'scanner'));

-- check: scanner-1 should show role 'scanner'
select email, raw_app_meta_data ->> 'fp_role' as role from auth.users where email = 'scanner-1@fp-devices.example';