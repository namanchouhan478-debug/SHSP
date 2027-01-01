-- Saathi: longer lists when full detail is asked (n = how many names, 3 to 20), and how many children are below 50 and 75 percent
do $patch$
declare d text := pg_get_functiondef('public._saathi_more(uuid,text,jsonb,integer,text,date,boolean)'::regprocedure); r record;
begin
  if position('lim int :=' in d) > 0 then return; end if;
  for r in select * from (values
    (1, $a$declare part text := p->>'part';$a$, $b$declare part text := p->>'part'; lim int := least(20, greatest(3, case when coalesce(p->>'n', '') ~ '^\d{1,2}$' then (p->>'n')::int else 3 end));$b$),
    (6, 'limit 3) z', 'limit lim) z'), (1, 'order by o limit 3) y', 'order by o limit lim) y'),
    (1, $a$  elsif f = 'top' and part = 'fees' then$a$, $b$  elsif f = 'att_low' then
    return (select jsonb_build_object('ok', true, 'all', count(*), 'u50', count(*) filter (where pc < 50), 'u75', count(*) filter (where pc < 75), 'u90', count(*) filter (where pc >= 90)) from (select 100.0 * sum(q.present_days) / sum(q.working_days) pc from public.monthly_summary q join public.students s on s.id = q.student_id and s.is_active
      where s.school_id = p_school and q.month between coalesce(date_trunc('month', p1)::date, v_from) and coalesce(p2, d) and q.working_days > 0 and (cid is null or s.class_id = cid) group by s.id having sum(q.working_days) >= 5) z);
  elsif f = 'top' and part = 'fees' then$b$)
  ) v(n, a, b) loop
    if (length(d) - length(replace(d, r.a, ''))) / length(r.a) <> r.n then raise exception 'does not fit: % (%)', left(r.a, 60), (length(d) - length(replace(d, r.a, ''))) / length(r.a); end if;
    d := replace(d, r.a, r.b);
  end loop;
  execute d;
  d := pg_get_functiondef('public.saathi_look(text,integer,jsonb)'::regprocedure);
  for r in select * from (values ($a$'new_adm', 'rte') and (p_who$a$, $b$'new_adm', 'rte', 'att_low') and (p_who$b$), ($a$'new_adm', 'rte', 'comp_kinds') then$a$, $b$'new_adm', 'rte', 'comp_kinds', 'att_low') then$b$)) v(a, b) loop
    if (length(d) - length(replace(d, r.a, ''))) / length(r.a) <> 1 then raise exception 'does not fit: %', r.a; end if;
    d := replace(d, r.a, r.b);
  end loop;
  execute d;
end $patch$;
notify pgrst, 'reload schema';
