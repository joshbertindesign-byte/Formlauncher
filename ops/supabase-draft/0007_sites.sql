-- 0007_sites.sql  -  several plants (sites) in ONE project, kept apart. RE-RUNNABLE. Run AFTER 0001-0006. No plant data in this file.
-- NOT APPLIED. Kept in ops/supabase-draft on purpose (see 0001).
--
-- How it works:
--   * Every device account carries its site in app_metadata.fp_site (set by an admin in the dashboard, next to fp_role).
--     An account WITHOUT fp_site counts as site 'main', so every account that exists today keeps working unchanged.
--   * Every data table gets a 'site' column that fills itself from the signed-in account (default public.fp_site()).
--     Existing rows become site 'main'. Pages and scripts do not have to send a site; they keep working as they are.
--   * One RESTRICTIVE policy per table says "a row is only visible/changeable when row.site = the account's site".
--     It is combined (AND) with the role rules from 0001-0006, which are left exactly as they are.
--   * Keys become (site, key) etc., so two plants can both have a 'schedule' document or a rack serial 1001.
--   * Scanner files: the bucket is shared, so a file of a site other than 'main' is stored under the name '<site>__<file>'.
--     The site id cannot contain '__', so the prefix is unambiguous. Files of 'main' keep their old names.
--
-- Adding a site (until a management app exists): insert a row in public.sites, then create its device accounts in the
-- dashboard with app_metadata {"fp_role": "...", "fp_site": "<id>"}.

create table if not exists public.sites (
  id         text primary key check (id ~ '^[a-z0-9]([a-z0-9-]{0,28}[a-z0-9])?$'),   -- short lower-case id, e.g. 'main', 'abilene'
  name       text not null,
  created_at timestamptz not null default now()
);
insert into public.sites (id, name) values ('main', 'Main plant') on conflict (id) do nothing;

create or replace function public.fp_site() returns text language sql stable as
  $$ select coalesce(nullif(auth.jwt() -> 'app_metadata' ->> 'fp_site', ''), 'main') $$;

-- the site column on every data table (existing rows become 'main')
alter table public.documents  add column if not exists site text not null default public.fp_site() references public.sites (id);
alter table public.entries    add column if not exists site text not null default public.fp_site() references public.sites (id);
alter table public.heartbeats add column if not exists site text not null default public.fp_site() references public.sites (id);
alter table public.operators  add column if not exists site text not null default public.fp_site() references public.sites (id);
alter table public.racks      add column if not exists site text not null default public.fp_site() references public.sites (id);
alter table public.scan_files add column if not exists site text not null default public.fp_site() references public.sites (id);

-- the keys include the site (done once; running the file again skips tables that already have it)
do $$
declare r record;
begin
  for r in select * from (values
      ('documents',  'site, key'),
      ('entries',    'site, id'),
      ('heartbeats', 'site, term'),
      ('operators',  'site, id'),
      ('racks',      'site, serial'),
      ('scan_files', 'site, name')) v(tbl, cols)
  loop
    if not exists (select 1 from pg_constraint c join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any (c.conkey)
                   where c.conrelid = ('public.' || r.tbl)::regclass and c.contype = 'p' and a.attname = 'site') then
      execute format('alter table public.%I drop constraint %I', r.tbl, r.tbl || '_pkey');
      execute format('alter table public.%I add primary key (%s)', r.tbl, r.cols);
    end if;
  end loop;
end $$;

-- lookups that ask "what is new for my site"
create index if not exists documents_site_updated on public.documents (site, updated_at);
create index if not exists racks_site_updated     on public.racks (site, updated_at);
create index if not exists entries_site_stream_at on public.entries (site, stream, at desc);
create index if not exists scan_files_site_seq    on public.scan_files (site, seq);

-- the site wall: restrictive policies are ANDed with every role policy already there
do $$
declare t text;
begin
  foreach t in array array['documents', 'entries', 'heartbeats', 'operators', 'racks', 'scan_files'] loop
    execute format('drop policy if exists site_wall on public.%I', t);
    execute format('create policy site_wall on public.%I as restrictive for all to authenticated using (site = public.fp_site()) with check (site = public.fp_site())', t);
  end loop;
end $$;

-- the sites list: a device may read only its own site's row; nobody changes it through the API (admin does it in the dashboard)
alter table public.sites enable row level security;
drop policy if exists sites_read on public.sites;
create policy sites_read on public.sites for select to authenticated using (id = public.fp_site());
grant select on public.sites to authenticated;

-- scanner bucket wall (storage.objects is shared by every bucket, so other buckets are left alone).
-- The helper runs as its owner so it can see ALL sites' ids, which a device's own read rule on public.sites hides.
create or replace function public.fp_scan_name_ok(obj_name text) returns boolean language sql stable security definer set search_path = public as
  $$ select case when public.fp_site() = 'main'
       then not exists (select 1 from public.sites s where s.id <> 'main' and starts_with(obj_name, s.id || '__'))
       else starts_with(obj_name, public.fp_site() || '__') end $$;
grant execute on function public.fp_scan_name_ok(text) to authenticated;
drop policy if exists scanner_site_wall on storage.objects;
create policy scanner_site_wall on storage.objects as restrictive for all to authenticated
  using (bucket_id <> 'scanner' or public.fp_scan_name_ok(name))
  with check (bucket_id <> 'scanner' or public.fp_scan_name_ok(name));