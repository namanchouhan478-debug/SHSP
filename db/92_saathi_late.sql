-- Saathi tells a teacher, when he or she stands alone in front, that the arrival was late today (from the fingerprint attendance)
create or replace function public._saathi_arrive(p_school uuid, p_who integer)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare t timestamp := now() at time zone 'Asia/Kolkata'; d date := (now() at time zone 'Asia/Kolkata')::date; r jsonb := public._staff_rules(p_school); x record; st time;
begin
  st := coalesce(nullif(r->>'start', '')::time, '09:00');
  if coalesce(r->'weekly_off', '[0]'::jsonb) @> to_jsonb(extract(dow from d)::int) or exists (select 1 from public.attendance_holidays h where h.school_id = p_school and h.date = d) then return jsonb_build_object('ok', true, 'off', true); end if;
  select q.in_t::time as i, q.late, q.status into x from public._staff_days(p_school, d, d) q where q.teacher_id = p_who limit 1;
  return jsonb_build_object('ok', true, 'in', to_char(x.i, 'HH24:MI'), 'late', coalesce(x.late, false), 'min', case when x.i > st then floor(extract(epoch from x.i - st) / 60)::int else 0 end, 'start', to_char(st, 'HH24:MI'),
    -- no finger today although the machine is in use and the day has begun
    'nofp', x.i is null and exists (select 1 from public.fp_fingers g where g.school_id = p_school and g.teacher_id = p_who) and coalesce(x.status, '') not in ('leave', 'half') and t::time > st + interval '10 minutes' and exists (select 1 from public._staff_days(p_school, d, d) q where q.in_t is not null),
    'n', case when coalesce(x.late, false) then (select count(*) from public._staff_days(p_school, date_trunc('month', d)::date, d) q where q.teacher_id = p_who and q.late) else 0 end);
end $$;
revoke all on function public._saathi_arrive(uuid, integer) from public, anon, authenticated;
do $patch$
declare d text := pg_get_functiondef('public.saathi_look(text,integer,jsonb)'::regprocedure); r record;
begin
  if position('_saathi_arrive' in d) = 0 then
    for r in select * from (values ($a$  if f = 'focus' and not v_known then$a$, $b$  if f = 'arrive' then
    if not v_known then return jsonb_build_object('ok', false, 'e', 'face'); end if;
    select id into v_admin from public.profiles where school_id = m.school_id and role = 'admin' and is_active order by created_at limit 1;
    perform set_config('request.jwt.claim.sub', v_admin::text, true), set_config('request.jwt.claims', jsonb_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
    return public._saathi_arrive(m.school_id, p_who);
  end if;
  if f = 'focus' and not v_known then$b$)) v(a, b) loop
      if length(d) - length(replace(d, r.a, '')) <> length(r.a) then raise exception 'does not fit: %', left(r.a, 80); end if;
      d := replace(d, r.a, r.b);
    end loop;
    execute d;
  end if;
  d := pg_get_functiondef('public.saathi_save(bigint,jsonb)'::regprocedure);
  if position('''late''' in d) = 0 then
    if position($a$'mot', 'open']$a$ in d) = 0 then raise exception 'does not fit: save'; end if;
    execute replace(d, $a$'mot', 'open']$a$, $b$'mot', 'open', 'late']$b$);
  end if;
end $patch$;
notify pgrst, 'reload schema';
