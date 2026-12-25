-- 57  TEACHER REMINDER on holidays and Sundays too (each can be switched on): only marks and monthly progress that are left,
--     only to those who have work left, once that day (at the first time). Complaints are not asked for on such a day.
alter table public.teacher_reminder_settings add column if not exists holidays boolean not null default false, add column if not exists sundays boolean not null default false;

create or replace function public._school_off(p_school uuid, p_date date)
returns boolean language sql stable security definer set search_path = public as $$
  select extract(dow from p_date) = 0 or exists (select 1 from public.attendance_holidays h where h.school_id = p_school and h.date = p_date)
$$;
revoke all on function public._school_off(uuid, date) from public, anon, authenticated;
grant execute on function public._school_off(uuid, date) to tenant_fn;

do $patch$
declare p record; d text;
begin
  for p in select * from (values
    ('_teacher_reminder_rows(uuid,date)', 'v_left boolean; v_none boolean;', 'v_left boolean; v_none boolean; v_off boolean := public._school_off(p_school, p_date);'),
    ('_teacher_reminder_rows(uuid,date)', 's.progress := true; end if;', E's.progress := true; end if;\n  if v_off then s.complaints := false; end if;'),
    ('_teacher_reminder_rows(uuid,date)', 'case when v_left then ''कृपया', 'case when v_left and v_off then ''आज छुट्टी है, समय मिलने पर बाकी काम SHSP ऐप में ज़रूर भर दें। 🙏'' when v_left then ''कृपया'),
    ('teacher_reminders()', '''enabled'', coalesce(s.enabled, false),', '''enabled'', coalesce(s.enabled, false), ''holidays'', coalesce(s.holidays, false), ''sundays'', coalesce(s.sundays, false), ''off_today'', public._school_off(me, d),'),
    ('teacher_reminder_save(jsonb)', 'marks, progress, updated_by)', 'marks, progress, holidays, sundays, updated_by)'),
    ('teacher_reminder_save(jsonb)', 'coalesce((p->>''progress'')::boolean, false), v.full_name)', 'coalesce((p->>''progress'')::boolean, false), coalesce((p->>''holidays'')::boolean, false), coalesce((p->>''sundays'')::boolean, false), v.full_name)'),
    ('teacher_reminder_save(jsonb)', 'progress = excluded.progress, updated_by', 'progress = excluded.progress, holidays = excluded.holidays, sundays = excluded.sundays, updated_by')
  ) x(f, a, b) loop
    d := pg_get_functiondef(('public.' || p.f)::regprocedure);
    if position(p.b in d) > 0 then continue; end if;
    if length(d) - length(replace(d, p.a, '')) <> length(p.a) then raise exception 'patch % does not fit: %', p.f, p.a; end if;
    execute replace(d, p.a, p.b);
  end loop;
end $patch$;

create or replace function public.teacher_reminders_due(p_limit integer default 6)
returns table (school_id uuid, teacher_id integer, phone text, body text, day date) language sql stable security definer set search_path = public as $$
  with n as (select (now() at time zone 'Asia/Kolkata') t),
  s0 as (select x.school_id, x.who, x.send_times, x.holidays, x.sundays, n.t, n.t::date d, public._school_off(x.school_id, n.t::date) off, (select min(z) from unnest(x.send_times) z) first
           from n, public.teacher_reminder_settings x where x.enabled),
  s as (select s0.*, (select max(z) from unnest(case when s0.off then array[s0.first] else s0.send_times end) z where s0.d + z <= s0.t and s0.t < s0.d + z + interval '2 hours') slot from s0
         where case when extract(dow from s0.t) = 0 then s0.sundays when s0.off then s0.holidays
                    else exists (select 1 from public.attendance_days a where a.school_id = s0.school_id and a.date = s0.d) end)
  select s.school_id, r.id, r.phone, r.body, s.d from (select * from s where slot is not null) s cross join lateral public._teacher_reminder_rows(s.school_id, s.d) r
   where r.phone is not null and not r.skip and coalesce(r.last_sent_at, '-infinity') < ((s.d + s.slot) at time zone 'Asia/Kolkata') - interval '20 minutes'
     and coalesce(r.last_try_at, '-infinity') < now() - interval '4 minutes' and (r.todo or (not s.off and (s.who = 'all' or (s.who = 'first' and s.slot = s.first))))
   order by r.last_try_at nulls first, r.name limit greatest(1, least(p_limit, 10))
$$;
