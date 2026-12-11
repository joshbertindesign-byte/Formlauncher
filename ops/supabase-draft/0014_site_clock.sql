-- 0014_site_clock.sql  -  the SERVICE holds the clock for the whole site: every page asks it for the time instead of trusting its PC's clock.
-- RE-RUNNABLE. Run AFTER 0001-0007 (needs public.sites and public.fp_site()). No plant data in this file.
-- NOT APPLIED until the person who manages the service runs it in the dashboard (SQL editor). Until then the pages simply keep using
-- each PC's own clock (nothing breaks), and they switch to the site clock by themselves the first time the function exists.
--
--   fp_now()  ->  { ms: <server time, milliseconds since 1970 UTC>, tz: <the site's time zone name> }
--
-- A page calls it a few times an hour (a few hundred bytes), works out how far its own clock is off, and from then on reads
-- "now" from the service's clock. The time zone is stored per site (default America/Chicago); pages warn when a PC is set to another zone.

alter table public.sites add column if not exists tz text not null default 'America/Chicago';

create or replace function public.fp_now() returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'ms', floor(extract(epoch from clock_timestamp()) * 1000)::bigint,
    'tz', coalesce((select tz from public.sites where id = public.fp_site()), 'America/Chicago'));
$$;
revoke all on function public.fp_now() from public, anon;
grant execute on function public.fp_now() to authenticated;

-- to change a site's time zone later:  update public.sites set tz = 'America/New_York' where id = 'main';
select public.fp_now() as test_only_run_as_a_signed_in_device;
