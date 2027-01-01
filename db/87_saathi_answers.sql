-- =====================================================================
--  87  SAATHI ANSWERS EXACTLY
--  The AI only understands the question and says which fact is asked. The fact itself comes from here, straight to the machine,
--  and never goes to the AI. One child's details: only when Saathi sees a teacher it knows. Fees: only for teachers chosen by the admin.
-- =====================================================================
create table if not exists public.saathi_log (
  id          bigint generated always as identity primary key,
  school_id   uuid not null references public.schools(id) on delete cascade,
  machine_id  bigint references public.saathi_machines(id) on delete cascade,
  at          timestamptz not null default now(),
  q           text not null,
  f           text,
  a           text,
  who         integer references public.teacher_directory(id) on delete set null
);
create index if not exists saathi_log_school_idx on public.saathi_log (school_id, id desc);
alter table public.saathi_log enable row level security;
revoke all on public.saathi_log from anon, public, authenticated;
grant select on public.saathi_log to tenant_fn;
drop policy if exists tenant_fn_read on public.saathi_log;
create policy tenant_fn_read on public.saathi_log for select to tenant_fn using (school_id = (select public.current_school_id()));

-- one way of writing for names that are written in many ways (Aarav, Arav / Pooja, Puja / Shivam, Sivam)
create or replace function public._saathi_nm(p text) returns text language sql immutable set search_path = public as $$
  select btrim(regexp_replace(regexp_replace(
    replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(
      regexp_replace(lower(coalesce(p, '')), '[^a-z ]', '', 'g'),
      'chh', 'c'), 'ch', 'c'), 'sh', 's'), 'kh', 'k'), 'gh', 'g'), 'jh', 'j'), 'th', 't'), 'dh', 'd'), 'bh', 'b'), 'ph', 'f'), 'w', 'v'), 'z', 'j'), 'x', 'ks'), 'q', 'k'), 'aa', 'a'), 'ee', 'i'), 'oo', 'u'), 'ou', 'u'), 'ai', 'e'), 'y', 'i'),
    '(.)\1+', '\1', 'g'), '([^aeiou ])a( |$)', '\1\2', 'g')) $$;
revoke all on function public._saathi_nm(text) from public, anon, authenticated;

create or replace function public.saathi_look(p_key text, p_who integer, p jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare m public.saathi_machines; d date := (now() at time zone 'Asia/Kolkata')::date; f text := p->>'f'; c int; cid int; v_admin uuid; v_fee boolean; v_ses text; v_from date;
        v jsonb; r jsonb; e record; s public.students; n int; x numeric; y numeric;
begin
  if p_key is null or char_length(p_key) > 60 or p is null or pg_column_size(p) > 3000 then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  select * into m from public.saathi_machines where key_hash = public._fp_key_hash(p_key) and is_active;
  if m.id is null or not exists (select 1 from public.schools z where z.id = m.school_id and z.status = 'active') then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  if p_who is null or not coalesce(m.info->'faces', '[]'::jsonb) @> to_jsonb(p_who) or not exists (select 1 from public.teacher_directory t where t.id = p_who and t.school_id = m.school_id and t.is_active) then
    return jsonb_build_object('ok', false, 'e', 'face');
  end if;
  v_fee := coalesce(m.settings->'fees', '[]'::jsonb) @> to_jsonb(p_who);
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
    if v is null then return jsonb_build_object('ok', false, 'e', 'nobody'); end if;
    if jsonb_array_length(v) > 1 then return jsonb_build_object('ok', true, 'many', (select jsonb_agg(z - 'id') from (select z from jsonb_array_elements(v) z limit 8) q), 'count', jsonb_array_length(v)); end if;
    select * into s from public.students where id = (v->0->>'id')::uuid;
    -- the fee and result functions of SHSP work for a signed-in admin: use the school's own admin for this one call
    select id into v_admin from public.profiles where school_id = m.school_id and role = 'admin' and is_active order by created_at limit 1;
    perform set_config('request.jwt.claim.sub', v_admin::text, true), set_config('request.jwt.claims', jsonb_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
    r := (v->0) - 'id' || jsonb_build_object('father', s.father_name, 'med', s.medium,
      'roll', (select roll_no from public.student_rolls where student_id = s.id and session = v_ses),
      'today', (select case when am.status = 'absent' then 'a' when am.status = 'leave' then 'l' else 'p' end from public.attendance_days a left join public.attendance_marks am on am.student_id = s.id and am.date = a.date where a.class_id = s.class_id and a.date = d),
      'months', (select coalesce(jsonb_agg(jsonb_build_object('m', z.month, 'w', z.working_days, 'p', z.present_days) order by z.month desc), '[]') from public.monthly_summary z where z.student_id = s.id and z.month >= v_from and z.working_days > 0),
      'comp', (select count(*) from public.complaints z where z.student_id = s.id and z.academic_session = v_ses and not coalesce(z.is_archived, false) and coalesce(z.record_type, '') <> 'appreciation'),
      'good', (select count(*) from public.complaints z where z.student_id = s.id and z.academic_session = v_ses and not coalesce(z.is_archived, false) and z.record_type = 'appreciation'),
      'last', (select jsonb_build_object('c', z.category, 'd', coalesce(z.complaint_date, z.created_at::date)) from public.complaints z where z.student_id = s.id and z.academic_session = v_ses and not coalesce(z.is_archived, false) and coalesce(z.record_type, '') <> 'appreciation' order by z.created_at desc limit 1),
      'bus', (select jsonb_build_object('r', b.name, 's', z.stop) from public.bus_students z join public.bus_routes b on b.id = z.route_id where z.student_id = s.id limit 1));
    if p->>'part' in ('marks', 'all') then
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
    return jsonb_build_object('ok', true, 'st', r);

  elsif f = 'absent' then
    return jsonb_build_object('ok', true, 'list', coalesce((select jsonb_agg(jsonb_build_object('n', a.full_name, 'so', k.sort_order, 'l', am.status = 'leave') order by k.sort_order, a.full_name)
      from public.attendance_marks am join public.students a on a.id = am.student_id and a.is_active join public.classes k on k.id = am.class_id
     where am.school_id = m.school_id and am.date = d and am.status in ('absent', 'leave') and (cid is null or am.class_id = cid)), '[]'::jsonb));

  elsif f = 'complaints' then
    return jsonb_build_object('ok', true,
      'today', (select count(*) from public.complaints z where z.school_id = m.school_id and (z.created_at at time zone 'Asia/Kolkata')::date = d and coalesce(z.record_type, '') <> 'appreciation' and (c is null or exists (select 1 from public.students a where a.id = z.student_id and a.class_id = cid))),
      'month', (select count(*) from public.complaints z where z.school_id = m.school_id and (z.created_at at time zone 'Asia/Kolkata')::date >= date_trunc('month', d)::date and coalesce(z.record_type, '') <> 'appreciation' and (c is null or exists (select 1 from public.students a where a.id = z.student_id and a.class_id = cid))),
      'year', (select count(*) from public.complaints z where z.school_id = m.school_id and z.academic_session = v_ses and not coalesce(z.is_archived, false) and coalesce(z.record_type, '') <> 'appreciation' and (c is null or exists (select 1 from public.students a where a.id = z.student_id and a.class_id = cid))),
      'good', (select count(*) from public.complaints z where z.school_id = m.school_id and z.academic_session = v_ses and not coalesce(z.is_archived, false) and z.record_type = 'appreciation' and (c is null or exists (select 1 from public.students a where a.id = z.student_id and a.class_id = cid))));

  elsif f = 'class_fee' then
    if cid is null then return jsonb_build_object('ok', false, 'e', 'needclass'); end if;
    return jsonb_build_object('ok', true, 'heads', coalesce((select jsonb_agg(jsonb_build_object('k', z.kind, 'n', z.name, 'a', z.a) order by z.sort) from (select h.kind, h.name, h.sort, sum(q.amount) a from public.fee_structure q join public.fee_heads h on h.id = q.head_id where q.school_id = m.school_id and q.session = v_ses and q.class_id = cid and h.is_active group by 1, 2, 3 having sum(q.amount) > 0) z), '[]'::jsonb));

  elsif f in ('fees_total', 'fees_got') then
    select count(*), coalesce(sum(z.amount) filter (where z.paid_on = d), 0), coalesce(sum(z.amount), 0) into n, x, y from public.fee_payments z where z.school_id = m.school_id and not z.cancelled and z.paid_on >= date_trunc('month', d)::date;
    r := jsonb_build_object('ok', true, 'day', x, 'month', y);
    if f = 'fees_total' then
      select id into v_admin from public.profiles where school_id = m.school_id and role = 'admin' and is_active order by created_at limit 1;
      perform set_config('request.jwt.claim.sub', v_admin::text, true), set_config('request.jwt.claims', jsonb_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
      select count(*) filter (where z.b > 0), coalesce(sum(z.b) filter (where z.b > 0), 0) into n, x from (select (public._fee_calc(a.id, v_ses, d)->>'balance_now')::numeric b from public.students a where a.school_id = m.school_id and a.is_active and (cid is null or a.class_id = cid)) z;
      r := r || jsonb_build_object('kids', n, 'due', x);
    end if;
    return r;
  end if;
  return jsonb_build_object('ok', false, 'e', 'what');
end $$;
revoke all on function public.saathi_look(text, integer, jsonb) from public;
grant execute on function public.saathi_look(text, integer, jsonb) to anon, authenticated;

create or replace function public.saathi_device(p_key text, p_action text, p_data jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m public.saathi_machines; v_now timestamptz := now(); r jsonb; v_st text; i jsonb;
begin
  if p_key is null or char_length(p_key) > 60 or coalesce(p_action, '') not in ('ping', 'hello', 'job') then raise exception 'Bad request'; end if;
  select * into m from public.saathi_machines where key_hash = public._fp_key_hash(p_key);
  if m.id is null then raise exception 'Machine code not valid' using errcode = '28000'; end if;
  if not m.is_active then raise exception 'Machine is turned off in SHSP' using errcode = '28000'; end if;
  if not exists (select 1 from public.schools sc where sc.id = m.school_id and sc.status = 'active') then raise exception 'School is not active' using errcode = '28000'; end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' or pg_column_size(p_data) > 20000 then p_data := '{}'::jsonb; end if;
  i := p_data->'info';
  update public.saathi_machines set last_seen_at = v_now, info = case when jsonb_typeof(i) = 'object' and pg_column_size(i) < 6000 then i else info end where id = m.id;

  -- nothing old is said later: a job waits 10 minutes at most
  if jsonb_typeof(p_data->'log') = 'array' then -- what people asked; kept 7 days for the admin
    insert into public.saathi_log (school_id, machine_id, q, f, a, who)
      select m.school_id, m.id, left(x->>'q', 200), left(x->>'f', 30), left(x->>'a', 300), (select td.id from public.teacher_directory td where td.school_id = m.school_id and td.id::text = x->>'w')
        from jsonb_array_elements(p_data->'log') with ordinality z(x, o) where o <= 10 and char_length(coalesce(x->>'q', '')) > 0;
    delete from public.saathi_log where at < v_now - interval '7 days';
  end if;
  update public.saathi_jobs set status = 'failed', message = 'Saathi was not reachable in 10 minutes', done_at = v_now
   where machine_id = m.id and status in ('pending', 'working') and created_at < v_now - interval '10 minutes';
  if p_action = 'job' then
    v_st := p_data->>'status';
    if v_st in ('working', 'done', 'failed') and coalesce(p_data->>'id', '') ~ '^\d{1,18}$' then
      update public.saathi_jobs set status = v_st, message = left(nullif(p_data->>'msg', ''), 200), done_at = case when v_st = 'working' then null else v_now end
       where id = (p_data->>'id')::bigint and machine_id = m.id and status in ('pending', 'working');
    end if;
  end if;

  r := jsonb_build_object('ok', true, 'sv', m.set_ver,
    'qv', (select coalesce(extract(epoch from max(q.updated_at))::bigint, 0) || '-' || count(*) from public.saathi_qa q where q.school_id = m.school_id and q.is_active),
    'jobs', coalesce((select jsonb_agg(jsonb_build_object('id', j.id, 'kind', j.kind, 'text', j.text, 't', j.teacher_id,
                        'n', (select td.name from public.teacher_directory td where td.id = j.teacher_id)) order by j.id)
                      from (select * from public.saathi_jobs z where z.machine_id = m.id and z.status = 'pending' order by z.id limit 5) j), '[]'::jsonb));
  if p_action = 'hello' or coalesce(p_data->>'sv', '') <> m.set_ver::text then r := r || jsonb_build_object('set', m.settings); end if;
  if p_action = 'hello' then
    r := r || jsonb_build_object('name', m.name, 'teachers', public._saathi_teachers(m.school_id), 'facts', public._saathi_facts(m.school_id),
      'qa', coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'q', to_jsonb(q.asks), 'a', q.answer, 'au', q.audio) order by q.id) from public.saathi_qa q where q.school_id = m.school_id and q.is_active), '[]'::jsonb));
  end if;
  return r;
end $$;
create or replace function public.saathi_ai(p_key text, p_ask boolean default true)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m public.saathi_machines; d date := (now() at time zone 'Asia/Kolkata')::date; f jsonb; v_n int;
begin
  if p_key is null or char_length(p_key) > 60 then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  select * into m from public.saathi_machines where key_hash = public._fp_key_hash(p_key) and is_active;
  if m.id is null or not exists (select 1 from public.schools s where s.id = m.school_id and s.status = 'active') then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  if not p_ask then return jsonb_build_object('ok', true); end if;
  update public.saathi_machines set ai_n = case when ai_day = d then ai_n else 0 end + 1, ai_day = d
   where id = m.id and (ai_day is distinct from d or ai_n < 250) returning ai_n into v_n;
  if v_n is null then return jsonb_build_object('ok', false, 'e', 'limit'); end if;
  f := public._saathi_facts(m.school_id);
  -- no person's name goes to the AI
  return jsonb_build_object('ok', true, 'n', v_n, 'facts', f - 'staff' - 'teach' - 'cls' || jsonb_build_object(
    'qa', coalesce((select jsonb_agg(jsonb_build_object('q', q.asks[1], 'a', q.answer) order by q.id) from (select * from public.saathi_qa z where z.school_id = m.school_id and z.is_active order by z.id limit 60) q), '[]'::jsonb),
    'teachers', (select count(*) from public.teacher_directory t where t.school_id = m.school_id and t.is_active),
    'cls', (select jsonb_agg(c - 'ct') from jsonb_array_elements(f->'cls') c)));
end $$;
create or replace function public.saathi_home()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.current_school_id();
begin
  perform public._tw_admin();
  return jsonb_build_object(
    'machine', (select to_jsonb(x) - 'key_hash' - 'school_id' from public.saathi_machines x where x.school_id = me order by x.id limit 1),
    'teachers', coalesce((select jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name) order by t.name) from public.teacher_directory t where t.school_id = me and t.is_active), '[]'::jsonb),
    'jobs', coalesce((select jsonb_agg(to_jsonb(j) - 'school_id' || jsonb_build_object('teacher', (select name from public.teacher_directory where id = j.teacher_id)) order by j.id desc)
                       from (select * from public.saathi_jobs z where z.school_id = me order by z.id desc limit 12) j), '[]'::jsonb),
    'log', coalesce((select jsonb_agg(jsonb_build_object('at', l.at, 'q', l.q, 'a', l.a, 'f', l.f, 'who', (select name from public.teacher_directory where id = l.who)) order by l.id desc) from (select * from public.saathi_log z where z.school_id = me order by z.id desc limit 60) l), '[]'::jsonb),
    'qa', coalesce((select jsonb_agg(to_jsonb(q) - 'school_id' - 'audio' || jsonb_build_object('voice', q.audio is not null) order by q.id desc) from public.saathi_qa q where q.school_id = me), '[]'::jsonb));
end $$;
create or replace function public.saathi_save(p_id bigint, p jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare s jsonb := '{}'::jsonb; k text; ok jsonb := '{"again":["din","1","10","30","120"],"dop":["12","13","14","15"],"far":["4","6","8","12"],"sun":["saamne","hamesha","band"]}';
begin
  perform public._tw_admin();
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Nothing to save'; end if;
  foreach k in array array['again', 'dop', 'far', 'sun'] loop
    if p ? k then if not (ok->k) ? (p->>k) then raise exception 'Setting is not valid: %', k; end if; s := s || jsonb_build_object(k, p->>k); end if;
  end loop;
  foreach k in array array['mute', 'kaam', 'mot'] loop
    if p ? k then if jsonb_typeof(p->k) <> 'boolean' then raise exception 'Setting is not valid: %', k; end if; s := s || jsonb_build_object(k, p->k); end if;
  end loop;
  if p ? 'fees' then -- teachers who may hear about fees
    s := s || jsonb_build_object('fees', coalesce((select jsonb_agg(t.id order by t.id) from public.teacher_directory t where t.school_id = public.current_school_id() and t.is_active and to_jsonb(t.id) <@ (p->'fees')), '[]'::jsonb));
  end if;
  if p ? 'vol' then if coalesce(p->>'vol', '') !~ '^\d{1,3}$' or (p->>'vol')::int > 100 then raise exception 'Volume is 0 to 100'; end if; s := s || jsonb_build_object('vol', p->>'vol'); end if;
  update public.saathi_machines set settings = settings || s, set_ver = set_ver + 1, is_active = case when jsonb_typeof(p->'on') = 'boolean' then (p->>'on')::boolean else is_active end, updated_at = now()
   where id = p_id and school_id = public.current_school_id();
  if not found then raise exception 'Saathi not found'; end if;
  perform public._audit('SAATHI_SETTINGS', 'saathi', p_id::text, s);
end $$;
notify pgrst, 'reload schema';
