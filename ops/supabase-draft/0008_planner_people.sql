-- 0008_planner_people.sql  -  the planner account (office: HR / plant manager) may also save the PEOPLE list ('operators') and the SHIFT/LINE settings ('config').
-- RE-RUNNABLE. Run AFTER 0001-0007. Needed for the "Site setup" page on a planner PC; the hub (admin) can already save them. No plant data in this file.
-- Added as extra permissive policies, so the rules from 0001-0006 stay as they are; the site wall from 0007 still applies on top.
drop policy if exists documents_planner_setup_insert on public.documents;
create policy documents_planner_setup_insert on public.documents for insert to authenticated
  with check (public.fp_role() = 'planner' and key in ('operators', 'config'));
drop policy if exists documents_planner_setup_update on public.documents;
create policy documents_planner_setup_update on public.documents for update to authenticated
  using (public.fp_role() = 'planner' and key in ('operators', 'config'))
  with check (public.fp_role() = 'planner' and key in ('operators', 'config'));
