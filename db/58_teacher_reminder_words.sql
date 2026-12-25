-- 58  TEACHER REMINDER: the last line asks to finish the pending work, with the last day in it (no "today is a holiday" any more).
--     While the reminder is switched on, the last day has to be chosen for marks and for monthly progress.
create or replace function public._teacher_end_text(p_today date, p_m_left integer, p_m_by date, p_p_left integer, p_p_by date)
returns text language plpgsql immutable set search_path = public as $$
declare a date := case when coalesce(p_m_left, 0) > 0 then p_m_by end; b date := case when coalesce(p_p_left, 0) > 0 then p_p_by end; d date := coalesce(a, b);
  mon text[] := array['जनवरी','फरवरी','मार्च','अप्रैल','मई','जून','जुलाई','अगस्त','सितंबर','अक्टूबर','नवंबर','दिसंबर'];
begin
  if d is null then return '👉 कृपया जल्द से जल्द अपना पेंडिंग काम पूरा करें। 🙏'; end if;
  if a is not null and b is not null and a <> b then return '👉 कृपया जल्द से जल्द, ऊपर लिखी तारीख तक अपना पेंडिंग काम पूरा करें। 🙏'; end if;
  if d < p_today then return '👉 तारीख निकल चुकी है। कृपया आज ही अपना पेंडिंग काम पूरा करें। 🙏'; end if;
  return format('👉 कृपया जल्द से जल्द, *%s %s तक* अपना पेंडिंग काम पूरा करें। 🙏', extract(day from d)::int, mon[extract(month from d)::int]);
end $$;
revoke all on function public._teacher_end_text(date, integer, date, integer, date) from public, anon, authenticated;

do $patch$
declare p record; d text;
begin
  for p in select * from (values
    ('_teacher_reminder_rows(uuid,date)', 'case when v_left and v_off then ''आज छुट्टी है, समय मिलने पर बाकी काम SHSP ऐप में ज़रूर भर दें। 🙏'' when v_left then ''कृपया बाकी काम जल्द से जल्द SHSP ऐप में भर दें। 🙏'' when',
      'case when v_left then public._teacher_end_text(p_date, case when s.marks then w.m_left end, s.marks_by, case when s.progress then w.p_left end, s.progress_by) when'),
    ('teacher_reminder_save(jsonb)', E'  if jsonb_typeof(p->''exam_ids'') = ''array'' then\n',
      E'  if coalesce((p->>''enabled'')::boolean, false) then\n    if coalesce((p->>''marks'')::boolean, false) and nullif(p->>''marks_by'', '''') is null then raise exception ''Choose the "Finish by" day under Exam marks''; end if;\n    if coalesce((p->>''progress'')::boolean, false) and nullif(p->>''progress_by'', '''') is null then raise exception ''Choose the "Finish by" day under Monthly progress''; end if;\n  end if;\n  if jsonb_typeof(p->''exam_ids'') = ''array'' then\n')
  ) x(f, a, b) loop
    d := pg_get_functiondef(('public.' || p.f)::regprocedure);
    if position(p.b in d) > 0 then continue; end if;
    if length(d) - length(replace(d, p.a, '')) <> length(p.a) then raise exception 'patch % does not fit', p.f; end if;
    execute replace(d, p.a, p.b);
  end loop;
end $patch$;
