-- Saathi, learnt from the first real questions: a child's mother and birth date (known teachers only), complaints of one day or month, and whose monthly progress was pending on a past day.
-- whose monthly progress was still to be filled on a day that has passed. What has been filled since then is left out by its time of writing.
create or replace function public._saathi_work(p_school uuid, p_on text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d date; mo date; today date := (now() at time zone 'Asia/Kolkata')::date;
begin
  begin d := least(p_on::date, today); exception when others then d := null; end;
  if d is null or d < today - 400 then return jsonb_build_object('ok', false, 'e', 'what'); end if;
  mo := case when extract(day from d) >= 20 then date_trunc('month', d) else date_trunc('month', d) - interval '1 month' end;
  return jsonb_build_object('ok', true, 'd', d, 'm', mo, 'list', coalesce((
    with num as (select x.class_id, count(*)::int n from public.students x where x.school_id = p_school and x.is_active group by 1),
    sub as (select t.id, t.name, a.class_id, a.subject, num.n, (select count(distinct q.student_id) from public.monthly_progress q join public.students x on x.id = q.student_id and x.is_active and x.class_id = a.class_id
              where q.month = mo and q.subject = a.subject and (q.created_at at time zone 'Asia/Kolkata')::date <= d)::int f
              from public.teacher_directory t join public.teaching_assignments a on lower(trim(a.teacher_name)) = lower(trim(t.name)) join public.classes c on c.id = a.class_id and c.school_id = p_school join num on num.class_id = a.class_id
             where t.school_id = p_school and t.is_active and t.track_activity is not false)
    select jsonb_agg(jsonb_build_object('n', z.name, 't', z.t, 'l', z.l) order by z.l desc, z.name) from (select name, count(*)::int t, count(*) filter (where f < n)::int l from sub group by id, name) z), '[]'::jsonb));
end $$;
revoke all on function public._saathi_work(uuid, text) from public, anon, authenticated;

create or replace FUNCTION public.saathi_look(p_key text, p_who integer, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare m public.saathi_machines; d date := (now() at time zone 'Asia/Kolkata')::date; f text := p->>'f'; c int; cid int; v_admin uuid; v_fee boolean; v_ses text; v_from date;
        v jsonb; r jsonb; e record; s public.students; n int; x numeric; y numeric; q1 date := d; q2 date; v_open boolean; v_known boolean; v_sid uuid := nullif(current_setting('saathi.sid', true), '')::uuid;
begin
  if p_key is null or char_length(p_key) > 60 or p is null or pg_column_size(p) > 3000 then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  select * into m from public.saathi_machines where key_hash = public._fp_key_hash(p_key) and is_active;
  if m.id is null or not exists (select 1 from public.schools z where z.id = m.school_id and z.status = 'active') then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  if coalesce(p->>'d', '') ~ '^20\d\d-\d\d-\d\d$' then begin q1 := least((p->>'d')::date, d); exception when others then q1 := d; end; end if;
  q2 := q1;
  if coalesce(p->>'d2', '') ~ '^20\d\d-\d\d-\d\d$' then begin q2 := least((p->>'d2')::date, d); exception when others then q2 := q1; end; end if;
  if q2 < q1 or q2 - q1 > 370 then q2 := q1; end if;
  if f = 'attendance' then
    if coalesce(p->>'c', '') ~ '^\d{1,2}$' then select id into cid from public.classes where school_id = m.school_id and sort_order = (p->>'c')::int and is_active limit 1;
      if cid is null then return jsonb_build_object('ok', false, 'e', 'class'); end if; end if;
    return public._saathi_att(m.school_id, cid, q1, q2);
  end if;
  v_open := coalesce(m.settings->'open' = 'true'::jsonb, false);
  v_known := p_who is not null and coalesce(m.info->'faces', '[]'::jsonb) @> to_jsonb(p_who) and exists (select 1 from public.teacher_directory t where t.id = p_who and t.school_id = m.school_id and t.is_active);
  if coalesce(f, '') not in ('top_class', 'result', 'bus_kids', 'new_adm', 'rte', 'att_low', 'trend', 'subjects', 'think', 'cmp') and not v_open and not v_known and (v_sid is null or f <> 'student') then
    return jsonb_build_object('ok', false, 'e', 'face');
  end if;
  v_fee := v_known and coalesce(m.settings->'fees', '[]'::jsonb) @> to_jsonb(p_who);
  if f = 'arrive' then
    if not v_known then return jsonb_build_object('ok', false, 'e', 'face'); end if;
    select id into v_admin from public.profiles where school_id = m.school_id and role = 'admin' and is_active order by created_at limit 1;
    perform set_config('request.jwt.claim.sub', v_admin::text, true), set_config('request.jwt.claims', jsonb_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
    return public._saathi_arrive(m.school_id, p_who);
  end if;
  if f = 'think' and not coalesce(m.settings->'soch' = 'true'::jsonb, false) then return jsonb_build_object('ok', false, 'e', 'soch'); end if;
  if f = 'focus' and not v_known then return jsonb_build_object('ok', false, 'e', 'face'); end if;
  if f in ('fees_total', 'fees_got') and not v_fee then return jsonb_build_object('ok', false, 'e', 'fees'); end if;
  if coalesce(p->>'c', '') ~ '^\d{1,2}$' then c := (p->>'c')::int; select id into cid from public.classes where school_id = m.school_id and sort_order = c and is_active limit 1;
    if cid is null then return jsonb_build_object('ok', false, 'e', 'class'); end if; end if;
  v_ses := public.academic_session_for(now()); v_from := make_date(left(v_ses, 4)::int, 4, 1);

  if f = 'student' then
    if jsonb_typeof(p->'names') <> 'array' or jsonb_array_length(p->'names') = 0 then return jsonb_build_object('ok', false, 'e', 'name'); end if;
    with q as (select o, array_remove(string_to_array(public._saathi_nm(z), ' '), '') w from jsonb_array_elements_text(p->'names') with ordinality k(z, o) where o <= 5),
    st as (select a.id, a.full_name, a.class_id, k.name cname, k.sort_order so, a.section, a.father_name, array_remove(string_to_array(public._saathi_nm(a.full_name), ' '), '') w
             from public.students a join public.classes k on k.id = a.class_id where a.school_id = m.school_id and a.is_active and (cid is null or a.class_id = cid)),
    sc as (select st.*, (select max(z.sx) from (select (select avg((select max(case when t = qt then 1 else similarity(t, qt) end - case when qo = 1 and tn > 1 then .12 else 0 end) from unnest(st.w) with ordinality u(t, tn))) from unnest(q.w) with ordinality g(qt, qo)) sx from q where cardinality(q.w) > 0) z) sx from st),
    best as (select max(sx) b from sc)
    select jsonb_agg(jsonb_build_object('id', sc.id, 'n', sc.full_name, 'so', sc.so, 'sec', sc.section, 'fa', split_part(coalesce(sc.father_name, ''), ' ', 1), 'v', round(sc.sx::numeric, 2)) order by sc.sx desc, sc.so)
      into v from sc, best where sc.sx >= .5 and sc.sx >= best.b - .06;
    if v_sid is not null then select jsonb_agg(jsonb_build_object('id', a.id, 'n', a.full_name, 'so', k.sort_order, 'sec', a.section)) into v from public.students a join public.classes k on k.id = a.class_id where a.id = v_sid and a.school_id = m.school_id and a.is_active; end if;
    if v is null then return jsonb_build_object('ok', false, 'e', 'nobody'); end if;
    if jsonb_array_length(v) > 1 then return jsonb_build_object('ok', true, 'many', (select jsonb_agg(z - 'id' - case when v_known then 'id' else 'fa' end) from (select z from jsonb_array_elements(v) z limit 8) q), 'count', jsonb_array_length(v)); end if;
    select * into s from public.students where id = (v->0->>'id')::uuid;
    -- the fee and result functions of SHSP work for a signed-in admin: use the school's own admin for this one call
    select id into v_admin from public.profiles where school_id = m.school_id and role = 'admin' and is_active order by created_at limit 1;
    perform set_config('request.jwt.claim.sub', v_admin::text, true), set_config('request.jwt.claims', jsonb_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
    r := (v->0) - 'id' - case when v_known then 'id' else 'fa' end || jsonb_build_object('hid', not v_known, 'prog', (select jsonb_build_object('m', max(q.month), 'good', count(*) filter (where q.studies in ('Good', 'Excellent')), 'weak', coalesce(jsonb_agg(distinct lower(trim(q.subject))) filter (where q.studies = 'Needs Improvement' and q.subject is not null), '[]'::jsonb)) from public.monthly_progress q where q.student_id = s.id and q.month = (select max(y.month) from public.monthly_progress y where y.student_id = s.id) having count(*) > 0), 'father', case when v_known then s.father_name end, 'med', s.medium,
      'mother', case when v_known then nullif(btrim(coalesce(s.mother_name, '')), '') end, 'dob', case when v_known then s.date_of_birth end,
      'roll', (select roll_no from public.student_rolls where student_id = s.id and session = v_ses),
      'today', (select case when am.status = 'absent' then 'a' when am.status = 'leave' then 'l' else 'p' end from public.attendance_days a left join public.attendance_marks am on am.student_id = s.id and am.date = a.date where a.class_id = s.class_id and a.date = d),
      'on', case when q1 < d then (select jsonb_build_object('d', q1, 'hol', (select h.name from public.attendance_holidays h where h.school_id = m.school_id and h.date = q1 limit 1),
                 's', (select case when am.status = 'absent' then 'a' when am.status = 'leave' then 'l' else 'p' end from public.attendance_days a left join public.attendance_marks am on am.student_id = s.id and am.date = a.date where a.class_id = s.class_id and a.date = q1))) end,
      'months', (select coalesce(jsonb_agg(jsonb_build_object('m', z.month, 'w', z.working_days, 'p', z.present_days) order by z.month desc), '[]') from public.monthly_summary z where z.student_id = s.id and z.month >= v_from and z.working_days > 0),
      'comp', (select count(*) from public.complaints z where z.student_id = s.id and z.academic_session = v_ses and not coalesce(z.is_archived, false) and coalesce(z.record_type, '') <> 'appreciation'),
      'good', (select count(*) from public.complaints z where z.student_id = s.id and z.academic_session = v_ses and not coalesce(z.is_archived, false) and z.record_type = 'appreciation'),
      'last', (select jsonb_build_object('c', z.category, 'd', coalesce(z.complaint_date, z.created_at::date)) from public.complaints z where z.student_id = s.id and z.academic_session = v_ses and not coalesce(z.is_archived, false) and coalesce(z.record_type, '') <> 'appreciation' order by z.created_at desc limit 1),
      'bus', (select case when v_known then jsonb_build_object('r', b.name, 's', z.stop) end from public.bus_students z join public.bus_routes b on b.id = z.route_id where z.student_id = s.id limit 1));
    if p->>'part' in ('marks', 'all', 'study') then
      v := '[]'::jsonb;
      for e in select * from public.result_exams where school_id = m.school_id and session = v_ses order by sort desc, id desc loop
        r := r || jsonb_build_object('t', public._result_calc(e.id, s.class_id, s.id)->0);
        if r->'t' is null or not exists (select 1 from jsonb_array_elements(r->'t'->'subjects') z where (z->>'entered')::boolean) then continue; end if;
        v := v || jsonb_build_object('n', e.name, 'total', r->'t'->'total', 'max', r->'t'->'max_total', 'pc', case when r->'t'->>'result' = 'incomplete' then null else r->'t'->'percent' end,
          'sub', (select jsonb_agg(jsonb_build_object('s', z->'subject', 'm', z->'total', 'x', z->'max', 'ab', z->'absent', 'g', case when (z->>'grade_only')::boolean then z->'grade' end)) from jsonb_array_elements(r->'t'->'subjects') z where (z->>'entered')::boolean));
        exit when jsonb_array_length(v) >= 6;
      end loop;
      r := r - 't' || jsonb_build_object('exams', v);
    end if;
    if p->>'part' in ('fees', 'all') then
      if v_fee then v := public._fee_calc(s.id, v_ses, d); r := r || jsonb_build_object('fee', jsonb_build_object('total', v->'year_total', 'paid', v->'paid', 'due', v->'balance_now', 'year', v->'balance_year'));
      else r := r || '{"nofee":true}'::jsonb; end if;
    end if;
    if p->>'part' in ('all', 'study') then
      r := r || jsonb_build_object('ai', (select case when v_known then z.summary else z.summary - 'suggestion' - 'concerns' end from public.ai_summaries z where z.student_id = s.id and z.lang = 'hi' and z.created_at > now() - interval '60 days' limit 1),
        'kinds', (select coalesce(jsonb_agg(jsonb_build_object('k', y.category, 'v', y.n) order by y.n desc), '[]'::jsonb) from (select z.category, count(*) n from public.complaints z where z.student_id = s.id and z.academic_session = v_ses and not coalesce(z.is_archived, false) and coalesce(z.record_type, '') <> 'appreciation' group by 1 order by 2 desc limit 2) y));
    end if;
    return jsonb_build_object('ok', true, 'st', r);

  elsif f = 'absent' then
    return jsonb_build_object('ok', true, 'list', coalesce((select jsonb_agg(jsonb_build_object('n', a.full_name, 'so', k.sort_order, 'l', am.status = 'leave') order by k.sort_order, a.full_name)
      from public.attendance_marks am join public.students a on a.id = am.student_id and a.is_active join public.classes k on k.id = am.class_id
     where am.school_id = m.school_id and am.date = q1 and am.status in ('absent', 'leave') and (cid is null or am.class_id = cid)), '[]'::jsonb));

  elsif f = 'staff' then
    select id into v_admin from public.profiles where school_id = m.school_id and role = 'admin' and is_active order by created_at limit 1;
    perform set_config('request.jwt.claim.sub', v_admin::text, true), set_config('request.jwt.claims', jsonb_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
    return jsonb_build_object('ok', true, 'list', coalesce((select jsonb_agg(jsonb_build_object('n', t.name, 's', z.status, 'late', z.late, 'in', to_char(z.in_t, 'FMHH12:MI')) order by t.name) from public._staff_days(m.school_id, q1, q1) z join public.teacher_directory t on t.id = z.teacher_id where t.is_active), '[]'::jsonb));

  elsif f = 'complaints' then
    return jsonb_build_object('ok', true,
      'rng', (select count(*) from public.complaints z where z.school_id = m.school_id and (z.created_at at time zone 'Asia/Kolkata')::date between q1 and q2 and coalesce(z.record_type, '') <> 'appreciation' and (c is null or exists (select 1 from public.students a where a.id = z.student_id and a.class_id = cid))),
      'today', (select count(*) from public.complaints z where z.school_id = m.school_id and (z.created_at at time zone 'Asia/Kolkata')::date = d and coalesce(z.record_type, '') <> 'appreciation' and (c is null or exists (select 1 from public.students a where a.id = z.student_id and a.class_id = cid))),
      'month', (select count(*) from public.complaints z where z.school_id = m.school_id and (z.created_at at time zone 'Asia/Kolkata')::date >= date_trunc('month', d)::date and coalesce(z.record_type, '') <> 'appreciation' and (c is null or exists (select 1 from public.students a where a.id = z.student_id and a.class_id = cid))),
      'year', (select count(*) from public.complaints z where z.school_id = m.school_id and z.academic_session = v_ses and not coalesce(z.is_archived, false) and coalesce(z.record_type, '') <> 'appreciation' and (c is null or exists (select 1 from public.students a where a.id = z.student_id and a.class_id = cid))),
      'good', (select count(*) from public.complaints z where z.school_id = m.school_id and z.academic_session = v_ses and not coalesce(z.is_archived, false) and z.record_type = 'appreciation' and (c is null or exists (select 1 from public.students a where a.id = z.student_id and a.class_id = cid))));

  elsif f = 'class_fee' then
    if cid is null then return jsonb_build_object('ok', false, 'e', 'needclass'); end if;
    return jsonb_build_object('ok', true, 'heads', coalesce((select jsonb_agg(jsonb_build_object('k', z.kind, 'n', z.name, 'a', z.a) order by z.sort) from (select h.kind, h.name, h.sort, sum(q.amount) a from public.fee_structure q join public.fee_heads h on h.id = q.head_id where q.school_id = m.school_id and q.session = v_ses and q.class_id = cid and h.is_active group by 1, 2, 3 having sum(q.amount) > 0) z), '[]'::jsonb));

  elsif f in ('fees_total', 'fees_got') then
    select count(*), coalesce(sum(z.amount) filter (where z.paid_on = d), 0), coalesce(sum(z.amount), 0) into n, x, y from public.fee_payments z where z.school_id = m.school_id and not z.cancelled and z.paid_on >= date_trunc('month', d)::date;
    r := jsonb_build_object('ok', true, 'day', x, 'month', y, 'rng', (select coalesce(sum(z.amount), 0) from public.fee_payments z where z.school_id = m.school_id and not z.cancelled and z.paid_on between q1 and q2));
    if f = 'fees_total' then
      select id into v_admin from public.profiles where school_id = m.school_id and role = 'admin' and is_active order by created_at limit 1;
      perform set_config('request.jwt.claim.sub', v_admin::text, true), set_config('request.jwt.claims', jsonb_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
      select count(*) filter (where z.b > 0), coalesce(sum(z.b) filter (where z.b > 0), 0) into n, x from (select (public._fee_calc(a.id, v_ses, d)->>'balance_now')::numeric b from public.students a where a.school_id = m.school_id and a.is_active and (cid is null or a.class_id = cid)) z;
      r := r || jsonb_build_object('kids', n, 'due', x);
    end if;
    return r;
  end if;
  if f in ('top', 'top_class', 'top_teacher', 'absent_run', 'result', 'birthday', 'bus_kids', 'new_adm', 'rte', 'comp_kinds', 'att_low', 'brief', 'focus', 'improved', 'subjects', 'trend', 'comp_list', 'docs_left', 'think', 'cmp') then
    select id into v_admin from public.profiles where school_id = m.school_id and role = 'admin' and is_active order by created_at limit 1;
    perform set_config('request.jwt.claim.sub', v_admin::text, true), set_config('request.jwt.claims', jsonb_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
    v := case when f in ('think', 'cmp') then public._saathi_think(m.school_id, cid, v_ses, v_from) when f in ('brief', 'focus', 'improved', 'subjects', 'trend', 'comp_list', 'docs_left') then public._saathi_smart(m.school_id, f, p, cid, v_ses, v_from, v_fee) else public._saathi_more(m.school_id, f, p, cid, v_ses, v_from, v_fee) end;
    if v is not null then return case when f in ('top', 'top_teacher') then v else v - 'top' end; end if;
  end if;
  return jsonb_build_object('ok', false, 'e', 'what');
end $function$;

create or replace FUNCTION public._saathi_more(p_school uuid, f text, p jsonb, cid integer, v_ses text, v_from date, v_fee boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare part text := p->>'part'; lim int := least(20, greatest(3, case when coalesce(p->>'n', '') ~ '^\d{1,2}$' then (p->>'n')::int else 3 end)); neg boolean := coalesce((p->>'neg')::boolean, false); d date := (now() at time zone 'Asia/Kolkata')::date; v jsonb; er record; w text := p->>'when'; kr record; l jsonb := '[]'::jsonb; a int := 0; b int := 0; c int := 0; p1 date; p2 date;
begin
  if coalesce(p->>'d', '') ~ '^20\d\d-\d\d-\d\d$' then begin p1 := least((p->>'d')::date, d); p2 := greatest(p1, least(coalesce(nullif(p->>'d2', '')::date, p1), d)); exception when others then p1 := null; end; end if;
  if f = 'top' and part in ('complaints', 'good') then
    return jsonb_build_object('ok', true, 'd', p1, 'top', coalesce((select jsonb_agg(jsonb_build_object('n', z.full_name, 'so', z.so, 'v', z.n) order by z.n desc, z.full_name) from (select s.full_name, k.sort_order so, count(*) n from public.complaints q join public.students s on s.id = q.student_id and s.is_active join public.classes k on k.id = s.class_id
      where q.school_id = p_school and (case when p1 is null then q.academic_session = v_ses else (q.created_at at time zone 'Asia/Kolkata')::date between p1 and p2 end) and not coalesce(q.is_archived, false) and (coalesce(q.record_type, '') = 'appreciation') = (part = 'good') and (cid is null or s.class_id = cid) group by s.id, s.full_name, k.sort_order order by count(*) desc, s.full_name limit lim) z), '[]'::jsonb));
  elsif f = 'top' and part = 'attendance' then
    return jsonb_build_object('ok', true, 'top', coalesce((select jsonb_agg(jsonb_build_object('n', z.full_name, 'so', z.so, 'v', z.pc) order by z.o) from (select y.*, row_number() over (order by case when neg then y.pc end, case when not neg then y.pc end desc, y.full_name) o from (select s.full_name, k.sort_order so, round(100.0 * sum(q.present_days) / sum(q.working_days), 0) pc from public.monthly_summary q join public.students s on s.id = q.student_id and s.is_active join public.classes k on k.id = s.class_id
      where s.school_id = p_school and q.month between coalesce(date_trunc('month', p1)::date, v_from) and coalesce(p2, d) and q.working_days > 0 and (cid is null or s.class_id = cid) group by s.id, s.full_name, k.sort_order having sum(q.working_days) >= case when p1 is null then 20 else 5 end) y order by o limit lim) z), '[]'::jsonb));
  elsif f = 'att_low' then
    return (select jsonb_build_object('ok', true, 'all', count(*), 'u50', count(*) filter (where pc < 50), 'u75', count(*) filter (where pc < 75), 'u90', count(*) filter (where pc >= 90)) from (select 100.0 * sum(q.present_days) / sum(q.working_days) pc from public.monthly_summary q join public.students s on s.id = q.student_id and s.is_active
      where s.school_id = p_school and q.month between coalesce(date_trunc('month', p1)::date, v_from) and coalesce(p2, d) and q.working_days > 0 and (cid is null or s.class_id = cid) group by s.id having sum(q.working_days) >= 5) z);
  elsif f = 'top' and part = 'fees' then
    if not v_fee then return jsonb_build_object('ok', false, 'e', 'fees'); end if;
    return jsonb_build_object('ok', true, 'top', coalesce((select jsonb_agg(jsonb_build_object('n', z.full_name, 'so', z.so, 'v', z.b) order by z.b desc) from (select s.full_name, k.sort_order so, (public._fee_calc(s.id, v_ses, d)->>'balance_now')::numeric b from public.students s join public.classes k on k.id = s.class_id where s.school_id = p_school and s.is_active and (cid is null or s.class_id = cid) order by 3 desc limit lim) z where z.b > 0), '[]'::jsonb));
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
      'top', (select jsonb_agg(z - 'r' order by o) from (select z, row_number() over (order by case when neg then (z->>'v')::numeric end, case when not neg then (z->>'v')::numeric end desc) o from jsonb_array_elements(l) z order by o limit lim) y));
  elsif f = 'top_class' and part = 'attendance' and p1 is not null then
    return jsonb_build_object('ok', true, 'cls', coalesce((select jsonb_agg(jsonb_build_object('so', z.so, 'v', z.pc, 'c', z.av) order by z.pc desc) from (select k.sort_order so, round(100.0 * sum(q.total - coalesce(q.absent, 0) - coalesce(q.on_leave, 0)) / sum(q.total), 0) pc, round(avg(q.total - coalesce(q.absent, 0) - coalesce(q.on_leave, 0)), 0) av from public.attendance_days q join public.classes k on k.id = q.class_id where q.school_id = p_school and q.date between p1 and p2 and q.total > 0 group by 1) z), '[]'::jsonb));
  elsif f = 'top_class' and part = 'attendance' then
    return jsonb_build_object('ok', true, 'cls', coalesce((select jsonb_agg(jsonb_build_object('so', z.so, 'v', z.pc) order by z.pc desc) from (select k.sort_order so, round(100.0 * sum(q.present_days) / sum(q.working_days), 0) pc from public.monthly_summary q join public.students s on s.id = q.student_id and s.is_active join public.classes k on k.id = s.class_id where s.school_id = p_school and q.month >= v_from and q.working_days > 0 group by 1) z), '[]'::jsonb));
  elsif f = 'top_class' and part in ('complaints', 'good') then
    return jsonb_build_object('ok', true, 'cls', coalesce((select jsonb_agg(jsonb_build_object('so', z.so, 'v', z.n) order by z.n desc) from (select k.sort_order so, count(q.student_id) n from public.classes k join public.students s on s.class_id = k.id and s.is_active left join public.complaints q on q.student_id = s.id and (case when p1 is null then q.academic_session = v_ses else (q.created_at at time zone 'Asia/Kolkata')::date between p1 and p2 end) and not coalesce(q.is_archived, false) and (coalesce(q.record_type, '') = 'appreciation') = (part = 'good') where k.school_id = p_school and k.is_active group by 1) z), '[]'::jsonb));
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
    return jsonb_build_object('ok', true, 'top', coalesce((select jsonb_agg(jsonb_build_object('n', z.nm, 'v', z.n) order by z.n desc, z.nm) from (select q.teacher_name nm, count(*) n from public.complaints q where q.school_id = p_school and (case when p1 is null then q.academic_session = v_ses else (q.created_at at time zone 'Asia/Kolkata')::date between p1 and p2 end) and not coalesce(q.is_archived, false) and coalesce(q.teacher_name, '') <> '' and (coalesce(q.record_type, '') = 'appreciation') = (part = 'good') group by 1 order by 2 desc, 1 limit lim) z), '[]'::jsonb));
  elsif f = 'top_teacher' and part in ('late', 'absent') then
    return jsonb_build_object('ok', true, 'top', coalesce((select jsonb_agg(jsonb_build_object('n', z.name, 'v', z.n) order by z.n desc, z.name) from (select t.name, count(*) filter (where case part when 'late' then q.late else q.status in ('absent', 'leave') end) n from public._staff_days(p_school, coalesce(p1, d - 60), coalesce(p2, d)) q join public.teacher_directory t on t.id = q.teacher_id and t.is_active group by 1 order by 2 desc, 1 limit lim) z where z.n > 0), '[]'::jsonb));
  elsif f = 'birthday' then
    return jsonb_build_object('ok', true, 'list', coalesce((select jsonb_agg(jsonb_build_object('n', z.full_name, 'so', z.so, 'in', z.g - d) order by z.g, z.full_name) from (select s.full_name, k.sort_order so, g::date g from generate_series(d, d + 7, interval '1 day') g join public.students s on s.school_id = p_school and s.is_active and to_char(s.date_of_birth, 'MM-DD') = to_char(g, 'MM-DD') join public.classes k on k.id = s.class_id where (cid is null or s.class_id = cid) order by g limit 15) z), '[]'::jsonb));
  elsif f = 'bus_kids' then
    return jsonb_build_object('ok', true, 'list', coalesce((select jsonb_agg(jsonb_build_object('n', z.name, 'v', z.n) order by z.n desc) from (select r.name, count(*) n from public.bus_students q join public.bus_routes r on r.id = q.route_id join public.students s on s.id = q.student_id and s.is_active where s.school_id = p_school and (cid is null or s.class_id = cid) group by r.name) z), '[]'::jsonb));
  elsif f = 'new_adm' then
    return jsonb_build_object('ok', true, 'v', (select count(*) from public.student_new q join public.students s on s.id = q.student_id and s.is_active where s.school_id = p_school and q.session = v_ses and (cid is null or s.class_id = cid)));
  elsif f = 'rte' then
    return jsonb_build_object('ok', true, 'v', (select count(*) from public.rte_students q join public.students s on s.id = q.student_id and s.is_active where s.school_id = p_school and (cid is null or s.class_id = cid)));
  elsif f = 'comp_kinds' then
    return jsonb_build_object('ok', true, 'kinds', coalesce((select jsonb_agg(jsonb_build_object('n', z.category, 'v', z.n) order by z.n desc) from (select q.category, count(*) n from public.complaints q where q.school_id = p_school and (case when p1 is null then q.academic_session = v_ses else (q.created_at at time zone 'Asia/Kolkata')::date between p1 and p2 end) and not coalesce(q.is_archived, false) and coalesce(q.record_type, '') <> 'appreciation' and (cid is null or exists (select 1 from public.students s where s.id = q.student_id and s.class_id = cid)) group by 1 order by 2 desc limit 4) z), '[]'::jsonb),
      'cls', coalesce((select jsonb_agg(jsonb_build_object('so', z.so, 'v', z.n) order by z.n desc) from (select k.sort_order so, count(*) n from public.complaints q join public.students s on s.id = q.student_id join public.classes k on k.id = s.class_id where q.school_id = p_school and (case when p1 is null then q.academic_session = v_ses else (q.created_at at time zone 'Asia/Kolkata')::date between p1 and p2 end) and not coalesce(q.is_archived, false) and coalesce(q.record_type, '') <> 'appreciation' group by 1 order by 2 desc limit lim) z), '[]'::jsonb));
  end if;
  return null;
end $function$;

create or replace FUNCTION public.saathi_ext(p_key text, p_who integer, p jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare m public.saathi_machines; a text := p->>'a'; v_known boolean; v_open boolean; v_admin uuid; v_name text; n int; r jsonb;
begin
  if p_key is null or char_length(p_key) > 60 or p is null or pg_column_size(p) > 5000 then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  select * into m from public.saathi_machines where key_hash = public._fp_key_hash(p_key) and is_active;
  if m.id is null or not exists (select 1 from public.schools z where z.id = m.school_id and z.status = 'active') then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  v_open := coalesce(m.settings->'open' = 'true'::jsonb, false);
  v_known := p_who is not null and coalesce(m.info->'faces', '[]'::jsonb) @> to_jsonb(p_who) and exists (select 1 from public.teacher_directory t where t.id = p_who and t.school_id = m.school_id and t.is_active);
  -- a visitor says himself who he is: no known face needed, but the switch, and not more than 80 in a day
  if a = 'visit' then
    if not coalesce(m.settings->'recep' = 'true'::jsonb, false) then return jsonb_build_object('ok', false, 'e', 'off'); end if;
    if (select count(*) from public.saathi_visits z where z.school_id = m.school_id and z.at > now() - interval '20 hours') >= 80 then return jsonb_build_object('ok', false, 'e', 'limit'); end if;
    v_name := nullif(left(btrim(regexp_replace(coalesce(p->>'name', ''), '[0-9<>@#*/|{}()_=+%&;:"\\]', '', 'g')), 80), '');
    insert into public.saathi_visits (school_id, machine_id, name, purpose, whom, note) values (m.school_id, m.id, v_name, case when p->>'purpose' in ('admission', 'fees', 'meet', 'paper', 'complaint') then p->>'purpose' else 'other' end,
      (select id from public.teacher_directory t where t.id = case when p->>'whom' ~ '^\d{1,9}$' then (p->>'whom')::int end and t.school_id = m.school_id), nullif(left(btrim(coalesce(p->>'note', '')), 300), '')) returning id into n;
    delete from public.saathi_visits where school_id = m.school_id and at < now() - interval '90 days';
    return jsonb_build_object('ok', true, 'id', n);
  end if;
  -- with "Everybody" on, an unknown person may hear a number, never a list of names
  if not v_known and not (v_open and a = 'find' and jsonb_typeof(p->'w') = 'array' and exists (select 1 from jsonb_array_elements(p->'w') z where z->>'k' = 'show' and z->>'x' in ('count', 'avg'))) then return jsonb_build_object('ok', false, 'e', 'face'); end if;
  select id into v_admin from public.profiles where school_id = m.school_id and role = 'admin' and is_active order by created_at limit 1;
  perform set_config('request.jwt.claim.sub', v_admin::text, true), set_config('request.jwt.claims', jsonb_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  if a = 'find' then r := public._saathi_find(m.school_id, p->'w', v_known and coalesce(m.settings->'fees', '[]'::jsonb) @> to_jsonb(p_who)); return case when v_known then r else r - 'list' end; end if;
  if a = 'alerts' then return public._saathi_alerts(m.school_id); end if;
  if a = 'work' then return public._saathi_work(m.school_id, case when coalesce(p->>'d', '') ~ '^20\d\d-[01]\d-[0-3]\d$' then p->>'d' end); end if;
  if a = 'visits' then return jsonb_build_object('ok', true, 'list', coalesce((select jsonb_agg(jsonb_build_object('n', z.name, 'p', z.purpose, 'w', (select name from public.teacher_directory where id = z.whom), 'note', z.note, 'at', to_char(z.at at time zone 'Asia/Kolkata', 'HH24:MI')) order by z.at desc) from public.saathi_visits z where z.school_id = m.school_id and (z.at at time zone 'Asia/Kolkata')::date = (now() at time zone 'Asia/Kolkata')::date), '[]'::jsonb)); end if;
  return jsonb_build_object('ok', false, 'e', 'what');
end $function$;

