-- 59  MONTHLY PROGRESS: attendance under "I am the class teacher" is no longer taken from a teacher login.
--     It comes by itself from daily attendance; the office and the admin can still type it. Behaviour / studies / observation save as before.
do $patch$
declare p record; f regprocedure := 'public.save_monthly_progress(date,integer,jsonb,text,text,boolean)'::regprocedure; d text := pg_get_functiondef(f);
begin
  if position('v_att_off' in d) > 0 then return; end if;
  for p in select * from (values
    ('v_has_progress boolean;', 'v_has_progress boolean; v_att_off boolean := false;'),
    ('v_present := case when v_att then nullif(r->>''present_days'', '''')::int end;',
     E'v_present := case when v_att and v_me.role <> ''teacher'' then nullif(r->>''present_days'', '''')::int end;\n      if v_att and v_me.role = ''teacher'' and nullif(r->>''present_days'', '''') is not null then v_att_off := true; end if;'),
    (E'  perform public._audit(''MONTHLY_PROGRESS_SAVED''',
     E'  if v_att_off then v_err := v_err || jsonb_build_object(''student_id'', null, ''name'', ''Attendance'', ''error'', ''not taken from here. It comes by itself from daily attendance. For a change, ask the admin.''); end if;\n  perform public._audit(''MONTHLY_PROGRESS_SAVED''')
  ) x(a, b) loop
    if length(d) - length(replace(d, p.a, '')) <> length(p.a) then raise exception 'does not fit: %', p.a; end if;
    d := replace(d, p.a, p.b);
  end loop;
  execute d;
end $patch$;
