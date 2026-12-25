-- 54  ABSENT IN AN EXAM: every AB typed in Marks Entry is kept as a record (which subject, when). When the marks are
--     given later (the child sat the test afterwards) the record stays, with the date, and the number shows apart as "late".
create table if not exists public.exam_absences (
  subject_id integer not null references public.result_subjects(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  school_id  uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  absent_at  timestamptz not null default now(),
  absent_by  text,
  late_on    date,
  late_by    text,
  primary key (subject_id, student_id)
);
create index if not exists exam_absences_student on public.exam_absences (student_id);
create index if not exists exam_absences_school on public.exam_absences (school_id);
alter table public.exam_absences enable row level security;
revoke all on public.exam_absences from anon, public, authenticated;
grant select, insert, update, delete on public.exam_absences to tenant_fn;
drop trigger if exists a0_tenant_fill on public.exam_absences;
create trigger a0_tenant_fill before insert on public.exam_absences for each row execute function public._tenant_fill();
drop trigger if exists a0_tenant_lock on public.exam_absences;
create trigger a0_tenant_lock before update of school_id on public.exam_absences for each row execute function public._tenant_lock();
drop policy if exists tenant_fn_all on public.exam_absences;
create policy tenant_fn_all on public.exam_absences for all to tenant_fn
  using (school_id = (select public.current_school_id())) with check (school_id = (select public.current_school_id()));

-- the AB marks that are there today
insert into public.exam_absences (subject_id, student_id, school_id, absent_at, absent_by)
select m.subject_id, m.student_id, m.school_id, m.updated_at, m.updated_by from public.result_marks m where m.absent
on conflict do nothing;

/** called for every saved mark. r may hold: late = false (the AB was a mistake: no record), late_on = the day of the later test */
create or replace function public._exam_absence_sync(p_subject integer, p_student uuid, p_absent boolean, p_has boolean, p_by text, r jsonb)
returns void language plpgsql set search_path = public as $$
declare v_today date := (now() at time zone 'Asia/Kolkata')::date; v_on date := nullif(r->>'late_on', '')::date;
begin
  if p_absent then
    insert into public.exam_absences (subject_id, student_id, absent_by) values (p_subject, p_student, p_by)
    on conflict (subject_id, student_id) do update set late_on = null, late_by = null;
  elsif (r->>'late')::boolean is false then
    delete from public.exam_absences where subject_id = p_subject and student_id = p_student;
  elsif p_has then
    if v_on is not null and (v_on > v_today or v_on < v_today - 400) then raise exception 'The date of the later test is not right'; end if;
    update public.exam_absences set late_on = coalesce(v_on, late_on, v_today), late_by = case when late_on is null or v_on is distinct from late_on then p_by else late_by end
     where subject_id = p_subject and student_id = p_student;
  else
    update public.exam_absences set late_on = null, late_by = null where subject_id = p_subject and student_id = p_student;
  end if;
end $$;
alter function public._exam_absence_sync(integer, uuid, boolean, boolean, text, jsonb) owner to tenant_fn;
revoke all on function public._exam_absence_sync(integer, uuid, boolean, boolean, text, jsonb) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.tmarks_save(p_subject integer, p_rows jsonb, p_teacher text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v public.profiles; v_name text; s public.result_subjects; e public.result_exams; r jsonb; v_give text[];
        v_t numeric; v_p numeric; v_ab boolean; v_g text; v_sid uuid; v_stu text; v_n int := 0;
begin
  v := public._tm_user();
  v_name := public._tm_name(v, p_teacher);
  select * into s from public.result_subjects where id = p_subject;
  if s.id is null then raise exception 'Subject not found'; end if;
  select * into e from public.result_exams where id = s.exam_id;
  if exists (select 1 from public.result_locks where exam_id = s.exam_id and class_id = s.class_id) then
    raise exception 'The admin has locked the marks of this class. Ask the admin to unlock.';
  end if;
  if v.role = 'teacher' then
    v_give := public._tm_givers(s.class_id, s.subject);
    if cardinality(v_give) > 0 and not exists (select 1 from unnest(v_give) g where lower(g) = lower(v_name)) then
      raise exception '% of this class is given to %. You can enter marks only in your own subjects.', s.subject, array_to_string(v_give, ', ');
    end if;
  end if;
  if jsonb_typeof(coalesce(p_rows, '[]')) <> 'array' or jsonb_array_length(coalesce(p_rows, '[]')) > 500 then raise exception 'Bad marks'; end if;
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]')) loop
    v_sid := (r->>'student_id')::uuid;
    select full_name into v_stu from public.students where id = v_sid and id in (select public._class_students(s.class_id, e.session));
    if v_stu is null then raise exception 'Student not found in this class'; end if;
    v_ab := coalesce((r->>'absent')::boolean, false);
    v_t := nullif(r->>'theory', '')::numeric; v_p := nullif(r->>'practical', '')::numeric;
    v_g := nullif(upper(btrim(coalesce(r->>'grade', ''))), '');
    if v_ab then v_t := null; v_p := null; end if;
    if s.grade_only then v_t := null; v_p := null; v_ab := false; else v_g := null; end if;
    if v_g is not null and v_g !~ '^[A-Z][+-]?$' then raise exception '%: grade must be like A+, A, B', v_stu; end if;
    if v_t is not null and (v_t < 0 or v_t > s.max_theory) then
      raise exception '%: % marks must be 0 to %', v_stu, s.subject, trim_scale(s.max_theory);
    end if;
    if v_p is not null and (v_p < 0 or v_p > s.max_practical) then
      raise exception '%: % practical marks must be 0 to %', v_stu, s.subject, trim_scale(s.max_practical);
    end if;
    if not v_ab and v_t is null and v_p is null and v_g is null then
      delete from public.result_marks where subject_id = s.id and student_id = v_sid;
    else
      insert into public.result_marks (subject_id, student_id, theory, practical, absent, grade, updated_by)
      values (s.id, v_sid, v_t, v_p, v_ab, v_g, v_name)
      on conflict (subject_id, student_id) do update set theory = excluded.theory, practical = excluded.practical,
        absent = excluded.absent, grade = excluded.grade, updated_by = excluded.updated_by, updated_at = now()
      where (result_marks.theory, result_marks.practical, result_marks.absent, result_marks.grade)
            is distinct from (excluded.theory, excluded.practical, excluded.absent, excluded.grade);
    end if;
    perform public._exam_absence_sync(s.id, v_sid, v_ab, v_t is not null or v_p is not null or v_g is not null, v_name, r);
    v_n := v_n + 1;
  end loop;
  perform public._audit('MARKS_SAVED', 'result', s.exam_id::text || '/' || s.class_id::text,
                        jsonb_build_object('cells', v_n, 'subject', s.subject, 'by', v_name));
  return jsonb_build_object('saved', v_n, 'by', v_name);
end $function$;

CREATE OR REPLACE FUNCTION public.results_save_marks(p_exam integer, p_class integer, p_rows jsonb, p_remarks jsonb DEFAULT '[]'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
    perform public._exam_absence_sync(s.id, v_sid, v_ab, v_t is not null or v_p is not null or v_g is not null, v_me.full_name, r);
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
end $function$;

CREATE OR REPLACE FUNCTION public.results_sheet(p_exam integer, p_class integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
    'abs', coalesce((select jsonb_agg(jsonb_build_object('subject_id', a.subject_id, 'student_id', a.student_id, 'late_on', a.late_on, 'late_by', a.late_by))
                       from public.exam_absences a join public.result_subjects r on r.id = a.subject_id
                      where r.exam_id = p_exam and r.class_id = p_class), '[]'),
    'remarks', coalesce((select jsonb_object_agg(x.student_id::text, x.remark)
                           from public.result_students x join public.students s on s.id = x.student_id
                          where x.exam_id = p_exam and s.id in (select public._class_students(p_class, v_sess)) and x.remark is not null), '{}'),
    'lock', (select jsonb_build_object('locked_by', l.locked_by, 'locked_at', l.locked_at)
               from public.result_locks l where l.exam_id = p_exam and l.class_id = p_class));
end $function$;

CREATE OR REPLACE FUNCTION public.tmarks_sheet(p_subject integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v public.profiles; s public.result_subjects; e public.result_exams;
begin
  v := public._tm_user();
  select * into s from public.result_subjects where id = p_subject;
  if s.id is null then raise exception 'Subject not found'; end if;
  select * into e from public.result_exams where id = s.exam_id;
  return jsonb_build_object(
    'subject', jsonb_build_object('id', s.id, 'subject', s.subject, 'max_theory', s.max_theory, 'max_practical', s.max_practical,
                                  'grade_only', s.grade_only, 'class_id', s.class_id),
    'exam', jsonb_build_object('id', e.id, 'name', e.name, 'session', e.session),
    'class_name', (select name from public.classes where id = s.class_id),
    'students', coalesce((select jsonb_agg(jsonb_build_object('id', x.id, 'full_name', x.full_name, 'admission_no', x.admission_no,
                            'section', x.sec, 'roll_no', x.roll_no)
                            order by x.sec nulls first, x.seq nulls last, x.full_name)
                            from (select st.id, st.full_name, st.admission_no, public._stu_section(st.id, e.session) as sec,
                                         ro.roll_no, ro.seq
                                    from public.students st
                                    left join public.student_rolls ro on ro.student_id = st.id and ro.session = e.session
                                   where st.id in (select public._class_students(s.class_id, e.session))) x), '[]'),
    'marks', coalesce((select jsonb_agg(jsonb_build_object('student_id', m.student_id, 'theory', m.theory, 'practical', m.practical,
                         'absent', m.absent, 'grade', m.grade, 'updated_by', m.updated_by, 'updated_at', m.updated_at))
                         from public.result_marks m where m.subject_id = s.id), '[]'),
    'abs', coalesce((select jsonb_agg(jsonb_build_object('subject_id', a.subject_id, 'student_id', a.student_id, 'late_on', a.late_on, 'late_by', a.late_by))
                       from public.exam_absences a where a.subject_id = s.id), '[]'),
    'lock', (select jsonb_build_object('locked_by', l.locked_by, 'locked_at', l.locked_at)
               from public.result_locks l where l.exam_id = s.exam_id and l.class_id = s.class_id));
end $function$;

CREATE OR REPLACE FUNCTION public._result_calc(p_exam integer, p_class smallint, p_student uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public'
AS $function$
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
           coalesce(m.absent, false) as absent, case when not m.absent then a.late_on end as late_on, m.theory, m.practical, m.grade,
           coalesce(m.theory, 0) + coalesce(m.practical, 0) as tot
      from stu cross join sub
      left join public.result_marks m on m.subject_id = sub.id and m.student_id = stu.id
      left join public.exam_absences a on a.subject_id = sub.id and a.student_id = stu.id
  ), agg as (
    select sid,
           coalesce(sum(tot) filter (where not grade_only), 0) as total,
           coalesce(sum(mx) filter (where not grade_only), 0) as max_total,
           count(*) filter (where not grade_only) as n_marks,
           count(*) filter (where not grade_only and not has) as missing,
           count(*) filter (where not grade_only and has and (absent or tot < passm)) as failed,
           coalesce(jsonb_agg(jsonb_build_object('subject_id', sub_id, 'subject', subject, 'grade_only', grade_only,
              'max', mx, 'max_theory', max_theory, 'max_practical', max_practical, 'pass_marks', round(passm, 2),
              'theory', theory, 'practical', practical, 'absent', absent, 'entered', has, 'late_on', case when has then late_on end,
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
end $function$;

CREATE OR REPLACE FUNCTION public.parent_view(p_token text, p_key text, p_student uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare k public.id_cards; d public.parent_devices; st public.students; x public.parent_page_settings; me uuid; v_ses text; v_today date := (now() at time zone 'Asia/Kolkata')::date;
        v_from date; fee jsonb; v_kids jsonb; v_exams jsonb := '[]'::jsonb; e record; r jsonb; v_id uuid;
begin
  k := public._parent_card(p_token);
  if k.id is null then return jsonb_build_object('ok', false, 'why', 'card'); end if;
  select v.* into d from public.parent_devices v join public.parent_pins p on p.student_id = v.student_id and p.ver = v.ver
   where v.key_hash = encode(sha256(convert_to(coalesce(p_key, ''), 'UTF8')), 'hex') and v.student_id = k.student_id and v.last_seen > now() - interval '180 days';
  if d.id is null then return jsonb_build_object('ok', false, 'why', 'ask'); end if;
  me := k.school_id;
  select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.full_name, 'class', c.name) order by c.sort_order desc, s.full_name) into v_kids
    from public.students s join public.classes c on c.id = s.class_id
   where s.school_id = me and s.is_active and s.id = any (public._parent_family(k.student_id));
  v_id := coalesce(p_student, k.student_id);
  if not exists (select 1 from jsonb_array_elements(v_kids) j where (j->>'id')::uuid = v_id) then v_id := k.student_id; end if;
  select * into st from public.students where id = v_id;
  select * into x from public.parent_page_settings where school_id = me;
  v_ses := public.academic_session_for(now()); v_from := make_date(left(v_ses, 4)::int, 4, 1);
  if d.last_seen < now() - interval '30 minutes' then update public.parent_pins set opens = opens + 1, last_open = now() where student_id = k.student_id; end if;
  update public.parent_devices set last_seen = now() where id = d.id;
  if coalesce(x.show_fees, true) then
    fee := public._fee_calc(st.id, v_ses, v_today);
    fee := jsonb_build_object('total', fee->'year_total', 'paid', fee->'paid', 'due', fee->'balance_now',
      'inst', (select coalesce(jsonb_agg(jsonb_build_object('name', i->'name', 'date', i->'due_date', 'amount', i->'amount', 'paid', i->'paid', 'balance', i->'balance', 'is_due', i->'is_due')), '[]') from jsonb_array_elements(fee->'installments') i),
      'receipts', (select coalesce(jsonb_agg(jsonb_build_object('no', y.receipt_no, 'date', y.paid_on, 'amount', y.amount + y.fine, 'mode', y.mode) order by y.paid_on desc, y.id desc), '[]')
                     from public.fee_payments y where y.student_id = st.id and y.session = v_ses and not y.cancelled));
  end if;
  for e in select * from public.result_exams where school_id = me and session = v_ses and id = any (coalesce(x.exam_ids, '{}')) order by sort desc, id desc loop
    r := public._result_calc(e.id, st.class_id, st.id)->0;
    if r is null or not exists (select 1 from jsonb_array_elements(r->'subjects') s where (s->>'entered')::boolean) then continue; end if;
    v_exams := v_exams || jsonb_build_object('name', e.name, 'total', r->'total', 'max', r->'max_total', 'percent', case when r->>'result' = 'incomplete' then null else r->'percent' end, 'result', r->'result',
      'subjects', (select jsonb_agg(jsonb_build_object('s', s->'subject', 'm', s->'total', 'x', s->'max', 'g', case when (s->>'grade_only')::boolean then s->'grade' end, 'ab', s->'absent', 'in', s->'entered', 'lt', s->'late_on')) from jsonb_array_elements(r->'subjects') s));
  end loop;
  return jsonb_build_object('ok', true, 'today', v_today, 'session', v_ses,
    'school', (select jsonb_build_object('name', school_name, 'phone', phone) from public.school_settings where school_id = me limit 1),
    'kids', v_kids,
    'student', jsonb_build_object('id', st.id, 'name', st.full_name, 'father', st.father_name, 'class', (select name from public.classes where id = st.class_id), 'photo_path', st.photo_path,
       'roll', (select roll_no from public.student_rolls where student_id = st.id and session = v_ses)),
    'days', (select coalesce(jsonb_agg(jsonb_build_object('d', a.date, 's', case when m.status = 'absent' then 'a' when m.status = 'leave' then 'l' else 'p' end) order by a.date), '[]')
               from public.attendance_days a left join public.attendance_marks m on m.student_id = st.id and m.date = a.date
              where a.school_id = me and a.class_id = st.class_id and a.date between v_from and v_today),
    'months', (select coalesce(jsonb_agg(jsonb_build_object('m', y.month, 'w', y.working_days, 'p', y.present_days, 'pr', y.principal_remark) order by y.month desc), '[]')
                 from public.monthly_summary y where y.student_id = st.id and y.month >= v_from),
    'holidays', (select coalesce(jsonb_agg(jsonb_build_object('d', h.date, 'n', h.name)), '[]') from public.attendance_holidays h where h.school_id = me and h.date >= v_from),
    'fees', fee, 'exams', v_exams,
    'progress', (select coalesce(jsonb_agg(jsonb_build_object('m', q.month, 's', q.subject, 'b', q.behaviour, 'st', q.studies) order by q.month desc, q.subject), '[]')
                   from public.monthly_progress q where q.student_id = st.id and q.month >= v_from and (q.behaviour is not null or q.studies is not null)),
    -- complaints: only those already sent home. The teacher's own words and name are never sent.
    'notes', case when coalesce(x.show_complaints, true) then (select coalesce(jsonb_agg(jsonb_build_object('t', case when c.record_type = 'appreciation' then 'g' else 'c' end,
                    'c', coalesce(to_jsonb(c.categories), jsonb_build_array(c.category)), 's', coalesce(to_jsonb(c.subjects), '[]'), 'd', coalesce(c.complaint_date, c.created_at::date)) order by c.created_at desc), '[]')
                    from public.complaints c where c.student_id = st.id and c.academic_session = v_ses and not coalesce(c.is_archived, false) and (c.record_type = 'appreciation' or c.parent_notified_at is not null)) end,
    'papers', (select coalesce(jsonb_agg(jsonb_build_object('e', z.name, 'd', t.exam_date, 'f', t.start_time, 'o', t.end_time, 's', t.subject) order by t.exam_date, t.start_time), '[]')
                 from public.exam_timetable t join public.result_exams z on z.id = t.exam_id where z.school_id = me and z.session = v_ses and t.class_id = st.class_id and t.exam_date >= v_today));
end $function$;

/** who was absent in which paper, and who gave it later. p_exam null = every exam of the session */
create or replace function public.exam_absences_list(p_session text, p_exam integer default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public._res_office();
  return coalesce((select jsonb_agg(jsonb_build_object('student_id', s.id, 'full_name', s.full_name, 'admission_no', s.admission_no, 'father_name', s.father_name,
             'parent_phone', s.parent_phone, 'section', public._stu_section(s.id, e.session), 'class_id', c.id, 'class_name', c.name, 'exam_id', e.id, 'exam', e.name,
             'subject_id', r.id, 'subject', r.subject, 'max_theory', r.max_theory, 'max_practical', r.max_practical,
             'theory', m.theory, 'practical', m.practical, 'has', m.id is not null and not m.absent, 'absent_at', a.absent_at, 'absent_by', a.absent_by, 'late_on', a.late_on, 'late_by', a.late_by,
             'locked', l.exam_id is not null) order by e.sort, e.id, c.sort_order, s.full_name, r.sort, r.subject)
     from public.exam_absences a join public.result_subjects r on r.id = a.subject_id join public.result_exams e on e.id = r.exam_id
     join public.classes c on c.id = r.class_id join public.students s on s.id = a.student_id and s.is_active
     left join public.result_marks m on m.subject_id = a.subject_id and m.student_id = a.student_id
     left join public.result_locks l on l.exam_id = r.exam_id and l.class_id = r.class_id
    where a.school_id = public.current_school_id() and e.session = p_session and (p_exam is null or e.id = p_exam)), '[]'::jsonb);
end $$;

/** one child, one paper, from the Absent list: marks of the later test, or p_mistake = the AB was wrong.
    The admin may do it on locked marks too (only for a child who was absent) */
create or replace function public.exam_late_mark(p_subject integer, p_student uuid, p_theory numeric, p_practical numeric, p_on date, p_mistake boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.profiles; s public.result_subjects;
begin
  v := public._res_office();
  select * into s from public.result_subjects where id = p_subject and school_id = public.current_school_id();
  if s.id is null or not exists (select 1 from public.exam_absences where subject_id = p_subject and student_id = p_student) then raise exception 'This child is not in the absent list'; end if;
  if public.my_role() <> 'admin' and exists (select 1 from public.result_locks where exam_id = s.exam_id and class_id = s.class_id) then
    raise exception 'The marks of this class are locked. Ask the admin.';
  end if;
  if p_theory is null and p_practical is null and not p_mistake then raise exception 'Write the marks'; end if;
  if p_theory is not null and (p_theory < 0 or p_theory > s.max_theory) then raise exception 'Marks must be 0 to %', trim_scale(s.max_theory); end if;
  if p_practical is not null and (p_practical < 0 or p_practical > s.max_practical) then raise exception 'Practical marks must be 0 to %', trim_scale(s.max_practical); end if;
  if p_theory is null and p_practical is null then
    delete from public.result_marks where subject_id = s.id and student_id = p_student;
  else
    insert into public.result_marks (subject_id, student_id, theory, practical, absent, updated_by) values (s.id, p_student, p_theory, p_practical, false, v.full_name)
    on conflict (subject_id, student_id) do update set theory = excluded.theory, practical = excluded.practical, absent = false, updated_by = excluded.updated_by, updated_at = now();
  end if;
  perform public._exam_absence_sync(s.id, p_student, false, p_theory is not null or p_practical is not null, v.full_name,
                                    case when p_mistake then '{"late": false}'::jsonb else jsonb_build_object('late_on', p_on) end);
  perform public._audit(case when p_mistake then 'ABSENT_WAS_MISTAKE' else 'LATE_MARKS_SAVED' end, 'result', s.exam_id::text || '/' || s.class_id::text,
                        jsonb_build_object('subject', s.subject, 'student', (select full_name from public.students where id = p_student), 'by', v.full_name));
  return jsonb_build_object('ok', true);
end $$;
alter function public.exam_absences_list(text, integer) owner to tenant_fn;
alter function public.exam_late_mark(integer, uuid, numeric, numeric, date, boolean) owner to tenant_fn;
revoke all on function public.exam_absences_list(text, integer), public.exam_late_mark(integer, uuid, numeric, numeric, date, boolean) from public, anon;
grant execute on function public.exam_absences_list(text, integer), public.exam_late_mark(integer, uuid, numeric, numeric, date, boolean) to authenticated;
