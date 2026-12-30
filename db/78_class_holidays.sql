-- =====================================================================
--  78  HOLIDAY FOR SOME CLASSES (cold, heat, exam leave): the other classes work as usual.
--  Kept apart from attendance_holidays (whole school), so an older app never stops the classes that are open.
-- =====================================================================
create table if not exists public.class_holidays (
  class_id   smallint not null references public.classes(id) on delete cascade,
  date       date not null,
  school_id  uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  name       text not null check (char_length(name) between 1 and 80),
  created_by text,
  created_at timestamptz not null default now(),
  primary key (class_id, date)
);
create index if not exists class_holidays_school on public.class_holidays (school_id, date);
alter table public.class_holidays enable row level security;
revoke all on public.class_holidays from public, anon, authenticated;
grant select on public.class_holidays to authenticated;
grant select, insert, update, delete on public.class_holidays to tenant_fn;
drop policy if exists class_holidays_select on public.class_holidays;
create policy class_holidays_select on public.class_holidays for select to authenticated using (public.is_active_user() and school_id = (select public.current_school_id()));
drop policy if exists class_holidays_t on public.class_holidays;
create policy class_holidays_t on public.class_holidays to tenant_fn using (school_id = public.current_school_id()) with check (school_id = public.current_school_id());

-- p_name empty = these classes work on these days again
create or replace function public.set_class_holiday(p_from date, p_to date, p_classes integer[], p_name text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; me uuid := public.current_school_id(); v_name text := nullif(left(btrim(coalesce(p_name, '')), 80), ''); r record; n int; v_removed int := 0; v_days int;
begin
  select * into v_me from public.profiles where id = auth.uid() and is_active;
  if v_me.id is null or me is null or v_me.role not in ('admin', 'office_staff') then raise exception 'Only admin / office can set holidays' using errcode = '42501'; end if;
  if p_from is null or p_to is null or p_to < p_from then raise exception 'Choose the dates'; end if;
  if p_to - p_from > 60 then raise exception 'Not more than 60 days at once'; end if;
  select count(*) into n from public.classes c where c.id = any (p_classes) and c.school_id = me;
  if n = 0 or n <> (select count(distinct x) from unnest(p_classes) x) then raise exception 'Choose the classes'; end if;
  if v_name is null then
    delete from public.class_holidays where school_id = me and class_id = any (p_classes) and date between p_from and p_to;
    get diagnostics n = row_count;
    return jsonb_build_object('removed', n);
  end if;
  insert into public.class_holidays (class_id, date, school_id, name, created_by)
  select c, g::date, me, v_name, v_me.full_name from unnest(p_classes) c, generate_series(p_from, p_to, interval '1 day') g where extract(dow from g) <> 0
  on conflict (class_id, date) do update set name = excluded.name, created_by = excluded.created_by, created_at = now();
  select count(*) into v_days from generate_series(p_from, p_to, interval '1 day') g where extract(dow from g) <> 0;
  if v_days = 0 then raise exception 'Sunday is a holiday already'; end if;
  for r in select d.class_id, d.date from public.attendance_days d where d.school_id = me and d.class_id = any (p_classes) and d.date between p_from and p_to loop
    delete from public.attendance_marks where class_id = r.class_id and date = r.date;
    delete from public.attendance_days where class_id = r.class_id and date = r.date;
    perform public._sync_month_attendance(r.class_id, r.date);
    v_removed := v_removed + 1;
  end loop;
  perform public._audit('CLASS_HOLIDAY_SET', 'attendance', p_from::text, jsonb_build_object('to', p_to, 'classes', n, 'name', v_name, 'cleared', v_removed));
  return jsonb_build_object('days', v_days, 'classes', n, 'cleared', v_removed);
end $$;
alter function public.set_class_holiday(date, date, integer[], text) owner to tenant_fn;
revoke all on function public.set_class_holiday(date, date, integer[], text) from public, anon;
grant execute on function public.set_class_holiday(date, date, integer[], text) to authenticated;

-- the functions that ask "is it a holiday": only the needed lines change, all of them must fit
do $patch$
declare d text; n text;
begin
  -- 1. attendance of such a class cannot be saved
  d := pg_get_functiondef('public.save_attendance(integer,date,jsonb,text)'::regprocedure);
  if position('class_holidays' in d) = 0 then
    n := replace(d, $q$  if v_me.role = 'teacher' then
    declare v_s time;$q$, $q$  if exists (select 1 from public.class_holidays h where h.class_id = p_class_id and h.date = p_date and h.school_id = v_sch) then
    raise exception 'This class has a holiday on % (%) — no attendance.', to_char(p_date, 'DD Mon'),
      (select h.name from public.class_holidays h where h.class_id = p_class_id and h.date = p_date and h.school_id = v_sch);
  end if;
  if v_me.role = 'teacher' then
    declare v_s time;$q$);
    if n = d then raise exception 'save_attendance does not fit'; end if;
    execute n;
  end if;
  -- 2. the evening report: these classes are not "attendance not taken"
  d := pg_get_functiondef('public._daily_report_text(uuid,date)'::regprocedure);
  if position('class_holidays' in d) = 0 then
    n := replace(d, $q$     and not exists (select 1 from public.attendance_days d where d.class_id = c.id and d.date = p_date);
  if a > 0 then$q$, $q$     and not exists (select 1 from public.attendance_days d where d.class_id = c.id and d.date = p_date)
     and not exists (select 1 from public.class_holidays h where h.class_id = c.id and h.date = p_date);
  select string_agg(q.x, E'\n' order by q.o) into s2 from (
    select format('🏖 *छुट्टी (%s):* %s', h.name, case when count(*) > 3 and count(*) = (select count(*) from public.classes z where z.school_id = p_school and z.is_active and z.sort_order between min(c.sort_order) and max(c.sort_order))
             then (array_agg(c.name order by c.sort_order))[1] || ' से ' || (array_agg(c.name order by c.sort_order desc))[1] || ' तक' else string_agg(c.name, ', ' order by c.sort_order) end) x, min(c.sort_order) o
      from public.class_holidays h join public.classes c on c.id = h.class_id where h.school_id = p_school and h.date = p_date group by h.name) q;
  if s2 is not null then t := t || s2 || E'\n'; end if;
  if a > 0 then$q$);
    n := replace(n, $q$else t := t || E'✅ सभी कक्षाओं की उपस्थिति लगी\n'; end if;$q$, $q$elsif n_tot > 0 then t := t || case when s2 is null then E'✅ सभी कक्षाओं की उपस्थिति लगी\n' else E'✅ बाकी सभी कक्षाओं की उपस्थिति लगी\n' end; end if;$q$);
    if n = d or position('बाकी सभी' in n) = 0 then raise exception '_daily_report_text does not fit'; end if;
    execute n;
  end if;
  -- 3. the parents' page: the holiday of the child's own class
  if to_regprocedure('public.parent_view(text,text,uuid)') is not null then
    d := pg_get_functiondef('public.parent_view(text,text,uuid)'::regprocedure);
    if position('class_holidays' in d) = 0 then
      n := replace(d, $q$from public.attendance_holidays h where h.school_id = me and h.date >= v_from)$q$, $q$from (select a.date, a.name from public.attendance_holidays a where a.school_id = me and a.date >= v_from
                   union all select b.date, b.name from public.class_holidays b where b.class_id = st.class_id and b.date >= v_from
                     and not exists (select 1 from public.attendance_holidays a where a.school_id = me and a.date = b.date)) h)$q$);
      if n = d then raise exception 'parent_view does not fit'; end if;
      execute n;
    end if;
  end if;
end $patch$;
