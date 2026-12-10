-- 0009_host_lease.sql  -  ONE main host per site, plus optional BACKUP hosts that take over when the main host goes quiet.
-- RE-RUNNABLE. Run AFTER 0001-0007 (needs public.sites, public.fp_site() and public.fp_role()). No plant data in this file.
-- NOT APPLIED until the person who manages the service runs it in the dashboard (SQL editor). Until then the programs simply skip the lease:
-- a PC that is the host keeps working exactly as before, and a backup host stays asleep (it never takes over without this).
--
-- The rules (all times are the DATABASE clock, never a PC's clock):
--   * The first PC that registers as host for a site becomes its MAIN host. A second PC that tries to register as host is refused ("the newer host cannot");
--     it must be set up as a BACKUP host instead. The same PC registering again (after a reinstall) is accepted: the PC is known by its computer name.
--   * The main host's publisher reports in every 30 seconds (fp_host_beat). Every report also takes the lease back if a backup had it.
--   * A backup host asks every 20 seconds (fp_host_standby). When the main host (or the backup that holds the lease) has been silent for 5 minutes,
--     the first backup to ask takes the lease and starts the host work. It keeps asking; the second the main host reports in again the lease goes back
--     and the backup sees it on its next question (within 20 seconds) and stops.
--   * A PC cannot change the lease any other way. An admin can clear the main host (fp_host_release) so another PC can register in its place.

create table if not exists public.host_lease (
  site           text primary key default public.fp_site() references public.sites (id),
  primary_holder text not null,                           -- the main host: its computer name
  primary_since  timestamptz not null default now(),
  primary_beat   timestamptz not null default now(),      -- when the main host last reported in
  active_holder  text not null,                           -- who does the host work now: the main host, or the backup that took over
  active_since   timestamptz not null default now(),
  active_beat    timestamptz not null default now()       -- when the holder last reported in
);
alter table public.host_lease enable row level security;
drop policy if exists host_lease_read on public.host_lease;
create policy host_lease_read on public.host_lease for select to authenticated using (public.fp_role() in ('host', 'admin'));
drop policy if exists site_wall on public.host_lease;
create policy site_wall on public.host_lease as restrictive for all to authenticated using (site = public.fp_site()) with check (site = public.fp_site());
revoke all on public.host_lease from anon, authenticated;
grant select on public.host_lease to authenticated;       -- reading only; every change goes through the functions below

-- a PC says "I am a host". Answers: primary | taken (somebody else is the main host) | denied
create or replace function public.fp_host_register(p_holder text) returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.host_lease; s text := public.fp_site();
begin
  if public.fp_role() not in ('host', 'admin') or coalesce(btrim(p_holder), '') = '' then return jsonb_build_object('result', 'denied'); end if;
  select * into r from public.host_lease where site = s for update;
  if not found then
    insert into public.host_lease (site, primary_holder, active_holder) values (s, btrim(p_holder), btrim(p_holder)) on conflict (site) do nothing;
    select * into r from public.host_lease where site = s;
  end if;
  if r.primary_holder = btrim(p_holder) then return jsonb_build_object('result', 'primary'); end if;
  return jsonb_build_object('result', 'taken', 'primary', r.primary_holder, 'since', r.primary_since);
end $$;

-- the main host reports in (and takes the lease back from a backup). Answers: ok | not-primary | denied
create or replace function public.fp_host_beat(p_holder text) returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.host_lease; s text := public.fp_site();
begin
  if public.fp_role() not in ('host', 'admin') then return jsonb_build_object('result', 'denied'); end if;
  update public.host_lease
     set primary_beat = now(),
         active_since = case when active_holder <> primary_holder then now() else active_since end,
         active_holder = primary_holder,
         active_beat = now()
   where site = s and primary_holder = btrim(p_holder)
   returning * into r;
  if not found then return jsonb_build_object('result', 'not-primary'); end if;
  return jsonb_build_object('result', 'ok', 'active', r.active_holder);
end $$;

-- a backup host asks "may I do the host work?". p_gap = seconds of silence that count as "the host is gone" (default 300 = 5 minutes).
-- Answers: active (you hold it) | took (you just took it) | waiting (somebody else holds it and is alive) | no-host | is-primary | denied
create or replace function public.fp_host_standby(p_holder text, p_gap integer default 300) returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.host_lease; s text := public.fp_site(); gap integer := greatest(60, least(coalesce(p_gap, 300), 3600)); who text := btrim(p_holder); silent numeric;
begin
  if public.fp_role() not in ('host', 'admin') or coalesce(who, '') = '' then return jsonb_build_object('result', 'denied'); end if;
  select * into r from public.host_lease where site = s for update;
  if not found then return jsonb_build_object('result', 'no-host'); end if;
  if r.primary_holder = who then return jsonb_build_object('result', 'is-primary'); end if;
  if r.active_holder = who then
    update public.host_lease set active_beat = now() where site = s;
    return jsonb_build_object('result', 'active');
  end if;
  silent := extract(epoch from (now() - r.active_beat));
  if silent > gap then
    update public.host_lease set active_holder = who, active_since = now(), active_beat = now() where site = s;
    return jsonb_build_object('result', 'took', 'from', r.active_holder, 'silentSeconds', round(silent));
  end if;
  return jsonb_build_object('result', 'waiting', 'active', r.active_holder, 'silentSeconds', round(silent));
end $$;

-- what the lease looks like now (for the Config window and the health page)
create or replace function public.fp_host_state() returns jsonb language plpgsql stable security definer set search_path = public as $$
declare r public.host_lease; s text := public.fp_site();
begin
  if public.fp_role() not in ('host', 'admin') then return jsonb_build_object('result', 'denied'); end if;
  select * into r from public.host_lease where site = s;
  if not found then return jsonb_build_object('result', 'no-host'); end if;
  return jsonb_build_object('result', 'ok', 'primary', r.primary_holder, 'active', r.active_holder,
    'primarySilentSeconds', round(extract(epoch from (now() - r.primary_beat))), 'activeSilentSeconds', round(extract(epoch from (now() - r.active_beat))),
    'activeSince', r.active_since, 'primarySince', r.primary_since);
end $$;

-- ADMIN ONLY: forget the main host (for example its PC is gone for good) so another PC can register as the main host.
create or replace function public.fp_host_release() returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if public.fp_role() <> 'admin' then return jsonb_build_object('result', 'denied'); end if;
  delete from public.host_lease where site = public.fp_site();
  return jsonb_build_object('result', 'released');
end $$;

revoke all on function public.fp_host_register(text), public.fp_host_beat(text), public.fp_host_standby(text, integer), public.fp_host_state(), public.fp_host_release() from public, anon;
grant execute on function public.fp_host_register(text), public.fp_host_beat(text), public.fp_host_standby(text, integer), public.fp_host_state(), public.fp_host_release() to authenticated;

-- check (read-only): the table and the five functions exist
select (select count(*) from information_schema.tables where table_schema = 'public' and table_name = 'host_lease') as lease_table,
       (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname like 'fp_host_%') as lease_functions;   -- expect 1 and 5
