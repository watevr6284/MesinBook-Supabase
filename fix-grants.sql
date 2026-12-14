-- Jalankan SEKALI di SQL Editor project Supabase bro.
-- Memperbaiki error: permission denied for table users (role service_role / authenticated)
grant usage on schema public to service_role, authenticated, anon;
grant all on all tables in schema public to service_role;
grant all on all sequences in schema public to service_role;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant select on public.usernames to anon;
alter default privileges in schema public grant all on tables to service_role;
alter default privileges in schema public grant select, insert, update, delete on tables to authenticated;
