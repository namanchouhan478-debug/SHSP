-- Saathi thinks over the school's own data: the day in short, children who need attention, who improved, weak subjects, which way attendance and marks go.
-- All numbers are worked out here, never by the AI. Names: only to a known teacher, or to everybody when the admin's switch is on (90).
create or replace function public._saathi_smart(p_school uuid, f text, p jsonb, cid integer, v_ses text, v_from date, v_fee boolean)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d date := (now() at time zone 'Asia/Kolkata')::date; lim int := least(20, greatest(3, case when coalesce(p->>'n', '') ~ '^\d{1,2}$' then (p->>'n')::int else 5 end));
  p1 date; p2 date; dd date; er record; kr record; v jsonb; l jsonb := '[]'::jsonb; l2 jsonb := '[]'::jsonb; e1 record; got boolean := false;
begin
  if coalesce(p->>'d', '') ~ '^20\d\d-\d\d-\d\d$' then begin p1 := least((p->>'d')::date, d); p2 := greatest(p1, least(coalesce(nullif(p->>'d2', '')::date, p1), d)); exception when others then p1 := null; end; end if;
  if f = 'brief' then
    select max(a.date) into dd from public.attendance_days a where a.school_id = p_school and a.total > 0 and a.date <= coalesce(p1, d) and a.date > coalesce(p1, d) - 30
      and (select count(*) from public.attendance_days b where b.school_id = p_school and b.date = a.date and b.total > 0) * 2 >= (select count(*) from public.classes c where c.school_id = p_school and c.is_active);
    return jsonb_build_object('ok', true, 'd', dd,
      'att', (select jsonb_build_object('t', sum(a.total), 'a', sum(coalesce(a.absent, 0) + coalesce(a.on_leave, 0))) from public.attendance_days a where a.school_id = p_school and a.date = dd and a.total > 0),
      'low', (select jsonb_build_object('so', k.sort_order, 'v', round(100.0 * (a.total - coalesce(a.absent, 0) - coalesce(a.on_leave, 0)) / a.total)) from public.attendance_days a join public.classes k on k.id = a.class_id where a.school_id = p_school and a.date = dd and a.total >= 5 order by 1.0 * (a.total - coalesce(a.absent, 0) - coalesce(a.on_leave, 0)) / a.total limit 1),
      'staff', (select jsonb_build_object('came', count(*) filter (where q.in_t is not null), 'no', count(*) filter (where q.status in ('absent', 'leave')), 'late', count(*) filter (where q.late)) from public._staff_days(p_school, dd, dd) q join public.teacher_directory t on t.id = q.teacher_id and t.is_active),
      'comp', (select jsonb_build_object('n', count(*) filter (where coalesce(q.record_type, '') <> 'appreciation'), 'g', count(*) filter (where q.record_type = 'appreciation')) from public.complaints q where q.school_id = p_school and q.complaint_date = dd and not coalesce(q.is_archived, false)),
      'kind', (select q.category from public.complaints q where q.school_id = p_school and q.complaint_date = dd and not coalesce(q.is_archived, false) and coalesce(q.record_type, '') <> 'appreciation' group by 1 order by count(*) desc limit 1),
      'run', (select count(*) from public.students s cross join lateral (select count(*) n, count(*) filter (where am.status in ('absent', 'leave')) ab from (select q.date from public.attendance_days q where q.class_id = s.class_id and q.total > 0 and q.date <= d order by q.date desc limit 3) y left join public.attendance_marks am on am.student_id = s.id and am.date = y.date) t where s.school_id = p_school and s.is_active and t.n = 3 and t.ab = 3),
      'fee', case when v_fee then (select coalesce(sum(q.amount), 0) from public.fee_payments q where q.school_id = p_school and not q.cancelled and q.paid_on = coalesce(p1, d)) end,
      'bday', (select count(*) from public.students s where s.school_id = p_school and s.is_active and to_char(s.date_of_birth, 'MM-DD') = to_char(d, 'MM-DD')),
      'enq', (select count(*) from public.enquiries q where q.school_id = p_school and q.status = 'new' and not coalesce(q.removed, false)));
  elsif f = 'comp_list' then
    return jsonb_build_object('ok', true, 'd', coalesce(p1, d), 'd2', coalesce(p2, d), 'count', (select count(*) from public.complaints q where q.school_id = p_school and q.complaint_date between coalesce(p1, d) and coalesce(p2, d) and not coalesce(q.is_archived, false) and (coalesce(q.record_type, '') = 'appreciation') = (coalesce(p->>'part', '') = 'good') and (cid is null or exists (select 1 from public.students s where s.id = q.student_id and s.class_id = cid))),
      'list', coalesce((select jsonb_agg(jsonb_build_object('n', z.full_name, 'so', z.so, 'k', z.category, 'by', z.teacher_name) order by z.o) from (select s.full_name, k.sort_order so, q.category, q.teacher_name, row_number() over (order by q.created_at desc) o from public.complaints q join public.students s on s.id = q.student_id join public.classes k on k.id = s.class_id
        where q.school_id = p_school and q.complaint_date between coalesce(p1, d) and coalesce(p2, d) and not coalesce(q.is_archived, false) and (coalesce(q.record_type, '') = 'appreciation') = (coalesce(p->>'part', '') = 'good') and (cid is null or s.class_id = cid) order by q.created_at desc limit lim) z), '[]'::jsonb));
  elsif f = 'docs_left' then
    return jsonb_build_object('ok', true, 'kids', (select count(distinct q.student_id) from public.student_documents q join public.students s on s.id = q.student_id and s.is_active where s.school_id = p_school and q.status = 'pending' and (cid is null or s.class_id = cid)),
      'list', coalesce((select jsonb_agg(jsonb_build_object('n', z.full_name, 'so', z.so, 'v', z.n) order by z.n desc, z.full_name) from (select s.full_name, k.sort_order so, count(*) n from public.student_documents q join public.students s on s.id = q.student_id and s.is_active join public.classes k on k.id = s.class_id where s.school_id = p_school and q.status = 'pending' and (cid is null or s.class_id = cid) group by s.id, s.full_name, k.sort_order order by count(*) desc, s.full_name limit lim) z), '[]'::jsonb));
  elsif f = 'trend' and coalesce(p->>'part', '') <> 'marks' then
    return jsonb_build_object('ok', true, 'months', coalesce((select jsonb_agg(jsonb_build_object('m', z.month, 'v', z.pc) order by z.month) from (select q.month, round(100.0 * sum(q.present_days) / sum(q.working_days)) pc from public.monthly_summary q join public.students s on s.id = q.student_id and s.is_active where s.school_id = p_school and q.working_days > 0 and q.month >= v_from and (cid is null or s.class_id = cid) group by 1 order by 1 desc limit 4) z), '[]'::jsonb));
  end if;
  -- from here on: marks. e1 = the newest exam with marks, l = its children; l2 = the one before it of the same kind, else the one before
  select null::text as name, null::text as kind into e1;
  if f in ('focus', 'improved', 'subjects', 'trend') then
    for er in select * from public.result_exams x where x.school_id = p_school and x.session = v_ses order by x.sort desc, x.id desc loop
      if got and er.kind is distinct from e1.kind and exists (select 1 from public.result_exams y where y.school_id = p_school and y.session = v_ses and y.sort < er.sort and y.kind is not distinct from e1.kind) then continue; end if;
      v := '[]'::jsonb;
      for kr in select id, sort_order from public.classes where school_id = p_school and is_active and (cid is null or id = cid) order by sort_order loop
        v := v || coalesce((select jsonb_agg(jsonb_build_object('id', z->'student_id', 'n', z->'full_name', 'so', kr.sort_order, 'v', z->'percent', 'sub', case when f = 'subjects' then z->'subjects' end)) from jsonb_array_elements(public._result_calc(er.id, kr.id::smallint, null)) z where z->>'result' in ('pass', 'fail', 'supp')), '[]'::jsonb);
      end loop;
      if jsonb_array_length(v) = 0 then continue; end if;
      if got then l2 := v; exit; end if;
      l := v; e1 := er; got := true;
      exit when f in ('focus', 'subjects');
    end loop;
    if f <> 'focus' and not got then return jsonb_build_object('ok', true, 'list', '[]'::jsonb); end if;
  end if;
  if f = 'subjects' then
    return jsonb_build_object('ok', true, 'exam', e1.name, 'list', coalesce((select jsonb_agg(jsonb_build_object('s', y.s, 'v', y.v, 'low', y.low) order by y.v) from (select lower(trim(x->>'subject')) s, round(avg(100.0 * (x->>'total')::numeric / (x->>'max')::numeric)) v, count(*) filter (where 100.0 * (x->>'total')::numeric / (x->>'max')::numeric < 33) low from jsonb_array_elements(l) z, jsonb_array_elements(z->'sub') x
      where coalesce((x->>'entered')::boolean, false) and not coalesce((x->>'grade_only')::boolean, false) and coalesce(x->>'max', '') ~ '^[\d.]+$' and (x->>'max')::numeric > 0 and coalesce(x->>'total', '') ~ '^[\d.]+$' group by 1 having count(*) >= 3) y), '[]'::jsonb));
  elsif f = 'trend' then
    return jsonb_build_object('ok', true, 'exam', e1.name, 'v', (select round(avg((z->>'v')::numeric)) from jsonb_array_elements(l) z), 'v2', (select round(avg((z->>'v')::numeric)) from jsonb_array_elements(l2) z), 'exam2', case when jsonb_array_length(l2) > 0 then er.name end);
  elsif f = 'improved' then
    return jsonb_build_object('ok', true, 'exam', e1.name, 'exam2', case when jsonb_array_length(l2) > 0 then er.name end, 'list', coalesce((select jsonb_agg(jsonb_build_object('n', y.n, 'so', y.so, 'v', y.v, 'v2', y.v2) order by y.o) from (select a->>'n' n, (a->>'so')::int so, round((a->>'v')::numeric) v, round((b->>'v')::numeric) v2,
      row_number() over (order by case when coalesce((p->>'neg')::boolean, false) then (a->>'v')::numeric - (b->>'v')::numeric else (b->>'v')::numeric - (a->>'v')::numeric end) o
      from jsonb_array_elements(l) a join jsonb_array_elements(l2) b on a->>'id' = b->>'id' where case when coalesce((p->>'neg')::boolean, false) then (a->>'v')::numeric < (b->>'v')::numeric else (a->>'v')::numeric > (b->>'v')::numeric end order by 5 limit lim) y), '[]'::jsonb));
  elsif f = 'focus' then
    return (with k as (select s.id, s.full_name n, c.sort_order so, (select round(100.0 * sum(q.present_days) / sum(q.working_days)) from public.monthly_summary q where q.student_id = s.id and q.working_days > 0 and q.month >= (date_trunc('month', d) - interval '2 months')::date) a,
        (select round((z->>'v')::numeric) from jsonb_array_elements(l) z where z->>'id' = s.id::text limit 1) m,
        (select count(*) from public.complaints q where q.student_id = s.id and q.complaint_date > d - 45 and not coalesce(q.is_archived, false) and coalesce(q.record_type, '') <> 'appreciation') c
      from public.students s join public.classes c on c.id = s.class_id where s.school_id = p_school and s.is_active and (cid is null or s.class_id = cid)),
      g as (select k.*, case when a < 50 then 3 when a < 65 then 2 when a < 75 then 1 else 0 end + case when m < 20 then 3 when m < 33 then 2 when m < 45 then 1 else 0 end + case when c >= 15 then 3 when c >= 8 then 2 when c >= 4 then 1 else 0 end w from k)
      select jsonb_build_object('ok', true, 'exam', e1.name, 'count', (select count(*) from g where w >= 4), 'list', coalesce((select jsonb_agg(jsonb_build_object('n', y.n, 'so', y.so, 'a', y.a, 'm', y.m, 'c', y.c) order by y.w desc, y.m, y.n) from (select * from g where w >= 4 order by w desc, m, n limit lim) y), '[]'::jsonb)));
  end if;
  return null;
end $$;
revoke all on function public._saathi_smart(uuid, text, jsonb, integer, text, date, boolean) from public, anon, authenticated;

do $patch$
declare d text := pg_get_functiondef('public.saathi_look(text,integer,jsonb)'::regprocedure); r record;
begin
  if position('_saathi_smart' in d) > 0 then return; end if;
  for r in select * from (values
    ($a$'rte', 'att_low') and not v_open$a$, $b$'rte', 'att_low', 'trend', 'subjects') and not v_open$b$),
    -- the list of children who need attention is never told to a person it does not know, whatever the switch says
    ($a$  if f in ('fees_total', 'fees_got') and not v_fee$a$, $b$  if f = 'focus' and not v_known then return jsonb_build_object('ok', false, 'e', 'face'); end if;
  if f in ('fees_total', 'fees_got') and not v_fee$b$),
    ($a$'comp_kinds', 'att_low') then$a$, $b$'comp_kinds', 'att_low', 'brief', 'focus', 'improved', 'subjects', 'trend', 'comp_list', 'docs_left') then$b$),
    ($a$    v := public._saathi_more(m.school_id, f, p, cid, v_ses, v_from, v_fee);$a$, $b$    v := case when f in ('brief', 'focus', 'improved', 'subjects', 'trend', 'comp_list', 'docs_left') then public._saathi_smart(m.school_id, f, p, cid, v_ses, v_from, v_fee) else public._saathi_more(m.school_id, f, p, cid, v_ses, v_from, v_fee) end;$b$),
    ($a$'hid', not v_known,$a$, $b$'hid', not v_known, 'prog', (select jsonb_build_object('m', max(q.month), 'good', count(*) filter (where q.studies in ('Good', 'Excellent')), 'weak', coalesce(jsonb_agg(distinct lower(trim(q.subject))) filter (where q.studies = 'Needs Improvement' and q.subject is not null), '[]'::jsonb)) from public.monthly_progress q where q.student_id = s.id and q.month = (select max(y.month) from public.monthly_progress y where y.student_id = s.id) having count(*) > 0),$b$)
  ) v(a, b) loop
    if length(d) - length(replace(d, r.a, '')) <> length(r.a) then raise exception 'does not fit: %', left(r.a, 80); end if;
    d := replace(d, r.a, r.b);
  end loop;
  execute d;
end $patch$;
notify pgrst, 'reload schema';
