-- 0015_release_policy.sql  -  lets EVERY kind of PC read the rollout setting (the shared document 'release-policy').
-- RE-RUNNABLE. Run AFTER 0001-0007. No plant data in this file.
-- NOT APPLIED until the person who manages the service runs it in the dashboard (SQL editor). Until then the rollout still works for
-- terminals, planners, hosts and hubs (they could already read documents); only SCANNER PCs cannot see it, so they keep updating by the
-- old rule (the newest published release, at night) and ignore the hold switch.
--
-- The document 'release-policy' is written by the Config window on a host or hub PC (those accounts can already write documents):
--   { "version": "0.1.40", "sha256": "<64 hex>", "atMs": <when approved, server time>, "hold": false,
--     "only": ["pc-name", ...] (empty = every PC), "notBeforeMs": null, "window": { "from": "22:00", "to": "05:00" } (null = any time), "by": "<who>" }
-- A PC installs ONLY the version named there (never a newer one), after checking the file's SHA-256 against this document.
--
-- NOTE: if another change has already used the number 0015, rename this file to the next free number; nothing in it depends on its number.

drop policy if exists documents_release_policy_read on public.documents;
create policy documents_release_policy_read on public.documents for select to authenticated
  using (key = 'release-policy' and public.fp_role() in ('scanner'));
