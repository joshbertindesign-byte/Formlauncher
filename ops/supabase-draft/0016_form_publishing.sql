-- RE-RUNNABLE. DRAFT 0016: lets the form editor publish. NOT APPLIED. The owner runs it in the SQL editor; nothing applies it automatically.
-- A published form is one row in public.documents with the key 'form:<form id>' (for example 'form:shift-sheet'). No table is created or changed:
-- forms never create SQL tables, and what a form saves still goes into public.entries as before (the rule entries_insert already lets a
-- terminal add entries to any stream, so no change is needed there).
--
-- What this adds: planner and admin accounts may write documents whose key starts with 'form:'. (Host and admin could already write any document.)
-- Everyone signed in could already read them (documents_read), so terminals pick a published form up on their normal document refresh.
-- The site wall from 0007 still applies on top of this: an account only ever sees and changes its own site's rows.
-- Undo: drop policy documents_forms_insert on public.documents; drop policy documents_forms_update on public.documents;

drop policy if exists documents_forms_insert on public.documents;
create policy documents_forms_insert on public.documents for insert to authenticated
  with check (public.fp_role() in ('planner', 'admin') and key like 'form:%');
drop policy if exists documents_forms_update on public.documents;
create policy documents_forms_update on public.documents for update to authenticated
  using (public.fp_role() in ('planner', 'admin') and key like 'form:%')
  with check (public.fp_role() in ('planner', 'admin') and key like 'form:%');
