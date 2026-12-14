-- =====================================================================
--  40  MARKS ENTRY BY THE TEACHER'S OWN SUBJECTS
--  A teacher sees and saves marks only for the class-subjects given to them
--  in the timetable (Teacher Activity → classes & subjects). A class-subject
--  that nobody is given stays open to every teacher (for example the
--  pre-primary classes). Admin / office are not limited.
--  Monthly subjects come from teaching_assignments (unchanged). Subjects that
--  have no monthly progress (Reading, Drawing, Games …) are kept in the new
--  table teaching_extra, so the monthly check in Teacher Activity is unchanged.
-- =====================================================================

create table if not exists public.teaching_extra (
  id           bigint generated always as identity primary key,
  school_id    uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  teacher_name text not null,
  class_id     int  not null references public.classes(id) on delete cascade,
  subject      text not null check (char_length(btrim(subject)) between 1 and 60
                 and subject <> all (array['Hindi','English','Maths','EVS','Science','Social Science','Computer','GK','Sanskrit'])),
  created_at   timestamptz not null default now(),
  constraint teaching_extra_key unique (school_id, teacher_name, class_id, subject),
  constraint teaching_extra_teacher_fkey foreign key (school_id, teacher_name)
    references public.teacher_directory (school_id, name) on update cascade on delete cascade
);
create index if not exists teaching_extra_class_idx on public.teaching_extra (class_id, subject);

-- the row belongs to the school of its class, and only to the user's own school
create or replace function public._te_fill()
returns trigger language plpgsql set search_path = public as $$
declare v uuid;
begin
  select school_id into v from public.classes where id = new.class_id;
  if v is null then raise exception 'Class not found'; end if;
  if public.current_school_id() is not null and v <> public.current_school_id() then
    raise exception 'This class belongs to another school' using errcode = '42501';
  end if;
  new.school_id := v;
  return new;
end $$;
drop trigger if exists a0_te_fill on public.teaching_extra;
create trigger a0_te_fill before insert or update of class_id, school_id on public.teaching_extra
  for each row execute function public._te_fill();

alter table public.teaching_extra enable row level security;
revoke all on public.teaching_extra from anon, public;
grant select, insert, delete on public.teaching_extra to authenticated;
grant select on public.teaching_extra to tenant_fn;
drop policy if exists te_select on public.teaching_extra;
create policy te_select on public.teaching_extra for select to authenticated
  using (public.is_active_user() and school_id = (select public.current_school_id()));
drop policy if exists te_admin_insert on public.teaching_extra;
create policy te_admin_insert on public.teaching_extra for insert to authenticated
  with check (public.is_admin() and school_id = (select public.current_school_id()));
drop policy if exists te_admin_delete on public.teaching_extra;
create policy te_admin_delete on public.teaching_extra for delete to authenticated
  using (public.is_admin() and school_id = (select public.current_school_id()));
drop policy if exists tenant_fn_all on public.teaching_extra;
create policy tenant_fn_all on public.teaching_extra for select to tenant_fn
  using (school_id = (select public.current_school_id()));

-- who is given this class-subject (both lists)
create or replace function public._tm_givers(p_class integer, p_subject text)
returns text[] language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(distinct n order by n), '{}') from (
    select teacher_name as n from public.teaching_assignments where class_id = p_class and lower(subject) = lower(p_subject)
    union
    select teacher_name from public.teaching_extra where class_id = p_class and lower(subject) = lower(p_subject)) x
$$;
revoke all on function public._tm_givers(integer, text) from public, anon, authenticated;
grant execute on function public._tm_givers(integer, text) to tenant_fn;

-- setup now also sends who is given which class-subject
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
    'assign', coalesce((select jsonb_agg(jsonb_build_object('class_id', a.class_id, 'subject', a.subject, 'teacher_name', a.teacher_name)
                          order by a.class_id, a.subject, a.teacher_name)
                          from (select class_id, subject, teacher_name from public.teaching_assignments
                                union
                                select class_id, subject, teacher_name from public.teaching_extra) a), '[]'),
    'grades', coalesce((select s.grades from public.result_settings s limit 1),
                       '[{"min":91,"grade":"A+"},{"min":76,"grade":"A"},{"min":61,"grade":"B"},{"min":46,"grade":"C"},{"min":33,"grade":"D"},{"min":0,"grade":"E"}]'::jsonb),
    'me', jsonb_build_object('name', case when v.role = 'teacher' and v.is_shared then null else v.full_name end,
                             'shared', v.role = 'teacher' and v.is_shared,
                             'role', v.role));
end $$;

-- save: a teacher may save only a class-subject given to them (or given to nobody)
create or replace function public.tmarks_save(p_subject integer, p_rows jsonb, p_teacher text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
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
    v_n := v_n + 1;
  end loop;
  perform public._audit('MARKS_SAVED', 'result', s.exam_id::text || '/' || s.class_id::text,
                        jsonb_build_object('cells', v_n, 'subject', s.subject, 'by', v_name));
  return jsonb_build_object('saved', v_n, 'by', v_name);
end $$;

alter function public.tmarks_setup(text) owner to tenant_fn;
alter function public.tmarks_save(integer, jsonb, text) owner to tenant_fn;
alter function public._tm_givers(integer, text) owner to tenant_fn;
