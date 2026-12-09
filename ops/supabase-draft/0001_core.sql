-- RE-RUNNABLE: running this file again replaces the access rules and leaves the tables and their data alone.
-- DRAFT 0001: core tables for the plant terminals. NOT APPLIED. Kept in ops/supabase-draft on purpose:
-- the project is linked to GitHub, so a file under supabase/migrations on a linked branch could run on the live database.
-- Move it there only after review. No plant data in this file.
--
-- Shape: the pages today read JSON files and append JSONL lines on the share. These tables keep that shape, so the rewrite is
-- mostly swapping the file reads/writes for table calls:
--   documents  = the JSON files (schedule, weights, customers, rack feed, config, ...)  one row per file, whole value as jsonb
--   entries    = the append-only logs (shift-data .jsonl, rack-notes .jsonl)             one row per line, never updated
--   heartbeats = what each terminal / agent reports about itself (health page)
--   operators  = badge IDs and PIN hashes (the PIN itself is never stored)

create table if not exists public.documents (
  key         text primary key,                 -- e.g. 'schedule', 'profile-weights', 'erp-feed'
  value       jsonb not null,
  updated_at  timestamptz not null default now(),
  updated_by  text
);

create table if not exists public.entries (
  id          text primary key,                 -- made by the terminal (TERM-timestamp-counter): sending it twice does nothing
  stream      text not null,                    -- 'shift', 'rack-note', ...
  term        text not null,
  kind        text,                             -- shift-start, hourly, run, run-summary, shift-end, partial, rack-claim, rack-dismiss ...
  line        text,
  shift_id    text,
  run_id      text,
  at          timestamptz not null,             -- when it happened on the terminal
  payload     jsonb not null,                   -- the whole entry exactly as the page wrote it
  received_at timestamptz not null default now()
);
create index if not exists entries_stream_at on public.entries (stream, at desc);
create index if not exists entries_shift on public.entries (shift_id);
create index if not exists entries_run on public.entries (run_id);

create table if not exists public.heartbeats (
  term        text primary key,
  at          timestamptz not null default now(),
  version     text,
  status      jsonb not null default '{}'::jsonb
);

create table if not exists public.operators (
  id          text primary key,                 -- badge number
  name        text not null,
  role        text not null default 'operator' check (role in ('operator', 'trainee', 'supervisor')),
  pin_salt    text,
  pin_hash    text,
  active      boolean not null default true
);

-- Who may do what. Each device signs in as its own user; its kind is set by an admin in app_metadata.fp_role:
--   'terminal' (floor), 'planner' (office: HR / plant manager, enters the needs and schedule), 'host' (the PC that reads the ERP), 'admin' (the hub)
create or replace function public.fp_role() returns text language sql stable as
  $$ select coalesce(auth.jwt() -> 'app_metadata' ->> 'fp_role', '') $$;

alter table public.documents  enable row level security;
alter table public.entries    enable row level security;
alter table public.heartbeats enable row level security;
alter table public.operators  enable row level security;

-- documents: every signed-in device reads; the host and admins write any document; a planner writes only the planning documents
-- (needs / schedule, goals, profile settings). Add a key to the list below to widen it.
drop policy if exists documents_read on public.documents;
create policy documents_read on public.documents for select to authenticated using (public.fp_role() in ('host', 'admin') or (public.fp_role() in ('terminal', 'planner') and key <> 'plant-config'));
drop policy if exists documents_write on public.documents;
create policy documents_write on public.documents for insert to authenticated with check (public.fp_role() in ('host', 'admin') or (public.fp_role() = 'planner' and key in ('schedule', 'goals', 'profile-settings')));
drop policy if exists documents_update on public.documents;
create policy documents_update on public.documents for update to authenticated using (public.fp_role() in ('host', 'admin') or (public.fp_role() = 'planner' and key in ('schedule', 'goals', 'profile-settings'))) with check (public.fp_role() in ('host', 'admin') or (public.fp_role() = 'planner' and key in ('schedule', 'goals', 'profile-settings')));

-- entries: append only. Terminals add, everyone signed in reads, nobody edits or deletes except admins
drop policy if exists entries_read on public.entries;
create policy entries_read on public.entries for select to authenticated using (public.fp_role() in ('terminal', 'planner', 'host', 'admin'));
drop policy if exists entries_insert on public.entries;
create policy entries_insert on public.entries for insert to authenticated with check (public.fp_role() in ('terminal', 'planner', 'host', 'admin'));
drop policy if exists entries_delete on public.entries;
create policy entries_delete on public.entries for delete to authenticated using (public.fp_role() = 'admin');

-- heartbeats: a device reports itself. Every device may read them (health notes only; an update of a device's own row also needs read access).
drop policy if exists heartbeats_read on public.heartbeats;
create policy heartbeats_read on public.heartbeats for select to authenticated using (public.fp_role() in ('terminal', 'planner', 'host', 'admin', 'scanner'));
drop policy if exists heartbeats_write on public.heartbeats;
create policy heartbeats_write on public.heartbeats for insert to authenticated with check (public.fp_role() in ('terminal', 'planner', 'host', 'admin', 'scanner'));
drop policy if exists heartbeats_update on public.heartbeats;
create policy heartbeats_update on public.heartbeats for update to authenticated using (public.fp_role() in ('terminal', 'planner', 'host', 'admin', 'scanner')) with check (public.fp_role() in ('terminal', 'planner', 'host', 'admin'));

-- operators: terminals read (badge scan and PIN check happen on the terminal); only admins change
drop policy if exists operators_read on public.operators;
create policy operators_read on public.operators for select to authenticated using (public.fp_role() in ('terminal', 'host', 'admin'));
drop policy if exists operators_admin on public.operators;
create policy operators_admin on public.operators for all to authenticated using (public.fp_role() = 'admin') with check (public.fp_role() = 'admin');
-- Table permissions. Newer projects do not hand these out automatically. A signed-in device gets only what its rules above can use
-- (the rules still decide row by row); a visitor who is not signed in gets nothing.
revoke all on public.documents, public.entries, public.heartbeats, public.operators from anon;
grant select, insert, update          on public.documents  to authenticated;
grant select, insert, delete          on public.entries    to authenticated;
grant select, insert, update          on public.heartbeats to authenticated;
grant select, insert, update, delete  on public.operators  to authenticated;
-- documents.updated_at is stamped by the database on every write, so a device can ask "anything newer than the time I hold?"
-- and get an empty answer when nothing changed. (Device clocks are never trusted for this.)
create or replace function public.fp_touch_updated_at() returns trigger language plpgsql as
  $$ begin new.updated_at := clock_timestamp(); return new; end $$;
drop trigger if exists documents_touch on public.documents;
create trigger documents_touch before insert or update on public.documents for each row execute function public.fp_touch_updated_at();
