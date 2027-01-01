-- =====================================================================
--  85  SAATHI (the talking machine in the office)  (admin only)
--  A small computer at the school that greets teachers by face. It asks
--  SHSP every few seconds for its settings, what to say, answers and how
--  much work each teacher has left. Faces stay on that computer: SHSP
--  only knows WHICH teachers it has learnt, never a photo or a face number.
--
--   saathi_machines : the machine, its secret code (hash only), settings, last report
--   saathi_jobs     : "say this" / "learn this teacher's face" / "forget this face"
--   saathi_qa       : questions people ask at the office and the school's answers
--
--  The machine talks to one function only: saathi_device(code, ...). It gets
--  teachers' names and a number of pending work, notices and answers.
--  No student, no fees, no phone number. Safe to run again.
-- =====================================================================
create table if not exists public.saathi_machines (
  id            bigint generated always as identity primary key,
  school_id     uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  name          text not null check (char_length(btrim(name)) between 2 and 40),
  key_hash      text not null unique,
  key_hint      text,
  is_active     boolean not null default true,
  settings      jsonb not null default '{}'::jsonb,
  set_ver       integer not null default 1,
  info          jsonb not null default '{}'::jsonb,
  last_seen_at  timestamptz,
  created_by    text,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);
create table if not exists public.saathi_jobs (
  id          bigint generated always as identity primary key,
  school_id   uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  machine_id  bigint not null references public.saathi_machines(id) on delete cascade,
  kind        text not null check (kind in ('say', 'learn', 'forget')),
  text        text check (text is null or char_length(text) <= 300),
  teacher_id  integer references public.teacher_directory(id) on delete cascade,
  status      text not null default 'pending' check (status in ('pending', 'working', 'done', 'failed', 'cancelled')),
  message     text check (message is null or char_length(message) <= 200),
  created_by  text,
  created_at  timestamptz not null default now(),
  done_at     timestamptz
);
create index if not exists saathi_jobs_machine_idx on public.saathi_jobs (machine_id, status, id);
create table if not exists public.saathi_qa (
  id          bigint generated always as identity primary key,
  school_id   uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  asks        text[] not null check (cardinality(asks) between 1 and 12),
  answer      text not null check (char_length(btrim(answer)) between 2 and 500),
  audio       text check (audio is null or char_length(audio) <= 700000),   -- ready voice (mp3, base64); null = the machine makes it
  is_active   boolean not null default true,
  updated_by  text,
  updated_at  timestamptz not null default now()
);

do $$
declare t text;
begin
  foreach t in array array['saathi_machines', 'saathi_jobs', 'saathi_qa'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, public, authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to tenant_fn', t);
    execute format('drop trigger if exists a0_tenant_fill on public.%I', t);
    execute format('create trigger a0_tenant_fill before insert on public.%I for each row execute function public._tenant_fill()', t);
    execute format('drop trigger if exists a0_tenant_lock on public.%I', t);
    execute format('create trigger a0_tenant_lock before update of school_id on public.%I for each row execute function public._tenant_lock()', t);
    execute format('drop policy if exists tenant_fn_all on public.%I', t);
    execute format('create policy tenant_fn_all on public.%I for all to tenant_fn
                      using (school_id = (select public.current_school_id()))
                      with check (school_id = (select public.current_school_id()))', t);
  end loop;
end $$;

-- teachers and how many subjects are still empty (marks + monthly progress), by the same rules as the WhatsApp reminder
create or replace function public._saathi_teachers(p_school uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'n', t.name, 'k', r.k) order by t.name), '[]'::jsonb)
    from public.teacher_directory t
    left join (select x.id, case when coalesce(s.marks, true) then x.m_left else 0 end + case when coalesce(s.progress, true) then x.p_left else 0 end as k
                 from public._teacher_reminder_rows(p_school, (now() at time zone 'Asia/Kolkata')::date) x
                 left join public.teacher_reminder_settings s on s.school_id = p_school) r on r.id = t.id
   where t.school_id = p_school and t.is_active
$$;
revoke all on function public._saathi_teachers(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------
--  THE MACHINE'S ONLY DOOR
--   "ping"  {info}                 : every few seconds. Answer: settings (when changed), jobs, version of the answers
--   "hello" {info}                 : teachers with pending work, and the questions and answers
--   "job"   {id, status, msg}      : a job is working / done / failed
-- ---------------------------------------------------------------------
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
    r := r || jsonb_build_object('name', m.name, 'teachers', public._saathi_teachers(m.school_id),
      'qa', coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'q', to_jsonb(q.asks), 'a', q.answer, 'au', q.audio) order by q.id) from public.saathi_qa q where q.school_id = m.school_id and q.is_active), '[]'::jsonb));
  end if;
  return r;
end $$;
revoke all on function public.saathi_device(text, text, jsonb) from public;
grant execute on function public.saathi_device(text, text, jsonb) to anon, authenticated;

-- ---------------------------------------------------------------------
--  ADMIN
-- ---------------------------------------------------------------------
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
    'qa', coalesce((select jsonb_agg(to_jsonb(q) - 'school_id' - 'audio' || jsonb_build_object('voice', q.audio is not null) order by q.id desc) from public.saathi_qa q where q.school_id = me), '[]'::jsonb));
end $$;

create or replace function public.saathi_add(p_name text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.profiles; k text := public._fp_new_key(); n text := left(btrim(coalesce(p_name, '')), 40); v_id bigint;
begin
  v := public._tw_admin();
  if char_length(n) < 2 then raise exception 'Please give the machine a name'; end if;
  if exists (select 1 from public.saathi_machines where school_id = public.current_school_id()) then raise exception 'Saathi is already added. Make a new code if the old one is lost.'; end if;
  insert into public.saathi_machines (name, key_hash, key_hint, created_by) values (n, public._fp_key_hash(k), right(k, 4), v.full_name) returning id into v_id;
  perform public._audit('SAATHI_ADDED', 'saathi', v_id::text, jsonb_build_object('name', n));
  return jsonb_build_object('id', v_id, 'name', n, 'key', k);
end $$;

create or replace function public.saathi_new_key(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare k text := public._fp_new_key();
begin
  perform public._tw_admin();
  update public.saathi_machines set key_hash = public._fp_key_hash(k), key_hint = right(k, 4), updated_at = now() where id = p_id and school_id = public.current_school_id();
  if not found then raise exception 'Saathi not found'; end if;
  perform public._audit('SAATHI_NEW_CODE', 'saathi', p_id::text, '{}'::jsonb);
  return jsonb_build_object('id', p_id, 'key', k);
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
  if p ? 'vol' then if coalesce(p->>'vol', '') !~ '^\d{1,3}$' or (p->>'vol')::int > 100 then raise exception 'Volume is 0 to 100'; end if; s := s || jsonb_build_object('vol', p->>'vol'); end if;
  update public.saathi_machines set settings = settings || s, set_ver = set_ver + 1, is_active = case when jsonb_typeof(p->'on') = 'boolean' then (p->>'on')::boolean else is_active end, updated_at = now()
   where id = p_id and school_id = public.current_school_id();
  if not found then raise exception 'Saathi not found'; end if;
  perform public._audit('SAATHI_SETTINGS', 'saathi', p_id::text, s);
end $$;

-- p_kind say: p_text. learn: the teacher has agreed in writing (p_consent). forget: the face is removed from the machine
create or replace function public.saathi_job(p_id bigint, p_kind text, p_text text default null, p_teacher integer default null, p_consent boolean default false)
returns bigint language plpgsql security definer set search_path = public as $$
declare v public.profiles; me uuid := public.current_school_id(); t text := btrim(regexp_replace(coalesce(p_text, ''), '\s+', ' ', 'g')); n text; v_id bigint;
begin
  v := public._tw_admin();
  if not exists (select 1 from public.saathi_machines where id = p_id and school_id = me and is_active) then raise exception 'Saathi not found or turned off'; end if;
  if (select count(*) from public.saathi_jobs where machine_id = p_id and status = 'pending' and created_at > now() - interval '10 minutes') >= 5 then raise exception 'Saathi still has 5 jobs waiting'; end if;
  if p_kind = 'say' then
    if char_length(t) not between 2 and 300 then raise exception 'Write 2 to 300 letters'; end if;
    p_teacher := null;
  elsif p_kind in ('learn', 'forget') then
    select name into n from public.teacher_directory where id = p_teacher and school_id = me;
    if n is null then raise exception 'Choose the teacher'; end if;
    if p_kind = 'learn' and not coalesce(p_consent, false) then raise exception 'The teacher must agree in writing first'; end if;
    t := null;
  else raise exception 'Unknown job'; end if;
  insert into public.saathi_jobs (machine_id, kind, text, teacher_id, created_by) values (p_id, p_kind, t, p_teacher, v.full_name) returning id into v_id;
  perform public._audit('SAATHI_' || upper(p_kind), 'saathi', coalesce(n, p_id::text), jsonb_build_object('text', t, 'agreed', case when p_kind = 'learn' then true end));
  return v_id;
end $$;

create or replace function public.saathi_job_get(p_job bigint)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public._tw_admin();
  return (select jsonb_build_object('id', j.id, 'status', j.status, 'message', j.message) from public.saathi_jobs j where j.id = p_job and j.school_id = public.current_school_id());
end $$;
create or replace function public.saathi_job_cancel(p_job bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public._tw_admin();
  update public.saathi_jobs set status = 'cancelled', done_at = now() where id = p_job and school_id = public.current_school_id() and status in ('pending', 'working');
end $$;

create or replace function public.saathi_qa_save(p_id bigint, p_asks text[], p_answer text, p_on boolean default true)
returns bigint language plpgsql security definer set search_path = public as $$
declare v public.profiles; me uuid := public.current_school_id(); q text[]; a text := btrim(coalesce(p_answer, '')); v_id bigint := p_id;
begin
  v := public._tw_admin();
  select array_agg(z order by o) into q from (select distinct on (lower(btrim(x))) left(btrim(x), 120) z, o from unnest(coalesce(p_asks, '{}')) with ordinality u(x, o) where char_length(btrim(coalesce(x, ''))) >= 2 order by lower(btrim(x)), o) y;
  if q is null or cardinality(q) > 12 then raise exception 'Write 1 to 12 ways of asking'; end if;
  if char_length(a) not between 2 and 500 then raise exception 'Write the answer (up to 500 letters)'; end if;
  if p_id is null then
    if (select count(*) from public.saathi_qa where school_id = me) >= 150 then raise exception 'At most 150 questions'; end if;
    insert into public.saathi_qa (asks, answer, is_active, updated_by) values (q, a, coalesce(p_on, true), v.full_name) returning id into v_id;
  else
    update public.saathi_qa set asks = q, audio = case when answer = a then audio end, answer = a, is_active = coalesce(p_on, true), updated_by = v.full_name, updated_at = now() where id = p_id and school_id = me;
    if not found then raise exception 'Question not found'; end if;
  end if;
  perform public._audit('SAATHI_ANSWER_SAVED', 'saathi', v_id::text, jsonb_build_object('ask', q[1], 'answer', a));
  return v_id;
end $$;
create or replace function public.saathi_qa_delete(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public._tw_admin();
  delete from public.saathi_qa where id = p_id and school_id = public.current_school_id();
  if not found then raise exception 'Question not found'; end if;
  perform public._audit('SAATHI_ANSWER_DELETED', 'saathi', p_id::text, '{}'::jsonb);
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.saathi_home()', 'public.saathi_add(text)', 'public.saathi_new_key(bigint)', 'public.saathi_save(bigint, jsonb)', 'public.saathi_job(bigint, text, text, integer, boolean)',
                           'public.saathi_job_get(bigint)', 'public.saathi_job_cancel(bigint)', 'public.saathi_qa_save(bigint, text[], text, boolean)', 'public.saathi_qa_delete(bigint)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
-- saathi_device and _saathi_teachers stay owned by postgres: the machine has no login, the school comes from its code.
notify pgrst, 'reload schema';
