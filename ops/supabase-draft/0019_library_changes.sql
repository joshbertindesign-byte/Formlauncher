-- 0019_library_changes.sql  -  People (not PCs) may record changes to the library. First use: "checked on the floor". RE-RUNNABLE.
-- Run AFTER 0001 and 0007. Nothing existing is changed; this only adds one table and its rules.
--
-- Until now every sign-in was a PC (role terminal, planner, host, admin, scanner, viewer). A library standard must not be changeable by
-- whoever happens to sit at a PC, so this adds a PERSON sign-in with the one role 'editor':
--   * a person account is an ordinary auth user whose address is  <name>@fp-people.example  (no real mailbox is needed);
--   * its app_metadata carries  fp_role = 'editor'  and  fp_name = the person's name as it should appear on a sheet.
-- An editor account can do exactly one thing: ADD a row to library_changes. It reads no documents and no entries.
-- The name, the account and the time on a row are filled in by the database from the sign-in; a page cannot choose them.
-- Rows are never changed or deleted: the newest row for a record and kind is the one in force (so a check can be taken back
-- by adding a row with checked = false), and the older rows are the history of who said what, when.
--
-- TO MAKE A PERSON AN EDITOR (the owner does this; the password is typed only in the dashboard):
--   1. Supabase dashboard > Authentication > Users > Add user > Create new user:
--        email  first.last@fp-people.example      password  (give it to that person)      tick "Auto Confirm User"
--   2. Then run, with the address and the name changed:
--        update auth.users set raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb)
--               || jsonb_build_object('fp_role', 'editor', 'fp_name', 'First Last', 'fp_site', 'main')
--         where email = 'first.last@fp-people.example';
-- TO TAKE THE RIGHT AWAY: delete that user in the dashboard (their past rows stay, with their name).

create table if not exists public.library_changes (
  id       bigint generated always as identity primary key,
  site     text not null default public.fp_site() references public.sites (id),
  record   text not null check (record ~ '^(PKG-|GL-|PL-)[A-Za-z0-9._() -]{1,60}$'),      -- the sheet it is about
  kind     text not null check (kind in ('floor-check')),
  value    jsonb not null default '{}'::jsonb check (pg_column_size(value) < 4000),       -- floor-check: { "checked": true|false, "note": "..." }
  by_user  uuid not null default auth.uid(),
  by_name  text not null default coalesce(auth.jwt() -> 'app_metadata' ->> 'fp_name', '') check (by_name <> ''),
  at       timestamptz not null default now()
);
create index if not exists library_changes_latest on public.library_changes (site, kind, record, at desc);
alter table public.library_changes enable row level security;

drop policy if exists library_changes_read on public.library_changes;
create policy library_changes_read on public.library_changes for select to authenticated
  using (public.fp_role() in ('terminal', 'planner', 'host', 'admin', 'editor'));
drop policy if exists library_changes_add on public.library_changes;
create policy library_changes_add on public.library_changes for insert to authenticated
  with check (public.fp_role() = 'editor' and by_user = auth.uid());
drop policy if exists site_wall on public.library_changes;
create policy site_wall on public.library_changes as restrictive for all to authenticated
  using (site = public.fp_site()) with check (site = public.fp_site());

revoke all on public.library_changes from anon, authenticated;
grant select on public.library_changes to authenticated;
grant insert (record, kind, value) on public.library_changes to authenticated;   -- only these three can be sent; the rest are the defaults above

-- check: the table and its three rules
select policyname, cmd from pg_policies where schemaname = 'public' and tablename = 'library_changes' order by policyname;
