-- 0005_plant_config.sql  -  the plant's own settings (warehouse names ...) live in ONE document, 'plant-config', that only host and admin accounts can read.
-- Terminals and planners can read every other document as before. Safe to run more than once.

drop policy if exists documents_read on public.documents;
create policy documents_read on public.documents for select to authenticated using (public.fp_role() in ('host', 'admin') or (public.fp_role() in ('terminal', 'planner') and key <> 'plant-config'));
