-- =====================================================================
--  101  30-DAY PLAN for a child who needs help
--   Picked from attendance, marks and complaints. The plan keeps where the child stood on the first day,
--   what will be done, and every week works out again from the school's own data whether it got better.
--   care_plans : one open plan for a child at a time
--   care_notes : what was done or said, by whom
--  Seen by the admin / office in Monitoring, and told by Saathi only to the class teacher of that class and to the
--  person ticked as Principal. Never to parents, never to another teacher.
--  Safe to run again.
-- =====================================================================
create table if not exists public.care_plans (
  id          bigint generated always as identity primary key,
  school_id   uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  student_id  uuid not null references public.students(id) on delete cascade,
  session     text not null,
  start_day   date not null,
  end_day     date not null,
  why         text[] not null check (cardinality(why) between 1 and 3 and why <@ array['att', 'marks', 'comp']),
  base        jsonb not null,
  steps       jsonb not null default '[]'::jsonb check (jsonb_typeof(steps) = 'array' and jsonb_array_length(steps) <= 8),
  state       text not null default 'open' check (state in ('open', 'better', 'same', 'worse', 'stopped')),
  final       jsonb,
  made_by     text not null,
  closed_by   text,
  closed_at   timestamptz,
  created_at  timestamptz not null default now(),
  constraint care_days check (end_day > start_day)
);
create unique index if not exists care_one_open on public.care_plans (student_id) where state = 'open';
create index if not exists care_school_idx on public.care_plans (school_id, state);
create table if not exists public.care_notes (
  id         bigint generated always as identity primary key,
  school_id  uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  plan_id    bigint not null references public.care_plans(id) on delete cascade,
  body       text not null check (char_length(body) between 2 and 400),
  by_name    text not null,
  via        text not null default 'app' check (via in ('app', 'saathi')),
  created_at timestamptz not null default now()
);
create index if not exists care_notes_plan on public.care_notes (plan_id);
create index if not exists care_notes_school on public.care_notes (school_id);
do $$
declare t text;
begin
  foreach t in array array['care_plans', 'care_notes'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, public, authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to tenant_fn', t);
    execute format('drop trigger if exists a0_tenant_fill on public.%I', t);
    execute format('create trigger a0_tenant_fill before insert on public.%I for each row execute function public._tenant_fill()', t);
    execute format('drop trigger if exists a0_tenant_lock on public.%I', t);
    execute format('create trigger a0_tenant_lock before update of school_id on public.%I for each row execute function public._tenant_lock()', t);
    execute format('drop policy if exists tenant_fn_all on public.%I', t);
    execute format('create policy tenant_fn_all on public.%I for all to tenant_fn using (school_id = (select public.current_school_id())) with check (school_id = (select public.current_school_id()))', t);
  end loop;
end $$;

-- ---- facts --------------------------------------------------------------
-- school days and days present of one child between two dates (the daily register)
create or replace function public._care_att(p_student uuid, p_class integer, p_from date, p_to date)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('w', count(*), 'p', count(*) filter (where coalesce(m.status, 'present') not in ('absent', 'leave')))
    from public.attendance_days a left join public.attendance_marks m on m.student_id = p_student and m.date = a.date
   where a.class_id = p_class and a.total > 0 and a.date between p_from and p_to $$;
create or replace function public._care_comp(p_student uuid, p_from date, p_to date)
returns integer language sql stable security definer set search_path = public as $$
  select count(*)::int from public.complaints c where c.student_id = p_student and c.complaint_date between p_from and p_to
     and not coalesce(c.is_archived, false) and coalesce(c.record_type, '') <> 'appreciation' $$;
-- the newest test in which this child has marks (only tests after p_after when it is given), with the weak subjects
create or replace function public._care_marks(p_school uuid, p_student uuid, p_class integer, p_session text, p_after integer default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare e record; r jsonb;
begin
  for e in select * from public.result_exams x where x.school_id = p_school and x.session = p_session and (p_after is null or x.sort > p_after) order by x.sort desc, x.id desc loop
    r := public._result_calc(e.id, p_class::smallint, p_student)->0;
    if r is null or coalesce(r->>'result', '') not in ('pass', 'fail', 'supp') or coalesce(r->>'percent', '') !~ '^[\d.]+$' then continue; end if;
    return jsonb_build_object('m', round((r->>'percent')::numeric), 'x', e.name, 'xs', e.sort, 'weak', coalesce((select jsonb_agg(jsonb_build_object('s', z.s, 'v', z.v) order by z.v) from (
      select s->>'subject' s, round(100.0 * (s->>'total')::numeric / (s->>'max')::numeric) v from jsonb_array_elements(r->'subjects') s
       where coalesce((s->>'entered')::boolean, false) and not coalesce((s->>'grade_only')::boolean, false) and coalesce(s->>'max', '') ~ '^[\d.]+$' and (s->>'max')::numeric > 0 and coalesce(s->>'total', '') ~ '^[\d.]+$' order by 2 limit 3) z where z.v < 45), '[]'::jsonb));
  end loop;
  return null;
end $$;

-- where the child stands on the first day
create or replace function public._care_base(p_school uuid, p_student uuid, p_day date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare st public.students; a jsonb; v_ses text := public._nb_session(p_day); m jsonb; w int; pr int;
begin
  select * into st from public.students where id = p_student and school_id = p_school and is_active;
  if st.id is null then return null; end if;
  a := public._care_att(st.id, st.class_id, p_day - 45, p_day - 1); w := (a->>'w')::int; pr := (a->>'p')::int;
  if w < 8 then -- the daily register is too young: the last two months from the monthly sheet
    select coalesce(sum(q.working_days), 0), coalesce(sum(q.present_days), 0) into w, pr from public.monthly_summary q where q.student_id = st.id and q.working_days > 0 and q.month >= (date_trunc('month', p_day) - interval '2 months')::date;
  end if;
  m := public._care_marks(p_school, st.id, st.class_id, v_ses);
  return jsonb_build_object('a', case when w > 0 then round(100.0 * pr / w) end, 'aw', w, 'c', public._care_comp(st.id, p_day - 30, p_day - 1), 'm', m->'m', 'x', m->'x', 'xs', m->'xs', 'weak', coalesce(m->'weak', '[]'::jsonb));
end $$;

-- why a child is on the list, from the same numbers
create or replace function public._care_why(b jsonb)
returns text[] language sql immutable set search_path = public as $$
  select array_remove(array[case when (b->>'a')::numeric < 75 then 'att' end, case when (b->>'m')::numeric < 33 then 'marks' end, case when (b->>'c')::int >= 3 then 'comp' end], null) $$;

-- what to do: short steps a teacher can really do. The office can change them before the start
create or replace function public._care_steps(p_why text[], p_weak jsonb)
returns jsonb language plpgsql immutable set search_path = public as $$
declare l text[] := '{}'; s text; hi jsonb := '{"hindi":"हिंदी","english":"अंग्रेज़ी","maths":"गणित","evs":"पर्यावरण","science":"विज्ञान","social science":"सामाजिक विज्ञान","computer":"कंप्यूटर","gk":"सामान्य ज्ञान","sanskrit":"संस्कृत"}';
begin
  if 'att' = any (p_why) then l := l || array['घर पर फोन करके न आने का कारण पूछें', 'माता-पिता को एक बार स्कूल बुलाकर बात करें']; end if;
  if 'marks' = any (p_why) then
    for s in select coalesce(hi->>lower(btrim(z->>'s')), z->>'s') from jsonb_array_elements(coalesce(p_weak, '[]'::jsonb)) z limit 2 loop l := l || (s || ': रोज़ 10 मिनट शुरू की बातों का अभ्यास'); end loop;
    if jsonb_array_length(coalesce(p_weak, '[]'::jsonb)) = 0 then l := l || 'रोज़ 10 मिनट शुरू की बातों का अभ्यास'::text; end if;
    l := l || 'हर शनिवार 5 सवाल का छोटा टेस्ट'::text;
  end if;
  if 'comp' = any (p_why) then l := l || array['अकेले में प्यार से बात करके कारण जानें', 'आगे की सीट पर बैठाएँ और अच्छा करे तो शाबाशी दें']; end if;
  return (select jsonb_agg(jsonb_build_object('t', x, 'd', null) order by o) from unnest(l[1:7]) with ordinality u(x, o));
end $$;

-- a plan with how it goes now. sign: 1 better, 0 the same, -1 worse, null = cannot be said yet
create or replace function public._care_view(k public.care_plans)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare st public.students; d date := public._nb_today(); dd date; a jsonb; n int; cn int; cx numeric; m jsonb; sa int; sc int; sm int; v text; l jsonb; b jsonb := k.base; q int; s int := 0; known boolean := false; w text;
begin
  select * into st from public.students where id = k.student_id;
  dd := least(case when k.state = 'open' then d else coalesce((k.closed_at at time zone 'Asia/Kolkata')::date, d) end, k.end_day);
  n := greatest(0, dd - k.start_day + 1);
  if k.state <> 'open' and k.final is not null then l := k.final;
  else
    a := public._care_att(k.student_id, st.class_id, k.start_day, dd); q := (a->>'w')::int;
    if q >= 4 and b->>'a' is not null then sa := case when 100.0 * (a->>'p')::int / q - (b->>'a')::numeric >= 5 then 1 when 100.0 * (a->>'p')::int / q - (b->>'a')::numeric <= -5 then -1 else 0 end; end if;
    cn := public._care_comp(k.student_id, k.start_day, dd); cx := (b->>'c')::numeric * n / 30;
    if n >= 7 then sc := case when cn <= .7 * cx and cx >= .7 then 1 when cn >= 2 and cn >= 1.3 * cx then -1 else 0 end; end if;
    m := public._care_marks(k.school_id, k.student_id, st.class_id, k.session, coalesce((b->>'xs')::int, 0));
    if m is not null and b->>'m' is not null then sm := case when (m->>'m')::numeric - (b->>'m')::numeric >= 5 then 1 when (m->>'m')::numeric - (b->>'m')::numeric <= -5 then -1 else 0 end; end if;
    foreach w in array k.why loop
      q := case w when 'att' then sa when 'comp' then sc else sm end;
      if q is not null then known := true; s := s + q; end if;
    end loop;
    v := case when not known then 'new' when s > 0 then 'better' when s < 0 then 'worse' else 'same' end;
    l := jsonb_build_object('v', v, 'att', jsonb_build_object('b', b->'a', 'n', case when (a->>'w')::int > 0 then round(100.0 * (a->>'p')::int / (a->>'w')::int) end, 'p', a->'p', 'w', a->'w', 's', sa),
      'comp', jsonb_build_object('b', b->'c', 'n', cn, 's', sc), 'marks', jsonb_build_object('b', b->'m', 'bx', b->'x', 'n', m->'m', 'nx', m->'x', 's', sm),
      'weeks', (select jsonb_agg(jsonb_build_object('f', f, 't', least(f + 6, k.end_day), 'a', case when f <= dd then public._care_att(k.student_id, st.class_id, f, least(f + 6, dd)) end, 'c', case when f <= dd then public._care_comp(k.student_id, f, least(f + 6, dd)) end) order by f) from (select k.start_day + 7 * g f from generate_series(0, 3) g) z));
  end if;
  return l || jsonb_build_object('id', k.id, 'student_id', k.student_id, 'name', st.full_name, 'father', st.father_name, 'phone', st.parent_phone, 'class_id', st.class_id, 'active', st.is_active, 'start', k.start_day, 'end', k.end_day, 'day', least(n, 30), 'over', d > k.end_day, 'why', to_jsonb(k.why), 'weak', b->'weak',
    'steps', k.steps, 'state', k.state, 'by', k.made_by, 'notes', coalesce((select jsonb_agg(jsonb_build_object('t', z.body, 'by', z.by_name, 'at', z.created_at, 'via', z.via) order by z.id desc) from public.care_notes z where z.plan_id = k.id), '[]'::jsonb));
end $$;

-- children who need a plan, the worst first
create or replace function public._care_pick(p_school uuid, p_class integer, p_max integer)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d date := public._nb_today(); s0 text := public._nb_session(d); e record; kr record; v jsonb; l jsonb := '[]'::jsonb; x text; n int;
begin
  for e in select * from public.result_exams q where q.school_id = p_school and q.session = s0 order by q.sort desc, q.id desc loop
    for kr in select id from public.classes where school_id = p_school and is_active and (p_class is null or id = p_class) loop
      l := l || coalesce((select jsonb_agg(jsonb_build_object('id', z->'student_id', 'v', z->'percent')) from jsonb_array_elements(public._result_calc(e.id, kr.id::smallint, null)) z where z->>'result' in ('pass', 'fail', 'supp')), '[]'::jsonb);
    end loop;
    if jsonb_array_length(l) > 0 then x := e.name; exit; end if;
  end loop;
  return jsonb_build_object('exam', x, 'list', coalesce((with t as (
      select s.id, s.full_name, s.father_name, s.class_id, c.sort_order so, (select case when count(*) >= 8 then round(100.0 * count(*) filter (where coalesce(am.status, 'present') not in ('absent', 'leave')) / count(*)) end from public.attendance_days a left join public.attendance_marks am on am.student_id = s.id and am.date = a.date where a.class_id = s.class_id and a.total > 0 and a.date between d - 45 and d - 1) a1,
        (select round(100.0 * sum(q.present_days) / sum(q.working_days)) from public.monthly_summary q where q.student_id = s.id and q.working_days > 0 and q.month >= (date_trunc('month', d) - interval '2 months')::date) a2,
        (select round((z->>'v')::numeric) from jsonb_array_elements(l) z where z->>'id' = s.id::text limit 1) m, public._care_comp(s.id, d - 30, d - 1) c
      from public.students s join public.classes c on c.id = s.class_id where s.school_id = p_school and s.is_active and (p_class is null or s.class_id = p_class) and not exists (select 1 from public.care_plans k where k.student_id = s.id and k.state = 'open')),
    g as (select t.*, coalesce(a1, a2) a, case when coalesce(a1, a2) < 50 then 3 when coalesce(a1, a2) < 65 then 2 when coalesce(a1, a2) < 75 then 1 else 0 end + case when m < 20 then 3 when m < 33 then 2 else 0 end + case when c >= 10 then 3 when c >= 5 then 2 when c >= 3 then 1 else 0 end w from t)
    select jsonb_agg(jsonb_build_object('student_id', y.id, 'name', y.full_name, 'father', y.father_name, 'class_id', y.class_id, 'so', y.so, 'a', y.a, 'm', y.m, 'c', y.c, 'w', y.w, 'why', to_jsonb(array_remove(array[case when y.a < 75 then 'att' end, case when y.m < 33 then 'marks' end, case when y.c >= 3 then 'comp' end], null))) order by y.w desc, y.m nulls last, y.full_name)
      from (select * from g where w >= 2 order by w desc, m nulls last, full_name limit p_max) y), '[]'::jsonb));
end $$;

create or replace function public._care_new(p_school uuid, p_student uuid, p_steps jsonb, p_by text)
returns public.care_plans language plpgsql security definer set search_path = public as $$
declare d date := public._nb_today(); b jsonb; w text[]; r public.care_plans; st jsonb;
begin
  b := public._care_base(p_school, p_student, d);
  if b is null then raise exception 'Student not found'; end if;
  if exists (select 1 from public.care_plans where student_id = p_student and state = 'open') then raise exception 'This child already has a plan'; end if;
  if (select count(*) from public.care_plans where school_id = p_school and state = 'open') >= 80 then raise exception 'There are already 80 plans. Close some of them first.'; end if;
  w := public._care_why(b); if cardinality(w) = 0 then w := array['marks']; end if;
  select jsonb_agg(jsonb_build_object('t', left(btrim(z), 160), 'd', null)) into st from jsonb_array_elements_text(case when jsonb_typeof(p_steps) = 'array' then p_steps else '[]'::jsonb end) with ordinality u(z, o) where char_length(btrim(z)) > 1 and o <= 8;
  insert into public.care_plans (school_id, student_id, session, start_day, end_day, why, base, steps, made_by)
    values (p_school, p_student, public._nb_session(d), d, d + 29, w, b, coalesce(st, public._care_steps(w, b->'weak')), p_by) returning * into r;
  return r;
end $$;
do $$
declare f text;
begin
  foreach f in array array['public._care_att(uuid, integer, date, date)', 'public._care_comp(uuid, date, date)', 'public._care_marks(uuid, uuid, integer, text, integer)', 'public._care_base(uuid, uuid, date)', 'public._care_why(jsonb)', 'public._care_steps(text[], jsonb)',
      'public._care_view(public.care_plans)', 'public._care_pick(uuid, integer, integer)', 'public._care_new(uuid, uuid, jsonb, text)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to tenant_fn', f);
  end loop;
end $$;

-- ---- the app: admin / office ----------------------------------------------
create or replace function public.care_home()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid;
begin
  perform public._nb_user(true); me := public.current_school_id();
  return jsonb_build_object('today', public._nb_today(),
    'plans', coalesce((select jsonb_agg(public._care_view(k) order by k.start_day, k.id) from public.care_plans k where k.school_id = me and k.state = 'open'), '[]'::jsonb),
    'done', coalesce((select jsonb_agg(public._care_view(k) order by k.closed_at desc) from (select * from public.care_plans where school_id = me and state <> 'open' order by closed_at desc limit 40) k0 join public.care_plans k on k.id = k0.id), '[]'::jsonb));
end $$;
create or replace function public.care_suggest(p_class integer default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public._nb_user(true);
  return public._care_pick(public.current_school_id(), p_class, 60);
end $$;
-- the steps the plan would have: shown before the start, so that they can be changed
create or replace function public.care_draft(p_student uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare b jsonb; w text[];
begin
  perform public._nb_user(true);
  b := public._care_base(public.current_school_id(), p_student, public._nb_today());
  if b is null then raise exception 'Student not found'; end if;
  w := public._care_why(b); if cardinality(w) = 0 then w := array['marks']; end if;
  return b || jsonb_build_object('why', to_jsonb(w), 'steps', public._care_steps(w, b->'weak'));
end $$;
create or replace function public.care_start(p_student uuid, p_steps jsonb default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.profiles; r public.care_plans;
begin
  v := public._nb_user(true);
  r := public._care_new(public.current_school_id(), p_student, p_steps, v.full_name);
  perform public._audit('CARE_PLAN_STARTED', 'student', p_student::text, jsonb_build_object('plan', r.id));
  return public._care_view(r);
end $$;
-- p = { id, step: 0.., done: true|false } | { id, note } | { id, close: true } | { id, stop: true }
create or replace function public.care_change(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.profiles; r public.care_plans; i int; z jsonb; t text;
begin
  v := public._nb_user(true);
  select * into r from public.care_plans where id = (p->>'id')::bigint and school_id = public.current_school_id() for update;
  if r.id is null then raise exception 'Plan not found'; end if;
  if r.state <> 'open' then raise exception 'This plan is closed'; end if;
  if p ? 'step' then
    i := (p->>'step')::int; if i < 0 or i >= jsonb_array_length(r.steps) then raise exception 'Step not found'; end if;
    update public.care_plans set steps = jsonb_set(r.steps, array[i::text, 'd'], case when coalesce((p->>'done')::boolean, true) then to_jsonb(public._nb_today()) else 'null'::jsonb end) where id = r.id returning * into r;
  elsif p ? 'note' then
    t := btrim(coalesce(p->>'note', '')); if char_length(t) not between 2 and 400 then raise exception 'Write the note (400 letters at most)'; end if;
    insert into public.care_notes (school_id, plan_id, body, by_name) values (r.school_id, r.id, t, v.full_name);
  elsif coalesce((p->>'close')::boolean, false) or coalesce((p->>'stop')::boolean, false) then
    z := public._care_view(r);
    update public.care_plans set state = case when coalesce((p->>'stop')::boolean, false) then 'stopped' when z->>'v' = 'new' then 'same' else z->>'v' end, final = jsonb_build_object('v', z->'v', 'att', z->'att', 'comp', z->'comp', 'marks', z->'marks', 'weeks', z->'weeks'),
      closed_by = v.full_name, closed_at = now() where id = r.id returning * into r;
    perform public._audit('CARE_PLAN_CLOSED', 'student', r.student_id::text, jsonb_build_object('plan', r.id, 'state', r.state));
  else raise exception 'Nothing to change'; end if;
  return public._care_view(r);
end $$;
do $$
declare f text;
begin
  foreach f in array array['public.care_home()', 'public.care_suggest(integer)', 'public.care_draft(uuid)', 'public.care_start(uuid, jsonb)', 'public.care_change(jsonb)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- ---- Saathi: only the class teacher of the class and the person ticked as Principal ("boss") -------------
-- list {c?}  the open plans, short          one {names, c, k?}  one child's plan          sug {c?}  who needs a plan
-- prep {names, c, k?}  what the plan would be (nothing is written)   start {k, c}   after the yes
-- note {k, c, text}   step {k, c, i}                                  news          the week in short, for the daily word
create or replace function public.saathi_care(p_key text, p_who integer, p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m public.saathi_machines; a text := p->>'a'; v_t public.teacher_directory; boss boolean; cid int; own int[]; see int[]; v jsonb; x jsonb; sid uuid; k public.care_plans; b jsonb; w text[]; i int;
begin
  if p_key is null or char_length(p_key) > 60 or p is null or pg_column_size(p) > 6000 then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  select * into m from public.saathi_machines where key_hash = public._fp_key_hash(p_key) and is_active;
  if m.id is null or not exists (select 1 from public.schools z where z.id = m.school_id and z.status = 'active') then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  select * into v_t from public.teacher_directory t where t.id = p_who and t.school_id = m.school_id and t.is_active;
  if v_t.id is null or not coalesce(m.info->'faces', '[]'::jsonb) @> to_jsonb(p_who) then return jsonb_build_object('ok', false, 'e', 'face'); end if;
  boss := coalesce(m.settings->'boss', '[]'::jsonb) @> to_jsonb(p_who);
  select coalesce(array_agg(c.id), '{}') into own from public.classes c where c.school_id = m.school_id and c.is_active and lower(regexp_replace(btrim(c.class_teacher), '\s+', ' ', 'g')) = lower(regexp_replace(btrim(v_t.name), '\s+', ' ', 'g'));
  if coalesce(p->>'c', '') ~ '^\d{1,2}$' then select id into cid from public.classes where school_id = m.school_id and sort_order = (p->>'c')::int and is_active limit 1;
    if cid is null then return jsonb_build_object('ok', false, 'e', 'class'); end if; end if;
  see := case when boss then (select array_agg(id) from public.classes where school_id = m.school_id and is_active) else own end;
  if cardinality(see) = 0 or cid is not null and not cid = any (see) then return jsonb_build_object('ok', false, 'e', 'own'); end if;
  if cid is not null then see := array[cid]; end if;

  if a in ('list', 'news') then
    return jsonb_build_object('ok', true, 'boss', boss, 'list', coalesce((select jsonb_agg(jsonb_build_object('n', z->'name', 'so', z.so, 'v', z.z->'v', 'day', z.z->'day', 'over', z.z->'over', 'why', z.z->'why', 'att', z.z->'att', 'comp', z.z->'comp', 'marks', z.z->'marks', 'left', (select count(*) from jsonb_array_elements(z.z->'steps') s where s->>'d' is null)) order by z.so, z.z->>'name')
      from (select public._care_view(q) z, c.sort_order so from public.care_plans q join public.students s on s.id = q.student_id join public.classes c on c.id = s.class_id where q.school_id = m.school_id and q.state = 'open' and s.class_id = any (see)) z), '[]'::jsonb));
  elsif a = 'sug' then
    v := '[]'::jsonb;
    if boss and cid is null then x := public._care_pick(m.school_id, null, 5); v := x->'list';
    else foreach i in array see loop x := public._care_pick(m.school_id, i, 5); v := v || (x->'list'); end loop; end if;
    return jsonb_build_object('ok', true, 'exam', x->'exam', 'list', (select coalesce(jsonb_agg(jsonb_build_object('n', z->'name', 'so', z->'so', 'a', z->'a', 'm', z->'m', 'c', z->'c', 'why', z->'why') order by (z->>'w')::int desc), '[]'::jsonb) from (select z from jsonb_array_elements(v) z order by (z->>'w')::int desc limit 6) q));
  end if;

  -- one child
  if coalesce(p->>'k', '') ~ '^[0-9a-f]{10}$' then
    select s.id into sid from public.students s where s.school_id = m.school_id and s.is_active and s.class_id = any (see) and left(md5(s.id::text), 10) = p->>'k' limit 1;
  else
    v := public._saathi_kids(m.school_id, p->'names', cid);
    select coalesce(jsonb_agg(z), '[]'::jsonb) into x from jsonb_array_elements(v) z where (select s.class_id from public.students s where s.id = (z->>'id')::uuid) = any (see);
    if jsonb_array_length(x) = 0 then return jsonb_build_object('ok', false, 'e', case when jsonb_array_length(v) > 0 then 'own' else 'nobody' end); end if;
    if jsonb_array_length(x) > 1 then return jsonb_build_object('ok', true, 'count', jsonb_array_length(x), 'many', (select jsonb_agg(z - 'id') from (select z from jsonb_array_elements(x) z limit 6) q)); end if;
    sid := (x->0->>'id')::uuid;
  end if;
  if sid is null then return jsonb_build_object('ok', false, 'e', 'nobody'); end if;
  x := (select jsonb_build_object('n', s.full_name, 'so', c.sort_order, 'k', left(md5(s.id::text), 10)) from public.students s join public.classes c on c.id = s.class_id where s.id = sid);
  select * into k from public.care_plans q where q.student_id = sid and q.state = 'open';
  if a = 'one' then
    if k.id is null then return x || jsonb_build_object('ok', true, 'none', true); end if;
    return x || jsonb_build_object('ok', true) || (public._care_view(k) - 'phone' - 'father' - 'student_id' - 'class_id' - 'name');
  elsif a = 'prep' then
    if k.id is not null then return x || jsonb_build_object('ok', false, 'e', 'has'); end if;
    b := public._care_base(m.school_id, sid, public._nb_today()); w := public._care_why(b);
    return x || jsonb_build_object('ok', true, 'a', b->'a', 'm', b->'m', 'x', b->'x', 'c', b->'c', 'why', to_jsonb(w), 'steps', public._care_steps(case when cardinality(w) = 0 then array['marks'] else w end, b->'weak'));
  elsif a = 'start' then
    if k.id is not null then return x || jsonb_build_object('ok', false, 'e', 'has'); end if;
    k := public._care_new(m.school_id, sid, null, v_t.name || ' (Saathi)');
    return x || jsonb_build_object('ok', true, 'id', k.id, 'end', k.end_day);
  elsif a in ('note', 'step') then
    if k.id is null then return x || jsonb_build_object('ok', false, 'e', 'noplan'); end if;
    if a = 'note' then
      if char_length(btrim(coalesce(p->>'text', ''))) not between 2 and 400 then return jsonb_build_object('ok', false, 'e', 'text'); end if;
      insert into public.care_notes (school_id, plan_id, body, by_name, via) values (m.school_id, k.id, btrim(p->>'text'), v_t.name, 'saathi');
    else
      if coalesce(p->>'i', '') !~ '^\d$' or (p->>'i')::int >= jsonb_array_length(k.steps) then return jsonb_build_object('ok', false, 'e', 'text'); end if;
      update public.care_plans set steps = jsonb_set(k.steps, array[p->>'i', 'd'], to_jsonb(public._nb_today())) where id = k.id;
    end if;
    return x || jsonb_build_object('ok', true);
  end if;
  return jsonb_build_object('ok', false, 'e', 'what');
end $$;
revoke all on function public.saathi_care(text, integer, jsonb) from public;
grant execute on function public.saathi_care(text, integer, jsonb) to anon, authenticated;
notify pgrst, 'reload schema';
