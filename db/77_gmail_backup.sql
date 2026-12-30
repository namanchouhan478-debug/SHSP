-- =====================================================================
--  77  GMAIL BACKUP: every night the whole school as two locked ZIP files in the admin's own Gmail.
--  A small Google script of the admin (in his own Google account) asks the function "mail-backup" with a secret code.
--  The answer is always locked with the admin's password: the code alone never opens anything.
--  The password is kept here only to lock the files. No user role can read this table and it is not in any backup.
-- =====================================================================
create table if not exists public.mail_backups (
  school_id  uuid primary key references public.schools(id) on delete cascade,
  code_hash  text not null unique,
  zip_pass   text not null,
  admin_id   uuid not null references public.profiles(id) on delete cascade,
  admin_name text,
  made_at    timestamptz not null default now(),
  day        date,
  tries      integer not null default 0,
  last_ok    timestamptz,
  last_rows  integer,
  last_bytes integer,
  last_error text,
  error_at   timestamptz
);
alter table public.mail_backups enable row level security;
revoke all on public.mail_backups from public, anon, authenticated, tenant_fn, service_role;

-- ---------- the admin's page ----------
create or replace function public.mail_backup_info()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v public.profiles; b public.mail_backups;
begin
  v := public._backup_admin();
  select * into b from public.mail_backups where school_id = v.school_id;
  if b.school_id is null then return jsonb_build_object('on', false); end if;
  return jsonb_build_object('on', true, 'at', b.made_at, 'by', b.admin_name, 'last_ok', b.last_ok, 'rows', b.last_rows, 'bytes', b.last_bytes,
    'error', case when b.error_at > coalesce(b.last_ok, '-infinity') then b.last_error end, 'error_at', b.error_at,
    'late', coalesce(b.last_ok, b.made_at) < now() - interval '2 days');
end $$;

-- a new code each time; the old script stops
create or replace function public.mail_backup_start(p_pass text)
returns text language plpgsql volatile security definer set search_path = public as $$
declare v public.profiles; c text := replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', '');
begin
  v := public._backup_admin();
  if coalesce(p_pass, '') !~ '^[!-~]{8,60}$' then raise exception 'The password needs 8 to 60 English letters, numbers or signs, without spaces'; end if;
  insert into public.mail_backups (school_id, code_hash, zip_pass, admin_id, admin_name)
  values (v.school_id, encode(sha256(convert_to(c, 'UTF8')), 'hex'), p_pass, v.id, v.full_name)
  on conflict (school_id) do update set code_hash = excluded.code_hash, zip_pass = excluded.zip_pass, admin_id = excluded.admin_id, admin_name = excluded.admin_name,
    made_at = now(), day = null, tries = 0, last_error = null, error_at = null;
  perform public._audit('GMAIL_BACKUP_ON', 'settings', to_char(now() at time zone 'Asia/Kolkata', 'YYYY-MM-DD'), '{}'::jsonb);
  return c;
end $$;

create or replace function public.mail_backup_stop()
returns void language plpgsql volatile security definer set search_path = public as $$
declare v public.profiles;
begin
  v := public._backup_admin();
  delete from public.mail_backups where school_id = v.school_id;
  if found then perform public._audit('GMAIL_BACKUP_OFF', 'settings', to_char(now() at time zone 'Asia/Kolkata', 'YYYY-MM-DD'), '{}'::jsonb); end if;
end $$;

-- ---------- only for the function "mail-backup" (service key) ----------
-- the school of this code; from here on the request works as the admin who turned it on, only until the end of this call
create or replace function public._mail_backup_as(p_code text)
returns public.mail_backups language plpgsql volatile security definer set search_path = public as $$
declare b public.mail_backups;
begin
  if coalesce(p_code, '') !~ '^[0-9a-f]{64}$' then raise exception 'code'; end if;
  select * into b from public.mail_backups where code_hash = encode(sha256(convert_to(p_code, 'UTF8')), 'hex');
  if b.school_id is null then raise exception 'code'; end if;
  perform set_config('request.jwt.claim.sub', b.admin_id::text, true),
          set_config('request.jwt.claims', jsonb_build_object('sub', b.admin_id, 'role', 'authenticated')::text, true);
  if public.current_school_id() is distinct from b.school_id then raise exception 'admin'; end if;
  return b;
end $$;

create or replace function public.mail_backup_begin(p_code text)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare b public.mail_backups; v_today date := (now() at time zone 'Asia/Kolkata')::date; n integer;
begin
  b := public._mail_backup_as(p_code);
  update public.mail_backups set tries = case when day = v_today then tries + 1 else 1 end, day = v_today where school_id = b.school_id returning tries into n;
  if n > 40 then return jsonb_build_object('why', 'many'); end if;
  return public.backup_info() || jsonb_build_object('pass', b.zip_pass,
    'school', (select coalesce(st.school_name, s.name) from public.schools s left join public.school_settings st on st.school_id = s.id where s.id = b.school_id),
    'fees', to_regprocedure('public.fees_dues(text,integer,date,boolean)') is not null);
end $$;

create or replace function public.mail_backup_part(p_code text, p_table text, p_from integer, p_n integer)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
begin
  perform public._mail_backup_as(p_code);
  return public.backup_table(p_table, p_from, p_n);
end $$;

create or replace function public.mail_backup_dues(p_code text)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
begin
  perform public._mail_backup_as(p_code);
  return to_jsonb(public.fees_dues(null, null, null, true));
end $$;

create or replace function public.mail_backup_done(p_code text, p_rows integer, p_bytes integer, p_error text default null)
returns void language plpgsql volatile security definer set search_path = public as $$
declare b public.mail_backups;
begin
  b := public._mail_backup_as(p_code);
  if p_error is null then update public.mail_backups set last_ok = now(), last_rows = p_rows, last_bytes = p_bytes, last_error = null, error_at = null where school_id = b.school_id;
  else update public.mail_backups set last_error = left(p_error, 200), error_at = now() where school_id = b.school_id; end if;
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.mail_backup_info()', 'public.mail_backup_start(text)', 'public.mail_backup_stop()'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['public._mail_backup_as(text)', 'public.mail_backup_begin(text)', 'public.mail_backup_part(text, text, integer, integer)', 'public.mail_backup_dues(text)', 'public.mail_backup_done(text, integer, integer, text)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  revoke all on function public._mail_backup_as(text) from service_role;
  foreach f in array array['public.mail_backup_begin(text)', 'public.mail_backup_part(text, text, integer, integer)', 'public.mail_backup_dues(text)', 'public.mail_backup_done(text, integer, integer, text)'] loop
    execute format('grant execute on function %s to service_role', f);
  end loop;
end $$;
