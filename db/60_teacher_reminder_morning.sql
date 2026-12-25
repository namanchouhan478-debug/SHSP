-- 60  TEACHER REMINDER: a time before 10 in the morning no longer waits for the first attendance of the day.
--     That early message holds only the work that is left (marks, monthly progress); the day's complaints come with the later times.
do $patch$
declare d text; o text;
begin
  if to_regprocedure('public._teacher_reminder_rows(uuid,date,boolean)') is null then
    d := pg_get_functiondef('public._teacher_reminder_rows(uuid,date)'::regprocedure);
    select proowner::regrole::text into o from pg_proc where oid = 'public._teacher_reminder_rows(uuid,date)'::regprocedure;
    if position('(p_school uuid, p_date date)' in d) = 0 or position('if v_off then s.complaints := false; end if;' in d) = 0 then raise exception 'does not fit'; end if;
    d := replace(replace(d, '(p_school uuid, p_date date)', '(p_school uuid, p_date date, p_work_only boolean default false)'),
      'if v_off then s.complaints := false; end if;', 'if v_off or p_work_only then s.complaints := false; end if;');
    drop function public._teacher_reminder_rows(uuid, date);
    execute d;
    execute format('alter function public._teacher_reminder_rows(uuid,date,boolean) owner to %s', o);
  end if;
  revoke all on function public._teacher_reminder_rows(uuid, date, boolean) from public, anon, authenticated;
  grant execute on function public._teacher_reminder_rows(uuid, date, boolean) to tenant_fn;
end $patch$;

create or replace function public.teacher_reminders_due(p_limit integer default 6)
returns table(school_id uuid, teacher_id integer, phone text, body text, day date)
language sql stable security definer set search_path = public as $$
  with n as (select (now() at time zone 'Asia/Kolkata') t),
  s0 as (select x.school_id, x.who, x.send_times, x.holidays, x.sundays, n.t, n.t::date d, public._school_off(x.school_id, n.t::date) off, (select min(z) from unnest(x.send_times) z) first,
                exists (select 1 from public.attendance_days a where a.school_id = x.school_id and a.date = n.t::date) att
           from n, public.teacher_reminder_settings x where x.enabled),
  s as (select s0.*, (select max(z) from unnest(case when s0.off then array[s0.first] else s0.send_times end) z
                       where s0.d + z <= s0.t and s0.t < s0.d + z + interval '2 hours' and (s0.off or s0.att or z < time '10:00')) slot from s0
         where case when extract(dow from s0.t) = 0 then s0.sundays when s0.off then s0.holidays else true end)
  select s.school_id, r.id, r.phone, r.body, s.d
    from (select * from s where slot is not null) s cross join lateral public._teacher_reminder_rows(s.school_id, s.d, not s.off and s.slot < time '10:00') r
   where r.phone is not null and not r.skip and coalesce(r.last_sent_at, '-infinity') < ((s.d + s.slot) at time zone 'Asia/Kolkata') - interval '20 minutes'
     and coalesce(r.last_try_at, '-infinity') < now() - interval '4 minutes' and (r.todo or (not s.off and (s.who = 'all' or (s.who = 'first' and s.slot = s.first))))
   order by r.last_try_at nulls first, r.name limit greatest(1, least(p_limit, 10))
$$;
