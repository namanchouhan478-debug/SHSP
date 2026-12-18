-- 45_wa_service_grant.sql
-- The "whatsapp" edge function reads the caller's school (id, code, status,
-- features, wa_session) and saves the school's new OpenWA session id after a
-- QR link. Its server-only client (service_role) had no rights on
-- public.schools, so it never found the school and could not make a session.
-- Only these columns are granted; nothing else changes.
grant select (id, code, status, features, wa_session) on public.schools to service_role;
grant update (wa_session, updated_at) on public.schools to service_role;
