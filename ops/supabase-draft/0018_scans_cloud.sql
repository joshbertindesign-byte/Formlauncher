-- 0018_scans_cloud.sql  -  every part of a scan lives in the cloud. APPLIED 14 Dec 2026 (owner: "you can run the script"). RE-RUNNABLE. Run AFTER 0001-0017.
-- Corrected before it was run: the two READ rules in part 5 keep 'terminal', which 0020 (run 13 Dec, written after this draft) had added;
-- as first drafted this script would have taken scan reading away from line terminals.
-- Kept in ops/supabase-draft on purpose (see 0001).
--
-- What it does
--   1. scans          one "contents" row per scan: which files make it up, each with its size and SHA-256, and where they are
--                     now ('cloud' or 'library'). The client uploads every file FIRST and writes this row LAST, so a scan with
--                     no row does not exist yet, and a reader trusts a file only when its size and hash match the row.
--   2. scan_readings  one row per measured sample (part, time, dimensions, verdict). Readable by EVERY device account, so a line
--                     terminal can see the dimensions. It carries has_picture so a terminal without picture access shows
--                     "readings only" and never claims a picture it cannot open.
--   3. Pictures and data files stay in the private bucket 'scanner' (0004). Their access is widened to the planner account
--      (owner decision 13 Dec 2026): read and write for planner, scanner, host, admin. Line terminals still cannot read them.
--   4. DELETE: only host and admin (the host's archive job removes cloud files after moving them to the library, and clears
--      old rows if ever needed). Nobody else can delete scan rows, scan_files rows or bucket files.
--   5. Same site rules as 0007: a site column, a (site, id) key, and a restrictive site wall.
--
-- Who may do what (account role from app_metadata.fp_role):
--                    scans / bucket files / scan_files          scan_readings
--   terminal         no                                         read
--   planner          read, add                                  read, add
--   scanner          read, add                                  read, add
--   host, admin      read, add, change, delete                  read, add, delete
--   viewer           no                                         no
--
-- Undo (if ever needed): drop table public.scan_readings; drop table public.scans; then run 0006 again to put the scan_files and
-- bucket policies back to host/admin/scanner, and drop the two *_delete policies below. No other table is changed.

-- 1. the contents row -------------------------------------------------------------------------------------------------------
create table if not exists public.scans (
  site         text not null default public.fp_site() references public.sites (id),
  id           text not null,                                  -- made by the PC that scanned: <PC>-<timestamp>-<counter>; sending it twice does nothing
  source       text not null check (source in ('multiscan', 'scanner')),
  part         text,                                           -- library name of the profile, if one was identified
  at           timestamptz not null,                           -- when the scan was made
  term         text,                                           -- which PC made it
  files        jsonb not null check (jsonb_typeof(files) = 'array' and jsonb_array_length(files) > 0),
                                                               -- [{ "name": "...", "path": "<bucket path>", "kind": "picture|data", "size": 123, "sha256": "..." }, ...]
  location     text not null default 'cloud' check (location in ('cloud', 'library')),
  library_name text,                                           -- the files' names in the archive library once location = 'library'
  archived_at  timestamptz,
  received_at  timestamptz not null default now(),
  primary key (site, id)
);
create index if not exists scans_site_at       on public.scans (site, at desc);
create index if not exists scans_site_loc_at   on public.scans (site, location, at);

-- 2. the readings -----------------------------------------------------------------------------------------------------------
create table if not exists public.scan_readings (
  site         text not null default public.fp_site() references public.sites (id),
  id           text not null,                                  -- <scan id>:<sample number> for Multiscan; made by the sender for other sources
  scan_id      text,                                           -- the scans row this came from, if there is one
  source       text not null check (source in ('multiscan', 'scanner')),
  part         text not null,
  sample       integer,
  at           timestamptz not null,
  term         text,
  line         text,
  shift_id     text,
  operator_id  text,                                           -- badge number; the name is looked up by the page, never stored here
  verdict      text check (verdict in ('pass', 'fail', 'not judged')),
  has_picture  boolean not null default false,
  dims         jsonb not null default '[]'::jsonb,             -- [{ "name": "...", "value": 0.0, "nominal": 0.0, "low": 0.0, "high": 0.0, "in": true }, ...]
  received_at  timestamptz not null default now(),
  primary key (site, id)
);
create index if not exists scan_readings_site_part_at on public.scan_readings (site, part, at desc);
create index if not exists scan_readings_site_at      on public.scan_readings (site, at desc);

alter table public.scans         enable row level security;
alter table public.scan_readings enable row level security;

-- 3. the rows: who may read, add, change, delete ----------------------------------------------------------------------------
drop policy if exists scans_read on public.scans;
create policy scans_read on public.scans for select to authenticated using (public.fp_role() in ('planner', 'scanner', 'host', 'admin'));
drop policy if exists scans_insert on public.scans;
create policy scans_insert on public.scans for insert to authenticated with check (public.fp_role() in ('planner', 'scanner', 'host', 'admin'));
drop policy if exists scans_update on public.scans;       -- moving a scan to the library changes location: host and admin only
create policy scans_update on public.scans for update to authenticated using (public.fp_role() in ('host', 'admin')) with check (public.fp_role() in ('host', 'admin'));
drop policy if exists scans_delete on public.scans;
create policy scans_delete on public.scans for delete to authenticated using (public.fp_role() in ('host', 'admin'));

drop policy if exists scan_readings_read on public.scan_readings;
create policy scan_readings_read on public.scan_readings for select to authenticated using (public.fp_role() in ('terminal', 'planner', 'scanner', 'host', 'admin'));
drop policy if exists scan_readings_insert on public.scan_readings;
create policy scan_readings_insert on public.scan_readings for insert to authenticated with check (public.fp_role() in ('planner', 'scanner', 'host', 'admin'));
drop policy if exists scan_readings_delete on public.scan_readings;
create policy scan_readings_delete on public.scan_readings for delete to authenticated using (public.fp_role() in ('host', 'admin'));

revoke all on public.scans, public.scan_readings from anon;
grant select, insert, update, delete on public.scans to authenticated;
grant select, insert, delete on public.scan_readings to authenticated;

-- 4. the site wall (same rule as 0007) ---------------------------------------------------------------------------------------
drop policy if exists site_wall on public.scans;
create policy site_wall on public.scans as restrictive for all to authenticated using (site = public.fp_site()) with check (site = public.fp_site());
drop policy if exists site_wall on public.scan_readings;
create policy site_wall on public.scan_readings as restrictive for all to authenticated using (site = public.fp_site()) with check (site = public.fp_site());

-- 5. the existing scan file list and the 'scanner' bucket: planner added, delete for host and admin ---------------------------
-- (0007's restrictive scanner_site_wall on storage.objects still applies on top of these. A site other than 'main' stores its
--  files under '<site>__...' as before.)
drop policy if exists scan_files_read on public.scan_files;
create policy scan_files_read on public.scan_files for select to authenticated using (public.fp_role() in ('planner', 'host', 'admin', 'scanner', 'terminal'));
drop policy if exists scan_files_insert on public.scan_files;
create policy scan_files_insert on public.scan_files for insert to authenticated with check (public.fp_role() in ('planner', 'host', 'admin', 'scanner'));
drop policy if exists scan_files_update on public.scan_files;
create policy scan_files_update on public.scan_files for update to authenticated using (public.fp_role() in ('planner', 'host', 'admin', 'scanner')) with check (public.fp_role() in ('planner', 'host', 'admin', 'scanner'));
drop policy if exists scan_files_delete on public.scan_files;
create policy scan_files_delete on public.scan_files for delete to authenticated using (public.fp_role() in ('host', 'admin'));
grant delete on public.scan_files to authenticated;

drop policy if exists scanner_read on storage.objects;
create policy scanner_read on storage.objects for select to authenticated using (bucket_id = 'scanner' and public.fp_role() in ('planner', 'host', 'admin', 'scanner', 'terminal'));
drop policy if exists scanner_insert on storage.objects;
create policy scanner_insert on storage.objects for insert to authenticated with check (bucket_id = 'scanner' and public.fp_role() in ('planner', 'host', 'admin', 'scanner'));
drop policy if exists scanner_update on storage.objects;
create policy scanner_update on storage.objects for update to authenticated using (bucket_id = 'scanner' and public.fp_role() in ('planner', 'host', 'admin', 'scanner')) with check (bucket_id = 'scanner' and public.fp_role() in ('planner', 'host', 'admin', 'scanner'));
drop policy if exists scanner_delete on storage.objects;
create policy scanner_delete on storage.objects for delete to authenticated using (bucket_id = 'scanner' and public.fp_role() in ('host', 'admin'));

-- check: expect both tables present and the policy counts below
select 'ok' as result,
  (select count(*) from pg_policies where tablename = 'scans')         as scans_policies,          -- 5 (4 role + site wall)
  (select count(*) from pg_policies where tablename = 'scan_readings') as scan_readings_policies,  -- 4 (3 role + site wall)
  (select count(*) from pg_policies where policyname = 'scanner_delete') as bucket_delete_policy;   -- 1
