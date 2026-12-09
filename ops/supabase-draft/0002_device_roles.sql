-- DRAFT 0002: give each device account its role. NOT APPLIED. Run by hand in the Supabase SQL editor AFTER creating the users
-- (Authentication > Users > Add user > Create new user, "Auto Confirm User" ticked). The role lives in app_metadata, which a
-- user cannot edit themselves; 0001's access rules read it.
--   terminal = floor terminal, planner = office (needs and schedule), host = the PC that reads the ERP, admin = the hub
-- Change the addresses to the ones you really created. Add or remove lines as needed.
update auth.users u
   set raw_app_meta_data = coalesce(u.raw_app_meta_data, '{}'::jsonb) || jsonb_build_object('fp_role', v.role)
  from (values
    ('terminal-1@fp-devices.example', 'terminal'),
    ('terminal-2@fp-devices.example', 'terminal'),
    ('terminal-3@fp-devices.example', 'terminal'),
    ('scanner-1@fp-devices.example',  'terminal'),
    ('planner-1@fp-devices.example',  'planner'),
    ('host-1@fp-devices.example',     'host'),
    ('hub-1@fp-devices.example',      'admin')
  ) as v(email, role)
 where u.email = v.email;

-- check: every device should show its role, and no row should show a blank role
select email, raw_app_meta_data ->> 'fp_role' as role, email_confirmed_at is not null as confirmed
  from auth.users order by email;
