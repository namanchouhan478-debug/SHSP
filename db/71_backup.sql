-- Backup by the admin: every table of this school, read page by page.
-- Never given: secret keys, the machine code, parents' PINs and logged-in parent phones, app error reports.
create or replace function public._backup_admin()
returns public.profiles language plpgsql stable security definer set search_path = public as $$
declare v public.profiles;
begin
  select * into v from public.profiles where id = auth.uid() and is_active;
  if v.id is null or v.role::text <> 'admin' or public.current_school_id() is null then
    raise exception 'Only the admin can take a backup' using errcode = '42501';
  end if;
  return v;
end $$;

-- the tables that belong to a school, without the secret ones
create or replace function public._backup_list()
returns table (t text, pk text) language sql stable security definer set search_path = public as $$
  select c.relname::text,
         coalesce((select string_agg(quote_ident(a.attname), ', ' order by array_position(i.indkey::int2[], a.attnum))
                     from pg_index i join pg_attribute a on a.attrelid = c.oid and a.attnum = any(i.indkey)
                    where i.indrelid = c.oid and i.indisprimary), 'ctid')
    from pg_class c
   where c.relnamespace = 'public'::regnamespace and c.relkind = 'r'
     and exists (select 1 from pg_attribute a where a.attrelid = c.oid and a.attname = 'school_id' and not a.attisdropped)
     and has_table_privilege(c.oid, 'select')
     and c.relname not in ('fp_machines', 'fp_commands', 'parent_pins', 'parent_devices', 'client_errors', 'app_secrets', 'app_config')
   order by 1
$$;

create or replace function public.backup_info()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v public.profiles; me uuid := public.current_school_id(); r record; n bigint; v_t jsonb := '[]'; v_last jsonb;
begin
  v := public._backup_admin();
  for r in select * from public._backup_list() loop
    execute format('select count(*) from public.%I where school_id = $1', r.t) into n using me;
    v_t := v_t || jsonb_build_object('t', r.t, 'n', n);
  end loop;
  select jsonb_build_object('at', a.created_at, 'by', a.user_name, 'rows', a.details->'rows') into v_last
    from public.audit_logs a where a.school_id = me and a.action = 'BACKUP_TAKEN' order by a.id desc limit 1;
  return jsonb_build_object('at', now(), 'tables', v_t, 'last', v_last);
end $$;

create or replace function public.backup_table(p_table text, p_from integer default 0, p_n integer default 1000)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v public.profiles; me uuid := public.current_school_id(); r record; v_rows jsonb; n bigint;
begin
  v := public._backup_admin();
  select * into r from public._backup_list() where t = p_table;
  if not found then raise exception 'This list is not in the backup'; end if;
  execute format('select coalesce(jsonb_agg(to_jsonb(q)), ''[]''::jsonb) from (select * from public.%I where school_id = $1 order by %s offset $2 limit $3) q', r.t, r.pk)
    into v_rows using me, greatest(coalesce(p_from, 0), 0), least(greatest(coalesce(p_n, 1000), 1), 2000);
  execute format('select count(*) from public.%I where school_id = $1', r.t) into n using me;
  return jsonb_build_object('rows', v_rows, 'n', n);
end $$;

create or replace function public.backup_done(p_rows integer, p_tables integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.profiles;
begin
  v := public._backup_admin();
  perform public._audit('BACKUP_TAKEN', 'settings', to_char(now() at time zone 'Asia/Kolkata', 'YYYY-MM-DD'), jsonb_build_object('rows', p_rows, 'tables', p_tables));
  return jsonb_build_object('at', now(), 'by', v.full_name, 'rows', p_rows);
end $$;

do $$
declare f text;
begin
  foreach f in array array['public._backup_admin()', 'public._backup_list()', 'public.backup_info()', 'public.backup_table(text, integer, integer)', 'public.backup_done(integer, integer)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to tenant_fn', f);
    if f not like 'public.\_%' then execute format('grant execute on function %s to authenticated', f); end if;
  end loop;
end $$;
