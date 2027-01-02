-- Saathi Pro: one memory for all devices of a school, messages to a class or to the homes of absent children, leave requests, papers and enquiries by voice,
-- early warning, punctuality, fee calls. Everything by voice still needs: a face the machine knows, the read-out, and a clear yes.

-- ---------------------------------------------------------------- 1. one memory (phone and office computer): only the machine with its code reads or writes it
create table if not exists public.saathi_mem (
  school_id uuid not null references public.schools(id) on delete cascade,
  id text not null check (char_length(id) between 2 and 60),
  kind text not null check (kind in ('n', 'm', 'y', 't', 'l', 'p', 'w')), -- note, question, own thinking, task for a teacher, lesson learnt, what she knows about a person
  who integer, at timestamptz not null default now(), d jsonb not null default '{}'::jsonb, gone boolean not null default false,
  seq bigint generated always as identity,
  primary key (school_id, id));
create unique index if not exists saathi_mem_seq on public.saathi_mem (school_id, seq);
alter table public.saathi_mem enable row level security;
revoke all on public.saathi_mem from public, anon, authenticated;

create or replace function public.saathi_sync(p_key text, p_after bigint, p_up jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m public.saathi_machines; n int; r jsonb; v_cur bigint;
begin
  if p_key is null or char_length(p_key) > 60 or (p_up is not null and (jsonb_typeof(p_up) <> 'array' or pg_column_size(p_up) > 200000)) then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  select * into m from public.saathi_machines where key_hash = public._fp_key_hash(p_key) and is_active;
  if m.id is null or not exists (select 1 from public.schools z where z.id = m.school_id and z.status = 'active') then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  perform pg_advisory_xact_lock(hashtextextended('smem' || m.school_id::text, 0));
  if jsonb_array_length(coalesce(p_up, '[]'::jsonb)) > 0 then
    -- the newest version of a thing wins. A changed row gets a new number, so the other device hears of it.
    with u as (select distinct on (x->>'id') left(x->>'id', 60) id, x->>'k' k, case when x->>'w' ~ '^\d{1,9}$' then (x->>'w')::int end w, least(now(), to_timestamp(least((x->>'at')::numeric, 4e12) / 1000)) at, coalesce(x->'d', '{}'::jsonb) d, coalesce((x->>'g')::boolean, false) g
                 from jsonb_array_elements(p_up) with ordinality z(x, o) where o <= 120 and char_length(coalesce(x->>'id', '')) between 2 and 60 and x->>'k' in ('n', 'm', 'y', 't', 'l', 'p', 'w') and coalesce(x->>'at', '') ~ '^\d{10,14}$' and pg_column_size(x) < 6000 order by x->>'id', (x->>'at')::numeric desc),
    k as (select * from u)
    insert into public.saathi_mem as q (school_id, id, kind, who, at, d, gone) select m.school_id, k.id, k.k, k.w, k.at, case when k.g then '{}'::jsonb else k.d end, k.g from k
      on conflict (school_id, id) do update set kind = excluded.kind, who = excluded.who, at = excluded.at, d = excluded.d, gone = excluded.gone, seq = default where q.at < excluded.at or excluded.gone and not q.gone;
  end if;
  delete from public.saathi_mem q where q.school_id = m.school_id and (q.at < now() - interval '180 days' or q.kind = 'm' and q.at < now() - interval '60 days' or q.gone and q.at < now() - interval '60 days');
  select coalesce(jsonb_agg(jsonb_build_object('id', z.id, 'k', z.kind, 'w', z.who, 'at', floor(extract(epoch from z.at) * 1000), 'd', z.d, 'g', z.gone) order by z.seq), '[]'::jsonb), max(z.seq), count(*) into r, v_cur, n
    from (select * from public.saathi_mem q where q.school_id = m.school_id and q.seq > coalesce(p_after, 0) order by q.seq limit 400) z;
  return jsonb_build_object('ok', true, 'rows', r, 'cur', coalesce(v_cur, p_after, 0), 'more', n = 400);
end $$;
revoke all on function public.saathi_sync(text, bigint, jsonb) from public;
grant execute on function public.saathi_sync(text, bigint, jsonb) to anon, authenticated;

-- ---------------------------------------------------------------- 2. one text to many homes, slowly, after one yes
create table if not exists public.saathi_batches (
  id bigint generated always as identity primary key,
  school_id uuid not null references public.schools(id) on delete restrict,
  machine_id bigint references public.saathi_machines(id) on delete set null,
  kind text not null check (kind in ('class', 'absent')), class_id smallint references public.classes(id) on delete set null, class_name text,
  text text check (char_length(text) <= 700),
  teacher_id integer not null references public.teacher_directory(id) on delete cascade, by_name text not null,
  state text not null default 'draft' check (state in ('draft', 'go', 'done', 'stop', 'no')),
  created_at timestamptz not null default now(), started_at timestamptz, done_at timestamptz);
create index if not exists saathi_batches_school on public.saathi_batches (school_id, id desc);
create index if not exists saathi_batches_teacher on public.saathi_batches (teacher_id);
create index if not exists saathi_batches_machine on public.saathi_batches (machine_id);
create index if not exists saathi_batches_class on public.saathi_batches (class_id);
create table if not exists public.saathi_batch_homes (
  batch_id bigint not null references public.saathi_batches(id) on delete cascade, no integer not null,
  phone text not null, students uuid[] not null, names text not null,
  state text not null default 'wait' check (state in ('wait', 'go', 'sent', 'maybe', 'failed')), err text, at timestamptz,
  primary key (batch_id, no));
alter table public.saathi_batches enable row level security; alter table public.saathi_batch_homes enable row level security;
revoke all on public.saathi_batches, public.saathi_batch_homes from public, anon, authenticated;

-- ---------------------------------------------------------------- 3. leave requests
create table if not exists public.staff_leaves (
  id bigint generated always as identity primary key,
  school_id uuid not null references public.schools(id) on delete cascade,
  teacher_id integer not null references public.teacher_directory(id) on delete cascade,
  from_date date not null, to_date date not null, reason text check (char_length(reason) <= 300),
  state text not null default 'ask' check (state in ('ask', 'yes', 'no', 'cancel')),
  asked_at timestamptz not null default now(), decided_by text, decided_at timestamptz,
  check (to_date >= from_date and to_date - from_date <= 30));
create index if not exists staff_leaves_school on public.staff_leaves (school_id, id desc);
create index if not exists staff_leaves_teacher on public.staff_leaves (teacher_id);
alter table public.staff_leaves enable row level security;
revoke all on public.staff_leaves from public, anon, authenticated;

-- yes: the days become "leave" in the teacher attendance (not Sundays and holidays; a day that already has an entry by hand is left alone). cancel takes those days away again.
create or replace function public._staff_leave_set(p_school uuid, p_id bigint, p_state text, p_by text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare x public.staff_leaves; v_off jsonb := coalesce(public._staff_rules(p_school)->'weekly_off', '[0]'::jsonb); n int := 0;
begin
  if p_state not in ('yes', 'no', 'cancel') then return jsonb_build_object('ok', false, 'e', 'what'); end if;
  update public.staff_leaves set state = p_state, decided_by = left(p_by, 80), decided_at = now() where id = p_id and school_id = p_school and (state = 'ask' or p_state = 'cancel' and state = 'yes') returning * into x;
  if x.id is null then return jsonb_build_object('ok', false, 'e', 'gone'); end if;
  if p_state = 'yes' then
    insert into public.staff_att_fixes (school_id, teacher_id, date, status, note, updated_by)
      select p_school, x.teacher_id, g::date, 'leave', left('Leave approved' || coalesce(': ' || x.reason, ''), 300), left(p_by, 80) from generate_series(x.from_date, x.to_date, interval '1 day') g
       where not v_off @> to_jsonb(extract(dow from g)::int) and not exists (select 1 from public.attendance_holidays h where h.school_id = p_school and h.date = g::date)
         and not exists (select 1 from public.staff_salary_slips s where s.teacher_id = x.teacher_id and s.month = date_trunc('month', g)::date and s.status = 'final')
      on conflict (teacher_id, date) do nothing;
    get diagnostics n = row_count;
  elsif p_state = 'cancel' then
    delete from public.staff_att_fixes f where f.school_id = p_school and f.teacher_id = x.teacher_id and f.date between x.from_date and x.to_date and f.status = 'leave' and f.note like 'Leave approved%';
    get diagnostics n = row_count;
  end if;
  return jsonb_build_object('ok', true, 'days', n, 't', x.teacher_id, 'from', x.from_date, 'to', x.to_date);
end $$;
revoke all on function public._staff_leave_set(uuid, bigint, text, text) from public, anon, authenticated;
-- the admin in SHSP
create or replace function public.staff_leave_decide(p_id bigint, p_state text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.profiles; r jsonb;
begin
  v := public._tw_admin();
  r := public._staff_leave_set(public.current_school_id(), p_id, p_state, v.full_name);
  if not (r->>'ok')::boolean then raise exception 'This request has already been answered'; end if;
  perform public._audit('STAFF_LEAVE', 'teacher', (select name from public.teacher_directory where id = (r->>'t')::int), jsonb_build_object('answer', p_state, 'from', r->'from', 'to', r->'to'));
  return r;
end $$;
revoke all on function public.staff_leave_decide(bigint, text) from public, anon;
grant execute on function public.staff_leave_decide(bigint, text) to authenticated;

-- ---------------------------------------------------------------- 4. numbers for the early warning and for praise
-- two kinds: may leave school (attendance falling or long absence), may fail (weak in the last two exams)
create or replace function public._saathi_risk(p_school uuid, cid integer, v_ses text, lim integer)
returns jsonb language plpgsql security definer set search_path to 'public', 'extensions' as $$
declare d date := (now() at time zone 'Asia/Kolkata')::date; er record; kr record; l jsonb[] := '{}'; v jsonb; nm text[] := '{}';
begin
  for er in select * from public.result_exams x where x.school_id = p_school and x.session = v_ses order by x.sort desc, x.id desc loop
    exit when cardinality(l) >= 2;
    v := '{}'::jsonb;
    for kr in select id from public.classes where school_id = p_school and is_active and (cid is null or id = cid) loop
      v := v || coalesce((select jsonb_object_agg(z->>'student_id', z->'percent') from jsonb_array_elements(public._result_calc(er.id, kr.id::smallint, null)) z where z->>'result' in ('pass', 'fail', 'supp')), '{}'::jsonb);
    end loop;
    if v <> '{}'::jsonb then l := l || v; nm := nm || er.name; end if;
  end loop;
  return (with k as (
      select s.id, s.full_name n, c.sort_order so,
        (select round(100.0 * sum(q.present_days) / sum(q.working_days)) from public.monthly_summary q where q.student_id = s.id and q.working_days > 0 and q.month = (select max(y.month) from public.monthly_summary y where y.student_id = s.id and y.working_days > 0)) a1,
        (select round(100.0 * sum(q.present_days) / sum(q.working_days)) from public.monthly_summary q where q.student_id = s.id and q.working_days > 0 and q.month < (select max(y.month) from public.monthly_summary y where y.student_id = s.id and y.working_days > 0) and q.month >= (date_trunc('month', d) - interval '4 months')::date) a0,
        round((l[1]->>s.id::text)::numeric) m1, round((l[2]->>s.id::text)::numeric) m2,
        (select count(*) from (select bool_and(coalesce(am.status in ('absent', 'leave'), false)) over (order by z.date desc) x from (select ad.date from public.attendance_days ad where ad.class_id = s.class_id and ad.total > 0 and ad.date <= d order by ad.date desc limit 25) z left join public.attendance_marks am on am.student_id = s.id and am.date = z.date) v1 where v1.x) run
      from public.students s join public.classes c on c.id = s.class_id where s.school_id = p_school and s.is_active and (cid is null or s.class_id = cid)),
    g as (select k.*, case when run >= 12 then 5 when run >= 6 then 4 when a1 < 35 then 4 when a1 < 50 then 3 when a0 - a1 >= 25 and a1 < 65 then 3 else 0 end wl,
                      case when m1 < 20 and m2 < 33 then 4 when m1 < 33 and m2 < 33 then 3 when m1 < 25 then 2 when m2 - m1 >= 25 and m1 < 40 then 2 else 0 end wf from k)
    select jsonb_build_object('ok', true, 'exam', nm[1], 'exam2', nm[2], 'nl', (select count(*) from g where wl >= 3), 'nf', (select count(*) from g where wf >= 3),
      'left', coalesce((select jsonb_agg(to_jsonb(y) - 'id' - 'wl' - 'wf' order by y.wl desc, y.a1, y.n) from (select * from g where wl >= 3 order by wl desc, a1, n limit lim) y), '[]'::jsonb),
      'fail', coalesce((select jsonb_agg(to_jsonb(y) - 'id' - 'wl' - 'wf' order by y.wf desc, y.m1, y.n) from (select * from g where wf >= 3 order by wf desc, m1, n limit lim) y), '[]'::jsonb)));
end $$;
revoke all on function public._saathi_risk(uuid, integer, text, integer) from public, anon, authenticated;

-- how punctual: the days in a row on time up to today, and the month. For one teacher, or the best of the month.
create or replace function public._saathi_punct(p_school uuid, p_who integer, p_month date)
returns jsonb language sql stable security definer set search_path = public as $$
  with x as (select q.teacher_id t, q.d, q.late, q.status s from public._staff_days(p_school, least(p_month, (now() at time zone 'Asia/Kolkata')::date - 75), (now() at time zone 'Asia/Kolkata')::date) q where q.status in ('full', 'in', 'out_missing', 'half', 'absent', 'leave') and (p_who is null or q.teacher_id = p_who)),
  w as (select *, bool_and(s in ('full', 'in', 'out_missing') and not late) over (partition by t order by d desc) ok from x),
  m as (select t, count(*) n, count(*) filter (where s in ('full', 'in', 'out_missing') and not late) ont, count(*) filter (where late) lt, count(*) filter (where s in ('absent', 'leave')) ab from x where d >= p_month and d < p_month + interval '1 month' group by 1)
  select case when p_who is not null then jsonb_build_object('ok', true, 'streak', (select count(*) from w where ok), 'month', (select to_jsonb(m) - 't' from m))
    else jsonb_build_object('ok', true, 'top', coalesce((select jsonb_agg(jsonb_build_object('t', z.t, 'n', d.name, 'ont', z.ont, 'of', z.n) order by z.ont::numeric / z.n desc, z.ont desc) from (select * from m where n >= 5 and ont >= n * .8 order by ont::numeric / n desc, ont desc limit 5) z join public.teacher_directory d on d.id = z.t), '[]'::jsonb)) end $$;
revoke all on function public._saathi_punct(uuid, integer, date) from public, anon, authenticated;

-- ---------------------------------------------------------------- 5. what a teacher tells her to do
create or replace function public.saathi_do(p_key text, p_who integer, p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m public.saathi_machines; a text := p->>'a'; t public.teacher_directory; d date := (now() at time zone 'Asia/Kolkata')::date; hh int := extract(hour from now() at time zone 'Asia/Kolkata');
        v jsonb; r jsonb; v_boss boolean; v_msgs boolean; v_fee boolean; cid int; v_ses text := public.academic_session_for(now()); v_admin uuid; v_text text; b public.saathi_batches; n int; n2 int; x record; f date; g date; v_name text;
begin
  if p_key is null or char_length(p_key) > 60 or p is null or pg_column_size(p) > 6000 then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  select * into m from public.saathi_machines where key_hash = public._fp_key_hash(p_key) and is_active;
  if m.id is null or not exists (select 1 from public.schools z where z.id = m.school_id and z.status = 'active') then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  select * into t from public.teacher_directory q where q.id = p_who and q.school_id = m.school_id and q.is_active;
  if t.id is null or not coalesce(m.info->'faces', '[]'::jsonb) @> to_jsonb(p_who) then return jsonb_build_object('ok', false, 'e', 'face'); end if;
  v_boss := coalesce(m.settings->'boss', '[]'::jsonb) @> to_jsonb(p_who); v_msgs := coalesce(m.settings->'msgs', '[]'::jsonb) @> to_jsonb(p_who); v_fee := coalesce(m.settings->'fees', '[]'::jsonb) @> to_jsonb(p_who);
  if coalesce(p->>'c', '') ~ '^\d{1,2}$' then select id into cid from public.classes where school_id = m.school_id and sort_order = (p->>'c')::int and is_active limit 1; if cid is null then return jsonb_build_object('ok', false, 'e', 'class'); end if; end if;
  select id into v_admin from public.profiles where school_id = m.school_id and role = 'admin' and is_active order by created_at limit 1;
  perform set_config('request.jwt.claim.sub', v_admin::text, true), set_config('request.jwt.claims', jsonb_build_object('sub', v_admin, 'role', 'authenticated')::text, true);

  -- ---- early warning, punctuality
  if a = 'risk' then return public._saathi_risk(m.school_id, cid, v_ses, least(greatest(coalesce((p->>'n')::int, 3), 1), 15)); end if;
  if a = 'punct' then
    if p->>'all' = 'true' then return public._saathi_punct(m.school_id, null, date_trunc('month', case when p->>'last' = 'true' then d - interval '1 month' else d end)::date); end if;
    return public._saathi_punct(m.school_id, p_who, date_trunc('month', d)::date);
  end if;

  -- ---- leave
  if a = 'leave_ask' then
    begin f := (p->>'from')::date; g := coalesce(nullif(p->>'to', ''), p->>'from')::date; exception when others then return jsonb_build_object('ok', false, 'e', 'date'); end;
    if f is null or f < d - 3 or g < f or g - f > 30 or f > d + 120 then return jsonb_build_object('ok', false, 'e', 'date'); end if;
    if exists (select 1 from public.staff_leaves z where z.teacher_id = p_who and z.state in ('ask', 'yes') and z.from_date <= g and z.to_date >= f) then return jsonb_build_object('ok', false, 'e', 'leavetwice'); end if;
    insert into public.staff_leaves (school_id, teacher_id, from_date, to_date, reason) values (m.school_id, p_who, f, g, nullif(left(btrim(coalesce(p->>'text', '')), 300), '')) returning id into n;
    return jsonb_build_object('ok', true, 'id', n);
  end if;
  if a = 'leave_list' then
    return jsonb_build_object('ok', true, 'list', coalesce((select jsonb_agg(jsonb_build_object('id', z.id, 'n', q.name, 'from', z.from_date, 'to', z.to_date, 'why', z.reason, 'state', z.state, 'mine', z.teacher_id = p_who) order by z.id) from public.staff_leaves z join public.teacher_directory q on q.id = z.teacher_id
      where z.school_id = m.school_id and case when p->>'mine' = 'true' then z.teacher_id = p_who and (z.state = 'ask' or z.decided_at > now() - interval '10 days') else v_boss and z.state = 'ask' end), '[]'::jsonb));
  end if;
  if a = 'leave_set' then
    if coalesce(p->>'id', '') !~ '^\d{1,18}$' then return jsonb_build_object('ok', false, 'e', 'gone'); end if;
    if p->>'state' = 'cancel' then if not v_boss and not exists (select 1 from public.staff_leaves z where z.id = (p->>'id')::bigint and z.teacher_id = p_who and z.from_date > d) then return jsonb_build_object('ok', false, 'e', 'boss'); end if;
    elsif not v_boss then return jsonb_build_object('ok', false, 'e', 'boss'); end if;
    return public._staff_leave_set(m.school_id, (p->>'id')::bigint, p->>'state', t.name || ' (Saathi)');
  end if;

  -- ---- office work by voice: the same persons who may send messages, and the principal
  if a in ('paper', 'paper_save', 'enquiry') and not v_msgs and not v_boss then return jsonb_build_object('ok', false, 'e', 'office'); end if;
  if a = 'paper' then
    v := public._saathi_kids(m.school_id, p->'names', cid);
    if coalesce(p->>'k', '') <> '' then select coalesce(jsonb_agg(z), '[]'::jsonb) into v from jsonb_array_elements(v) z where z->>'k' = p->>'k'; end if;
    if jsonb_array_length(v) = 0 then return jsonb_build_object('ok', false, 'e', 'nobody'); end if;
    if jsonb_array_length(v) > 1 then return jsonb_build_object('ok', true, 'count', jsonb_array_length(v), 'many', (select jsonb_agg(z - 'id') from (select z from jsonb_array_elements(v) z limit 8) q)); end if;
    return jsonb_build_object('ok', true, 'n', v->0->'n', 'so', v->0->'so', 'k', v->0->'k', 'left', coalesce((select jsonb_agg(jsonb_build_object('n', s.doc_name, 'h', coalesce(nullif(y.name_hi, ''), s.doc_name)) order by y.sort_order) from public.student_documents s left join public.document_types y on y.school_id = m.school_id and y.name = s.doc_name where s.student_id = (v->0->>'id')::uuid and s.status = 'pending'), '[]'::jsonb));
  end if;
  if a = 'paper_save' then
    update public.student_documents s set status = 'received', received_by = t.name || ' (Saathi)', received_at = now(), updated_at = now()
      from public.students q where q.id = s.student_id and q.school_id = m.school_id and q.is_active and left(md5(q.id::text), 10) = p->>'k' and s.status = 'pending' and s.doc_name = p->>'doc' returning q.full_name, q.admission_no into x;
    if x is null then return jsonb_build_object('ok', false, 'e', 'gone'); end if;
    perform public._audit('DOCUMENTS_SAVED', 'student', x.admission_no, jsonb_build_object('received', p->>'doc', 'by', t.name, 'via', 'Saathi'));
    return jsonb_build_object('ok', true, 'n', x.full_name);
  end if;
  if a = 'enquiry' then
    if public._enq_phone(p->>'phone') is null then return jsonb_build_object('ok', false, 'e', 'phone'); end if;
    if cid is null then return jsonb_build_object('ok', false, 'e', 'needclass'); end if;
    v_name := public._enq_txt(p->>'student', 80); if char_length(coalesce(v_name, '')) < 2 then return jsonb_build_object('ok', false, 'e', 'name'); end if;
    if char_length(coalesce(public._enq_txt(p->>'father', 80), '')) < 2 then return jsonb_build_object('ok', false, 'e', 'father'); end if;
    if char_length(coalesce(public._enq_txt(p->>'village', 60), '')) < 2 then return jsonb_build_object('ok', false, 'e', 'village'); end if;
    if exists (select 1 from public.enquiries e where e.school_id = m.school_id and e.session = public._enq_session() and e.phone = public._enq_phone(p->>'phone') and e.class_id = cid and not e.removed and lower(coalesce(e.student_name, '')) = lower(v_name)) then return jsonb_build_object('ok', false, 'e', 'enqtwice'); end if;
    insert into public.enquiries (school_id, session, student_name, father_name, phone, village, class_id, is_new, source, created_by)
      values (m.school_id, public._enq_session(), v_name, public._enq_txt(p->>'father', 80), public._enq_phone(p->>'phone'), public._enq_txt(p->>'village', 60), cid, true, 'admin', t.name || ' (Saathi)') returning id into n;
    insert into public.enquiry_talks (school_id, enquiry_id, kind, note, by_name) values (m.school_id, n, 'form', 'Written by voice with Saathi.', t.name);
    return jsonb_build_object('ok', true, 'id', n);
  end if;

  -- ---- fees: only for persons ticked in "Who may ask about fees"
  if a in ('fee_calls', 'fee_text') and not v_fee then return jsonb_build_object('ok', false, 'e', 'fees'); end if;
  if a = 'fee_calls' then
    select count(*) into n from public._fee_call_due(v_ses);
    select jsonb_agg(z order by z.o, z.due desc) into v from (
      select y.*, (select string_agg(s.full_name || '|' || c.sort_order, ';' order by c.sort_order desc) from public.students s join public.classes c on c.id = s.class_id where s.id = any (y.students)) kids,
        (select split_part(coalesce(s.father_name, ''), ' ', 1) || ' ' || split_part(coalesce(s.father_name, ''), ' ', 2) from public.students s where s.id = y.students[1]) fa
      from (select q.students, q.phone, q.nx, q.last, sum((public._fee_calc(u, v_ses, d)->>'balance_now')::numeric) due, case when q.nx <= d then 1 when q.nx is null and q.last is null then 2 when q.nx is null then 3 else 9 end o
              from (select w.students, w.phone, public._fee_call_next(w.students, v_ses) nx, (select max(z.created_at)::date from public.fee_followups z where z.student_id = any (w.students) and z.session = v_ses) last from public._fee_call_due(v_ses) w where w.phone) q cross join lateral unnest(q.students) u
             where (q.nx is null or q.nx <= d) and coalesce(q.last, d - 99) < d group by 1, 2, 3, 4 order by o, q.nx, due desc limit 40) y) z;
    return jsonb_build_object('ok', true, 'n', n, 'list', coalesce((select jsonb_agg(jsonb_build_object('kids', q->'kids', 'fa', btrim(q->>'fa'), 'due', q->'due', 'nx', q->'nx', 'last', q->'last') order by o) from jsonb_array_elements(v) with ordinality z(q, o) where o <= least(greatest(coalesce((p->>'n')::int, 5), 1), 15)), '[]'::jsonb));
  end if;
  if a = 'fee_text' then
    v := public._saathi_kids(m.school_id, p->'names', cid);
    if coalesce(p->>'k', '') <> '' then select coalesce(jsonb_agg(z), '[]'::jsonb) into v from jsonb_array_elements(v) z where z->>'k' = p->>'k'; end if;
    if jsonb_array_length(v) = 0 then return jsonb_build_object('ok', false, 'e', 'nobody'); end if;
    if jsonb_array_length(v) > 1 then return jsonb_build_object('ok', true, 'count', jsonb_array_length(v), 'many', (select jsonb_agg(z - 'id') from (select z from jsonb_array_elements(v) z limit 8) q)); end if;
    r := public._fee_calc((v->0->>'id')::uuid, v_ses, d);
    if coalesce((r->>'balance_now')::numeric, 0) <= 0 then return jsonb_build_object('ok', false, 'e', 'nofee', 'n', v->0->'n'); end if;
    return jsonb_build_object('ok', true, 'n', v->0->'n', 'k', v->0->'k', 'so', v->0->'so', 'due', r->'balance_now', 'text', 'फीस के ' || to_char((r->>'balance_now')::numeric, 'FM99,99,99,990') || ' रुपये बाकी हैं। कृपया जल्द विद्यालय में जमा कर दें। यदि जमा कर चुके हैं, तो इस संदेश पर ध्यान न दें।');
  end if;

  -- ---- one text to a class, or to the homes of the children who are absent today
  if a = 'many' then
    if not v_msgs then return jsonb_build_object('ok', false, 'e', 'msgs'); end if;
    if hh < 7 or hh >= 21 then return jsonb_build_object('ok', false, 'e', 'hour'); end if;
    -- a batch whose machine was closed in the middle does not block the next one
    update public.saathi_batches z set state = 'stop', done_at = now() where z.school_id = m.school_id and z.state = 'go' and greatest(z.started_at, (select max(q.at) from public.saathi_batch_homes q where q.batch_id = z.id)) < now() - interval '3 minutes';
    if exists (select 1 from public.saathi_batches z where z.school_id = m.school_id and z.state = 'go') then return jsonb_build_object('ok', false, 'e', 'busy'); end if;
    v_text := btrim(regexp_replace(coalesce(p->>'text', ''), '\s+', ' ', 'g'));
    if p->>'kind' = 'class' then if cid is null then return jsonb_build_object('ok', false, 'e', 'needclass'); end if; if char_length(v_text) < 2 then return jsonb_build_object('ok', false, 'e', 'text'); end if;
    elsif p->>'kind' = 'absent' then if not exists (select 1 from public.attendance_days q where q.school_id = m.school_id and q.date = d and q.total > 0 and (cid is null or q.class_id = cid)) then return jsonb_build_object('ok', false, 'e', 'noatt'); end if;
    else return jsonb_build_object('ok', false, 'e', 'what'); end if;
    update public.saathi_batches set state = 'no', done_at = now() where school_id = m.school_id and state = 'draft';
    insert into public.saathi_batches (school_id, machine_id, kind, class_id, class_name, text, teacher_id, by_name) values (m.school_id, m.id, p->>'kind', cid, (select name from public.classes where id = cid), nullif(left(v_text, 600), ''), p_who, t.name) returning * into b;
    with k as (select s.id, s.full_name, c.sort_order so, right(regexp_replace(coalesce(s.parent_phone, ''), '\D', '', 'g'), 10) ph from public.students s join public.classes c on c.id = s.class_id
                where s.school_id = m.school_id and s.is_active and (cid is null or s.class_id = cid)
                  and (b.kind = 'class' or exists (select 1 from public.attendance_marks q where q.student_id = s.id and q.date = d and q.status = 'absent')
                       and not exists (select 1 from public.wa_messages w where w.student_id = s.id and w.kind in ('absence', 'voice') and w.record_id like case when w.kind = 'voice' then 'absent-%' else '%' end and w.created_at >= (d::timestamp at time zone 'Asia/Kolkata')))),
    h as (select ph, array_agg(id order by so desc, full_name) ids, string_agg(full_name, ', ' order by so desc, full_name) nm from k where ph ~ '^[6-9]\d{9}$' group by ph)
    insert into public.saathi_batch_homes (batch_id, no, phone, students, names) select b.id, row_number() over (order by nm), ph, ids, left(nm, 300) from h;
    get diagnostics n = row_count;
    select count(*) into n2 from public.students s where s.school_id = m.school_id and s.is_active and (cid is null or s.class_id = cid) and right(regexp_replace(coalesce(s.parent_phone, ''), '\D', '', 'g'), 10) !~ '^[6-9]\d{9}$' and (b.kind = 'class' or exists (select 1 from public.attendance_marks q where q.student_id = s.id and q.date = d and q.status = 'absent'));
    if n = 0 then update public.saathi_batches set state = 'no' where id = b.id; return jsonb_build_object('ok', false, 'e', case when b.kind = 'absent' then 'noone' else 'nophone' end); end if;
    -- the WhatsApp number must not be blocked: not more than 60 homes at a time, 120 in a day
    if n > 60 or n + (select count(*) from public.saathi_batch_homes q join public.saathi_batches z on z.id = q.batch_id where z.school_id = m.school_id and q.state in ('sent', 'maybe') and q.at > now() - interval '20 hours') > 120 then update public.saathi_batches set state = 'no' where id = b.id; return jsonb_build_object('ok', false, 'e', 'toomany', 'n', n); end if;
    return jsonb_build_object('ok', true, 'id', b.id, 'n', n, 'nophone', n2, 'names', (select string_agg(names, ', ' order by no) from public.saathi_batch_homes where batch_id = b.id and no <= 6), 'text', b.text);
  end if;
  if a = 'many_stop' then
    update public.saathi_batches set state = case when state = 'draft' then 'no' else 'stop' end, done_at = now() where school_id = m.school_id and state in ('draft', 'go') returning * into b;
    return jsonb_build_object('ok', b.id is not null, 'sent', (select count(*) from public.saathi_batch_homes where batch_id = b.id and state in ('sent', 'maybe')));
  end if;
  return jsonb_build_object('ok', false, 'e', 'what');
end $$;
revoke all on function public.saathi_do(text, integer, jsonb) from public;
grant execute on function public.saathi_do(text, integer, jsonb) to anon, authenticated;

-- only for the server function saathi-send: the next home of an agreed batch. The first call must come within 3 minutes of the read-out; not faster than one in 6 seconds.
create or replace function public.saathi_many_take(p_key text, p_who integer, p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m public.saathi_machines; b public.saathi_batches; h public.saathi_batch_homes; sc record; v_left int; v_last timestamptz;
begin
  select * into m from public.saathi_machines where key_hash = public._fp_key_hash(p_key) and is_active;
  if m.id is null or not coalesce(m.info->'faces', '[]'::jsonb) @> to_jsonb(p_who) or not coalesce(m.settings->'msgs', '[]'::jsonb) @> to_jsonb(p_who) then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  select * into b from public.saathi_batches where id = p_id and school_id = m.school_id and teacher_id = p_who for update;
  if b.id is null or b.state not in ('draft', 'go') or b.state = 'draft' and b.created_at < now() - interval '3 minutes' or b.started_at < now() - interval '3 hours' then return jsonb_build_object('ok', false, 'e', case when b.state in ('done', 'stop') then 'end' else 'gone' end); end if;
  if b.state = 'draft' then update public.saathi_batches set state = 'go', started_at = now() where id = b.id; end if;
  select max(at) into v_last from public.saathi_batch_homes where batch_id = b.id;
  if v_last > now() - interval '6 seconds' then return jsonb_build_object('ok', false, 'e', 'wait'); end if;
  -- three in a row that did not go: WhatsApp has a problem, stop
  if (select count(*) filter (where q.state = 'failed') = 3 from (select state from public.saathi_batch_homes where batch_id = b.id and state <> 'wait' order by at desc limit 3) q) then update public.saathi_batches set state = 'stop', done_at = now() where id = b.id; return jsonb_build_object('ok', false, 'e', 'wa'); end if;
  select * into h from public.saathi_batch_homes where batch_id = b.id and state = 'wait' order by no limit 1;
  if h.no is null then update public.saathi_batches set state = 'done', done_at = now() where id = b.id; return jsonb_build_object('ok', false, 'e', 'end'); end if;
  select coalesce(ss.school_name, z.name) nm, ss.phone, z.code, z.wa_session, z.status, z.features into sc from public.schools z left join public.school_settings ss on ss.school_id = z.id where z.id = m.school_id;
  if sc.status <> 'active' or sc.features->'whatsapp' = 'false'::jsonb then update public.saathi_batches set state = 'stop', done_at = now() where id = b.id; return jsonb_build_object('ok', false, 'e', 'wa'); end if;
  update public.saathi_batch_homes set state = 'go', at = now() where batch_id = b.id and no = h.no;
  select count(*) into v_left from public.saathi_batch_homes where batch_id = b.id and state = 'wait';
  return jsonb_build_object('ok', true, 'no', h.no, 'left', v_left, 'phone', h.phone, 'session', sc.wa_session, 'code', sc.code, 'body', case when b.kind = 'class' then
      format(E'*%s*\n\nआदरणीय अभिभावक,\n%s के सभी अभिभावकों के लिए सूचना:\n\n📢 %s\n\nबच्चे: %s', upper(sc.nm), b.class_name, b.text, h.names)
    else format(E'*%s*\n\nआदरणीय अभिभावक,\nआपके बच्चे *%s* आज %s को विद्यालय नहीं आए हैं।\n\nकृपया कारण बताएँ और बच्चे को नियमित विद्यालय भेजें।%s', upper(sc.nm), h.names, to_char(now() at time zone 'Asia/Kolkata', 'DD/MM/YYYY'), case when b.text is not null then E'\n\n📝 ' || b.text else '' end) end
    || format(E'\n\nधन्यवाद\n%s%s', sc.nm, case when btrim(coalesce(sc.phone, '')) <> '' then E'\n📞 ' || btrim(sc.phone) else '' end));
end $$;
create or replace function public.saathi_many_done(p_id bigint, p_no integer, p_state text, p_err text, p_wamid text)
returns void language plpgsql security definer set search_path = public as $$
declare h public.saathi_batch_homes; b public.saathi_batches;
begin
  if p_state not in ('sent', 'maybe', 'failed') then raise exception 'Bad state'; end if;
  update public.saathi_batch_homes set state = p_state, err = left(nullif(p_err, ''), 250), at = now() where batch_id = p_id and no = p_no and state = 'go' returning * into h;
  if h.no is null or p_state = 'failed' then return; end if;
  select * into b from public.saathi_batches where id = p_id;
  insert into public.wa_messages (wamid, kind, record_id, student_id, student_name, phone_last4, template, sent_by, status, school_id)
    select coalesce(nullif(p_wamid, ''), 'saathi-m' || p_id || '-' || p_no) || case when o > 1 then '#' || o else '' end, 'voice', b.kind || '-' || p_id, s.id, s.full_name, right(h.phone, 4), 'openwa_text', b.by_name || ' (Saathi)', case when p_state = 'sent' then 'sent' else 'accepted' end, b.school_id
      from unnest(h.students) with ordinality u(id, o) join public.students s on s.id = u.id
    on conflict (wamid) do nothing;
  if not exists (select 1 from public.saathi_batch_homes where batch_id = p_id and state in ('wait', 'go')) then update public.saathi_batches set state = 'done', done_at = now() where id = p_id and state = 'go'; end if;
end $$;
revoke all on function public.saathi_many_take(text, integer, bigint), public.saathi_many_done(bigint, integer, text, text, text) from public, anon, authenticated;
grant execute on function public.saathi_many_take(text, integer, bigint), public.saathi_many_done(bigint, integer, text, text, text) to service_role;

-- ---------------------------------------------------------------- 6. the page in SHSP, and the comparison of two classes (numbers only, no switch needed)
do $patch$
declare d text; r record;
begin
  d := pg_get_functiondef('public.saathi_look(text,integer,jsonb)'::regprocedure);
  if position('''cmp''' in d) = 0 then
    for r in select * from (values
      ($a$'trend', 'subjects', 'think') and not v_open$a$, $b$'trend', 'subjects', 'think', 'cmp') and not v_open$b$),
      ($a$'comp_list', 'docs_left', 'think') then$a$, $b$'comp_list', 'docs_left', 'think', 'cmp') then$b$),
      ($a$v := case when f = 'think' then$a$, $b$v := case when f in ('think', 'cmp') then$b$)) v(a, b) loop
      if length(d) - length(replace(d, r.a, '')) <> length(r.a) then raise exception 'does not fit: %', left(r.a, 80); end if;
      d := replace(d, r.a, r.b);
    end loop;
    execute d;
  end if;
  d := pg_get_functiondef('public.saathi_home()'::regprocedure);
  if position('staff_leaves' in d) = 0 then
    if length(d) - length(replace(d, $a$    'qa', coalesce((select jsonb_agg(to_jsonb(q)$a$, '')) <> length($a$    'qa', coalesce((select jsonb_agg(to_jsonb(q)$a$) then raise exception 'does not fit: home'; end if;
    execute replace(d, $a$    'qa', coalesce((select jsonb_agg(to_jsonb(q)$a$, $b$    'leaves', coalesce((select jsonb_agg(jsonb_build_object('id', z.id, 'n', t.name, 'from', z.from_date, 'to', z.to_date, 'why', z.reason, 'state', z.state, 'by', z.decided_by, 'at', z.asked_at) order by (z.state = 'ask') desc, z.id desc) from (select * from public.staff_leaves q where q.school_id = me order by (q.state = 'ask') desc, q.id desc limit 15) z join public.teacher_directory t on t.id = z.teacher_id), '[]'::jsonb),
    'batches', coalesce((select jsonb_agg(jsonb_build_object('id', z.id, 'kind', z.kind, 'c', z.class_name, 'text', z.text, 'by', z.by_name, 'state', case when z.state = 'go' and greatest(z.started_at, (select max(h.at) from public.saathi_batch_homes h where h.batch_id = z.id)) < now() - interval '5 minutes' then 'stop' else z.state end, 'at', z.created_at, 'n', (select count(*) from public.saathi_batch_homes h where h.batch_id = z.id), 'sent', (select count(*) from public.saathi_batch_homes h where h.batch_id = z.id and h.state in ('sent', 'maybe')), 'bad', (select count(*) from public.saathi_batch_homes h where h.batch_id = z.id and h.state = 'failed')) order by z.id desc) from (select * from public.saathi_batches q where q.school_id = me and q.state not in ('draft', 'no') order by q.id desc limit 10) z), '[]'::jsonb),
    'fix', coalesce((select jsonb_agg(jsonb_build_object('id', z.id, 'q', z.d->>'q', 'a', z.d->>'a', 'src', coalesce(z.d->>'src', 'fix'), 'by', (select name from public.teacher_directory where id = z.who), 'at', z.at) order by z.at desc) from (select * from public.saathi_mem q where q.school_id = me and q.kind = 'l' and not q.gone and q.d->>'t' = 'fact' order by q.at desc limit 20) z), '[]'::jsonb),
    'qa', coalesce((select jsonb_agg(to_jsonb(q)$b$);
  end if;
end $patch$;
-- the tick "learns by watching and listening"
do $patch$
declare d text := pg_get_functiondef('public.saathi_save(bigint,jsonb)'::regprocedure);
begin
  if position('''seekh''' in d) = 0 then
    if position($a$'saath', 'soch']$a$ in d) = 0 then raise exception 'does not fit: save'; end if;
    execute replace(d, $a$'saath', 'soch']$a$, $b$'saath', 'soch', 'seekh']$b$);
  end if;
end $patch$;
-- a correction that the admin has dealt with is taken off the list
create or replace function public.saathi_fix_done(p_id text)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public._tw_admin();
  update public.saathi_mem set d = d || '{"t":"factdone"}'::jsonb where school_id = public.current_school_id() and id = p_id and kind = 'l';
end $$;
revoke all on function public.saathi_fix_done(text) from public, anon;
grant execute on function public.saathi_fix_done(text) to authenticated;
notify pgrst, 'reload schema';
