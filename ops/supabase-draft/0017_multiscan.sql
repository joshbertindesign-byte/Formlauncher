-- 0017_multiscan.sql  -  Multiscan reads its library and people list from the server, and sends its readings to it. RE-RUNNABLE.
-- Run AFTER 0004, 0006 and 0007 (and 0012 if you use it). Nothing existing is changed; this only adds.
--
--   * READ  the document 'multiscan-library' (the host publisher sends it, key added to Publish-Docs.ps1). The scanner account could read
--           no documents before (0006); it may now read this ONE key. Terminals, planners, host and admin already read documents (0001 / 0005).
--   * READ  the people list through fp_multiscan_people(): badge id -> name, the shifts and the active lines. PIN salts and hashes are never
--           returned (same idea as fp_viewer_users in 0012), and the 'operators' document itself stays unreadable to the scanner account.
--   * WRITE the readings: the scanner account already may add files to the 'scanner' bucket and rows to scan_files (0006), which is how
--           Multiscan's reading files travel. Nothing to add for that.
-- Not for line terminals / Goal Tracker or Schedule displays: they have no Multiscan step, and nothing here is granted to the viewer account.

drop policy if exists documents_scanner_read on public.documents;
create policy documents_scanner_read on public.documents for select to authenticated
  using (public.fp_role() = 'scanner' and key = 'multiscan-library');

create or replace function public.fp_multiscan_people() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare w text := ''; ops jsonb; cfg jsonb; res jsonb;
begin
  if public.fp_role() not in ('scanner', 'planner', 'host', 'admin') then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'documents' and column_name = 'site') then
    w := ' and site = ' || quote_literal(public.fp_site());
  end if;
  execute format('select value from public.documents where key = %L %s', 'operators', w) into ops;
  execute format('select value from public.documents where key = %L %s', 'config', w) into cfg;
  select jsonb_build_object(
    'operators', coalesce((select jsonb_object_agg(e.key, e.value ->> 'name') from jsonb_each(coalesce(ops -> 'operators', '{}'::jsonb)) e), '{}'::jsonb),
    'shifts', coalesce((select jsonb_agg(jsonb_build_object('name', s ->> 'name', 'start', s ->> 'start', 'end', s ->> 'end')) from jsonb_array_elements(coalesce(cfg -> 'shifts', '[]'::jsonb)) s), '[]'::jsonb),
    'lines', coalesce(cfg -> 'activeLines', '[]'::jsonb)) into res;
  return res;
end $$;
revoke all on function public.fp_multiscan_people() from public, anon;
grant execute on function public.fp_multiscan_people() to authenticated;

select 'ok' as result, (select count(*) from pg_policies where policyname = 'documents_scanner_read') as scanner_read_policy;
