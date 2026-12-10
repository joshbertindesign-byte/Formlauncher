-- 0012_viewer_read.sql  -  read-only views of goals, schedule, racks, shift entries and users for the phone page. RE-RUNNABLE.
-- Run AFTER 0010_viewer.sql (and 0011). NOT APPLIED. Kept in ops/supabase-draft on purpose (see 0001).
--
-- The 'viewer' role (0010) may READ, never write. This file adds read access to:
--   * a fixed LIST of documents (goals, schedule, the tracker screens, ws-catalogue, erp-feed-meta, last-week-report)
--       NOT the 'operators' document (it holds the PIN salts and hashes), NOT 'plant-config', NOT anything not on the list.
--       To show another document on the phone, add its key to the list below and run this file again.
--   * the racks table (rack details)
--   * the entries table (shift starts, hourly counts, runs, rack notes: the "line status" history)
--   * the user list, but ONLY through fp_viewer_users(): badge id, name, role and whether a PIN is set. PIN salts and hashes are never returned.
-- Each of these is a separate, new read policy; no existing policy is changed. The site wall (0007) still applies to the viewer
-- (it sees only its own site; without 0007 it sees everything, as the other roles do). Nothing here lets the viewer write.
-- Risk to know: a phone that is signed in can read all of the above. If a phone is lost, disable the viewer user in the dashboard
-- (Authentication > Users) and its access ends at once (a signed-in session expires within the hour).

drop policy if exists documents_viewer_read on public.documents;
create policy documents_viewer_read on public.documents for select to authenticated
  using (public.fp_role() = 'viewer' and key in ('goals', 'schedule', 'tracker-goals', 'tracker-schedule', 'tracker-pulse', 'ws-catalogue', 'erp-feed-meta', 'last-week-report'));

drop policy if exists racks_viewer_read on public.racks;
create policy racks_viewer_read on public.racks for select to authenticated using (public.fp_role() = 'viewer');

drop policy if exists entries_viewer_read on public.entries;
create policy entries_viewer_read on public.entries for select to authenticated using (public.fp_role() = 'viewer');

-- users without any PIN data. The platform keeps its users in the document 'operators' ({"operators": {"<badge>": {name, role, pin}}}).
-- The function whitelists name and role (and says only whether a PIN is set); the pin object itself is never returned.
create or replace function public.fp_viewer_users() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare w text := ''; doc jsonb; res jsonb;
begin
  if public.fp_role() not in ('viewer', 'host', 'admin') then
    raise exception 'not allowed' using errcode = '42501';
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'documents' and column_name = 'site') then
    w := ' and site = ' || quote_literal(public.fp_site());
  end if;
  execute format('select value from public.documents where key = %L %s', 'operators', w) into doc;
  select coalesce(jsonb_agg(jsonb_build_object('id', e.key, 'name', e.value ->> 'name', 'role', e.value ->> 'role', 'hasPin', (e.value ? 'pin')) order by e.value ->> 'name'), '[]'::jsonb)
    into res from jsonb_each(coalesce(doc -> 'operators', '{}'::jsonb)) e;
  return res;
end $$;
revoke all on function public.fp_viewer_users() from public, anon;
grant execute on function public.fp_viewer_users() to authenticated;

select 'ok' as result, (select count(*) from pg_policies where policyname like '%viewer%') as viewer_policies;
