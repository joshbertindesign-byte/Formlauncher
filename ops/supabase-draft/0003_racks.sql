-- DRAFT 0003: one row per rack (replaces publishing the whole rack feed / rack ledger as two big documents).
-- RE-RUNNABLE. Run AFTER 0001_core.sql (it uses public.fp_role() and public.fp_touch_updated_at() from there). No plant data in this file.
-- The host sends only racks that are new or changed (~0.3 KB each); devices ask only for rows changed since their last check.
create table if not exists public.racks (
  serial        text primary key,
  number        text,
  length        text,
  colour        text,
  pieces        integer,
  at            text,                       -- as the ERP feed writes it (local time, no zone), so pages compare it the way they do today
  location      text,
  tab           text,
  counted       boolean not null default false,
  doomed        boolean not null default false,
  doom_reason   text,
  line          text,
  ws            text,
  ws_status     text,
  reprint_of    text,
  reprint_state text,
  scanned       text,
  updated_at    timestamptz not null default clock_timestamp()
);
create index if not exists racks_updated on public.racks (updated_at);
create index if not exists racks_at on public.racks (at);
drop trigger if exists racks_touch on public.racks;
create trigger racks_touch before insert or update on public.racks for each row execute function public.fp_touch_updated_at();

alter table public.racks enable row level security;
drop policy if exists racks_read on public.racks;
create policy racks_read on public.racks for select to authenticated using (public.fp_role() in ('terminal', 'planner', 'host', 'admin'));
drop policy if exists racks_insert on public.racks;
create policy racks_insert on public.racks for insert to authenticated with check (public.fp_role() in ('host', 'admin'));
drop policy if exists racks_update on public.racks;
create policy racks_update on public.racks for update to authenticated using (public.fp_role() in ('host', 'admin')) with check (public.fp_role() in ('host', 'admin'));
drop policy if exists racks_delete on public.racks;
create policy racks_delete on public.racks for delete to authenticated using (public.fp_role() in ('host', 'admin'));
revoke all on public.racks from anon;
grant select, insert, update, delete on public.racks to authenticated;
