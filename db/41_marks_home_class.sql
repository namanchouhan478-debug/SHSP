-- =====================================================================
--  41  MARKS ENTRY: OWN CLASS TEACHERS (pre-primary)
--  A class-subject that no teacher is given in the timetable now goes to
--  the teacher whose "own class" it is (Teacher Activity → Own class), e.g.
--  every Nursery subject to the Nursery teacher. Only when a class has
--  neither stays it open to every teacher.
-- =====================================================================

create or replace function public._tm_givers(p_class integer, p_subject text)
returns text[] language sql stable security definer set search_path = public as $$
  with given as (
    select teacher_name as n from public.teaching_assignments where class_id = p_class and lower(subject) = lower(p_subject)
    union
    select teacher_name from public.teaching_extra where class_id = p_class and lower(subject) = lower(p_subject))
  select coalesce(
    (select array_agg(distinct n order by n) from given),
    (select array_agg(distinct d.name order by d.name) from public.teacher_directory d where d.is_active and d.home_class_id = p_class),
    '{}')
$$;
revoke all on function public._tm_givers(integer, text) from public, anon, authenticated;
grant execute on function public._tm_givers(integer, text) to tenant_fn;
alter function public._tm_givers(integer, text) owner to tenant_fn;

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
    -- who is given each class-subject of the session: timetable first, else the class's own teacher
    'assign', coalesce((select jsonb_agg(jsonb_build_object('class_id', x.class_id, 'subject', x.subject, 'teacher_name', g.n)
                          order by x.class_id, x.subject, g.n)
                          from (select distinct r.class_id, r.subject from public.result_subjects r
                                  join public.result_exams e on e.id = r.exam_id where e.session = p_session) x
                          cross join lateral unnest(public._tm_givers(x.class_id, x.subject)) as g(n)), '[]'),
    'grades', coalesce((select s.grades from public.result_settings s limit 1),
                       '[{"min":91,"grade":"A+"},{"min":76,"grade":"A"},{"min":61,"grade":"B"},{"min":46,"grade":"C"},{"min":33,"grade":"D"},{"min":0,"grade":"E"}]'::jsonb),
    'me', jsonb_build_object('name', case when v.role = 'teacher' and v.is_shared then null else v.full_name end,
                             'shared', v.role = 'teacher' and v.is_shared,
                             'role', v.role));
end $$;
alter function public.tmarks_setup(text) owner to tenant_fn;
