-- 0013_viewer_lease.sql  -  lets the phone page (viewer role) see WHICH host holds the host lease. RE-RUNNABLE. Read-only.
-- Run AFTER 0009_host_lease.sql and 0010_viewer.sql. NOT APPLIED. Kept in ops/supabase-draft on purpose (see 0001).
--
-- The lease table (0009) can only be read by host/admin. This adds one SECURITY DEFINER function that returns just the lease's
-- computer names and timings (who is the main host, who holds the lease now, how long each has been quiet). No plant data, no secrets.
-- If 0009 has not been run, the function answers {"result":"no-lease"} and the page behaves as before.

create or replace function public.fp_viewer_lease() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  if public.fp_role() not in ('viewer', 'host', 'admin') then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if to_regclass('public.host_lease') is null then
    return jsonb_build_object('result', 'no-lease');
  end if;
  execute format($q$
    select to_jsonb(x) from (
      select primary_holder as "primary", active_holder as "active",
             round(extract(epoch from (now() - primary_beat)))::int as "primarySilentSeconds",
             round(extract(epoch from (now() - active_beat)))::int as "activeSilentSeconds",
             primary_since as "primarySince", active_since as "activeSince"
        from public.host_lease where site = %L) x$q$, public.fp_site()) into r;
  if r is null then
    return jsonb_build_object('result', 'no-host');
  end if;
  return r || jsonb_build_object('result', 'ok');
end $$;
revoke all on function public.fp_viewer_lease() from public, anon;
grant execute on function public.fp_viewer_lease() to authenticated;

select 'ok' as result, (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname = 'fp_viewer_lease') as functions;   -- expect 1
