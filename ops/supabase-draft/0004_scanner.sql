-- 0004_scanner.sql  -  scanner files for the hub (pictures + CSVs that ScanQC reads). Safe to run more than once.
-- Files live in a PRIVATE storage bucket 'scanner'; the table scan_files is the cheap "what is new?" list the hub asks.
-- Only the host / admin accounts can write or read them; terminals and planners see nothing.

insert into storage.buckets (id, name, public) values ('scanner', 'scanner', false) on conflict (id) do nothing;

create sequence if not exists public.scan_files_seq;
create table if not exists public.scan_files (
  name text primary key,                                   -- the file's real name as the scanner copy wrote it
  path text not null,                                      -- its key in the bucket (safe characters only)
  size bigint not null,
  seq bigint not null default nextval('public.scan_files_seq'),   -- strictly increasing: the hub's cursor
  received_at timestamptz not null default now()
);
create index if not exists scan_files_seq_idx on public.scan_files (seq);

create or replace function public.fp_scan_files_bump() returns trigger language plpgsql as $$
begin new.seq := nextval('public.scan_files_seq'); new.received_at := now(); return new; end $$;
drop trigger if exists scan_files_bump on public.scan_files;
create trigger scan_files_bump before update on public.scan_files for each row execute function public.fp_scan_files_bump();

alter table public.scan_files enable row level security;
drop policy if exists scan_files_read on public.scan_files;
create policy scan_files_read on public.scan_files for select to authenticated using (public.fp_role() in ('host', 'admin', 'scanner'));
drop policy if exists scan_files_insert on public.scan_files;
create policy scan_files_insert on public.scan_files for insert to authenticated with check (public.fp_role() in ('host', 'admin', 'scanner'));
drop policy if exists scan_files_update on public.scan_files;
create policy scan_files_update on public.scan_files for update to authenticated using (public.fp_role() in ('host', 'admin', 'scanner')) with check (public.fp_role() in ('host', 'admin', 'scanner'));

revoke all on public.scan_files from anon;
grant select, insert, update on public.scan_files to authenticated;
grant usage, select on sequence public.scan_files_seq to authenticated;

-- the bucket: host/admin may add, replace and read files in it; nobody else
drop policy if exists scanner_read on storage.objects;
create policy scanner_read on storage.objects for select to authenticated using (bucket_id = 'scanner' and public.fp_role() in ('host', 'admin', 'scanner'));
drop policy if exists scanner_insert on storage.objects;
create policy scanner_insert on storage.objects for insert to authenticated with check (bucket_id = 'scanner' and public.fp_role() in ('host', 'admin', 'scanner'));
drop policy if exists scanner_update on storage.objects;
create policy scanner_update on storage.objects for update to authenticated using (bucket_id = 'scanner' and public.fp_role() in ('host', 'admin', 'scanner')) with check (bucket_id = 'scanner' and public.fp_role() in ('host', 'admin', 'scanner'));
