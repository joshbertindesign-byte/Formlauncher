-- DRAFT 0002: give a device account its role. NOT APPLIED. Run by hand in the Supabase SQL editor AFTER creating the user
-- (Authentication > Users > Add user, with "Auto Confirm User" ticked). The role lives in app_metadata, which a user cannot edit
-- themselves, and 0001's access rules read it. Replace the address with the device's own sign-in address.
--   fp_role: 'terminal' (floor), 'planner' (office: needs and schedule), 'host' (the PC that reads the ERP), 'admin' (the hub)
update auth.users
   set raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb) || '{"fp_role":"terminal"}'::jsonb
 where email = 'terminal-1@example.invalid';
-- check
select email, raw_app_meta_data ->> 'fp_role' as role from auth.users order by email;
