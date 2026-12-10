-- 0010_viewer.sql  -  a read-only 'viewer' role for the phone health page (ops/phone-health). RE-RUNNABLE. Run AFTER 0001-0009.
-- NOT APPLIED. Kept in ops/supabase-draft on purpose (see 0001).
--
-- What it does: an account whose app_metadata.fp_role is 'viewer' may READ the heartbeats table and nothing else.
-- It cannot write, update or delete anything, and cannot read documents, entries, operators, racks or scanner files
-- (those policies list the roles that may read, and 'viewer' is not in any of them).
-- The site wall from 0007 still applies: the viewer sees only the heartbeats of its own site (no fp_site = 'main').
-- It does not change any existing policy: it only adds one new, separate read policy.
--
-- Creating the account (dashboard > Authentication > Users > Add user, tick auto-confirm), then in the SQL editor:
--   update auth.users set raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb) || '{"fp_role": "viewer"}'::jsonb
--    where email = '<your viewer e-mail>';
-- (add "fp_site": "<id>" to the same object for a site other than 'main'). Sign out and in again on the phone after changing it:
-- the role is read from the sign-in token.

drop policy if exists heartbeats_viewer_read on public.heartbeats;
create policy heartbeats_viewer_read on public.heartbeats for select to authenticated using (public.fp_role() = 'viewer');
-- table permission for select already exists from 0001 (grant select, insert, update on heartbeats to authenticated);
-- a viewer has no insert/update policy, so the rules still refuse any write.

select email, raw_app_meta_data ->> 'fp_role' as role, raw_app_meta_data ->> 'fp_site' as site
  from auth.users where raw_app_meta_data ->> 'fp_role' = 'viewer';
