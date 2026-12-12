-- =====================================================================
--  29  RESULT MANAGEMENT + EXAM TIMETABLE  (admin / office only)
--  * exams per session (Unit Test, Trimasik, Ardhvarshik, Varshik ...)
--  * class-wise subjects with full marks (theory + practical) per exam,
--    grade-only subjects (Nursery–UKG, activities)
--  * marks entry by the office, lock a class when done (admin)
--  * result: total, %, grade, division, Pass / Purak (supplementary) /
--    Fail, rank, attendance (from monthly attendance), remarks
--  * exam timetable per class, WhatsApp result / timetable to parents
--  * every school's results are separate (school_id + row level security)
--  Teachers do not use any of this (their app does not change).
-- =====================================================================

create table if not exists public.result_settings (
  school_id      uuid primary key default public.current_school_id() references public.schools(id) on delete cascade,
  pass_percent   numeric(5,2) not null default 33 check (pass_percent between 0 and 100),
  purak_max      integer not null default 2 check (purak_max between 0 and 10),
  grades         jsonb not null default '[{"min":91,"grade":"A+"},{"min":76,"grade":"A"},{"min":61,"grade":"B"},{"min":46,"grade":"C"},{"min":33,"grade":"D"},{"min":0,"grade":"E"}]',
  divisions      jsonb not null default '[{"min":60,"name":"प्रथम (First)"},{"min":45,"name":"द्वितीय (Second)"},{"min":33,"name":"तृतीय (Third)"}]',
  rank_scope     text not null default 'class' check (rank_scope in ('class', 'section')),
  show_rank      boolean not null default true,
  show_grade     boolean not null default true,
  show_division  boolean not null default true,
  show_photo     boolean not null default true,
  show_attendance boolean not null default true,
  updated_at     timestamptz not null default now(),
  updated_by     text
);

create table if not exists public.result_exams (
  id          serial primary key,
  school_id   uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  session     text not null check (session ~ '^[0-9]{4}-[0-9]{2}$'),
  name        text not null check (char_length(btrim(name)) between 2 and 60),
  kind        text not null default 'other' check (kind in ('unit', 'quarterly', 'half_yearly', 'annual', 'other')),
  sort        integer not null default 100,
  is_final    boolean not null default false,
  result_date date,
  att_from    date,
  att_to      date,
  created_at  timestamptz not null default now(),
  constraint result_exams_name_key unique (school_id, session, name)
);

-- subjects + full marks of one class in one exam
create table if not exists public.result_subjects (
  id            serial primary key,
  school_id     uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  exam_id       integer not null references public.result_exams(id) on delete cascade,
  class_id      smallint not null references public.classes(id) on delete cascade,
  subject       text not null check (char_length(btrim(subject)) between 1 and 60),
  max_theory    numeric(6,2) not null default 100 check (max_theory >= 0 and max_theory <= 1000),
  max_practical numeric(6,2) not null default 0 check (max_practical >= 0 and max_practical <= 1000),
  pass_marks    numeric(6,2) check (pass_marks is null or pass_marks >= 0),
  grade_only    boolean not null default false,
  sort          integer not null default 100,
  constraint result_subjects_key unique (exam_id, class_id, subject),
  constraint result_subjects_max_check check (grade_only or max_theory + max_practical > 0)
);
create index if not exists result_subjects_exam_idx on public.result_subjects (exam_id, class_id);

create table if not exists public.result_marks (
  id          bigserial primary key,
  school_id   uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  subject_id  integer not null references public.result_subjects(id) on delete restrict,
  student_id  uuid not null references public.students(id) on delete cascade,
  theory      numeric(6,2) check (theory is null or theory >= 0),
  practical   numeric(6,2) check (practical is null or practical >= 0),
  absent      boolean not null default false,
  grade       text check (grade is null or char_length(grade) <= 10),
  updated_by  text,
  updated_at  timestamptz not null default now(),
  constraint result_marks_key unique (subject_id, student_id)
);
create index if not exists result_marks_student_idx on public.result_marks (student_id);

-- remark + WhatsApp mark per student per exam
create table if not exists public.result_students (
  school_id          uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  exam_id            integer not null references public.result_exams(id) on delete cascade,
  student_id         uuid not null references public.students(id) on delete cascade,
  remark             text check (remark is null or char_length(remark) <= 300),
  parent_notified_at timestamptz,
  parent_notified_by text,
  tt_notified_at     timestamptz,
  updated_at         timestamptz not null default now(),
  primary key (exam_id, student_id)
);

create table if not exists public.result_locks (
  school_id uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  exam_id   integer not null references public.result_exams(id) on delete cascade,
  class_id  smallint not null references public.classes(id) on delete cascade,
  locked_by text,
  locked_at timestamptz not null default now(),
  primary key (exam_id, class_id)
);

create table if not exists public.exam_timetable (
  id         serial primary key,
  school_id  uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  exam_id    integer not null references public.result_exams(id) on delete cascade,
  class_id   smallint not null references public.classes(id) on delete cascade,
  exam_date  date not null,
  start_time time,
  end_time   time,
  subject    text not null check (char_length(btrim(subject)) between 1 and 60),
  note       text check (note is null or char_length(note) <= 120),
  constraint exam_timetable_time_check check (start_time is null or end_time is null or end_time > start_time)
);
create index if not exists exam_timetable_exam_idx on public.exam_timetable (exam_id, class_id, exam_date);

-- ---------------------------------------------------------------------
--  class of a student in a session. When a session is closed by the
--  promotion (35), every student's class / section of that session is kept
--  in student_sessions, so the old results stay with the old class. A
--  session without such a row uses the student's present class.
-- ---------------------------------------------------------------------
create table if not exists public.student_sessions (
  student_id  uuid not null references public.students(id) on delete cascade,
  session     text not null check (session ~ '^[0-9]{4}-[0-9]{2}$'),
  school_id   uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  class_id    smallint not null references public.classes(id) on delete restrict,
  section     text,
  outcome     text not null default 'promoted' check (outcome in ('promoted', 'detained', 'passed_out', 'left')),
  to_class_id smallint references public.classes(id) on delete set null,
  to_section  text,
  was_active  boolean not null default true,
  done_by     text,
  done_at     timestamptz not null default now(),
  primary key (student_id, session)
);
create index if not exists student_sessions_class_idx on public.student_sessions (school_id, session, class_id);

-- students of a class in a session (the kept class if the session is closed, else the present class of active students)
create or replace function public._class_students(p_class integer, p_session text)
returns setof uuid language sql stable set search_path = public as $$
  select s.id from public.students s
    left join public.student_sessions h on h.student_id = s.id and h.session = p_session
   where case when h.student_id is not null then h.class_id = p_class else s.class_id = p_class and s.is_active end
$$;
create or replace function public._stu_class(p_student uuid, p_session text)
returns smallint language sql stable set search_path = public as $$
  select coalesce((select class_id from public.student_sessions where student_id = p_student and session = p_session),
                  (select class_id from public.students where id = p_student))
$$;
create or replace function public._stu_section(p_student uuid, p_session text)
returns text language sql stable set search_path = public as $$
  select case when exists (select 1 from public.student_sessions where student_id = p_student and session = p_session)
              then (select section from public.student_sessions where student_id = p_student and session = p_session)
              else (select section from public.students where id = p_student) end
$$;

create index if not exists result_exams_school_idx on public.result_exams (school_id, session);
create index if not exists result_marks_school_idx on public.result_marks (school_id);
create index if not exists result_students_school_idx on public.result_students (school_id);

-- ---------------------------------------------------------------------
--  school_id is always taken from the parent record (see 27, 28)
-- ---------------------------------------------------------------------
create or replace function public._tenant_fill()
returns trigger language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  case tg_table_name
    when 'complaints', 'monthly_progress', 'monthly_summary', 'attendance_marks', 'attendance_alerts',
         'student_documents', 'ai_summaries', 'bus_students', 'bus_attendance_marks',
         'fee_concessions', 'fee_payments', 'fee_followups', 'result_marks', 'result_students', 'student_sessions' then
      select school_id into v from public.students where id = new.student_id;
    when 'wa_messages' then
      if new.student_id is not null then select school_id into v from public.students where id = new.student_id; end if;
    when 'complaint_status_history', 'admin_remarks' then
      select school_id into v from public.complaints where id = new.complaint_id;
    when 'attendance_days', 'teaching_assignments', 'fee_structure', 'result_subjects', 'result_locks', 'exam_timetable' then
      select school_id into v from public.classes where id = new.class_id;
    when 'bus_attendance_days' then
      select school_id into v from public.bus_routes where id = new.route_id;
    when 'teachers' then
      select school_id into v from public.profiles where id = new.id;
    else
      v := null;
  end case;
  if v is not null then
    if new.school_id is not null and new.school_id <> v then
      raise exception 'This record belongs to another school' using errcode = '42501';
    end if;
    new.school_id := v;
  else
    new.school_id := coalesce(new.school_id, public.current_school_id());
  end if;
  if new.school_id is null and tg_table_name <> 'audit_logs' then
    raise exception 'Please log in again (school not found)' using errcode = '42501';
  end if;
  return new;
end $$;

-- the exam of a row must belong to the same school as its class / student
create or replace function public._result_exam_check()
returns trigger language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  select school_id into v from public.result_exams where id = new.exam_id;
  if v is null or v <> new.school_id then
    raise exception 'This record belongs to another school' using errcode = '42501';
  end if;
  return new;
end $$;

create or replace function public._result_mark_check()
returns trigger language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  select school_id into v from public.result_subjects where id = new.subject_id;
  if v is null or v <> new.school_id then
    raise exception 'This record belongs to another school' using errcode = '42501';
  end if;
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array['result_settings','result_exams','result_subjects','result_marks','result_students',
                           'result_locks','exam_timetable','student_sessions']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke insert, update, delete on public.%I from authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to tenant_fn', t);
    execute format('drop trigger if exists a0_tenant_fill on public.%I', t);
    execute format('create trigger a0_tenant_fill before insert on public.%I for each row execute function public._tenant_fill()', t);
    execute format('drop trigger if exists a0_tenant_lock on public.%I', t);
    execute format('create trigger a0_tenant_lock before update of school_id on public.%I for each row execute function public._tenant_lock()', t);
    execute format('drop policy if exists result_office_select on public.%I', t);
    execute format('create policy result_office_select on public.%I for select to authenticated
                      using (public.is_office() and school_id = (select public.current_school_id()))', t);
    execute format('drop policy if exists tenant_fn_all on public.%I', t);
    execute format('create policy tenant_fn_all on public.%I for all to tenant_fn
                      using (school_id = (select public.current_school_id()))
                      with check (school_id = (select public.current_school_id()))', t);
  end loop;
  foreach t in array array['result_subjects','result_students','result_locks','exam_timetable'] loop
    execute format('drop trigger if exists a1_exam_check on public.%I', t);
    execute format('create trigger a1_exam_check before insert or update of exam_id on public.%I for each row execute function public._result_exam_check()', t);
  end loop;
end $$;
drop trigger if exists a1_mark_check on public.result_marks;
create trigger a1_mark_check before insert or update of subject_id on public.result_marks
  for each row execute function public._result_mark_check();
grant usage, select on all sequences in schema public to tenant_fn;

-- ---------------------------------------------------------------------
--  helpers
-- ---------------------------------------------------------------------
create or replace function public._res_office()
returns public.profiles language plpgsql stable security definer set search_path = public as $$
declare v public.profiles;
begin
  select * into v from public.profiles where id = auth.uid() and is_active;
  if v.id is null or public.current_school_id() is null or public.my_role() not in ('admin', 'office_staff') then
    raise exception 'Results are only for admin / office' using errcode = '42501';
  end if;
  return v;
end $$;
revoke all on function public._res_office() from public, anon, authenticated;
grant execute on function public._res_office() to tenant_fn;

create or replace function public._res_admin()
returns public.profiles language plpgsql stable security definer set search_path = public as $$
declare v public.profiles;
begin
  v := public._res_office();
  if public.my_role() <> 'admin' then raise exception 'Only the admin can change this' using errcode = '42501'; end if;
  return v;
end $$;
revoke all on function public._res_admin() from public, anon, authenticated;
grant execute on function public._res_admin() to tenant_fn;

create or replace function public._res_defaults(p_session text)
returns void language plpgsql security definer set search_path = public as $$
declare v_sch uuid := public.current_school_id();
begin
  if v_sch is null then return; end if;
  insert into public.result_settings (school_id) values (v_sch) on conflict (school_id) do nothing;
  if not exists (select 1 from public.result_exams where school_id = v_sch and session = p_session) then
    insert into public.result_exams (school_id, session, name, kind, sort, is_final) values
      (v_sch, p_session, 'Unit Test 1', 'unit', 1, false),
      (v_sch, p_session, 'त्रैमासिक परीक्षा (Quarterly)', 'quarterly', 2, false),
      (v_sch, p_session, 'अर्धवार्षिक परीक्षा (Half Yearly)', 'half_yearly', 3, false),
      (v_sch, p_session, 'वार्षिक परीक्षा (Annual)', 'annual', 4, true);
  end if;
end $$;
revoke all on function public._res_defaults(text) from public, anon, authenticated;
grant execute on function public._res_defaults(text) to tenant_fn;

create or replace function public._res_pick(p_scale jsonb, p_pct numeric, p_key text)
returns text language sql immutable as $$
  select g->>p_key from jsonb_array_elements(coalesce(p_scale, '[]'::jsonb)) g
   where p_pct is not null and p_pct >= coalesce((g->>'min')::numeric, 0)
   order by coalesce((g->>'min')::numeric, 0) desc limit 1
$$;
grant execute on function public._res_pick(jsonb, numeric, text) to tenant_fn, authenticated;

/** the result of every active student of a class in an exam
    (optionally only one student). Grade-only subjects are not counted
    in the total. result: pass / supp (purak) / fail / incomplete / grades */
create or replace function public._result_calc(p_exam integer, p_class smallint, p_student uuid default null)
returns jsonb language plpgsql stable set search_path = public as $$
declare e public.result_exams; st public.result_settings; v jsonb; v_from date; v_to date;
begin
  select * into e from public.result_exams where id = p_exam;
  if e.id is null then return null; end if;
  select * into st from public.result_settings where school_id = e.school_id;
  if st.school_id is null then st.pass_percent := 33; st.purak_max := 2; st.rank_scope := 'class';
    st.grades := '[{"min":91,"grade":"A+"},{"min":76,"grade":"A"},{"min":61,"grade":"B"},{"min":46,"grade":"C"},{"min":33,"grade":"D"},{"min":0,"grade":"E"}]';
    st.divisions := '[{"min":60,"name":"प्रथम (First)"},{"min":45,"name":"द्वितीय (Second)"},{"min":33,"name":"तृतीय (Third)"}]';
  end if;
  v_from := coalesce(e.att_from, make_date(left(e.session, 4)::int, 4, 1));
  v_to := coalesce(e.att_to, e.result_date, (now() at time zone 'Asia/Kolkata')::date);

  with stu as (
    select s.id, s.full_name, s.admission_no, public._stu_section(s.id, e.session) as section, s.father_name, s.mother_name, s.date_of_birth,
           s.parent_phone, s.photo_path, s.photo_at, c.id as class_id, c.name as class_name, c.sort_order
      from public.students s join public.classes c on c.id = p_class
     where s.id in (select public._class_students(p_class, e.session)) and s.school_id = e.school_id
       and (p_student is null or s.id = p_student)
  ), sub as (
    select r.*, r.max_theory + r.max_practical as mx,
           coalesce(r.pass_marks, (r.max_theory + r.max_practical) * st.pass_percent / 100) as passm
      from public.result_subjects r where r.exam_id = p_exam and r.class_id = p_class
  ), sm as (
    select stu.id as sid, sub.id as sub_id, sub.subject, sub.sort, sub.grade_only, sub.mx, sub.passm,
           sub.max_theory, sub.max_practical,
           m.id is not null and (m.absent or m.theory is not null or m.practical is not null or m.grade is not null) as has,
           coalesce(m.absent, false) as absent, m.theory, m.practical, m.grade,
           coalesce(m.theory, 0) + coalesce(m.practical, 0) as tot
      from stu cross join sub
      left join public.result_marks m on m.subject_id = sub.id and m.student_id = stu.id
  ), agg as (
    select sid,
           coalesce(sum(tot) filter (where not grade_only), 0) as total,
           coalesce(sum(mx) filter (where not grade_only), 0) as max_total,
           count(*) filter (where not grade_only) as n_marks,
           count(*) filter (where not grade_only and not has) as missing,
           count(*) filter (where not grade_only and has and (absent or tot < passm)) as failed,
           coalesce(jsonb_agg(jsonb_build_object('subject_id', sub_id, 'subject', subject, 'grade_only', grade_only,
              'max', mx, 'max_theory', max_theory, 'max_practical', max_practical, 'pass_marks', round(passm, 2),
              'theory', theory, 'practical', practical, 'absent', absent, 'entered', has,
              'total', case when has and not grade_only then tot end,
              'grade', case when grade_only then grade
                            when has and mx > 0 then public._res_pick(st.grades, round(tot * 100 / mx, 2), 'grade') end,
              'pass', case when grade_only or not has then null else not absent and tot >= passm end)
              order by sort, subject), '[]'::jsonb) as subjects,
           coalesce(jsonb_agg(subject order by sort, subject) filter (where not grade_only and has and (absent or tot < passm)), '[]'::jsonb) as failed_subjects
      from sm group by sid
  ), att as (
    select x.student_id as sid, sum(x.working_days) as wd, sum(x.present_days) as pd
      from public.monthly_summary x join stu on stu.id = x.student_id
     where x.month >= date_trunc('month', v_from)::date and x.month <= v_to and x.working_days is not null
     group by x.student_id
  ), res as (
    select stu.*, coalesce(a.subjects, '[]'::jsonb) as subjects, coalesce(a.failed_subjects, '[]'::jsonb) as failed_subjects,
           coalesce(a.total, 0) as total, coalesce(a.max_total, 0) as max_total, coalesce(a.failed, 0) as failed,
           case when coalesce(a.max_total, 0) > 0 then round(a.total * 100 / a.max_total, 2) end as percent,
           case when coalesce(a.n_marks, 0) = 0 then 'grades'
                when a.missing > 0 then 'incomplete'
                when a.failed = 0 and a.total * 100 / a.max_total >= st.pass_percent then 'pass'
                when a.failed between 1 and st.purak_max then 'supp'
                else 'fail' end as result,
           att.wd, att.pd, rs.remark, rs.parent_notified_at, rs.tt_notified_at
      from stu left join agg a on a.sid = stu.id left join att on att.sid = stu.id
      left join public.result_students rs on rs.exam_id = p_exam and rs.student_id = stu.id
  ), ranked as (
    select res.*, case when result = 'pass' then
             rank() over (partition by (result = 'pass'), case when st.rank_scope = 'section' then section end order by percent desc) end as rnk
      from res
  )
  select coalesce(jsonb_agg(jsonb_build_object(
      'student_id', id, 'full_name', full_name, 'admission_no', admission_no, 'section', section,
      'father_name', father_name, 'mother_name', mother_name, 'date_of_birth', date_of_birth, 'parent_phone', parent_phone,
      'photo_path', photo_path, 'photo_at', photo_at, 'class_id', class_id, 'class_name', class_name,
      'subjects', subjects, 'total', total, 'max_total', max_total, 'percent', percent,
      'grade', case when percent is not null and result <> 'incomplete' then public._res_pick(st.grades, percent, 'grade') end,
      'division', case when result = 'pass' then public._res_pick(st.divisions, percent, 'name') end,
      'result', result, 'failed', failed, 'failed_subjects', failed_subjects, 'rank', rnk,
      'working_days', wd, 'present_days', pd,
      'attendance_pct', case when wd > 0 then round(pd * 100.0 / wd, 1) end,
      'remark', remark, 'parent_notified_at', parent_notified_at, 'tt_notified_at', tt_notified_at)
      order by section nulls first, full_name), '[]'::jsonb)
    into v from ranked;
  return v;
end $$;
revoke all on function public._result_calc(integer, smallint, uuid) from public, anon, authenticated;
grant execute on function public._result_calc(integer, smallint, uuid) to tenant_fn;

-- ---------------------------------------------------------------------
--  setup (admin)
-- ---------------------------------------------------------------------
create or replace function public.results_setup(p_session text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session);
begin
  perform public._res_office();
  perform public._res_defaults(v_s);
  return jsonb_build_object(
    'session', v_s,
    'settings', (select to_jsonb(x) - 'school_id' from public.result_settings x where x.school_id = public.current_school_id()),
    'exams', coalesce((select jsonb_agg(to_jsonb(e) - 'school_id' order by e.sort, e.id)
                         from public.result_exams e where e.session = v_s), '[]'),
    'subjects', coalesce((select jsonb_agg(to_jsonb(r) - 'school_id' order by r.class_id, r.sort, r.subject)
                            from public.result_subjects r join public.result_exams e on e.id = r.exam_id
                           where e.session = v_s), '[]'),
    'locks', coalesce((select jsonb_agg(jsonb_build_object('exam_id', l.exam_id, 'class_id', l.class_id,
                          'locked_by', l.locked_by, 'locked_at', l.locked_at))
                         from public.result_locks l join public.result_exams e on e.id = l.exam_id where e.session = v_s), '[]'),
    -- how many marks are filled per exam / class (progress)
    'progress', coalesce((select jsonb_agg(jsonb_build_object('exam_id', r.exam_id, 'class_id', r.class_id,
                             'subjects', r.n_sub, 'filled', r.n_fill, 'students', r.n_stu))
                            from (select rs.exam_id, rs.class_id, count(distinct rs.id) as n_sub,
                                         count(m.id) filter (where m.absent or m.theory is not null or m.practical is not null or m.grade is not null) as n_fill,
                                         (select count(*) from public._class_students(rs.class_id, (select x.session from public.result_exams x where x.id = rs.exam_id))) as n_stu
                                    from public.result_subjects rs join public.result_exams e on e.id = rs.exam_id
                                    left join public.result_marks m on m.subject_id = rs.id
                                    left join public.students s2 on s2.id = m.student_id
                                   where e.session = v_s and (m.id is null or s2.id in (select public._class_students(rs.class_id, e.session)))
                                   group by rs.exam_id, rs.class_id) r), '[]'),
    'timetable_count', coalesce((select jsonb_object_agg(t.exam_id::text, t.n)
                                  from (select tt.exam_id, count(*) n from public.exam_timetable tt
                                          join public.result_exams e on e.id = tt.exam_id where e.session = v_s
                                         group by tt.exam_id) t), '{}'));
end $$;

create or replace function public.results_save_exam(p_id integer, p_session text, p_name text, p_kind text,
                                                    p_result_date date default null, p_att_from date default null,
                                                    p_att_to date default null, p_is_final boolean default false,
                                                    p_delete boolean default false)
returns integer language plpgsql security definer set search_path = public as $$
declare v_id int; v_s text := public._fee_session(p_session);
begin
  perform public._res_admin();
  if coalesce(p_delete, false) then
    if exists (select 1 from public.result_marks m join public.result_subjects r on r.id = m.subject_id where r.exam_id = p_id) then
      raise exception 'Marks are already entered in this exam. It cannot be deleted.';
    end if;
    delete from public.result_exams where id = p_id returning id into v_id;
    if v_id is null then raise exception 'Exam not found'; end if;
    perform public._audit('EXAM_DELETED', 'result', p_id::text, '{}'::jsonb);
    return v_id;
  end if;
  if char_length(btrim(coalesce(p_name, ''))) < 2 then raise exception 'Write the exam name'; end if;
  if p_att_from is not null and p_att_to is not null and p_att_to < p_att_from then raise exception 'Attendance dates are wrong'; end if;
  if p_id is null then
    insert into public.result_exams (session, name, kind, sort, is_final, result_date, att_from, att_to)
    values (v_s, btrim(p_name), coalesce(p_kind, 'other'),
            (select coalesce(max(sort), 0) + 1 from public.result_exams where session = v_s),
            coalesce(p_is_final, false), p_result_date, p_att_from, p_att_to)
    returning id into v_id;
  else
    update public.result_exams set name = btrim(p_name), kind = coalesce(p_kind, kind), is_final = coalesce(p_is_final, false),
           result_date = p_result_date, att_from = p_att_from, att_to = p_att_to
     where id = p_id returning id into v_id;
    if v_id is null then raise exception 'Exam not found'; end if;
  end if;
  if coalesce(p_is_final, false) then
    update public.result_exams set is_final = false where session = (select session from public.result_exams where id = v_id) and id <> v_id;
  end if;
  perform public._audit('EXAM_SAVED', 'result', btrim(p_name), jsonb_build_object('session', v_s));
  return v_id;
end $$;

-- p_rows: [{subject, max_theory, max_practical, pass_marks, grade_only}] (in order) → saved for every class
create or replace function public.results_save_subjects(p_exam integer, p_class_ids integer[], p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare c int; r jsonb; i int; v_names text[]; v_bad text; v_n int := 0; v_name text;
begin
  perform public._res_admin();
  if not exists (select 1 from public.result_exams where id = p_exam) then raise exception 'Exam not found'; end if;
  if coalesce(array_length(p_class_ids, 1), 0) = 0 then raise exception 'Choose a class'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 30 then raise exception 'Bad subject list'; end if;
  select array_agg(btrim(x->>'subject')) into v_names from jsonb_array_elements(p_rows) x;
  if exists (select 1 from unnest(coalesce(v_names, '{}')) n group by n having count(*) > 1) then
    raise exception 'A subject is written twice';
  end if;
  foreach c in array p_class_ids loop
    if not exists (select 1 from public.classes where id = c) then raise exception 'Class not found'; end if;
    select string_agg(r2.subject, ', ') into v_bad from public.result_subjects r2
     where r2.exam_id = p_exam and r2.class_id = c and not (r2.subject = any (coalesce(v_names, '{}')))
       and exists (select 1 from public.result_marks m where m.subject_id = r2.id);
    if v_bad is not null then
      raise exception 'Marks are already entered for % in %. Keep that subject.', v_bad, (select name from public.classes where id = c);
    end if;
    delete from public.result_subjects r2 where r2.exam_id = p_exam and r2.class_id = c
       and not (r2.subject = any (coalesce(v_names, '{}')));
    i := 0;
    for r in select * from jsonb_array_elements(p_rows) loop
      i := i + 1;
      v_name := btrim(r->>'subject');
      if char_length(coalesce(v_name, '')) = 0 then raise exception 'Write the subject name'; end if;
      insert into public.result_subjects (exam_id, class_id, subject, max_theory, max_practical, pass_marks, grade_only, sort)
      values (p_exam, c, v_name, coalesce(nullif(r->>'max_theory', '')::numeric, 0), coalesce(nullif(r->>'max_practical', '')::numeric, 0),
              nullif(r->>'pass_marks', '')::numeric, coalesce((r->>'grade_only')::boolean, false), i)
      on conflict (exam_id, class_id, subject) do update set max_theory = excluded.max_theory,
        max_practical = excluded.max_practical, pass_marks = excluded.pass_marks, grade_only = excluded.grade_only, sort = excluded.sort;
      v_n := v_n + 1;
    end loop;
  end loop;
  -- full marks lowered below marks already entered?
  if exists (select 1 from public.result_marks m join public.result_subjects s on s.id = m.subject_id
              where s.exam_id = p_exam and s.class_id = any (p_class_ids)
                and (coalesce(m.theory, 0) > s.max_theory or coalesce(m.practical, 0) > s.max_practical)) then
    raise exception 'Some marks already entered are more than the new full marks. Check the full marks.';
  end if;
  perform public._audit('EXAM_SUBJECTS_SAVED', 'result', p_exam::text, jsonb_build_object('classes', p_class_ids, 'subjects', v_n));
  return jsonb_build_object('saved', v_n);
end $$;

-- copy every class's subjects of one exam to another (only classes that have none yet)
create or replace function public.results_copy_subjects(p_from integer, p_to integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_n int;
begin
  perform public._res_admin();
  if not exists (select 1 from public.result_exams where id = p_from) or not exists (select 1 from public.result_exams where id = p_to) then
    raise exception 'Exam not found';
  end if;
  insert into public.result_subjects (exam_id, class_id, subject, max_theory, max_practical, pass_marks, grade_only, sort)
  select p_to, r.class_id, r.subject, r.max_theory, r.max_practical, r.pass_marks, r.grade_only, r.sort
    from public.result_subjects r
   where r.exam_id = p_from
     and not exists (select 1 from public.result_subjects x where x.exam_id = p_to and x.class_id = r.class_id);
  get diagnostics v_n = row_count;
  return jsonb_build_object('copied', v_n);
end $$;

create or replace function public.results_save_settings(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles;
begin
  v_me := public._res_admin();
  if jsonb_typeof(p->'grades') is distinct from 'array' or jsonb_typeof(p->'divisions') is distinct from 'array' then
    raise exception 'Bad grade / division list';
  end if;
  insert into public.result_settings (school_id) values (public.current_school_id()) on conflict (school_id) do nothing;
  update public.result_settings set
    pass_percent = least(greatest(coalesce((p->>'pass_percent')::numeric, 33), 0), 100),
    purak_max = least(greatest(coalesce((p->>'purak_max')::int, 2), 0), 10),
    grades = p->'grades', divisions = p->'divisions',
    rank_scope = case when p->>'rank_scope' = 'section' then 'section' else 'class' end,
    show_rank = coalesce((p->>'show_rank')::boolean, true), show_grade = coalesce((p->>'show_grade')::boolean, true),
    show_division = coalesce((p->>'show_division')::boolean, true), show_photo = coalesce((p->>'show_photo')::boolean, true),
    show_attendance = coalesce((p->>'show_attendance')::boolean, true),
    updated_at = now(), updated_by = v_me.full_name
   where school_id = public.current_school_id();
  perform public._audit('RESULT_SETTINGS_SAVED', 'result', null, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;

-- ---------------------------------------------------------------------
--  marks entry (office)
-- ---------------------------------------------------------------------
create or replace function public.results_sheet(p_exam integer, p_class integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_sess text;
begin
  perform public._res_office();
  select session into v_sess from public.result_exams where id = p_exam;
  if not exists (select 1 from public.result_exams where id = p_exam) then raise exception 'Exam not found'; end if;
  if not exists (select 1 from public.classes where id = p_class) then raise exception 'Class not found'; end if;
  return jsonb_build_object(
    'exam', (select to_jsonb(e) - 'school_id' from public.result_exams e where e.id = p_exam),
    'subjects', coalesce((select jsonb_agg(to_jsonb(r) - 'school_id' order by r.sort, r.subject)
                            from public.result_subjects r where r.exam_id = p_exam and r.class_id = p_class), '[]'),
    'students', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'full_name', s.full_name, 'admission_no', s.admission_no,
                            'section', s.sec, 'father_name', s.father_name) order by s.sec nulls first, s.full_name)
                            from (select s.*, public._stu_section(s.id, v_sess) as sec from public.students s
                                   where s.id in (select public._class_students(p_class, v_sess))) s), '[]'),
    'marks', coalesce((select jsonb_agg(jsonb_build_object('subject_id', m.subject_id, 'student_id', m.student_id,
                          'theory', m.theory, 'practical', m.practical, 'absent', m.absent, 'grade', m.grade))
                         from public.result_marks m join public.result_subjects r on r.id = m.subject_id
                        where r.exam_id = p_exam and r.class_id = p_class), '[]'),
    'remarks', coalesce((select jsonb_object_agg(x.student_id::text, x.remark)
                           from public.result_students x join public.students s on s.id = x.student_id
                          where x.exam_id = p_exam and s.id in (select public._class_students(p_class, v_sess)) and x.remark is not null), '{}'),
    'lock', (select jsonb_build_object('locked_by', l.locked_by, 'locked_at', l.locked_at)
               from public.result_locks l where l.exam_id = p_exam and l.class_id = p_class));
end $$;

-- p_rows: [{student_id, subject_id, theory, practical, absent, grade}]
-- p_remarks: [{student_id, remark}]
create or replace function public.results_save_marks(p_exam integer, p_class integer, p_rows jsonb, p_remarks jsonb default '[]')
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; r jsonb; s public.result_subjects; v_t numeric; v_p numeric; v_ab boolean; v_g text;
        v_n int := 0; v_sid uuid; v_name text; v_sess text;
begin
  v_me := public._res_office();
  select session into v_sess from public.result_exams where id = p_exam;
  if not exists (select 1 from public.result_exams where id = p_exam) then raise exception 'Exam not found'; end if;
  if exists (select 1 from public.result_locks where exam_id = p_exam and class_id = p_class) then
    raise exception 'The marks of this class are locked. Ask the admin to unlock.';
  end if;
  if jsonb_typeof(coalesce(p_rows, '[]')) <> 'array' or jsonb_array_length(coalesce(p_rows, '[]')) > 5000 then raise exception 'Bad marks'; end if;
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]')) loop
    select * into s from public.result_subjects where id = (r->>'subject_id')::int and exam_id = p_exam and class_id = p_class;
    if s.id is null then raise exception 'Subject not found'; end if;
    v_sid := (r->>'student_id')::uuid;
    select full_name into v_name from public.students where id = v_sid and id in (select public._class_students(p_class, v_sess));
    if v_name is null then raise exception 'Student not found in this class'; end if;
    v_ab := coalesce((r->>'absent')::boolean, false);
    v_t := nullif(r->>'theory', '')::numeric; v_p := nullif(r->>'practical', '')::numeric;
    v_g := nullif(upper(btrim(coalesce(r->>'grade', ''))), '');
    if v_ab then v_t := null; v_p := null; end if;
    if s.grade_only then v_t := null; v_p := null; else v_g := null; end if;
    if v_t is not null and (v_t < 0 or v_t > s.max_theory) then
      raise exception '%: % marks must be 0 to %', v_name, s.subject, s.max_theory;
    end if;
    if v_p is not null and (v_p < 0 or v_p > s.max_practical) then
      raise exception '%: % practical marks must be 0 to %', v_name, s.subject, s.max_practical;
    end if;
    if not v_ab and v_t is null and v_p is null and v_g is null then
      delete from public.result_marks where subject_id = s.id and student_id = v_sid;
    else
      insert into public.result_marks (subject_id, student_id, theory, practical, absent, grade, updated_by)
      values (s.id, v_sid, v_t, v_p, v_ab, v_g, v_me.full_name)
      on conflict (subject_id, student_id) do update set theory = excluded.theory, practical = excluded.practical,
        absent = excluded.absent, grade = excluded.grade, updated_by = excluded.updated_by, updated_at = now()
      where (result_marks.theory, result_marks.practical, result_marks.absent, result_marks.grade)
            is distinct from (excluded.theory, excluded.practical, excluded.absent, excluded.grade);
    end if;
    v_n := v_n + 1;
  end loop;
  for r in select * from jsonb_array_elements(coalesce(p_remarks, '[]')) loop
    v_sid := (r->>'student_id')::uuid;
    if not exists (select 1 from public.students where id = v_sid and id in (select public._class_students(p_class, v_sess))) then raise exception 'Student not found in this class'; end if;
    insert into public.result_students (exam_id, student_id, remark)
    values (p_exam, v_sid, nullif(btrim(coalesce(r->>'remark', '')), ''))
    on conflict (exam_id, student_id) do update set remark = excluded.remark, updated_at = now();
  end loop;
  perform public._audit('MARKS_SAVED', 'result', p_exam::text || '/' || p_class::text, jsonb_build_object('cells', v_n));
  return jsonb_build_object('saved', v_n);
end $$;

create or replace function public.results_lock(p_exam integer, p_class integer, p_lock boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles;
begin
  v_me := public._res_admin();
  if not exists (select 1 from public.result_exams where id = p_exam) then raise exception 'Exam not found'; end if;
  if coalesce(p_lock, true) then
    insert into public.result_locks (exam_id, class_id, locked_by) values (p_exam, p_class, v_me.full_name)
    on conflict (exam_id, class_id) do nothing;
  else
    delete from public.result_locks where exam_id = p_exam and class_id = p_class;
  end if;
  perform public._audit(case when coalesce(p_lock, true) then 'MARKS_LOCKED' else 'MARKS_UNLOCKED' end, 'result',
                        p_exam::text || '/' || p_class::text, '{}'::jsonb);
  return jsonb_build_object('locked', coalesce(p_lock, true));
end $$;

-- ---------------------------------------------------------------------
--  results / marksheets
-- ---------------------------------------------------------------------
create or replace function public.results_class(p_exam integer, p_class integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_rows jsonb;
begin
  perform public._res_office();
  if not exists (select 1 from public.result_exams where id = p_exam) then raise exception 'Exam not found'; end if;
  if not exists (select 1 from public.classes where id = p_class) then raise exception 'Class not found'; end if;
  v_rows := public._result_calc(p_exam, p_class::smallint, null);
  return jsonb_build_object(
    'exam', (select to_jsonb(e) - 'school_id' from public.result_exams e where e.id = p_exam),
    'class', (select jsonb_build_object('id', c.id, 'name', c.name) from public.classes c where c.id = p_class),
    'settings', (select to_jsonb(x) - 'school_id' from public.result_settings x where x.school_id = public.current_school_id()),
    'subjects', coalesce((select jsonb_agg(to_jsonb(r) - 'school_id' order by r.sort, r.subject)
                            from public.result_subjects r where r.exam_id = p_exam and r.class_id = p_class), '[]'),
    'locked', exists (select 1 from public.result_locks where exam_id = p_exam and class_id = p_class),
    'rows', v_rows);
end $$;

create or replace function public.results_student(p_exam integer, p_student uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_class smallint; v jsonb;
begin
  perform public._res_office();
  if not exists (select 1 from public.result_exams where id = p_exam) then raise exception 'Exam not found'; end if;
  v_class := public._stu_class(p_student, (select session from public.result_exams where id = p_exam));
  if v_class is null or not exists (select 1 from public.students where id = p_student) then raise exception 'Student not found'; end if;
  -- rank needs the whole class
  select x into v from jsonb_array_elements(public._result_calc(p_exam, v_class, null)) x where x->>'student_id' = p_student::text;
  return jsonb_build_object(
    'exam', (select to_jsonb(e) - 'school_id' from public.result_exams e where e.id = p_exam),
    'settings', (select to_jsonb(x) - 'school_id' from public.result_settings x where x.school_id = public.current_school_id()),
    'row', v);
end $$;

-- ---------------------------------------------------------------------
--  exam timetable
-- ---------------------------------------------------------------------
create or replace function public.timetable_get(p_exam integer)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public._res_office();
  if not exists (select 1 from public.result_exams where id = p_exam) then raise exception 'Exam not found'; end if;
  return jsonb_build_object(
    'exam', (select to_jsonb(e) - 'school_id' from public.result_exams e where e.id = p_exam),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'class_id', t.class_id, 'class_name', c.name,
                         'exam_date', t.exam_date, 'start_time', to_char(t.start_time, 'HH24:MI'),
                         'end_time', to_char(t.end_time, 'HH24:MI'), 'subject', t.subject, 'note', t.note)
                         order by c.sort_order, t.exam_date, t.start_time nulls first, t.subject)
                        from public.exam_timetable t join public.classes c on c.id = t.class_id
                       where t.exam_id = p_exam), '[]'));
end $$;

-- p_rows: [{exam_date, start_time, end_time, subject, note}] replace the timetable of every class in p_class_ids
create or replace function public.timetable_save(p_exam integer, p_class_ids integer[], p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare c int; r jsonb; v_n int := 0; v_clash text;
begin
  perform public._res_admin();
  if not exists (select 1 from public.result_exams where id = p_exam) then raise exception 'Exam not found'; end if;
  if coalesce(array_length(p_class_ids, 1), 0) = 0 then raise exception 'Choose a class'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 40 then raise exception 'Bad timetable'; end if;
  foreach c in array p_class_ids loop
    if not exists (select 1 from public.classes where id = c) then raise exception 'Class not found'; end if;
    delete from public.exam_timetable where exam_id = p_exam and class_id = c;
    for r in select * from jsonb_array_elements(p_rows) loop
      if nullif(r->>'exam_date', '') is null then raise exception 'Choose the date for %', coalesce(r->>'subject', 'every paper'); end if;
      if char_length(btrim(coalesce(r->>'subject', ''))) = 0 then raise exception 'Write the subject'; end if;
      insert into public.exam_timetable (exam_id, class_id, exam_date, start_time, end_time, subject, note)
      values (p_exam, c, (r->>'exam_date')::date, nullif(r->>'start_time', '')::time, nullif(r->>'end_time', '')::time,
              btrim(r->>'subject'), nullif(btrim(coalesce(r->>'note', '')), ''));
      v_n := v_n + 1;
    end loop;
  end loop;
  -- two papers of one class at the same time on the same day
  select string_agg(distinct format('%s %s', c2.name, to_char(a.exam_date, 'DD Mon')), ', ') into v_clash
    from public.exam_timetable a join public.exam_timetable b
      on b.exam_id = a.exam_id and b.class_id = a.class_id and b.exam_date = a.exam_date and b.id > a.id
     and (a.start_time is null or b.start_time is null
          or (a.start_time < coalesce(b.end_time, b.start_time + interval '3 hours')
              and b.start_time < coalesce(a.end_time, a.start_time + interval '3 hours')))
    join public.classes c2 on c2.id = a.class_id
   where a.exam_id = p_exam and a.class_id = any (p_class_ids);
  perform public._audit('TIMETABLE_SAVED', 'result', p_exam::text, jsonb_build_object('classes', p_class_ids, 'papers', v_n));
  return jsonb_build_object('saved', v_n, 'clash', v_clash);
end $$;

-- ---------------------------------------------------------------------
--  WhatsApp: result (kind "result") and timetable (kind "exam_tt"),
--  id = "<exam id>:<student id>"
-- ---------------------------------------------------------------------
alter table public.wa_messages drop constraint if exists wa_messages_kind_check;
alter table public.wa_messages add constraint wa_messages_kind_check
  check (kind in ('complaint', 'monthly', 'summary', 'documents', 'absence', 'fees', 'fee_receipt', 'result', 'exam_tt'));

create or replace function public._result_wa_mark(p_kind text, p_id text, p_by text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_exam int; v_sid uuid; v_ref text;
begin
  if p_id !~ '^[0-9]+:[0-9a-fA-F-]{36}$' then raise exception 'Record not found'; end if;
  v_exam := split_part(p_id, ':', 1)::int; v_sid := split_part(p_id, ':', 2)::uuid;
  if not exists (select 1 from public.result_exams where id = v_exam and school_id = public.current_school_id()) then
    raise exception 'Exam not found';
  end if;
  select admission_no into v_ref from public.students where id = v_sid and school_id = public.current_school_id();
  if v_ref is null then raise exception 'Student not found'; end if;
  if p_kind = 'result' then
    insert into public.result_students (exam_id, student_id, parent_notified_at, parent_notified_by)
    values (v_exam, v_sid, now(), p_by)
    on conflict (exam_id, student_id) do update set parent_notified_at = now(), parent_notified_by = p_by, updated_at = now();
  else
    insert into public.result_students (exam_id, student_id, tt_notified_at)
    values (v_exam, v_sid, now())
    on conflict (exam_id, student_id) do update set tt_notified_at = now(), updated_at = now();
  end if;
  perform public._audit('WHATSAPP_SENT_TO_PARENT', p_kind, v_ref, jsonb_build_object('exam', v_exam));
  return jsonb_build_object('sent_at', now(), 'sent_by', p_by);
end $$;
revoke all on function public._result_wa_mark(text, text, text) from public, anon, authenticated;

create or replace function public.mark_parent_notified(p_kind text, p_id text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_at timestamptz; v_by text; v_ref text; v_sid uuid; v_month date;
        v_type text; v_status text; v_resolved boolean := false; v_n int;
begin
  select * into v_me from public.profiles where id = auth.uid() and is_active;
  if v_me.id is null or public.my_role() not in ('admin','office_staff') then
    raise exception 'Only admin / office can send WhatsApp messages' using errcode = '42501';
  end if;
  if p_kind in ('result', 'exam_tt') then
    return public._result_wa_mark(p_kind, p_id, v_me.full_name);
  end if;
  if p_kind = 'fees' then
    select admission_no into v_ref from public.students where id = p_id::uuid;
    if v_ref is null then raise exception 'Student not found'; end if;
    insert into public.fee_followups (student_id, session, kind, note, created_by)
    values (p_id::uuid, public.academic_session_for(now()), 'whatsapp', 'Fee reminder sent on WhatsApp', v_me.full_name);
    perform public._audit('WHATSAPP_SENT_TO_PARENT', 'fees', v_ref, '{}'::jsonb);
    return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name);
  end if;
  if p_kind = 'fee_receipt' then
    update public.fee_payments set parent_notified_at = now(), parent_notified_by = v_me.full_name
     where id = p_id::bigint and not cancelled returning receipt_no into v_ref;
    if v_ref is null then raise exception 'Receipt not found'; end if;
    perform public._audit('WHATSAPP_SENT_TO_PARENT', 'fee_receipt', v_ref, '{}'::jsonb);
    return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name);
  end if;
  if p_kind = 'absence' then
    select admission_no into v_ref from public.students where id = p_id::uuid;
    if v_ref is null then raise exception 'Student not found'; end if;
    insert into public.attendance_alerts (student_id, sent_by) values (p_id::uuid, v_me.full_name);
    perform public._audit('WHATSAPP_SENT_TO_PARENT', 'absence', v_ref, '{}'::jsonb);
    return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name);
  end if;
  if p_kind = 'documents' then
    select admission_no into v_ref from public.students where id = p_id::uuid;
    if v_ref is null then raise exception 'Student not found'; end if;
    update public.student_documents set parent_notified_at = now(), parent_notified_by = v_me.full_name,
           notify_count = notify_count + 1, updated_at = now()
     where student_id = p_id::uuid and status = 'pending';
    get diagnostics v_n = row_count;
    if v_n = 0 then raise exception 'No pending documents for this student'; end if;
    perform public._audit('WHATSAPP_SENT_TO_PARENT', 'documents', v_ref, jsonb_build_object('documents', v_n));
    return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name, 'documents', v_n);
  end if;
  if p_kind = 'complaint' then
    select parent_notified_at, parent_notified_by, complaint_no, record_type, status
      into v_at, v_by, v_ref, v_type, v_status
      from public.complaints where id = p_id::uuid and not is_archived for update;
    if v_ref is null then raise exception 'Record not found'; end if;
    if v_at is not null then
      raise exception 'Already sent to parent on % by %', to_char(v_at at time zone 'Asia/Kolkata', 'DD Mon YYYY, HH12:MI AM'), v_by;
    end if;
    if v_type = 'complaint' and v_status is distinct from 'Resolved' then
      update public.complaints set
        parent_notified_at = now(), parent_notified_by = v_me.full_name,
        status = 'Resolved',
        resolution_date = greatest(coalesce(resolution_date, (now() at time zone 'Asia/Kolkata')::date), complaint_date),
        action_taken = coalesce(nullif(btrim(coalesce(action_taken, '')), ''), 'Parent informed on WhatsApp'),
        last_updated_by = auth.uid()
      where id = p_id::uuid;
      v_resolved := true;
    else
      update public.complaints set parent_notified_at = now(), parent_notified_by = v_me.full_name where id = p_id::uuid;
    end if;
    perform public._audit('WHATSAPP_SENT_TO_PARENT', p_kind, v_ref, jsonb_build_object('resolved', v_resolved));
    return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name, 'resolved', v_resolved);
  elsif p_kind = 'monthly' then
    select m.student_id, m.month into v_sid, v_month from public.monthly_progress m where m.id = p_id::bigint;
  elsif p_kind = 'summary' then
    select x.student_id, x.month into v_sid, v_month from public.monthly_summary x where x.id = p_id::bigint;
  else
    raise exception 'Unknown record type';
  end if;
  if v_sid is null then raise exception 'Record not found'; end if;
  select admission_no || ' ' || to_char(v_month, 'YYYY-MM') into v_ref from public.students where id = v_sid;
  insert into public.monthly_summary (student_id, month) values (v_sid, v_month) on conflict (student_id, month) do nothing;
  select parent_notified_at, parent_notified_by into v_at, v_by
    from public.monthly_summary where student_id = v_sid and month = v_month for update;
  if v_at is not null then
    raise exception 'Already sent to parent on % by %', to_char(v_at at time zone 'Asia/Kolkata', 'DD Mon YYYY, HH12:MI AM'), v_by;
  end if;
  update public.monthly_summary set parent_notified_at = now(), parent_notified_by = v_me.full_name, updated_at = now()
   where student_id = v_sid and month = v_month;
  perform public._audit('WHATSAPP_SENT_TO_PARENT', 'monthly', v_ref, '{}'::jsonb);
  return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name);
end $$;

-- a failed WhatsApp send undoes the "sent" mark
create or replace function public.wa_failed(p_wamid text, p_error text)
returns void language plpgsql security definer set search_path = public as $$
declare w public.wa_messages; v_sid uuid; v_month date;
begin
  select * into w from public.wa_messages where wamid = p_wamid for update;
  if w.id is null or w.status = 'failed' then return; end if;
  update public.wa_messages set status = 'failed', error = left(p_error, 500), updated_at = now() where id = w.id;
  if w.kind in ('documents', 'absence', 'fees') then return; end if;
  perform set_config('shs.wa_undo', '1', true);
  if w.kind = 'result' then
    update public.result_students set parent_notified_at = null, parent_notified_by = null
     where exam_id = split_part(w.record_id, ':', 1)::int and student_id = split_part(w.record_id, ':', 2)::uuid;
  elsif w.kind = 'exam_tt' then
    update public.result_students set tt_notified_at = null
     where exam_id = split_part(w.record_id, ':', 1)::int and student_id = split_part(w.record_id, ':', 2)::uuid;
  elsif w.kind = 'fee_receipt' then
    update public.fee_payments set parent_notified_at = null, parent_notified_by = null where id = w.record_id::bigint;
  elsif w.kind = 'complaint' then
    update public.complaints set parent_notified_at = null, parent_notified_by = null
     where id = w.record_id::uuid;
    if w.resolved and w.prev_status is not null then

      update public.complaints set
        status = w.prev_status,
        resolution_date = case when w.prev_status = 'Resolved' then resolution_date else null end,
        action_taken = case when action_taken = 'Parent informed on WhatsApp' then null else action_taken end
       where id = w.record_id::uuid and status = 'Resolved';
    end if;
  else
    if w.kind = 'monthly' then
      select student_id, month into v_sid, v_month from public.monthly_progress where id = w.record_id::bigint;
    else
      select student_id, month into v_sid, v_month from public.monthly_summary where id = w.record_id::bigint;
    end if;
    update public.monthly_summary set parent_notified_at = null, parent_notified_by = null, updated_at = now()
     where student_id = v_sid and month = v_month;
  end if;
  perform set_config('shs.wa_undo', '', true);
end $$;

-- ---------------------------------------------------------------------
--  run the result functions as tenant_fn (only the caller's school)
-- ---------------------------------------------------------------------
do $$
declare f text;
begin
  foreach f in array array[
    'public.results_setup(text)',
    'public.results_save_exam(integer, text, text, text, date, date, date, boolean, boolean)',
    'public.results_save_subjects(integer, integer[], jsonb)',
    'public.results_copy_subjects(integer, integer)',
    'public.results_save_settings(jsonb)',
    'public.results_sheet(integer, integer)',
    'public.results_save_marks(integer, integer, jsonb, jsonb)',
    'public.results_lock(integer, integer, boolean)',
    'public.results_class(integer, integer)',
    'public.results_student(integer, uuid)',
    'public.timetable_get(integer)',
    'public.timetable_save(integer, integer[], jsonb)']
  loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
alter function public._result_calc(integer, smallint, uuid) owner to tenant_fn;
alter function public._result_wa_mark(text, text, text) owner to tenant_fn;
grant execute on function public._result_wa_mark(text, text, text) to tenant_fn;
