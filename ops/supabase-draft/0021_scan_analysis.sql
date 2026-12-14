-- 0021_scan_analysis.sql  -  Scan Watch: the result of tracing a scan picture is kept once, for every PC. RE-RUNNABLE.
-- Run AFTER 0006, 0007 and 0020. Nothing existing is changed; this only adds one table and its rules.
--
-- Until now every PC downloaded every scan picture and traced it itself (about 1,000 pictures, 74 MB, a long wait on first use).
-- With this table a PC whose sign-in may write scan data (host, hub/admin, scanner PC) stores each result it traced (about 4 KB),
-- and every PC that may read scan data reads the results instead of the pictures. A picture is fetched only when one scan is opened.
-- Rows are only added, never changed or deleted: when a picture is traced again, the newest row for that picture is the one used.
-- TO UNDO: drop table public.scan_analysis;  (every PC then traces the pictures itself again, as before; no scan data is lost)

create table if not exists public.scan_analysis (
  seq   bigint generated always as identity primary key,
  site  text not null default public.fp_site() references public.sites (id),
  name  text not null check (length(name) between 1 and 200),          -- the picture's file name, as in scan_files
  ver   int  not null,                                                  -- version of the tracing program that made it
  rec   jsonb not null check (pg_column_size(rec) < 20000),
  by_user uuid not null default auth.uid(),
  at    timestamptz not null default now()
);
create index if not exists scan_analysis_site_seq on public.scan_analysis (site, seq);
alter table public.scan_analysis enable row level security;

drop policy if exists scan_analysis_read on public.scan_analysis;
create policy scan_analysis_read on public.scan_analysis for select to authenticated
  using (public.fp_role() in ('host', 'admin', 'scanner', 'terminal', 'planner'));
drop policy if exists scan_analysis_add on public.scan_analysis;
create policy scan_analysis_add on public.scan_analysis for insert to authenticated
  with check (public.fp_role() in ('host', 'admin', 'scanner'));
drop policy if exists site_wall on public.scan_analysis;
create policy site_wall on public.scan_analysis as restrictive for all to authenticated
  using (site = public.fp_site()) with check (site = public.fp_site());

revoke all on public.scan_analysis from anon, authenticated;
grant select on public.scan_analysis to authenticated;
grant insert (name, ver, rec) on public.scan_analysis to authenticated;

-- check: the table's rules
select policyname, cmd from pg_policies where schemaname = 'public' and tablename = 'scan_analysis' order by policyname;
