-- 61  MONTHLY PROGRESS: the admin switches "I am the class teacher" (attendance typed by a teacher) on or off for the teacher login.
--     Off (the start) = as in 59: attendance comes only from daily attendance, or from the office / admin.
alter table public.school_settings add column if not exists monthly_ct boolean not null default false;

create or replace function public.set_monthly_ct(p_on boolean)
returns boolean language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from public.profiles where id = auth.uid() and is_active) or public.my_role() is distinct from 'admin' then
    raise exception 'Only the admin can change this' using errcode = '42501';
  end if;
  update public.school_settings set monthly_ct = coalesce(p_on, false) where school_id = public.current_school_id();
  perform public._audit('MONTHLY_CLASS_TEACHER', 'settings', case when p_on then 'on' else 'off' end, '{}'::jsonb);
  return coalesce(p_on, false);
end $$;
alter function public.set_monthly_ct(boolean) owner to tenant_fn;
revoke all on function public.set_monthly_ct(boolean) from public, anon;
grant execute on function public.set_monthly_ct(boolean) to authenticated;

do $patch$
declare p record; d text := pg_get_functiondef('public.save_monthly_progress(date,integer,jsonb,text,text,boolean)'::regprocedure);
begin
  if position('v_att_ok' in d) > 0 then return; end if;
  for p in select * from (values
    ('v_att_off boolean := false;', 'v_att_off boolean := false; v_att_ok boolean := true;'),
    (E'  v_month := date_trunc(''month'', p_month)::date;\n', E'  if v_me.role = ''teacher'' then v_att_ok := coalesce((select monthly_ct from public.school_settings where school_id = public.current_school_id() limit 1), false); end if;\n  v_month := date_trunc(''month'', p_month)::date;\n'),
    ('case when v_att and v_me.role <> ''teacher'' then', 'case when v_att and v_att_ok then'),
    ('if v_att and v_me.role = ''teacher'' and nullif', 'if v_att and not v_att_ok and nullif')
  ) x(a, b) loop
    if length(d) - length(replace(d, p.a, '')) <> length(p.a) then raise exception 'does not fit: %', p.a; end if;
    d := replace(d, p.a, p.b);
  end loop;
  execute d;
end $patch$;
