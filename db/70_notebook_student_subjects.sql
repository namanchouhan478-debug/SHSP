-- =====================================================================
--  70  ONE CHILD: COPIES SUBJECT BY SUBJECT  (Search Student, Parent Visit)
--  nb_student also gives every subject of the class: chapters done (typed by
--  the teacher), the child's copy at the last check, and how often it was
--  not complete, and every check of the session, week by week. Read only; no data is changed. Admin / office as before.
-- =====================================================================
create or replace function public.nb_student(p_student uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare s text := public._nb_session(public._nb_today()); sch uuid; c int; v_from date;
begin
  perform public._nb_user(true);
  sch := public.current_school_id();
  select class_id into c from public.students where id = p_student and school_id = sch;
  if not found then raise exception 'Student not found'; end if;
  select admission_date into v_from from public.student_ids where student_id = p_student;   -- checks before the child came do not count
  return jsonb_build_object('session', s,
    'syllabus', (select jsonb_build_object('status', y.status, 'received_on', y.received_on, 'comment', y.comment, 'entered_by', y.entered_by, 'at', y.updated_at) from public.syllabus_status y where y.student_id = p_student and y.session = s and y.school_id = sch),
    'log', coalesce((select jsonb_agg(jsonb_build_object('status', l.status, 'received_on', l.received_on, 'comment', l.comment, 'entered_by', l.entered_by, 'at', l.at) order by l.at desc) from public.syllabus_log l where l.student_id = p_student and l.session = s and l.school_id = sch), '[]'::jsonb),
    'checks', (select count(*) from public.nb_checks k where k.school_id = sch and k.class_id = c and k.session = s and (v_from is null or k.week + 6 >= v_from)),
    'subjects', coalesce((select jsonb_agg(jsonb_build_object('subject', q.subject, 'teacher', coalesce(l.teacher_name, q.teacher), 'week', l.week,
          'status', case when l.id is null then null else coalesce(m.status, 'done') end, 'comment', m.comment,
          'chapters', (select k.chapters from public.nb_checks k where k.school_id = sch and k.class_id = c and k.session = s and k.subject = q.subject and k.chapters is not null order by k.week desc limit 1),
          'checks', n.checks, 'bad', n.bad) order by q.subject)
        from (select e.subject, min(e.teacher_name) as teacher from public._nb_expected(s) e where e.class_id = c and e.weekly group by 1
              union select k.subject, null from public.nb_checks k where k.school_id = sch and k.class_id = c and k.session = s
                and not exists (select 1 from public._nb_expected(s) e where e.class_id = c and e.weekly and e.subject = k.subject)) q
        left join lateral (select k.id, k.week, k.teacher_name from public.nb_checks k where k.school_id = sch and k.class_id = c and k.session = s and k.subject = q.subject
                              and (v_from is null or k.week + 6 >= v_from) order by k.week desc limit 1) l on true
        left join public.nb_marks m on m.check_id = l.id and m.student_id = p_student
        cross join lateral (select count(*) as checks, count(b.check_id) as bad from public.nb_checks k left join public.nb_marks b on b.check_id = k.id and b.student_id = p_student
                             where k.school_id = sch and k.class_id = c and k.session = s and k.subject = q.subject and (v_from is null or k.week + 6 >= v_from)) n), '[]'::jsonb),
    'history', coalesce((select jsonb_agg(jsonb_build_object('week', k.week, 'subject', k.subject, 'status', coalesce(m.status, 'done'), 'comment', m.comment, 'chapters', k.chapters, 'teacher', k.teacher_name) order by k.week desc, k.subject)
                from public.nb_checks k left join public.nb_marks m on m.check_id = k.id and m.student_id = p_student
               where k.school_id = sch and k.class_id = c and k.session = s and (v_from is null or k.week + 6 >= v_from)), '[]'::jsonb),
    'marks', coalesce((select jsonb_agg(jsonb_build_object('week', k.week, 'subject', k.subject, 'status', m.status, 'comment', m.comment, 'teacher', k.teacher_name) order by k.week desc, k.subject)
                from public.nb_marks m join public.nb_checks k on k.id = m.check_id where m.student_id = p_student and k.session = s and k.school_id = sch), '[]'::jsonb));
end $$;
