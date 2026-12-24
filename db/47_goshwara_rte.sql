-- =====================================================================
--  47  GOSHWARA (school summaries) + RTE STUDENTS
--  New tables rte_students, report_formats and read functions. No existing data is changed.
-- =====================================================================
create table if not exists public.rte_students (
  id             bigserial primary key,
  school_id      uuid not null default public.current_school_id() references public.schools(id),
  student_id     uuid references public.students(id) on delete cascade,
  -- only for a child who is not in Student Records (already left the school)
  full_name      text,
  father_name    text,
  gender         text check (gender in ('Male', 'Female')),
  category       text,
  -- RTE admission
  start_session  text not null check (start_session ~ '^20[0-9]{2}-[0-9]{2}$'),
  start_class_id smallint not null references public.classes(id),
  app_no         text,
  -- last RTE year, when it ended before Class 8
  end_session    text check (end_session ~ '^20[0-9]{2}-[0-9]{2}$'),
  end_reason     text,
  created_by     text,
  created_at     timestamptz not null default now(),
  updated_by     text,
  updated_at     timestamptz not null default now(),
  constraint rte_who check (student_id is not null or length(trim(coalesce(full_name, ''))) >= 2),
  constraint rte_years check (end_session is null or end_session >= start_session)
);
create unique index if not exists rte_students_one on public.rte_students (school_id, student_id) where student_id is not null;

alter table public.rte_students enable row level security;
revoke all on public.rte_students from anon, public;
revoke insert, update, delete on public.rte_students from authenticated;
grant select on public.rte_students to authenticated;
grant select, insert, update, delete on public.rte_students to tenant_fn;
grant usage, select on sequence public.rte_students_id_seq to tenant_fn;
drop trigger if exists a0_tenant_fill on public.rte_students;
create trigger a0_tenant_fill before insert on public.rte_students for each row execute function public._tenant_fill();
drop trigger if exists a0_tenant_lock on public.rte_students;
create trigger a0_tenant_lock before update of school_id on public.rte_students for each row execute function public._tenant_lock();
drop policy if exists tenant_fn_all on public.rte_students;
create policy tenant_fn_all on public.rte_students for all to tenant_fn
  using (school_id = (select public.current_school_id())) with check (school_id = (select public.current_school_id()));
drop policy if exists office_select on public.rte_students;
create policy office_select on public.rte_students for select to authenticated
  using (public.is_office() and school_id = (select public.current_school_id()));

create or replace function public.rte_list()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public._res_office();
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', r.id, 'student_id', r.student_id, 'full_name', coalesce(s.full_name, r.full_name),
      'father_name', coalesce(s.father_name, r.father_name), 'gender', coalesce(s.gender, r.gender),
      'category', coalesce(nullif(trim(i.category), ''), r.category), 'sssm_id', i.sssm_id, 'admission_no', s.admission_no,
      'class_id', s.class_id, 'is_active', s.is_active, 'start_session', r.start_session, 'start_class_id', r.start_class_id,
      'app_no', r.app_no, 'end_session', r.end_session, 'end_reason', r.end_reason)
      order by r.start_session desc, coalesce(s.full_name, r.full_name))
    from public.rte_students r left join public.students s on s.id = r.student_id
    left join public.student_ids i on i.student_id = r.student_id
   where r.school_id = public.current_school_id()), '[]'::jsonb);
end $$;

create or replace function public.rte_save(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v public.profiles; v_id bigint := nullif(p->>'id', '')::bigint; v_st uuid := nullif(p->>'student_id', '')::uuid;
        v_cls smallint := nullif(p->>'start_class_id', '')::smallint; n text; me uuid := public.current_school_id();
begin
  v := public._tw_admin();
  if v_st is not null then
    select full_name into n from public.students where id = v_st and school_id = me;
    if n is null then raise exception 'Student not found'; end if;
    if exists (select 1 from public.rte_students where student_id = v_st and school_id = me and id is distinct from v_id) then
      raise exception '% is already in the RTE list', n; end if;
  else
    n := nullif(trim(p->>'full_name'), '');
    if n is null then raise exception 'Write the name of the student'; end if;
  end if;
  if not exists (select 1 from public.classes where id = v_cls and school_id = me) then raise exception 'Choose the class of RTE admission'; end if;
  if coalesce(p->>'start_session', '') !~ '^20[0-9]{2}-[0-9]{2}$' then raise exception 'Choose the year of RTE admission'; end if;
  if nullif(p->>'end_session', '') < p->>'start_session' then raise exception 'The last RTE year is before the first one'; end if;
  if v_id is null then
    insert into public.rte_students (student_id, full_name, father_name, gender, category, start_session, start_class_id, app_no, end_session, end_reason, created_by, updated_by)
    values (v_st, case when v_st is null then n end, case when v_st is null then nullif(trim(p->>'father_name'), '') end,
            case when v_st is null then nullif(p->>'gender', '') end, case when v_st is null then nullif(p->>'category', '') end,
            p->>'start_session', v_cls, nullif(trim(p->>'app_no'), ''), nullif(p->>'end_session', ''), nullif(trim(p->>'end_reason'), ''), v.full_name, v.full_name)
    returning id into v_id;
  else
    update public.rte_students set student_id = v_st, full_name = case when v_st is null then n end,
           father_name = case when v_st is null then nullif(trim(p->>'father_name'), '') end,
           gender = case when v_st is null then nullif(p->>'gender', '') end, category = case when v_st is null then nullif(p->>'category', '') end,
           start_session = p->>'start_session', start_class_id = v_cls, app_no = nullif(trim(p->>'app_no'), ''),
           end_session = nullif(p->>'end_session', ''), end_reason = nullif(trim(p->>'end_reason'), ''),
           updated_by = v.full_name, updated_at = now()
     where id = v_id and school_id = me;
    if not found then raise exception 'RTE record not found'; end if;
  end if;
  perform public._audit('RTE_SAVED', 'rte', n, jsonb_build_object('from', p->>'start_session', 'to', p->>'end_session'));
  return v_id;
end $$;

create or replace function public.rte_delete(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
declare n text;
begin
  perform public._tw_admin();
  select coalesce(s.full_name, r.full_name) into n from public.rte_students r left join public.students s on s.id = r.student_id
   where r.id = p_id and r.school_id = public.current_school_id();
  if n is null then raise exception 'RTE record not found'; end if;
  delete from public.rte_students where id = p_id and school_id = public.current_school_id();
  perform public._audit('RTE_REMOVED', 'rte', n, '{}'::jsonb);
end $$;

-- active students: class x category x gender
create or replace function public.goshwara_enrolment()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public._res_office();
  return coalesce((select jsonb_agg(to_jsonb(x)) from (
    select s.class_id, coalesce(nullif(trim(i.category), ''), 'Not filled') as category, coalesce(s.gender, 'Not filled') as gender, count(*)::int as n
      from public.students s left join public.student_ids i on i.student_id = s.id
     where s.is_active and s.school_id = public.current_school_id() group by 1, 2, 3) x), '[]'::jsonb);
end $$;

-- one line per class; "appeared" = has at least one mark and was not absent in every paper
create or replace function public.goshwara_result(p_exam integer)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v jsonb := '[]'; c record; r jsonb; me uuid := public.current_school_id();
begin
  perform public._res_office();
  if not exists (select 1 from public.result_exams where id = p_exam and school_id = me) then raise exception 'Exam not found'; end if;
  for c in select id from public.classes where school_id = me and is_active order by sort_order loop
    select jsonb_agg(jsonb_build_object('class_id', c.id, 'student_id', s.id, 'gender', s.gender, 'category', nullif(trim(i.category), ''),
             'appeared', exists (select 1 from jsonb_array_elements(x->'subjects') z where (z->>'entered')::boolean and not (z->>'absent')::boolean and not (z->>'grade_only')::boolean),
             'result', x->>'result', 'percent', (x->>'percent')::numeric))
      into r from jsonb_array_elements(coalesce(public._result_calc(p_exam, c.id::smallint, null), '[]'::jsonb)) x
      join public.students s on s.id = (x->>'student_id')::uuid
      left join public.student_ids i on i.student_id = s.id;
    v := v || coalesce(r, '[]'::jsonb);
  end loop;
  return v;
end $$;

-- a month of Daily Attendance; only the days a class was marked are counted
create or replace function public.goshwara_attendance(p_month date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a date := date_trunc('month', p_month)::date; b date := (date_trunc('month', p_month) + interval '1 month')::date; me uuid := public.current_school_id();
begin
  perform public._res_office();
  return coalesce((select jsonb_agg(to_jsonb(x)) from (
    select c.id as class_id,
      (select count(*)::int from public.students s where s.class_id = c.id and s.is_active and s.gender = 'Male') as boys,
      (select count(*)::int from public.students s where s.class_id = c.id and s.is_active and s.gender = 'Female') as girls,
      d.days, d.total, d.away,
      (select count(*)::int from public.attendance_marks m join public.students s on s.id = m.student_id and s.is_active
        where m.class_id = c.id and m.date >= a and m.date < b and m.status in ('absent', 'leave') and s.gender = 'Male') as away_boys,
      (select count(*)::int from public.attendance_marks m join public.students s on s.id = m.student_id and s.is_active
        where m.class_id = c.id and m.date >= a and m.date < b and m.status in ('absent', 'leave') and s.gender = 'Female') as away_girls
    from public.classes c
    cross join lateral (select count(*)::int as days, coalesce(sum(total), 0)::int as total, coalesce(sum(absent + on_leave), 0)::int as away
      from public.attendance_days t where t.class_id = c.id and t.date >= a and t.date < b and t.school_id = me) d
    where c.school_id = me and c.is_active order by c.sort_order) x), '[]'::jsonb);
end $$;

-- ---------- Custom Report: the student list + saved formats ----------
create table if not exists public.report_formats (
  id         bigserial primary key,
  school_id  uuid not null default public.current_school_id() references public.schools(id),
  name       text not null check (length(trim(name)) between 2 and 60),
  config     jsonb not null,
  updated_by text,
  updated_at timestamptz not null default now(),
  constraint report_formats_name unique (school_id, name)
);
alter table public.report_formats enable row level security;
revoke all on public.report_formats from anon, public;
revoke insert, update, delete on public.report_formats from authenticated;
grant select on public.report_formats to authenticated;
grant select, insert, update, delete on public.report_formats to tenant_fn;
grant usage, select on sequence public.report_formats_id_seq to tenant_fn;
drop trigger if exists a0_tenant_fill on public.report_formats;
create trigger a0_tenant_fill before insert on public.report_formats for each row execute function public._tenant_fill();
drop trigger if exists a0_tenant_lock on public.report_formats;
create trigger a0_tenant_lock before update of school_id on public.report_formats for each row execute function public._tenant_lock();
drop policy if exists tenant_fn_all on public.report_formats;
create policy tenant_fn_all on public.report_formats for all to tenant_fn
  using (school_id = (select public.current_school_id())) with check (school_id = (select public.current_school_id()));
drop policy if exists office_select on public.report_formats;
create policy office_select on public.report_formats for select to authenticated
  using (public.is_office() and school_id = (select public.current_school_id()));

create or replace function public.report_formats_list()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public._res_office();
  return coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'config', config) order by name)
                     from public.report_formats where school_id = public.current_school_id()), '[]'::jsonb);
end $$;
-- the same name again replaces the old format
create or replace function public.report_format_save(p_name text, p_config jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v public.profiles; v_id bigint;
begin
  v := public._res_office();
  if length(trim(coalesce(p_name, ''))) not between 2 and 60 then raise exception 'Write a name for this format'; end if;
  if length(p_config::text) > 8000 then raise exception 'This format is too big'; end if;
  insert into public.report_formats (school_id, name, config, updated_by) values (public.current_school_id(), trim(p_name), p_config, v.full_name)
  on conflict (school_id, name) do update set config = excluded.config, updated_by = excluded.updated_by, updated_at = now()
  returning id into v_id;
  return v_id;
end $$;
create or replace function public.report_format_delete(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public._res_office();
  delete from public.report_formats where id = p_id and school_id = public.current_school_id();
end $$;

-- every active student with the details the office may put in a report
create or replace function public.report_students(p_session text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.current_school_id(); a date;
begin
  perform public._res_office();
  if coalesce(p_session, '') !~ '^20[0-9]{2}-[0-9]{2}$' then raise exception 'Session is not valid'; end if;
  a := make_date(left(p_session, 4)::int, 4, 1);
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.so, x.section nulls first, x.full_name) from (
    select s.id, c.sort_order as so, s.class_id, c.name as class_name, s.section, r.roll_no, s.admission_no, s.full_name, s.father_name, s.mother_name,
           s.gender, s.date_of_birth, s.parent_phone, s.address, s.medium,
           i.category, i.sssm_id, i.family_id, i.pen, i.apaar_id, i.aadhaar, i.father_aadhaar, i.mother_aadhaar, i.birth_cert_no, i.caste_cert_no, i.prev_school, i.admission_date,
           t.start_session as rte_since, t.app_no as rte_app,
           (t.id is not null and (t.end_session is null or t.end_session >= p_session)) as rte,
           d.days as att_days, d.days - w.away as att_present,
           (select count(*)::int from public.complaints q where q.student_id = s.id and q.record_type = 'complaint' and not q.is_archived and q.academic_session = p_session) as complaints
      from public.students s join public.classes c on c.id = s.class_id
      left join public.student_ids i on i.student_id = s.id
      left join public.student_rolls r on r.student_id = s.id and r.session = p_session
      left join public.rte_students t on t.student_id = s.id
      cross join lateral (select count(*)::int as days from public.attendance_days y where y.class_id = s.class_id and y.date >= a and y.date < a + interval '1 year') d
      cross join lateral (select count(*)::int as away from public.attendance_marks y where y.student_id = s.id and y.class_id = s.class_id and y.date >= a and y.date < a + interval '1 year' and y.status in ('absent', 'leave')) w
     where s.is_active and s.school_id = me) x), '[]'::jsonb);
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.rte_list()', 'public.rte_save(jsonb)', 'public.rte_delete(bigint)', 'public.goshwara_enrolment()',
                           'public.goshwara_result(integer)', 'public.goshwara_attendance(date)',
                           'public.report_formats_list()', 'public.report_format_save(text, jsonb)', 'public.report_format_delete(bigint)', 'public.report_students(text)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
