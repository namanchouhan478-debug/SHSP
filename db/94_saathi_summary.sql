-- "How is this child doing?": Saathi also gets the AI summary that SHSP has already made (ai_summaries, Hindi, at most 60 days old) and the kinds of complaints.
-- Nothing is sent to an AI here. The advice meant for the school is left out for a person whose face is not known.
-- Settings: "saath" = a parent may hear about a child while a known teacher stands in front too (off until the admin ticks it).
do $patch$
declare d text := pg_get_functiondef('public.saathi_look(text,integer,jsonb)'::regprocedure); r record;
begin
  if position('ai_summaries' in d) = 0 then
    for r in select * from (values
      ($a$    if p->>'part' in ('marks', 'all') then$a$, $b$    if p->>'part' in ('marks', 'all', 'study') then$b$),
      ($a$    return jsonb_build_object('ok', true, 'st', r);$a$, $b$    if p->>'part' in ('all', 'study') then
      r := r || jsonb_build_object('ai', (select case when v_known then z.summary else z.summary - 'suggestion' - 'concerns' end from public.ai_summaries z where z.student_id = s.id and z.lang = 'hi' and z.created_at > now() - interval '60 days' limit 1),
        'kinds', (select coalesce(jsonb_agg(jsonb_build_object('k', y.category, 'v', y.n) order by y.n desc), '[]'::jsonb) from (select z.category, count(*) n from public.complaints z where z.student_id = s.id and z.academic_session = v_ses and not coalesce(z.is_archived, false) and coalesce(z.record_type, '') <> 'appreciation' group by 1 order by 2 desc limit 2) y));
    end if;
    return jsonb_build_object('ok', true, 'st', r);$b$)) v(a, b) loop
      if length(d) - length(replace(d, r.a, '')) <> length(r.a) then raise exception 'does not fit: %', left(r.a, 80); end if;
      d := replace(d, r.a, r.b);
    end loop;
    execute d;
  end if;
  d := pg_get_functiondef('public.saathi_save(bigint,jsonb)'::regprocedure);
  if position('''saath''' in d) = 0 then
    if position($a$'hat', 'puch']$a$ in d) = 0 then raise exception 'does not fit: save'; end if;
    execute replace(d, $a$'hat', 'puch']$a$, $b$'hat', 'puch', 'saath']$b$);
  end if;
end $patch$;
-- "Which children need more attention, and why?": for each child also the exam before, the weakest subject, the commonest complaint and the days missed in a row.
-- For one class the list begins earlier (2 points instead of 4), so that a class teacher always hears who needs help first.
do $patch$
declare d text := pg_get_functiondef('public._saathi_smart(uuid,text,jsonb,integer,text,date,boolean)'::regprocedure); r record;
begin
  if position('''wk''' in d) > 0 then return; end if;
  for r in select * from (values
    ($a$exit when f in ('focus', 'subjects');$a$, $b$exit when f = 'subjects';$b$),
    ($a$case when f = 'subjects' then z->'subjects' end$a$, $b$case when f in ('subjects', 'focus') then z->'subjects' end$b$),
    ($a$(select count(*) from g where w >= 4)$a$, $b$(select count(*) from g where w >= case when cid is null then 4 else 2 end)$b$),
    ($a$'a', y.a, 'm', y.m, 'c', y.c) order by$a$, $b$'a', y.a, 'm', y.m, 'c', y.c,
        'm2', (select round((z->>'v')::numeric) from jsonb_array_elements(l2) z where z->>'id' = y.id::text limit 1),
        'wk', (select jsonb_build_object('s', lower(trim(x->>'subject')), 'v', round(100.0 * (x->>'total')::numeric / (x->>'max')::numeric)) from jsonb_array_elements(l) z, jsonb_array_elements(z->'sub') x where z->>'id' = y.id::text and coalesce((x->>'entered')::boolean, false) and not coalesce((x->>'grade_only')::boolean, false) and coalesce(x->>'max', '') ~ '^[\d.]+$' and (x->>'max')::numeric > 0 and coalesce(x->>'total', '') ~ '^[\d.]+$' and not coalesce((x->>'absent')::boolean, false) order by (x->>'total')::numeric / (x->>'max')::numeric limit 1),
        'ab', (select count(*) from jsonb_array_elements(l) z, jsonb_array_elements(z->'sub') x where z->>'id' = y.id::text and coalesce((x->>'absent')::boolean, false)),
        'k', (select q.category from public.complaints q where q.student_id = y.id and q.complaint_date > d - 45 and not coalesce(q.is_archived, false) and coalesce(q.record_type, '') <> 'appreciation' group by 1 order by count(*) desc limit 1),
        'run', (select count(*) from (select bool_and(coalesce(am.status in ('absent', 'leave'), false)) over (order by z.date desc) x from (select ad.date from public.attendance_days ad join public.students s1 on s1.id = y.id and s1.class_id = ad.class_id where ad.total > 0 and ad.date <= d order by ad.date desc limit 30) z left join public.attendance_marks am on am.student_id = y.id and am.date = z.date) v where v.x)) order by$b$),
    ($a$from g where w >= 4 order by$a$, $b$from g where w >= case when cid is null then 4 else 2 end order by$b$)
  ) v(a, b) loop
    if length(d) - length(replace(d, r.a, '')) <> length(r.a) then raise exception 'does not fit: %', left(r.a, 80); end if;
    d := replace(d, r.a, r.b);
  end loop;
  execute d;
end $patch$;
notify pgrst, 'reload schema';
