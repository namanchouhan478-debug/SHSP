-- Saathi's own thinking ("why is it falling?", "what would you do?"). The AI gets only numbers: class, averages, counts. No name, phone, father, roll number or fees.
-- Off until the admin ticks "soch" in SHSP. For one child nothing new is needed here: the machine takes the numbers it already gets and leaves the names out.
create or replace function public._saathi_think(p_school uuid, cid integer, v_ses text, v_from date)
returns jsonb language plpgsql security definer set search_path to 'public', 'extensions' as $$
declare d date := (now() at time zone 'Asia/Kolkata')::date; er record; kr record; ex jsonb := '[]'; z jsonb; cls jsonb; r jsonb; lim int := case when cid is null then 2 else 6 end; k int := 0;
begin
  for er in select * from public.result_exams x where x.school_id = p_school and x.session = v_ses order by x.sort desc, x.id desc loop
    exit when k >= lim;
    z := '[]'::jsonb;
    for kr in select id, sort_order from public.classes where school_id = p_school and is_active and (cid is null or id = cid) order by sort_order loop
      z := z || coalesce((select jsonb_agg(jsonb_build_object('so', kr.sort_order, 'v', q->'percent', 'sub', q->'subjects')) from jsonb_array_elements(public._result_calc(er.id, kr.id::smallint, null)) q where q->>'result' in ('pass', 'fail', 'supp')), '[]'::jsonb);
    end loop;
    if jsonb_array_length(z) = 0 then continue; end if;
    k := k + 1;
    ex := ex || jsonb_build_array(jsonb_build_object('n', er.name, 'kids', z));
  end loop;
  with c as (select id, sort_order so from public.classes where school_id = p_school and is_active and (cid is null or id = cid)),
  st as (select s.id, s.class_id from public.students s join c on c.id = s.class_id where s.school_id = p_school and s.is_active),
  ms as (select st.class_id, q.month, sum(q.present_days) p, sum(q.working_days) w from public.monthly_summary q join st on st.id = q.student_id where q.month >= v_from and q.working_days > 0 group by 1, 2),
  lo as (select class_id, count(*) filter (where v < 75) u75, count(*) filter (where v < 50) u50 from (select st.id, st.class_id, 100.0 * sum(q.present_days) / sum(q.working_days) v from public.monthly_summary q join st on st.id = q.student_id where q.month >= (date_trunc('month', d) - interval '2 months')::date and q.working_days > 0 group by 1, 2) y group by 1),
  co as (select st.class_id, count(*) filter (where q.complaint_date > d - 30) n1, count(*) filter (where q.complaint_date <= d - 30) n0 from public.complaints q join st on st.id = q.student_id where q.complaint_date > d - 60 and not coalesce(q.is_archived, false) and coalesce(q.record_type, '') <> 'appreciation' group by 1)
  select jsonb_agg(jsonb_build_object('c', c.so, 'kids', (select count(*) from st where st.class_id = c.id),
    'att', (select jsonb_agg(jsonb_build_object('m', to_char(y.month, 'YYYY-MM'), 'v', round(100.0 * y.p / y.w)) order by y.month) from (select * from ms where ms.class_id = c.id order by month desc limit 5) y),
    'u75', (select u75 from lo where lo.class_id = c.id), 'u50', (select u50 from lo where lo.class_id = c.id),
    'ex', (select jsonb_agg(jsonb_build_object('n', e.x->>'n', 'v', (select round(avg((q->>'v')::numeric)) from jsonb_array_elements(e.x->'kids') q where (q->>'so')::int = c.so), 'f33', (select count(*) from jsonb_array_elements(e.x->'kids') q where (q->>'so')::int = c.so and (q->>'v')::numeric < 33)) order by e.o desc) from jsonb_array_elements(ex) with ordinality e(x, o)),
    'comp', coalesce((select n1 from co where co.class_id = c.id), 0), 'comp0', coalesce((select n0 from co where co.class_id = c.id), 0)) order by c.so) into cls from c;
  r := jsonb_build_object('ok', true, 'd', (select max(date) from public.attendance_days where school_id = p_school and total > 0), 'cls', coalesce(cls, '[]'::jsonb));
  if cid is not null then
    r := r || jsonb_build_object(
      'sub', (select jsonb_agg(jsonb_build_object('n', e.x->>'n', 's', (select jsonb_object_agg(y.s, y.v) from (select lower(trim(t->>'subject')) s, round(avg(100.0 * (t->>'total')::numeric / (t->>'max')::numeric)) v from jsonb_array_elements(e.x->'kids') q, jsonb_array_elements(q->'sub') t
          where coalesce((t->>'entered')::boolean, false) and not coalesce((t->>'grade_only')::boolean, false) and not coalesce((t->>'absent')::boolean, false) and coalesce(t->>'max', '') ~ '^[\d.]+$' and (t->>'max')::numeric > 0 and coalesce(t->>'total', '') ~ '^[\d.]+$' group by 1) y),
          'miss', (select count(*) from jsonb_array_elements(e.x->'kids') q, jsonb_array_elements(q->'sub') t where coalesce((t->>'absent')::boolean, false))) order by e.o desc) from jsonb_array_elements(ex) with ordinality e(x, o) where e.o <= 3),
      'kinds', (select jsonb_agg(jsonb_build_object('k', y.category, 'n', y.n) order by y.n desc) from (select q.category, count(*) n from public.complaints q join public.students s on s.id = q.student_id where s.class_id = cid and s.is_active and q.complaint_date > d - 60 and not coalesce(q.is_archived, false) and coalesce(q.record_type, '') <> 'appreciation' group by 1 order by 2 desc limit 4) y),
      'wday', (select jsonb_agg(jsonb_build_object('w', y.w, 'v', y.v) order by y.w) from (select extract(isodow from a.date)::int w, round(100.0 * sum(a.total - a.absent - a.on_leave) / sum(a.total)) v from public.attendance_days a where a.class_id = cid and a.total > 0 and a.date > d - 75 group by 1 having count(*) >= 3) y));
  end if;
  return r;
end $$;
revoke all on function public._saathi_think(uuid, integer, text, date) from public, anon, authenticated;

do $patch$
declare d text := pg_get_functiondef('public.saathi_look(text,integer,jsonb)'::regprocedure); r record;
begin
  if position('_saathi_think' in d) = 0 then
    for r in select * from (values
      -- class and school numbers name nobody; the machine itself tells her thoughts only to a teacher it knows
      ($a$'att_low', 'trend', 'subjects') and not v_open$a$, $b$'att_low', 'trend', 'subjects', 'think') and not v_open$b$),
      ($a$  if f = 'focus' and not v_known then$a$, $b$  if f = 'think' and not coalesce(m.settings->'soch' = 'true'::jsonb, false) then return jsonb_build_object('ok', false, 'e', 'soch'); end if;
  if f = 'focus' and not v_known then$b$),
      ($a$'comp_list', 'docs_left') then
$a$, $b$'comp_list', 'docs_left', 'think') then
$b$),
      ($a$v := case when f in ('brief',$a$, $b$v := case when f = 'think' then public._saathi_think(m.school_id, cid, v_ses, v_from) when f in ('brief',$b$)) v(a, b) loop
      if length(d) - length(replace(d, r.a, '')) <> length(r.a) then raise exception 'does not fit: %', left(r.a, 80); end if;
      d := replace(d, r.a, r.b);
    end loop;
    execute d;
  end if;
  d := pg_get_functiondef('public.saathi_save(bigint,jsonb)'::regprocedure);
  if position('''soch''' in d) = 0 then
    if position($a$'puch', 'saath']$a$ in d) = 0 then raise exception 'does not fit: save'; end if;
    execute replace(d, $a$'puch', 'saath']$a$, $b$'puch', 'saath', 'soch']$b$);
  end if;
end $patch$;
notify pgrst, 'reload schema';
