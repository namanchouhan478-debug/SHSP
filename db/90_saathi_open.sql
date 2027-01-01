-- Saathi: one switch of the admin (settings "open"). On: it answers everybody, also a person whose face it does not know.
-- Fees stay with the teachers ticked by the admin. To a person it does not know it never tells a child's bus or father: that shows where the child lives.
-- "wake" = naam (say "Saathi" first) or chehra (a known teacher in front may ask straight away)
do $patch$
declare d text := pg_get_functiondef('public.saathi_look(text,integer,jsonb)'::regprocedure); r record;
begin
  if position('v_open' in d) = 0 then
    for r in select * from (values
      ($a$ q1 date := d; q2 date;$a$, $b$ q1 date := d; q2 date; v_open boolean; v_known boolean;$b$),
      ($a$  if coalesce(f, '') not in ('top_class', 'result', 'bus_kids', 'new_adm', 'rte', 'att_low') and (p_who is null or not coalesce(m.info->'faces', '[]'::jsonb) @> to_jsonb(p_who) or not exists (select 1 from public.teacher_directory t where t.id = p_who and t.school_id = m.school_id and t.is_active)) then$a$,
       $b$  v_open := coalesce(m.settings->'open' = 'true'::jsonb, false);
  v_known := p_who is not null and coalesce(m.info->'faces', '[]'::jsonb) @> to_jsonb(p_who) and exists (select 1 from public.teacher_directory t where t.id = p_who and t.school_id = m.school_id and t.is_active);
  if coalesce(f, '') not in ('top_class', 'result', 'bus_kids', 'new_adm', 'rte', 'att_low') and not v_open and not v_known then$b$),
      ($a$  v_fee := p_who is not null and coalesce(m.info->'faces', '[]'::jsonb) @> to_jsonb(p_who) and$a$, $b$  v_fee := v_known and$b$),
      ($a$'father', s.father_name$a$, $b$'hid', not v_known, 'father', case when v_known then s.father_name end$b$),
      ($a$r := (v->0) - 'id' ||$a$, $b$r := (v->0) - 'id' - case when v_known then 'id' else 'fa' end ||$b$),
      ($a$jsonb_agg(z - 'id')$a$, $b$jsonb_agg(z - 'id' - case when v_known then 'id' else 'fa' end)$b$),
      ($a$'bus', (select jsonb_build_object('r', b.name$a$, $b$'bus', (select case when v_known then jsonb_build_object('r', b.name$b$),
      ($a$, 's', z.stop) from public.bus_students$a$, $b$, 's', z.stop) end from public.bus_students$b$)
    ) v(a, b) loop
      if length(d) - length(replace(d, r.a, '')) <> length(r.a) then raise exception 'does not fit: %', left(r.a, 80); end if;
      d := replace(d, r.a, r.b);
    end loop;
    execute d;
  end if;
  d := pg_get_functiondef('public.saathi_save(bigint,jsonb)'::regprocedure);
  if position('''open''' in d) = 0 then
    for r in select * from (values
      ($a$"sun":["saamne","hamesha","band"]}$a$, $b$"sun":["saamne","hamesha","band"],"wake":["naam","chehra"]}$b$),
      ($a$array['again', 'dop', 'far', 'sun']$a$, $b$array['again', 'dop', 'far', 'sun', 'wake']$b$),
      ($a$array['mute', 'kaam', 'mot']$a$, $b$array['mute', 'kaam', 'mot', 'open']$b$)
    ) v(a, b) loop
      if length(d) - length(replace(d, r.a, '')) <> length(r.a) then raise exception 'does not fit: %', left(r.a, 80); end if;
      d := replace(d, r.a, r.b);
    end loop;
    execute d;
  end if;
end $patch$;
