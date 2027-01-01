-- =====================================================================
--  88  SAATHI KNOWS OTHER DAYS: yesterday, a date, a week, a month
--  p.d = the day asked about, p.d2 = the last day of a period. Attendance counts need no known face; names still do.
-- =====================================================================
create or replace function public._saathi_att(p_school uuid, p_class integer, d1 date, d2 date)
returns jsonb language sql stable security definer set search_path = public as $$
  with cl as (select count(*) n from public.classes c where c.school_id = p_school and c.is_active and (p_class is null or c.id = p_class) and exists (select 1 from public.students s where s.class_id = c.id and s.is_active)),
  r as (select a.date d, count(*) cl, sum(a.total) t, sum(coalesce(a.absent, 0) + coalesce(a.on_leave, 0)) a from public.attendance_days a
         where a.school_id = p_school and (p_class is null or a.class_id = p_class) and a.date between d1 - 60 and d2 and a.total > 0 group by 1),
  f as (select r.* from r, cl where r.cl * 2 >= cl.n)
  select jsonb_build_object('ok', true, 'd', d1, 'd2', d2, 'n', (select n from cl),
    'hol', (select name from public.attendance_holidays h where h.school_id = p_school and h.date = d1 limit 1),
    'choff', (select name from public.class_holidays h where h.class_id = p_class and h.date = d1 limit 1),
    'day', (select to_jsonb(r) from r where r.d = d1),
    'prev', (select to_jsonb(f) from f where f.d < d1 order by f.d desc limit 1),
    'sum', case when d2 > d1 then (select jsonb_build_object('days', count(*), 't', sum(f.t), 'a', sum(f.a)) from f where f.d >= d1) end,
    'best', case when d2 > d1 then (select to_jsonb(f) from f where f.d >= d1 order by f.a::numeric / f.t, f.d desc limit 1) end,
    'worst', case when d2 > d1 then (select to_jsonb(f) from f where f.d >= d1 order by f.a::numeric / f.t desc, f.d desc limit 1) end) $$;
revoke all on function public._saathi_att(uuid, integer, date, date) from public, anon, authenticated;

create or replace function public._saathi_more(p_school uuid, f text, p jsonb, cid integer, v_ses text, v_from date, v_fee boolean)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare part text := p->>'part'; neg boolean := coalesce((p->>'neg')::boolean, false); d date := (now() at time zone 'Asia/Kolkata')::date; v jsonb; er record; w text := p->>'when'; kr record; l jsonb := '[]'::jsonb; a int := 0; b int := 0; c int := 0; p1 date; p2 date;
begin
  if coalesce(p->>'d', '') ~ '^20\d\d-\d\d-\d\d$' then begin p1 := least((p->>'d')::date, d); p2 := greatest(p1, least(coalesce(nullif(p->>'d2', '')::date, p1), d)); exception when others then p1 := null; end; end if;
  if f = 'top' and part in ('complaints', 'good') then
    return jsonb_build_object('ok', true, 'top', coalesce((select jsonb_agg(jsonb_build_object('n', z.full_name, 'so', z.so, 'v', z.n) order by z.n desc, z.full_name) from (select s.full_name, k.sort_order so, count(*) n from public.complaints q join public.students s on s.id = q.student_id and s.is_active join public.classes k on k.id = s.class_id
      where q.school_id = p_school and q.academic_session = v_ses and not coalesce(q.is_archived, false) and (coalesce(q.record_type, '') = 'appreciation') = (part = 'good') and (cid is null or s.class_id = cid) group by s.id, s.full_name, k.sort_order order by count(*) desc, s.full_name limit 3) z), '[]'::jsonb));
  elsif f = 'top' and part = 'attendance' then
    return jsonb_build_object('ok', true, 'top', coalesce((select jsonb_agg(jsonb_build_object('n', z.full_name, 'so', z.so, 'v', z.pc) order by z.o) from (select y.*, row_number() over (order by case when neg then y.pc end, case when not neg then y.pc end desc, y.full_name) o from (select s.full_name, k.sort_order so, round(100.0 * sum(q.present_days) / sum(q.working_days), 0) pc from public.monthly_summary q join public.students s on s.id = q.student_id and s.is_active join public.classes k on k.id = s.class_id
      where s.school_id = p_school and q.month between coalesce(date_trunc('month', p1)::date, v_from) and coalesce(p2, d) and q.working_days > 0 and (cid is null or s.class_id = cid) group by s.id, s.full_name, k.sort_order having sum(q.working_days) >= case when p1 is null then 20 else 5 end) y order by o limit 3) z), '[]'::jsonb));
  elsif f = 'top' and part = 'fees' then
    if not v_fee then return jsonb_build_object('ok', false, 'e', 'fees'); end if;
    return jsonb_build_object('ok', true, 'top', coalesce((select jsonb_agg(jsonb_build_object('n', z.full_name, 'so', z.so, 'v', z.b) order by z.b desc) from (select s.full_name, k.sort_order so, (public._fee_calc(s.id, v_ses, d)->>'balance_now')::numeric b from public.students s join public.classes k on k.id = s.class_id where s.school_id = p_school and s.is_active and (cid is null or s.class_id = cid) order by 3 desc limit 3) z where z.b > 0), '[]'::jsonb));
  elsif f = 'result' or f in ('top', 'top_class') and part = 'marks' then
    for er in select * from public.result_exams x where x.school_id = p_school and x.session = v_ses and case w when 'test1' then x.name ~* 'test ?1' when 'test2' then x.name ~* 'test ?2' when 'test3' then x.name ~* 'test ?3' when 'test4' then x.name ~* 'test ?4' when 'half' then x.kind = 'half_yearly' when 'annual' then x.kind = 'annual' else true end order by x.sort desc, x.id desc loop
      l := '[]'::jsonb; a := 0; b := 0; c := 0;
      for kr in select id, sort_order from public.classes where school_id = p_school and is_active and (cid is null or id = cid) order by sort_order loop
        v := public._result_calc(er.id, kr.id::smallint, null);
        l := l || coalesce((select jsonb_agg(jsonb_build_object('n', z->'full_name', 'so', kr.sort_order, 'v', z->'percent', 'r', z->'result')) from jsonb_array_elements(v) z where z->>'result' in ('pass', 'fail', 'supp')), '[]'::jsonb);
      end loop;
      exit when jsonb_array_length(l) > 0;
    end loop;
    if jsonb_array_length(l) = 0 then return jsonb_build_object('ok', true, 'top', '[]'::jsonb, 'all', 0); end if;
    return jsonb_build_object('ok', true, 'exam', er.name, 'all', jsonb_array_length(l), 'pass', (select count(*) from jsonb_array_elements(l) z where z->>'r' = 'pass'), 'supp', (select count(*) from jsonb_array_elements(l) z where z->>'r' = 'supp'), 'fail', (select count(*) from jsonb_array_elements(l) z where z->>'r' = 'fail'), 'avg', (select round(avg((z->>'v')::numeric), 0) from jsonb_array_elements(l) z),
      'cls', (select jsonb_agg(jsonb_build_object('so', y.so, 'v', y.v) order by y.v desc) from (select (z->>'so')::int so, round(avg((z->>'v')::numeric), 0) v from jsonb_array_elements(l) z group by 1) y),
      'top', (select jsonb_agg(z - 'r' order by o) from (select z, row_number() over (order by case when neg then (z->>'v')::numeric end, case when not neg then (z->>'v')::numeric end desc) o from jsonb_array_elements(l) z order by o limit 3) y));
  elsif f = 'top_class' and part = 'attendance' and p1 is not null then
    return jsonb_build_object('ok', true, 'cls', coalesce((select jsonb_agg(jsonb_build_object('so', z.so, 'v', z.pc, 'c', z.av) order by z.pc desc) from (select k.sort_order so, round(100.0 * sum(q.total - coalesce(q.absent, 0) - coalesce(q.on_leave, 0)) / sum(q.total), 0) pc, round(avg(q.total - coalesce(q.absent, 0) - coalesce(q.on_leave, 0)), 0) av from public.attendance_days q join public.classes k on k.id = q.class_id where q.school_id = p_school and q.date between p1 and p2 and q.total > 0 group by 1) z), '[]'::jsonb));
  elsif f = 'top_class' and part = 'attendance' then
    return jsonb_build_object('ok', true, 'cls', coalesce((select jsonb_agg(jsonb_build_object('so', z.so, 'v', z.pc) order by z.pc desc) from (select k.sort_order so, round(100.0 * sum(q.present_days) / sum(q.working_days), 0) pc from public.monthly_summary q join public.students s on s.id = q.student_id and s.is_active join public.classes k on k.id = s.class_id where s.school_id = p_school and q.month >= v_from and q.working_days > 0 group by 1) z), '[]'::jsonb));
  elsif f = 'top_class' and part in ('complaints', 'good') then
    return jsonb_build_object('ok', true, 'cls', coalesce((select jsonb_agg(jsonb_build_object('so', z.so, 'v', z.n) order by z.n desc) from (select k.sort_order so, count(q.student_id) n from public.classes k join public.students s on s.class_id = k.id and s.is_active left join public.complaints q on q.student_id = s.id and q.academic_session = v_ses and not coalesce(q.is_archived, false) and (coalesce(q.record_type, '') = 'appreciation') = (part = 'good') where k.school_id = p_school and k.is_active group by 1) z), '[]'::jsonb));
  elsif f = 'top_class' and part = 'fees' then
    if not v_fee then return jsonb_build_object('ok', false, 'e', 'fees'); end if;
    return jsonb_build_object('ok', true, 'cls', coalesce((select jsonb_agg(jsonb_build_object('so', z.so, 'v', z.n) order by z.n desc) from (select k.sort_order so, sum(greatest((public._fee_calc(s.id, v_ses, d)->>'balance_now')::numeric, 0)) n from public.classes k join public.students s on s.class_id = k.id and s.is_active where k.school_id = p_school and k.is_active group by 1) z), '[]'::jsonb));
  elsif f = 'absent_run' then -- absent on each of the last n days on which the class took attendance
    a := least(20, greatest(2, case when coalesce(p->>'n', '') ~ '^\d{1,2}$' then (p->>'n')::int else 3 end));
    return jsonb_build_object('ok', true, 'n', a, 'list', coalesce((select jsonb_agg(jsonb_build_object('n', z.full_name, 'so', z.so) order by z.so, z.full_name) from (
      select s.full_name, k.sort_order so from public.students s join public.classes k on k.id = s.class_id
        cross join lateral (select count(*) n, count(*) filter (where am.status in ('absent', 'leave')) ab from (select q.date from public.attendance_days q where q.class_id = s.class_id and q.total > 0 and q.date <= d order by q.date desc limit a) y left join public.attendance_marks am on am.student_id = s.id and am.date = y.date) t
       where s.school_id = p_school and s.is_active and (cid is null or s.class_id = cid) and t.n = a and t.ab = a) z), '[]'::jsonb));
  elsif f = 'top_teacher' and part in ('complaints', 'good') then
    return jsonb_build_object('ok', true, 'top', coalesce((select jsonb_agg(jsonb_build_object('n', z.nm, 'v', z.n) order by z.n desc, z.nm) from (select q.teacher_name nm, count(*) n from public.complaints q where q.school_id = p_school and q.academic_session = v_ses and not coalesce(q.is_archived, false) and coalesce(q.teacher_name, '') <> '' and (coalesce(q.record_type, '') = 'appreciation') = (part = 'good') group by 1 order by 2 desc, 1 limit 3) z), '[]'::jsonb));
  elsif f = 'top_teacher' and part in ('late', 'absent') then
    return jsonb_build_object('ok', true, 'top', coalesce((select jsonb_agg(jsonb_build_object('n', z.name, 'v', z.n) order by z.n desc, z.name) from (select t.name, count(*) filter (where case part when 'late' then q.late else q.status in ('absent', 'leave') end) n from public._staff_days(p_school, coalesce(p1, d - 60), coalesce(p2, d)) q join public.teacher_directory t on t.id = q.teacher_id and t.is_active group by 1 order by 2 desc, 1 limit 3) z where z.n > 0), '[]'::jsonb));
  elsif f = 'birthday' then
    return jsonb_build_object('ok', true, 'list', coalesce((select jsonb_agg(jsonb_build_object('n', z.full_name, 'so', z.so, 'in', z.g - d) order by z.g, z.full_name) from (select s.full_name, k.sort_order so, g::date g from generate_series(d, d + 7, interval '1 day') g join public.students s on s.school_id = p_school and s.is_active and to_char(s.date_of_birth, 'MM-DD') = to_char(g, 'MM-DD') join public.classes k on k.id = s.class_id where (cid is null or s.class_id = cid) order by g limit 15) z), '[]'::jsonb));
  elsif f = 'bus_kids' then
    return jsonb_build_object('ok', true, 'list', coalesce((select jsonb_agg(jsonb_build_object('n', z.name, 'v', z.n) order by z.n desc) from (select r.name, count(*) n from public.bus_students q join public.bus_routes r on r.id = q.route_id join public.students s on s.id = q.student_id and s.is_active where s.school_id = p_school and (cid is null or s.class_id = cid) group by r.name) z), '[]'::jsonb));
  elsif f = 'new_adm' then
    return jsonb_build_object('ok', true, 'v', (select count(*) from public.student_new q join public.students s on s.id = q.student_id and s.is_active where s.school_id = p_school and q.session = v_ses and (cid is null or s.class_id = cid)));
  elsif f = 'rte' then
    return jsonb_build_object('ok', true, 'v', (select count(*) from public.rte_students q join public.students s on s.id = q.student_id and s.is_active where s.school_id = p_school and (cid is null or s.class_id = cid)));
  elsif f = 'comp_kinds' then
    return jsonb_build_object('ok', true, 'kinds', coalesce((select jsonb_agg(jsonb_build_object('n', z.category, 'v', z.n) order by z.n desc) from (select q.category, count(*) n from public.complaints q where q.school_id = p_school and q.academic_session = v_ses and not coalesce(q.is_archived, false) and coalesce(q.record_type, '') <> 'appreciation' and (cid is null or exists (select 1 from public.students s where s.id = q.student_id and s.class_id = cid)) group by 1 order by 2 desc limit 4) z), '[]'::jsonb),
      'cls', coalesce((select jsonb_agg(jsonb_build_object('so', z.so, 'v', z.n) order by z.n desc) from (select k.sort_order so, count(*) n from public.complaints q join public.students s on s.id = q.student_id join public.classes k on k.id = s.class_id where q.school_id = p_school and q.academic_session = v_ses and not coalesce(q.is_archived, false) and coalesce(q.record_type, '') <> 'appreciation' group by 1 order by 2 desc limit 3) z), '[]'::jsonb));
  end if;
  return null;
end $$;
revoke all on function public._saathi_more(uuid, text, jsonb, integer, text, date, boolean) from public, anon, authenticated;

do $patch$
declare d text := pg_get_functiondef('public.saathi_look(text,integer,jsonb)'::regprocedure); r record;
begin
  if position('_saathi_att' in d) > 0 then return; end if;
  for r in select * from (values
    ($a$s public.students; n int; x numeric; y numeric;$a$, $b$s public.students; n int; x numeric; y numeric; q1 date := d; q2 date;$b$),
    ($a$  if p_who is null or not coalesce($a$, $b$  if coalesce(p->>'d', '') ~ '^20\d\d-\d\d-\d\d$' then begin q1 := least((p->>'d')::date, d); exception when others then q1 := d; end; end if;
  q2 := q1;
  if coalesce(p->>'d2', '') ~ '^20\d\d-\d\d-\d\d$' then begin q2 := least((p->>'d2')::date, d); exception when others then q2 := q1; end; end if;
  if q2 < q1 or q2 - q1 > 370 then q2 := q1; end if;
  if f = 'attendance' then
    if coalesce(p->>'c', '') ~ '^\d{1,2}$' then select id into cid from public.classes where school_id = m.school_id and sort_order = (p->>'c')::int and is_active limit 1;
      if cid is null then return jsonb_build_object('ok', false, 'e', 'class'); end if; end if;
    return public._saathi_att(m.school_id, cid, q1, q2);
  end if;
  if coalesce(f, '') not in ('top_class', 'result', 'bus_kids', 'new_adm', 'rte') and (p_who is null or not coalesce($b$),
    ($a$and t.school_id = m.school_id and t.is_active) then
    return jsonb_build_object('ok', false, 'e', 'face');$a$, $b$and t.school_id = m.school_id and t.is_active)) then
    return jsonb_build_object('ok', false, 'e', 'face');$b$),
    ($a$  v_fee := coalesce(m.settings->'fees', '[]'::jsonb) @> to_jsonb(p_who);$a$, $b$  v_fee := p_who is not null and coalesce(m.info->'faces', '[]'::jsonb) @> to_jsonb(p_who) and coalesce(m.settings->'fees', '[]'::jsonb) @> to_jsonb(p_who);$b$),
    ($a$      'months', (select coalesce($a$, $b$      'on', case when q1 < d then (select jsonb_build_object('d', q1, 'hol', (select h.name from public.attendance_holidays h where h.school_id = m.school_id and h.date = q1 limit 1),
                 's', (select case when am.status = 'absent' then 'a' when am.status = 'leave' then 'l' else 'p' end from public.attendance_days a left join public.attendance_marks am on am.student_id = s.id and am.date = a.date where a.class_id = s.class_id and a.date = q1))) end,
      'months', (select coalesce($b$),
    ($a$where am.school_id = m.school_id and am.date = d and$a$, $b$where am.school_id = m.school_id and am.date = q1 and$b$),
    ($a$  elsif f = 'complaints' then
    return jsonb_build_object('ok', true,$a$, $b$  elsif f = 'staff' then
    select id into v_admin from public.profiles where school_id = m.school_id and role = 'admin' and is_active order by created_at limit 1;
    perform set_config('request.jwt.claim.sub', v_admin::text, true), set_config('request.jwt.claims', jsonb_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
    return jsonb_build_object('ok', true, 'list', coalesce((select jsonb_agg(jsonb_build_object('n', t.name, 's', z.status, 'late', z.late, 'in', to_char(z.in_t, 'FMHH12:MI')) order by t.name) from public._staff_days(m.school_id, q1, q1) z join public.teacher_directory t on t.id = z.teacher_id where t.is_active), '[]'::jsonb));

  elsif f = 'complaints' then
    return jsonb_build_object('ok', true,
      'rng', (select count(*) from public.complaints z where z.school_id = m.school_id and (z.created_at at time zone 'Asia/Kolkata')::date between q1 and q2 and coalesce(z.record_type, '') <> 'appreciation' and (c is null or exists (select 1 from public.students a where a.id = z.student_id and a.class_id = cid))),$b$),
    ($a$    r := jsonb_build_object('ok', true, 'day', x, 'month', y);$a$, $b$    r := jsonb_build_object('ok', true, 'day', x, 'month', y, 'rng', (select coalesce(sum(z.amount), 0) from public.fee_payments z where z.school_id = m.school_id and not z.cancelled and z.paid_on between q1 and q2));$b$),
    ($a$  return jsonb_build_object('ok', false, 'e', 'what');$a$, $b$  if f in ('top', 'top_class', 'top_teacher', 'absent_run', 'result', 'birthday', 'bus_kids', 'new_adm', 'rte', 'comp_kinds') then
    select id into v_admin from public.profiles where school_id = m.school_id and role = 'admin' and is_active order by created_at limit 1;
    perform set_config('request.jwt.claim.sub', v_admin::text, true), set_config('request.jwt.claims', jsonb_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
    v := public._saathi_more(m.school_id, f, p, cid, v_ses, v_from, v_fee);
    if v is not null then return case when f in ('top', 'top_teacher') then v else v - 'top' end; end if;
  end if;
  return jsonb_build_object('ok', false, 'e', 'what');$b$)
  ) v(a, b) loop
    if length(d) - length(replace(d, r.a, '')) <> length(r.a) then raise exception 'does not fit: %', left(r.a, 60); end if;
    d := replace(d, r.a, r.b);
  end loop;
  execute d;
end $patch$;
-- work left: monthly progress and marks apart
do $patch$
declare d text := pg_get_functiondef('public._saathi_teachers(uuid)'::regprocedure); r record;
begin
  if position('''kp''' in d) > 0 then return; end if;
  for r in select * from (values
    ($a$'n', t.name, 'k', r.k)$a$, $b$'n', t.name, 'k', r.k, 'kp', r.p_left, 'km', r.m_left)$b$),
    ($a$(select x.id, case$a$, $b$(select x.id, x.p_left, x.m_left, case$b$)
  ) v(a, b) loop
    if length(d) - length(replace(d, r.a, '')) <> length(r.a) then raise exception 'does not fit: %', r.a; end if;
    d := replace(d, r.a, r.b);
  end loop;
  execute d;
end $patch$;
notify pgrst, 'reload schema';
