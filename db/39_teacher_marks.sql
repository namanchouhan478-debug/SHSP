-- =====================================================================
--  39  MARKS ENTRY FOR TEACHERS
--  A teacher (own login or the shared teacher login + their name) enters
--  the marks of ONE subject of ONE class in ONE exam. Subjects and full
--  marks come from the Results set-up made by the admin. A class whose
--  marks the admin has locked cannot be changed. Teachers do not see
--  totals, ranks or results — those stay on the admin / office Results page.
-- =====================================================================

create or replace function public._tm_user()
returns public.profiles language plpgsql stable security definer set search_path = public as $$
declare v public.profiles;
begin
  select * into v from public.profiles where id = auth.uid() and is_active;
  if v.id is null or public.current_school_id() is null or public.my_role() not in ('teacher', 'admin', 'office_staff') then
    raise exception 'Please log in again' using errcode = '42501';
  end if;
  return v;
end $$;
revoke all on function public._tm_user() from public, anon, authenticated;
grant execute on function public._tm_user() to tenant_fn;

-- the name saved with the marks: the shared login picks a name from the teacher list
create or replace function public._tm_name(v public.profiles, p_teacher text)
returns text language plpgsql stable security definer set search_path = public as $$
declare v_name text;
begin
  if v.role = 'teacher' and v.is_shared then
    v_name := nullif(regexp_replace(btrim(coalesce(p_teacher, '')), '\s+', ' ', 'g'), '');
    if v_name is null then raise exception 'Please select your name (Teacher)'; end if;
    if exists (select 1 from public.teacher_directory where is_active) then
      select name into v_name from public.teacher_directory where is_active and lower(name) = lower(v_name) limit 1;
      if v_name is null then raise exception 'Please choose your name from the teacher list'; end if;
    end if;
    if char_length(v_name) > 80 then raise exception 'Name is too long'; end if;
    return v_name;
  end if;
  return v.full_name;
end $$;
revoke all on function public._tm_name(public.profiles, text) from public, anon, authenticated;
grant execute on function public._tm_name(public.profiles, text) to tenant_fn;

-- exams of the session, the subjects of every class, locks and how many marks are filled
create or replace function public.tmarks_setup(p_session text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.profiles;
begin
  v := public._tm_user();
  if p_session is null or p_session !~ '^[0-9]{4}-[0-9]{2}$' then raise exception 'Bad session'; end if;
  return jsonb_build_object(
    'exams', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'name', e.name, 'kind', e.kind, 'sort', e.sort, 'is_final', e.is_final)
                         order by e.sort, e.id)
                         from public.result_exams e where e.session = p_session), '[]'),
    'subjects', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'exam_id', r.exam_id, 'class_id', r.class_id, 'subject', r.subject,
                            'max_theory', r.max_theory, 'max_practical', r.max_practical, 'grade_only', r.grade_only,
                            'filled', (select count(*) from public.result_marks m where m.subject_id = r.id))
                            order by r.class_id, r.sort, r.subject)
                            from public.result_subjects r join public.result_exams e on e.id = r.exam_id
                           where e.session = p_session), '[]'),
    'locks', coalesce((select jsonb_agg(jsonb_build_object('exam_id', l.exam_id, 'class_id', l.class_id))
                         from public.result_locks l join public.result_exams e on e.id = l.exam_id
                        where e.session = p_session), '[]'),
    'class_sizes', coalesce((select jsonb_object_agg(c.id::text, (select count(*) from public._class_students(c.id, p_session)))
                               from public.classes c
                              where c.id in (select r.class_id from public.result_subjects r join public.result_exams e on e.id = r.exam_id
                                              where e.session = p_session)), '{}'),
    'grades', coalesce((select s.grades from public.result_settings s limit 1),
                       '[{"min":91,"grade":"A+"},{"min":76,"grade":"A"},{"min":61,"grade":"B"},{"min":46,"grade":"C"},{"min":33,"grade":"D"},{"min":0,"grade":"E"}]'::jsonb),
    'me', jsonb_build_object('name', case when v.role = 'teacher' and v.is_shared then null else v.full_name end,
                             'shared', v.role = 'teacher' and v.is_shared));
end $$;

-- one subject of one class: students (with roll no.), their marks, lock
create or replace function public.tmarks_sheet(p_subject integer)
returns jsonb language plpgsql security definer set search_path = public as $$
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
    'lock', (select jsonb_build_object('locked_by', l.locked_by, 'locked_at', l.locked_at)
               from public.result_locks l where l.exam_id = s.exam_id and l.class_id = s.class_id));
end $$;

-- p_rows: [{student_id, theory, practical, absent, grade}]  (a row with nothing = marks taken off)
create or replace function public.tmarks_save(p_subject integer, p_rows jsonb, p_teacher text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.profiles; v_name text; s public.result_subjects; e public.result_exams; r jsonb;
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
    v_n := v_n + 1;
  end loop;
  perform public._audit('MARKS_SAVED', 'result', s.exam_id::text || '/' || s.class_id::text,
                        jsonb_build_object('cells', v_n, 'subject', s.subject, 'by', v_name));
  return jsonb_build_object('saved', v_n, 'by', v_name);
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.tmarks_setup(text)', 'public.tmarks_sheet(integer)', 'public.tmarks_save(integer, jsonb, text)']
  loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
alter function public._tm_user() owner to tenant_fn;
alter function public._tm_name(public.profiles, text) owner to tenant_fn;
