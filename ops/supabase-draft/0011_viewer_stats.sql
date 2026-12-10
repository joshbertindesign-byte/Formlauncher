-- 0011_viewer_stats.sql  -  counts for the phone page's Activity tab: scan files per hour and racks per hour. RE-RUNNABLE.
-- Run AFTER 0010_viewer.sql. NOT APPLIED. Kept in ops/supabase-draft on purpose (see 0001).
--
-- ONE function, fp_viewer_stats(tz), returns a small JSON of COUNTS ONLY (about 2-3 KB):
--   * scans: how many scanner files arrived each hour of the last 24 h (and how many of them are CSVs), plus the time of the last one.
--     Only the scan_files table is counted. Pictures and file names are never read or returned; the storage bucket is not touched.
--   * racks: racks made per hour of the last 24 h (count, pieces, how many were doomed), today's totals per line, plus the last rack time.
-- Who may call it: viewer, host, admin. Anyone else gets an error. It runs with the owner's rights so the viewer needs no read access
-- to racks or scan_files, but it applies the site wall itself (only the caller's site is counted; with 0007 not yet run it counts all rows).
-- 'tz' is a time zone name such as 'America/Chicago'. Rack times (racks.at) are the ERP's local plant time written as text, so the hour a
-- rack belongs to is simply its own text, and tz only decides what "the last 24 hours" and "today" mean.

create index if not exists scan_files_received on public.scan_files (received_at);

create or replace function public.fp_viewer_stats(tz text default 'UTC') returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  has_site boolean; w text := ''; res jsonb := '{}'::jsonb; part jsonb;
  local_now timestamp; cutoff text; today text; t text;
begin
  if public.fp_role() not in ('viewer', 'host', 'admin') then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  begin
    local_now := now() at time zone tz;
  exception when others then
    raise exception 'unknown time zone %', tz using errcode = '22023';
  end;
  cutoff := to_char(local_now - interval '24 hours', 'YYYY-MM-DD"T"HH24');
  today  := to_char(local_now, 'YYYY-MM-DD');
  select exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'racks' and column_name = 'site') into has_site;
  if has_site then w := ' and site = ' || quote_literal(public.fp_site()); end if;

  -- scan files per hour (counts only)
  execute format($q$
    select coalesce(jsonb_agg(jsonb_build_object('h', h, 'files', files, 'csv', csv) order by h), '[]'::jsonb) from (
      select to_char(date_trunc('hour', received_at at time zone %L), 'YYYY-MM-DD"T"HH24') as h,
             count(*) as files, count(*) filter (where lower(name) like '%%.csv') as csv
        from public.scan_files where received_at > now() - interval '24 hours' %s group by 1) x
  $q$, tz, w) into part;
  res := res || jsonb_build_object('scans', part);
  execute format('select to_char(max(received_at) at time zone %L, %L) from public.scan_files where true %s', tz, 'YYYY-MM-DD"T"HH24:MI:SS', w) into t;
  res := res || jsonb_build_object('scanLast', t);

  -- racks per hour (counts only)
  execute format($q$
    select coalesce(jsonb_agg(jsonb_build_object('h', h, 'racks', racks, 'pieces', pieces, 'doomed', doomed) order by h), '[]'::jsonb) from (
      select replace(left(at, 13), ' ', 'T') as h, count(*) as racks, coalesce(sum(pieces), 0) as pieces, count(*) filter (where doomed) as doomed
        from public.racks where at is not null and replace(left(at, 13), ' ', 'T') >= %L %s group by 1) x
  $q$, cutoff, w) into part;
  res := res || jsonb_build_object('racks', part);
  execute format($q$
    select coalesce(jsonb_agg(jsonb_build_object('line', line, 'racks', racks, 'pieces', pieces) order by line), '[]'::jsonb) from (
      select coalesce(line, '-') as line, count(*) as racks, coalesce(sum(pieces), 0) as pieces
        from public.racks where left(at, 10) = %L and not doomed %s group by 1) x
  $q$, today, w) into part;
  res := res || jsonb_build_object('rackLines', part);
  execute format('select max(replace(left(at, 19), %L, %L)) from public.racks where at is not null %s', ' ', 'T', w) into t;
  res := res || jsonb_build_object('rackLast', t);

  return res || jsonb_build_object('now', to_char(local_now, 'YYYY-MM-DD"T"HH24:MI:SS'), 'today', today);
end $$;

revoke all on function public.fp_viewer_stats(text) from public, anon;
grant execute on function public.fp_viewer_stats(text) to authenticated;
