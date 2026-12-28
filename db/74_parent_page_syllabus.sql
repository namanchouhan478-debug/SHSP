-- =====================================================================
--  74  PARENTS' PAGE (QR on the ID card): SYLLABUS DATE AND COPY CHECK
--  parent_view also gives: syl    = has the child's syllabus (books) come, and which day
--                          copies = every subject: chapters done in class, the child's copy at the last check
--  Read only. The teacher's name and comments are not sent. No data is changed. Safe to run again.
-- =====================================================================
do $do$
declare d text := pg_get_functiondef('public.parent_view(text, text, uuid)'::regprocedure);
        a text := $a$    'papers', (select $a$; b text := $b$    'syl', (select jsonb_build_object('s', y.status, 'd', y.received_on) from public.syllabus_status y where y.student_id = st.id and y.school_id = me and y.session = v_ses),
    'copies', (select coalesce(jsonb_agg(jsonb_build_object('s', q.subject, 'w', q.week, 'ch', q.chapters, 'st', q.status) order by q.subject), '[]')
                 from (select distinct on (n.subject) n.subject, n.week, n.chapters, coalesce(m.status, 'done') as status
                         from public.nb_checks n left join public.nb_marks m on m.check_id = n.id and m.student_id = st.id
                        where n.school_id = me and n.class_id = st.class_id and n.session = v_ses
                          and n.week + 6 >= coalesce((select i.admission_date from public.student_ids i where i.student_id = st.id), n.week)
                        order by n.subject, n.week desc) q),
$b$;
begin
  if position($c$'copies', (select$c$ in d) > 0 then return; end if;
  if (length(d) - length(replace(d, a, ''))) / length(a) <> 1 then raise exception 'parent_view is not the expected version'; end if;
  execute replace(d, a, b || a);
end $do$;
