-- =====================================================================
--  46  TEACHER FINGERPRINT ATTENDANCE + SALARY  (admin only)
--  A fingerprint machine (ESP + R307 sensor) in the school sends every
--  teacher's scan here. The fingerprints themselves stay inside the
--  machine; SHSP keeps only "finger number 7 on machine 1 = this teacher".
--
--   fp_machines        : machines of the school. Each has its own secret
--                        machine code (only its hash is kept here).
--   fp_fingers         : finger number on a machine -> teacher
--   fp_commands        : "enroll a finger" / "delete a finger" jobs the
--                        admin starts; the machine picks them up
--   staff_punches      : every scan (date + time), as the machine sent it
--   staff_att_fixes    : the admin's corrections for a teacher and a day
--   staff_att_rules    : school time, late, half day, CL, salary rules
--   staff_salaries     : monthly salary of each teacher
--   staff_salary_slips : a month's salary of a teacher (draft / final)
--
--  The machine talks to one function only: fp_device(machine code, ...).
--  It has no database key besides the public one the website also has.
--  Teachers' app does not change. Safe to run again.
-- =====================================================================

create table if not exists public.fp_machines (
  id            bigint generated always as identity primary key,
  school_id     uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  name          text not null check (char_length(btrim(name)) between 2 and 40),
  key_hash      text not null unique,
  key_hint      text,
  is_active     boolean not null default true,
  last_seen_at  timestamptz,
  info          jsonb not null default '{}'::jsonb,
  created_by    text,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now()
);

create table if not exists public.fp_fingers (
  id           bigint generated always as identity primary key,
  school_id    uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  machine_id   bigint not null references public.fp_machines(id) on delete cascade,
  fp_id        smallint not null check (fp_id between 1 and 1000),
  teacher_id   integer not null references public.teacher_directory(id) on delete cascade,
  finger       text check (finger is null or char_length(finger) <= 30),
  enrolled_by  text,
  enrolled_at  timestamptz not null default now(),
  constraint fp_fingers_slot unique (machine_id, fp_id)
);
create index if not exists fp_fingers_teacher_idx on public.fp_fingers (teacher_id);

create table if not exists public.fp_commands (
  id          bigint generated always as identity primary key,
  school_id   uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  machine_id  bigint not null references public.fp_machines(id) on delete cascade,
  kind        text not null check (kind in ('enroll', 'delete')),
  fp_id       smallint not null check (fp_id between 1 and 1000),
  teacher_id  integer references public.teacher_directory(id) on delete set null,
  finger      text check (finger is null or char_length(finger) <= 30),
  status      text not null default 'pending' check (status in ('pending', 'working', 'done', 'failed', 'cancelled')),
  message     text check (message is null or char_length(message) <= 200),
  created_by  text,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  done_at     timestamptz
);
create index if not exists fp_commands_machine_idx on public.fp_commands (machine_id, status, id);

create table if not exists public.staff_punches (
  id           bigint generated always as identity primary key,
  school_id    uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  teacher_id   integer references public.teacher_directory(id) on delete set null,
  machine_id   bigint references public.fp_machines(id) on delete set null,
  fp_id        smallint,
  punched_at   timestamptz not null,
  time_ok      boolean not null default true,
  ref          text check (ref is null or char_length(ref) <= 40),
  received_at  timestamptz not null default now(),
  constraint staff_punches_ref unique (machine_id, ref)
);
create index if not exists staff_punches_school_time_idx on public.staff_punches (school_id, punched_at);
create index if not exists staff_punches_teacher_time_idx on public.staff_punches (teacher_id, punched_at);

create table if not exists public.staff_att_fixes (
  id          bigint generated always as identity primary key,
  school_id   uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  teacher_id  integer not null references public.teacher_directory(id) on delete cascade,
  date        date not null,
  status      text check (status is null or status in ('full', 'half', 'absent', 'leave', 'off')),
  in_time     time,
  out_time    time,
  note        text check (note is null or char_length(note) <= 300),
  updated_by  text,
  updated_at  timestamptz not null default now(),
  constraint staff_att_fixes_key unique (teacher_id, date)
);

create table if not exists public.staff_att_rules (
  school_id   uuid primary key default public.current_school_id() references public.schools(id) on delete cascade,
  rules       jsonb not null default '{}'::jsonb,
  updated_by  text,
  updated_at  timestamptz not null default now()
);

create table if not exists public.staff_salaries (
  id          bigint generated always as identity primary key,
  school_id   uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  teacher_id  integer not null references public.teacher_directory(id) on delete cascade,
  monthly     numeric(10,2) not null check (monthly >= 0 and monthly <= 10000000),
  updated_by  text,
  updated_at  timestamptz not null default now(),
  constraint staff_salaries_key unique (teacher_id)
);

create table if not exists public.staff_salary_slips (
  id            bigint generated always as identity primary key,
  school_id     uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  teacher_id    integer not null references public.teacher_directory(id) on delete cascade,
  month         date not null check (extract(day from month) = 1),
  data          jsonb not null default '{}'::jsonb,
  other_cut     numeric(10,2) not null default 0 check (other_cut >= 0 and other_cut <= 10000000),
  cut_note      text check (cut_note is null or char_length(cut_note) <= 200),
  extra         numeric(10,2) not null default 0 check (extra >= 0 and extra <= 10000000),
  extra_note    text check (extra_note is null or char_length(extra_note) <= 200),
  status        text not null default 'draft' check (status in ('draft', 'final')),
  slip_no       text,
  finalized_by  text,
  finalized_at  timestamptz,
  updated_by    text,
  updated_at    timestamptz not null default now(),
  constraint staff_salary_slips_key unique (teacher_id, month)
);

do $$
declare t text;
begin
  foreach t in array array['fp_machines', 'fp_fingers', 'fp_commands', 'staff_punches', 'staff_att_fixes',
                           'staff_att_rules', 'staff_salaries', 'staff_salary_slips'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, public', t);
    execute format('revoke insert, update, delete on public.%I from authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to tenant_fn', t);
    execute format('drop trigger if exists a0_tenant_fill on public.%I', t);
    execute format('create trigger a0_tenant_fill before insert on public.%I for each row execute function public._tenant_fill()', t);
    execute format('drop trigger if exists a0_tenant_lock on public.%I', t);
    execute format('create trigger a0_tenant_lock before update of school_id on public.%I for each row execute function public._tenant_lock()', t);
    execute format('drop policy if exists tenant_fn_all on public.%I', t);
    execute format('create policy tenant_fn_all on public.%I for all to tenant_fn
                      using (school_id = (select public.current_school_id()))
                      with check (school_id = (select public.current_school_id()))', t);
    -- only the admin reads these (salary too); teachers share one login, so never them
    execute format('drop policy if exists admin_select on public.%I', t);
    execute format('create policy admin_select on public.%I for select to authenticated
                      using (public.my_role() = ''admin'' and school_id = (select public.current_school_id()))', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
--  RULES (defaults below; the admin changes them in Settings)
-- ---------------------------------------------------------------------
create or replace function public._staff_rules(p_school uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'start', '09:00', 'late_after', '09:10', 'end', '15:00',
    'half_in_after', '11:00', 'half_out_before', '14:30',
    'min_gap', 5, 'weekly_off', jsonb_build_array(0),
    'cl_per_month', 1, 'late_cut', false, 'late_per_half', 3,
    'month_days', 30, 'count_from', null)
  || coalesce((select rules from public.staff_att_rules where school_id = p_school), '{}'::jsonb)
$$;
revoke all on function public._staff_rules(uuid) from public, anon, authenticated;
grant execute on function public._staff_rules(uuid) to tenant_fn;

-- ---------------------------------------------------------------------
--  ONE ROW PER TEACHER AND DAY: IN, OUT and the status
--   status: full | half | absent | leave | off | in (in school now)
--           | not_in (not come yet today) | out_missing | future | none (not counted)
--   The day's first scan is IN, the last scan is OUT (scans closer than
--   min_gap minutes to IN are the same scan). A teacher counts from the
--   day of the first enrolled finger (or the rules' "count from" date).
-- ---------------------------------------------------------------------
create or replace function public._staff_days(p_school uuid, p_from date, p_to date)
returns table (teacher_id integer, d date, in_t time, out_t time, scans integer, status text, late boolean,
               fixed boolean, note text, time_warn boolean)
language plpgsql stable security definer set search_path = public as $$
declare r jsonb := public._staff_rules(p_school);
        v_now timestamp := now() at time zone 'Asia/Kolkata';
        v_today date := (now() at time zone 'Asia/Kolkata')::date;
        v_gap interval := make_interval(mins => greatest(0, least(120, coalesce((r->>'min_gap')::int, 5))));
        v_start time := coalesce(nullif(r->>'start', '')::time, '09:00');
        v_late time := coalesce(nullif(r->>'late_after', '')::time, '09:10');
        v_end time := coalesce(nullif(r->>'end', '')::time, '15:00');
        v_half_in time := nullif(r->>'half_in_after', '')::time;
        v_half_out time := nullif(r->>'half_out_before', '')::time;
        v_from_rule date := nullif(r->>'count_from', '')::date;
        v_off int[] := coalesce((select array_agg(x::int) from jsonb_array_elements_text(coalesce(r->'weekly_off', '[0]'::jsonb)) x), '{0}');
begin
  if p_to < p_from or p_to - p_from > 400 then raise exception 'Date range is not valid'; end if;
  return query
  with tch as (
    select td.id,
           (select min((f.enrolled_at at time zone 'Asia/Kolkata')::date) from public.fp_fingers f where f.teacher_id = td.id) as enr,
           (select min((sp.punched_at at time zone 'Asia/Kolkata')::date) from public.staff_punches sp where sp.teacher_id = td.id) as fp1
      from public.teacher_directory td
     where td.school_id = p_school
       and (td.is_active or exists (select 1 from public.staff_punches sp where sp.teacher_id = td.id
                                     and sp.punched_at >= (p_from::timestamp at time zone 'Asia/Kolkata')
                                     and sp.punched_at < ((p_to + 1)::timestamp at time zone 'Asia/Kolkata')))
  ), days as (
    select g::date as d from generate_series(p_from, p_to, interval '1 day') g
  ), pun as (
    select sp.teacher_id as tid, (sp.punched_at at time zone 'Asia/Kolkata')::date as d,
           min(sp.punched_at at time zone 'Asia/Kolkata') as t1, max(sp.punched_at at time zone 'Asia/Kolkata') as t2,
           count(*)::int as n, bool_or(not sp.time_ok) as warn
      from public.staff_punches sp
     where sp.school_id = p_school and sp.teacher_id is not null
       and sp.punched_at >= (p_from::timestamp at time zone 'Asia/Kolkata')
       and sp.punched_at < ((p_to + 1)::timestamp at time zone 'Asia/Kolkata')
     group by 1, 2
  ), base as (
    select t.id as tid, dd.d,
           case when coalesce(t.enr, t.fp1) is null then null else greatest(coalesce(v_from_rule, '-infinity'::date), coalesce(t.enr, t.fp1)) end as cfrom,
           (extract(dow from dd.d)::int = any (v_off)
             or exists (select 1 from public.attendance_holidays h where h.school_id = p_school and h.date = dd.d)) as is_off,
           p.n, p.warn,
           coalesce(fx.in_time, p.t1::time) as i,
           coalesce(fx.out_time, case when p.n >= 2 and p.t2 - p.t1 >= v_gap then p.t2::time end) as o,
           fx.status as fst, fx.note as fnote, (fx.id is not null) as has_fix
      from tch t cross join days dd
      left join pun p on p.tid = t.id and p.d = dd.d
      left join public.staff_att_fixes fx on fx.teacher_id = t.id and fx.date = dd.d
  ), st as (
    select b.*,
      case
        when b.fst is not null then b.fst
        when b.d > v_today then 'future'
        when b.cfrom is null or b.d < b.cfrom then 'none'
        when b.is_off then 'off'
        when b.i is null then case when b.d = v_today and v_now::time < v_end then 'not_in' else 'absent' end
        when v_half_in is not null and b.i > v_half_in then 'half'
        when b.o is null then case when b.d = v_today and v_now::time < v_end + interval '60 minutes' then 'in' else 'out_missing' end
        when v_half_out is not null and b.o < v_half_out then 'half'
        else 'full'
      end as s
      from base b
  )
  select st.tid, st.d, st.i, st.o, coalesce(st.n, 0), st.s,
         (st.s in ('full', 'in', 'out_missing') and st.i is not null and st.i > v_late),
         st.has_fix, st.fnote, coalesce(st.warn, false)
    from st
   order by st.tid, st.d;
end $$;
revoke all on function public._staff_days(uuid, date, date) from public, anon, authenticated;
grant execute on function public._staff_days(uuid, date, date) to tenant_fn;

-- ---------------------------------------------------------------------
--  THE MACHINE'S ONLY DOOR
--  fp_device(machine code, action, data)
--   "hello" : name list for the LCD (finger number -> teacher), time, rules
--   "ping"  : alive; returns the next job (enroll / delete) if any
--   "punch" : {scans: [{ref, fp, t}]}  t = unix seconds (UTC), null = machine
--             did not know the time (then the time it reaches here is used
--             and the admin sees a warning)
--   "cmd"   : {id, status: working|done|failed, msg}  progress of a job
--  Every answer has "cmd" (next job or null) and "list" (version of the
--  name list, so the machine asks "hello" again only when it changed).
-- ---------------------------------------------------------------------
create or replace function public._fp_key_hash(p_key text)
returns text language sql immutable set search_path = public as $$
  select encode(sha256(convert_to(upper(regexp_replace(coalesce(p_key, ''), '[^A-Za-z0-9]', '', 'g')), 'UTF8')), 'hex')
$$;
revoke all on function public._fp_key_hash(text) from public, anon, authenticated;
grant execute on function public._fp_key_hash(text) to tenant_fn;

create or replace function public.fp_device(p_key text, p_action text, p_data jsonb default '{}'::jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m public.fp_machines; c public.fp_commands; r jsonb; v_list text; v_names jsonb; v_cmd jsonb;
        s jsonb; v_t timestamptz; v_ok boolean; v_tid integer; v_saved jsonb := '[]'::jsonb; v_n int := 0;
        v_now timestamptz := now();
begin
  if p_key is null or char_length(p_key) > 60 or p_action is null or char_length(p_action) > 10 then
    raise exception 'Bad request';
  end if;
  select * into m from public.fp_machines where key_hash = public._fp_key_hash(p_key);
  if m.id is null then raise exception 'Machine code not valid' using errcode = '28000'; end if;
  if not m.is_active then raise exception 'Machine is turned off in SHSP' using errcode = '28000'; end if;
  if not exists (select 1 from public.schools sc where sc.id = m.school_id and sc.status = 'active') then
    raise exception 'School is not active' using errcode = '28000';
  end if;
  if p_data is null or jsonb_typeof(p_data) <> 'object' or pg_column_size(p_data) > 60000 then p_data := '{}'::jsonb; end if;

  update public.fp_machines set last_seen_at = v_now,
         info = case when p_data ? 'info' and jsonb_typeof(p_data->'info') = 'object' and pg_column_size(p_data->'info') < 2000
                     then p_data->'info' || jsonb_build_object('ip_seen', v_now) else info end
   where id = m.id;

  -- jobs nobody finished in 10 minutes are given up
  update public.fp_commands set status = 'failed', message = 'Machine did not finish in 10 minutes', updated_at = v_now, done_at = v_now
   where machine_id = m.id and status in ('pending', 'working') and created_at < v_now - interval '10 minutes';

  if p_action = 'punch' then
    for s in select * from jsonb_array_elements(case when jsonb_typeof(p_data->'scans') = 'array' then p_data->'scans' else '[]'::jsonb end) loop
      v_n := v_n + 1;
      exit when v_n > 200;
      v_ok := true; v_t := null;
      begin v_t := to_timestamp((s->>'t')::double precision); exception when others then v_t := null; end;
      if v_t is null or v_t < v_now - interval '40 days' or v_t > v_now + interval '10 minutes' then v_t := v_now; v_ok := false; end if;
      select f.teacher_id into v_tid from public.fp_fingers f
       where f.machine_id = m.id and f.fp_id = nullif(s->>'fp', '')::int;
      begin
        insert into public.staff_punches (school_id, teacher_id, machine_id, fp_id, punched_at, time_ok, ref)
        values (m.school_id, v_tid, m.id, nullif(s->>'fp', '')::int, v_t, v_ok, left(nullif(s->>'ref', ''), 40))
        on conflict (machine_id, ref) do nothing;
      exception when others then null;
      end;
      v_saved := v_saved || to_jsonb(coalesce(s->>'ref', ''));
      v_tid := null;
    end loop;
  elsif p_action = 'cmd' then
    select * into c from public.fp_commands where id = nullif(p_data->>'id', '')::bigint and machine_id = m.id;
    if c.id is not null and c.status in ('pending', 'working') then
      if p_data->>'status' = 'working' then
        update public.fp_commands set status = 'working', message = left(p_data->>'msg', 200), updated_at = v_now where id = c.id;
      elsif p_data->>'status' = 'done' then
        update public.fp_commands set status = 'done', message = left(coalesce(p_data->>'msg', 'Done'), 200), updated_at = v_now, done_at = v_now where id = c.id;
        if c.kind = 'enroll' and c.teacher_id is not null then
          delete from public.fp_fingers where machine_id = m.id and fp_id = c.fp_id;
          insert into public.fp_fingers (school_id, machine_id, fp_id, teacher_id, finger, enrolled_by)
          values (m.school_id, m.id, c.fp_id, c.teacher_id, c.finger, c.created_by);
        elsif c.kind = 'delete' then
          delete from public.fp_fingers where machine_id = m.id and fp_id = c.fp_id;
        end if;
      elsif p_data->>'status' = 'failed' then
        update public.fp_commands set status = 'failed', message = left(coalesce(p_data->>'msg', 'Failed on the machine'), 200),
               updated_at = v_now, done_at = v_now where id = c.id;
      end if;
    end if;
  elsif p_action not in ('hello', 'ping') then
    raise exception 'Unknown action';
  end if;

  -- version of the name list, and the list itself on "hello"
  select coalesce(jsonb_agg(jsonb_build_array(f.fp_id, left(td.name, 16)) order by f.fp_id), '[]'::jsonb) into v_names
    from public.fp_fingers f join public.teacher_directory td on td.id = f.teacher_id
   where f.machine_id = m.id;
  v_list := left(md5(v_names::text), 8);

  select * into c from public.fp_commands where machine_id = m.id and status in ('pending', 'working') order by id limit 1;
  v_cmd := case when c.id is null then null else
             jsonb_build_object('id', c.id, 'kind', c.kind, 'fp', c.fp_id,
                                'name', left(coalesce((select name from public.teacher_directory where id = c.teacher_id), ''), 16)) end;
  r := jsonb_build_object('ok', true, 'now', floor(extract(epoch from v_now))::bigint, 'cmd', v_cmd, 'list', v_list);
  if p_action = 'hello' then
    r := r || jsonb_build_object('names', v_names, 'machine', m.name,
      'gap', coalesce((select (ru.rules->>'min_gap')::int from public.staff_att_rules ru where ru.school_id = m.school_id), 5),
      'school', left(coalesce((select st.school_name from public.school_settings st where st.school_id = m.school_id limit 1),
                              (select sc.name from public.schools sc where sc.id = m.school_id)), 40));
  elsif p_action = 'punch' then
    r := r || jsonb_build_object('saved', v_saved);
  end if;
  return r;
end $$;
revoke all on function public.fp_device(text, text, jsonb) from public;
grant execute on function public.fp_device(text, text, jsonb) to anon, authenticated;

-- ---------------------------------------------------------------------
--  ADMIN: machines
-- ---------------------------------------------------------------------
create or replace function public._fp_new_key()
returns text language sql volatile set search_path = public as $$
  -- 20 hex letters (80 random bits), shown as ABCD-EF12-...
  select upper(substr(x, 1, 4) || '-' || substr(x, 5, 4) || '-' || substr(x, 9, 4) || '-' || substr(x, 13, 4) || '-' || substr(x, 17, 4))
    from (select md5(gen_random_uuid()::text || gen_random_uuid()::text || clock_timestamp()::text) as x) k
$$;
revoke all on function public._fp_new_key() from public, anon, authenticated;
grant execute on function public._fp_new_key() to tenant_fn;

create or replace function public.fp_machines_list()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public._tw_admin();
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', m.id, 'name', m.name, 'key_hint', m.key_hint, 'is_active', m.is_active, 'last_seen_at', m.last_seen_at,
      'info', m.info, 'created_at', m.created_at,
      'fingers', (select count(*) from public.fp_fingers f where f.machine_id = m.id),
      'scans_today', (select count(*) from public.staff_punches sp where sp.machine_id = m.id
                       and sp.punched_at >= (((now() at time zone 'Asia/Kolkata')::date)::timestamp at time zone 'Asia/Kolkata')))
      order by m.id) from public.fp_machines m where m.school_id = public.current_school_id()), '[]'::jsonb);
end $$;

create or replace function public.fp_machine_add(p_name text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.profiles; k text; m public.fp_machines;
begin
  v := public._tw_admin();
  if char_length(btrim(coalesce(p_name, ''))) < 2 then raise exception 'Please give the machine a name'; end if;
  if (select count(*) from public.fp_machines where school_id = public.current_school_id()) >= 10 then
    raise exception 'A school can have 10 machines at most';
  end if;
  k := public._fp_new_key();
  insert into public.fp_machines (name, key_hash, key_hint, created_by)
  values (left(btrim(p_name), 40), public._fp_key_hash(k), right(k, 4), v.full_name) returning * into m;
  perform public._audit('FP_MACHINE_ADDED', 'fp_machine', m.id::text, jsonb_build_object('name', m.name));
  return jsonb_build_object('id', m.id, 'name', m.name, 'key', k);
end $$;

create or replace function public.fp_machine_save(p_id bigint, p_name text, p_active boolean)
returns void language plpgsql security definer set search_path = public as $$
declare v public.profiles;
begin
  v := public._tw_admin();
  if char_length(btrim(coalesce(p_name, ''))) < 2 then raise exception 'Please give the machine a name'; end if;
  update public.fp_machines set name = left(btrim(p_name), 40), is_active = coalesce(p_active, is_active), updated_at = now()
   where id = p_id and school_id = public.current_school_id();
  if not found then raise exception 'Machine not found'; end if;
  perform public._audit(case when coalesce(p_active, true) then 'FP_MACHINE_SAVED' else 'FP_MACHINE_TURNED_OFF' end, 'fp_machine', p_id::text,
                        jsonb_build_object('name', p_name, 'active', p_active));
end $$;

create or replace function public.fp_machine_new_key(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.profiles; k text := public._fp_new_key();
begin
  v := public._tw_admin();
  update public.fp_machines set key_hash = public._fp_key_hash(k), key_hint = right(k, 4), updated_at = now()
   where id = p_id and school_id = public.current_school_id();
  if not found then raise exception 'Machine not found'; end if;
  perform public._audit('FP_MACHINE_NEW_CODE', 'fp_machine', p_id::text, '{}'::jsonb);
  return jsonb_build_object('id', p_id, 'key', k);
end $$;

create or replace function public.fp_machine_delete(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
declare v public.profiles; n text;
begin
  v := public._tw_admin();
  delete from public.fp_machines where id = p_id and school_id = public.current_school_id() returning name into n;
  if n is null then raise exception 'Machine not found'; end if;
  perform public._audit('FP_MACHINE_DELETED', 'fp_machine', p_id::text, jsonb_build_object('name', n));
end $$;

-- ---------------------------------------------------------------------
--  ADMIN: rules
-- ---------------------------------------------------------------------
create or replace function public.staff_rules_get()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public._tw_admin();
  return public._staff_rules(public.current_school_id());
end $$;

create or replace function public.staff_rules_save(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.profiles; r jsonb := '{}'::jsonb; k text; t time; i int;
begin
  v := public._tw_admin();
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'Bad rules'; end if;
  foreach k in array array['start', 'late_after', 'end', 'half_in_after', 'half_out_before'] loop
    if p ? k then
      if nullif(btrim(coalesce(p->>k, '')), '') is null then
        if k in ('half_in_after', 'half_out_before') then r := r || jsonb_build_object(k, ''); continue; end if;
        raise exception 'Please fill every time';
      end if;
      begin t := (p->>k)::time; exception when others then raise exception 'Time is not valid: %', p->>k; end;
      r := r || jsonb_build_object(k, to_char(t, 'HH24:MI'));
    end if;
  end loop;
  if (r ? 'start') and (r ? 'end') and (r->>'end')::time <= (r->>'start')::time then
    raise exception 'School end time must be after the start time';
  end if;
  if p ? 'min_gap' then i := (p->>'min_gap')::int; if i < 0 or i > 120 then raise exception 'Repeat-scan gap is 0 to 120 minutes'; end if; r := r || jsonb_build_object('min_gap', i); end if;
  if p ? 'cl_per_month' then
    if (p->>'cl_per_month')::numeric < 0 or (p->>'cl_per_month')::numeric > 10 then raise exception 'Free leaves are 0 to 10 a month'; end if;
    r := r || jsonb_build_object('cl_per_month', (p->>'cl_per_month')::numeric);
  end if;
  if p ? 'late_cut' then r := r || jsonb_build_object('late_cut', coalesce((p->>'late_cut')::boolean, false)); end if;
  if p ? 'late_per_half' then i := (p->>'late_per_half')::int; if i < 1 or i > 31 then raise exception 'Late count is 1 to 31'; end if; r := r || jsonb_build_object('late_per_half', i); end if;
  if p ? 'month_days' then i := (p->>'month_days')::int; if i not in (0, 26, 30, 31) then raise exception 'Days in a month: 30, 26, 31 or the real days'; end if; r := r || jsonb_build_object('month_days', i); end if;
  if p ? 'weekly_off' then
    if jsonb_typeof(p->'weekly_off') <> 'array' or exists (select 1 from jsonb_array_elements_text(p->'weekly_off') x where x !~ '^[0-6]$') then
      raise exception 'Weekly off is not valid';
    end if;
    r := r || jsonb_build_object('weekly_off', p->'weekly_off');
  end if;
  if p ? 'count_from' then
    if nullif(p->>'count_from', '') is null then r := r || jsonb_build_object('count_from', null);
    else r := r || jsonb_build_object('count_from', ((p->>'count_from')::date)::text); end if;
  end if;
  insert into public.staff_att_rules (rules, updated_by) values (r, v.full_name)
  on conflict (school_id) do update set rules = public.staff_att_rules.rules || excluded.rules, updated_by = excluded.updated_by, updated_at = now();
  perform public._audit('STAFF_ATT_RULES_SAVED', 'staff_attendance', null, r);
  return public._staff_rules(public.current_school_id());
end $$;

-- ---------------------------------------------------------------------
--  ADMIN: fingers (enroll / remove)
-- ---------------------------------------------------------------------
create or replace function public.fp_teachers()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public._tw_admin();
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', td.id, 'name', td.name, 'subject', td.subject, 'is_active', td.is_active,
      'salary', (select s.monthly from public.staff_salaries s where s.teacher_id = td.id),
      'fingers', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'machine_id', f.machine_id, 'machine', m.name,
                                                               'fp_id', f.fp_id, 'finger', f.finger, 'enrolled_at', f.enrolled_at) order by f.enrolled_at)
                             from public.fp_fingers f join public.fp_machines m on m.id = f.machine_id where f.teacher_id = td.id), '[]'::jsonb))
      order by td.name)
    from public.teacher_directory td
   where td.school_id = public.current_school_id()
     and (td.is_active or exists (select 1 from public.fp_fingers f where f.teacher_id = td.id))), '[]'::jsonb);
end $$;

create or replace function public.fp_enroll(p_machine bigint, p_teacher integer, p_finger text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.profiles; m public.fp_machines; c public.fp_commands; n text; slot int;
begin
  v := public._tw_admin();
  select * into m from public.fp_machines where id = p_machine and school_id = public.current_school_id();
  if m.id is null then raise exception 'Machine not found'; end if;
  if not m.is_active then raise exception 'This machine is turned off. Turn it on first.'; end if;
  select name into n from public.teacher_directory where id = p_teacher and school_id = public.current_school_id();
  if n is null then raise exception 'Teacher not found'; end if;
  update public.fp_commands set status = 'failed', message = 'Machine did not finish in 10 minutes', updated_at = now(), done_at = now()
   where machine_id = m.id and status in ('pending', 'working') and created_at < now() - interval '10 minutes';
  if exists (select 1 from public.fp_commands where machine_id = m.id and status in ('pending', 'working')) then
    raise exception 'The machine is busy with another finger. Wait for it to finish or cancel it.';
  end if;
  if (select count(*) from public.fp_fingers where teacher_id = p_teacher) >= 4 then
    raise exception '% already has 4 fingers saved. Remove one first.', n;
  end if;
  select min(g) into slot from generate_series(1, 1000) g
   where not exists (select 1 from public.fp_fingers f where f.machine_id = m.id and f.fp_id = g);
  if slot is null then raise exception 'The machine is full (1000 fingers)'; end if;
  insert into public.fp_commands (machine_id, kind, fp_id, teacher_id, finger, created_by)
  values (m.id, 'enroll', slot, p_teacher, nullif(left(btrim(coalesce(p_finger, '')), 30), ''), v.full_name) returning * into c;
  perform public._audit('FP_ENROLL_STARTED', 'teacher', n, jsonb_build_object('machine', m.name, 'fp_id', slot, 'finger', p_finger));
  return jsonb_build_object('id', c.id, 'status', c.status, 'fp_id', c.fp_id, 'machine', m.name, 'teacher', n,
                            'online', m.last_seen_at > now() - interval '1 minute');
end $$;

create or replace function public.fp_command_get(p_id bigint)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare c public.fp_commands; m public.fp_machines;
begin
  perform public._tw_admin();
  select * into c from public.fp_commands where id = p_id and school_id = public.current_school_id();
  if c.id is null then raise exception 'Not found'; end if;
  select * into m from public.fp_machines where id = c.machine_id;
  return jsonb_build_object('id', c.id, 'kind', c.kind, 'status', c.status, 'message', c.message, 'fp_id', c.fp_id,
                            'machine', m.name, 'online', m.last_seen_at > now() - interval '1 minute', 'last_seen_at', m.last_seen_at);
end $$;

create or replace function public.fp_command_cancel(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public._tw_admin();
  update public.fp_commands set status = 'cancelled', message = 'Cancelled in SHSP', updated_at = now(), done_at = now()
   where id = p_id and school_id = public.current_school_id() and status in ('pending', 'working');
end $$;

-- remove a finger: SHSP forgets it now; the machine is told to delete it too
create or replace function public.fp_finger_remove(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
declare v public.profiles; f public.fp_fingers; n text;
begin
  v := public._tw_admin();
  delete from public.fp_fingers where id = p_id and school_id = public.current_school_id() returning * into f;
  if f.id is null then raise exception 'Finger not found'; end if;
  insert into public.fp_commands (machine_id, kind, fp_id, teacher_id, created_by) values (f.machine_id, 'delete', f.fp_id, f.teacher_id, v.full_name);
  select name into n from public.teacher_directory where id = f.teacher_id;
  perform public._audit('FP_FINGER_REMOVED', 'teacher', n, jsonb_build_object('fp_id', f.fp_id, 'finger', f.finger));
end $$;

-- ---------------------------------------------------------------------
--  ADMIN: attendance
-- ---------------------------------------------------------------------
create or replace function public.staff_att_day(p_date date default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_sch uuid; v_d date := coalesce(p_date, (now() at time zone 'Asia/Kolkata')::date);
begin
  perform public._tw_admin();
  v_sch := public.current_school_id();
  return jsonb_build_object(
    'date', v_d, 'now', now(), 'rules', public._staff_rules(v_sch),
    'machines_online', (select count(*) from public.fp_machines m where m.school_id = v_sch and m.is_active and m.last_seen_at > now() - interval '2 minutes'),
    'machines', (select count(*) from public.fp_machines m where m.school_id = v_sch),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'teacher_id', x.teacher_id, 'name', td.name, 'subject', td.subject,
        'in', to_char(x.in_t, 'HH24:MI'), 'out', to_char(x.out_t, 'HH24:MI'), 'scans', x.scans, 'status', x.status,
        'late', x.late, 'fixed', x.fixed, 'note', x.note, 'time_warn', x.time_warn,
        'fingers', (select count(*) from public.fp_fingers f where f.teacher_id = x.teacher_id),
        'punches', coalesce((select jsonb_agg(jsonb_build_object('t', to_char(sp.punched_at at time zone 'Asia/Kolkata', 'HH24:MI:SS'),
                                                                  'machine', m.name, 'time_ok', sp.time_ok) order by sp.punched_at)
                               from public.staff_punches sp left join public.fp_machines m on m.id = sp.machine_id
                              where sp.teacher_id = x.teacher_id
                                and sp.punched_at >= (v_d::timestamp at time zone 'Asia/Kolkata')
                                and sp.punched_at < ((v_d + 1)::timestamp at time zone 'Asia/Kolkata')), '[]'::jsonb))
        order by td.name)
      from public._staff_days(v_sch, v_d, v_d) x join public.teacher_directory td on td.id = x.teacher_id), '[]'::jsonb),
    'unknown', (select count(*) from public.staff_punches sp where sp.school_id = v_sch and sp.teacher_id is null
                  and sp.punched_at >= (v_d::timestamp at time zone 'Asia/Kolkata')
                  and sp.punched_at < ((v_d + 1)::timestamp at time zone 'Asia/Kolkata')));
end $$;

create or replace function public.staff_att_range(p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_sch uuid;
begin
  perform public._tw_admin();
  v_sch := public.current_school_id();
  return jsonb_build_object('from', p_from, 'to', p_to, 'rules', public._staff_rules(v_sch),
    'teachers', coalesce((select jsonb_agg(jsonb_build_object('id', td.id, 'name', td.name, 'subject', td.subject) order by td.name)
                            from public.teacher_directory td
                           where td.id in (select distinct teacher_id from public._staff_days(v_sch, p_from, p_to))), '[]'::jsonb),
    'cells', coalesce((select jsonb_agg(jsonb_build_array(x.teacher_id, x.d, x.status, x.late, to_char(x.in_t, 'HH24:MI'),
                                                          to_char(x.out_t, 'HH24:MI'), x.fixed))
                         from public._staff_days(v_sch, p_from, p_to) x), '[]'::jsonb),
    'holidays', coalesce((select jsonb_agg(jsonb_build_object('date', h.date, 'name', h.name) order by h.date)
                            from public.attendance_holidays h where h.school_id = v_sch and h.date between p_from and p_to), '[]'::jsonb));
end $$;

-- the admin's correction for one teacher and day. p = { status?, in?, out?, note? }  (all empty = remove the correction)
create or replace function public.staff_att_fix_save(p_teacher integer, p_date date, p jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare v public.profiles; n text; v_st text; v_in time; v_out time; v_note text;
begin
  v := public._tw_admin();
  select name into n from public.teacher_directory where id = p_teacher and school_id = public.current_school_id();
  if n is null then raise exception 'Teacher not found'; end if;
  if p_date is null or p_date > (now() at time zone 'Asia/Kolkata')::date then raise exception 'Date is not valid'; end if;
  if exists (select 1 from public.staff_salary_slips s where s.teacher_id = p_teacher and s.month = date_trunc('month', p_date)::date and s.status = 'final') then
    raise exception 'The salary of % for this month is final. Reopen it first.', n;
  end if;
  v_st := nullif(p->>'status', '');
  if v_st is not null and v_st not in ('full', 'half', 'absent', 'leave', 'off') then raise exception 'Status is not valid'; end if;
  begin v_in := nullif(p->>'in', '')::time; v_out := nullif(p->>'out', '')::time;
  exception when others then raise exception 'Time is not valid'; end;
  if v_in is not null and v_out is not null and v_out <= v_in then raise exception 'OUT time must be after IN time'; end if;
  v_note := nullif(left(btrim(coalesce(p->>'note', '')), 300), '');
  if v_st is null and v_in is null and v_out is null and v_note is null then
    delete from public.staff_att_fixes where teacher_id = p_teacher and date = p_date;
    perform public._audit('STAFF_ATT_FIX_REMOVED', 'teacher', n, jsonb_build_object('date', p_date));
    return;
  end if;
  insert into public.staff_att_fixes (teacher_id, date, status, in_time, out_time, note, updated_by)
  values (p_teacher, p_date, v_st, v_in, v_out, v_note, v.full_name)
  on conflict (teacher_id, date) do update set status = excluded.status, in_time = excluded.in_time, out_time = excluded.out_time,
     note = excluded.note, updated_by = excluded.updated_by, updated_at = now();
  perform public._audit('STAFF_ATT_FIXED', 'teacher', n, jsonb_build_object('date', p_date, 'status', v_st, 'in', v_in, 'out', v_out, 'note', v_note));
end $$;

-- ---------------------------------------------------------------------
--  ADMIN: salary
-- ---------------------------------------------------------------------
create or replace function public.staff_salary_set(p_teacher integer, p_amount numeric)
returns void language plpgsql security definer set search_path = public as $$
declare v public.profiles; n text;
begin
  v := public._tw_admin();
  select name into n from public.teacher_directory where id = p_teacher and school_id = public.current_school_id();
  if n is null then raise exception 'Teacher not found'; end if;
  if p_amount is null then
    delete from public.staff_salaries where teacher_id = p_teacher;
  else
    if p_amount < 0 or p_amount > 10000000 then raise exception 'Salary is not valid'; end if;
    insert into public.staff_salaries (teacher_id, monthly, updated_by) values (p_teacher, round(p_amount, 2), v.full_name)
    on conflict (teacher_id) do update set monthly = excluded.monthly, updated_by = excluded.updated_by, updated_at = now();
  end if;
  perform public._audit('STAFF_SALARY_SET', 'teacher', n, jsonb_build_object('monthly', p_amount));
end $$;

-- the month's numbers for every teacher (worked out now; a final slip keeps what it had when it was made final)
create or replace function public._staff_salary_calc(p_school uuid, p_month date)
returns table (teacher_id integer, data jsonb)
language plpgsql stable security definer set search_path = public as $$
declare r jsonb := public._staff_rules(p_school); m1 date := date_trunc('month', p_month)::date;
        m2 date := (date_trunc('month', p_month) + interval '1 month - 1 day')::date;
        v_md int := coalesce((r->>'month_days')::int, 30); v_cl numeric := coalesce((r->>'cl_per_month')::numeric, 1);
        v_lc boolean := coalesce((r->>'late_cut')::boolean, false); v_lp int := greatest(1, coalesce((r->>'late_per_half')::int, 3));
begin
  if v_md = 0 then v_md := m2 - m1 + 1; end if;
  return query
  with d as (select * from public._staff_days(p_school, m1, m2)),
  agg as (
    select d.teacher_id as tid,
      count(*) filter (where d.status = 'full')::int as full_days,
      count(*) filter (where d.status = 'in')::int as in_days,
      count(*) filter (where d.status = 'out_missing')::int as out_missing,
      count(*) filter (where d.status = 'half')::int as half_days,
      count(*) filter (where d.status = 'absent')::int as absent,
      count(*) filter (where d.status = 'leave')::int as leave,
      count(*) filter (where d.status = 'off')::int as off_days,
      count(*) filter (where d.status in ('none', 'future', 'not_in'))::int as not_counted,
      count(*) filter (where d.late)::int as late
      from d group by d.teacher_id
  )
  select a.tid, jsonb_build_object(
      'monthly', s.monthly, 'month_days', v_md, 'per_day', round(s.monthly / v_md, 2),
      'full', a.full_days + a.in_days, 'out_missing', a.out_missing, 'half', a.half_days, 'absent', a.absent,
      'leave', a.leave, 'off', a.off_days, 'not_counted', a.not_counted, 'late', a.late,
      'cl_free', least(v_cl, a.absent + a.leave),
      'late_half', case when v_lc then (a.late / v_lp) else 0 end,
      'cut_days', (a.absent + a.leave - least(v_cl, a.absent + a.leave)) + a.half_days * 0.5
                  + case when v_lc then (a.late / v_lp) * 0.5 else 0 end,
      'cut', round(s.monthly / v_md * ((a.absent + a.leave - least(v_cl, a.absent + a.leave)) + a.half_days * 0.5
                  + case when v_lc then (a.late / v_lp) * 0.5 else 0 end), 0),
      'rules', jsonb_build_object('cl_per_month', v_cl, 'late_cut', v_lc, 'late_per_half', v_lp, 'month_days', v_md))
    from agg a join public.staff_salaries s on s.teacher_id = a.tid;
end $$;
revoke all on function public._staff_salary_calc(uuid, date) from public, anon, authenticated;
grant execute on function public._staff_salary_calc(uuid, date) to tenant_fn;

create or replace function public.staff_salary_month(p_month date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_sch uuid; m1 date := date_trunc('month', p_month)::date;
begin
  perform public._tw_admin();
  v_sch := public.current_school_id();
  return jsonb_build_object('month', m1, 'rules', public._staff_rules(v_sch),
    'rows', coalesce((select jsonb_agg(q.rw order by q.rw->>'name') from (
      select jsonb_build_object('teacher_id', td.id, 'name', td.name, 'subject', td.subject,
        'salary', s.monthly,
        'calc', case when sl.status = 'final' then sl.data else c.data end,
        'live', c.data,
        'other_cut', coalesce(sl.other_cut, 0), 'cut_note', sl.cut_note, 'extra', coalesce(sl.extra, 0), 'extra_note', sl.extra_note,
        'status', coalesce(sl.status, 'draft'), 'slip_no', sl.slip_no, 'finalized_by', sl.finalized_by, 'finalized_at', sl.finalized_at) as rw
        from public.staff_salaries s
        join public.teacher_directory td on td.id = s.teacher_id and td.school_id = v_sch
        left join public._staff_salary_calc(v_sch, m1) c on c.teacher_id = s.teacher_id
        left join public.staff_salary_slips sl on sl.teacher_id = s.teacher_id and sl.month = m1
       where td.is_active or sl.id is not null) q), '[]'::jsonb));
end $$;

-- p = { other_cut, cut_note, extra, extra_note }
create or replace function public.staff_salary_adjust(p_teacher integer, p_month date, p jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare v public.profiles; n text; m1 date := date_trunc('month', p_month)::date; oc numeric; ex numeric;
begin
  v := public._tw_admin();
  select name into n from public.teacher_directory where id = p_teacher and school_id = public.current_school_id();
  if n is null then raise exception 'Teacher not found'; end if;
  if exists (select 1 from public.staff_salary_slips where teacher_id = p_teacher and month = m1 and status = 'final') then
    raise exception 'The salary of % for this month is final. Reopen it first.', n;
  end if;
  begin oc := coalesce(nullif(p->>'other_cut', '')::numeric, 0); ex := coalesce(nullif(p->>'extra', '')::numeric, 0);
  exception when others then raise exception 'Amount is not valid'; end;
  if oc < 0 or ex < 0 or oc > 10000000 or ex > 10000000 then raise exception 'Amount is not valid'; end if;
  insert into public.staff_salary_slips (teacher_id, month, other_cut, cut_note, extra, extra_note, updated_by)
  values (p_teacher, m1, round(oc, 2), nullif(left(btrim(coalesce(p->>'cut_note', '')), 200), ''), round(ex, 2),
          nullif(left(btrim(coalesce(p->>'extra_note', '')), 200), ''), v.full_name)
  on conflict (teacher_id, month) do update set other_cut = excluded.other_cut, cut_note = excluded.cut_note,
     extra = excluded.extra, extra_note = excluded.extra_note, updated_by = excluded.updated_by, updated_at = now();
end $$;

-- make the month's salary final for these teachers (null = everyone with a salary)
create or replace function public.staff_salary_finalize(p_month date, p_teachers integer[] default null)
returns integer language plpgsql security definer set search_path = public as $$
declare v public.profiles; v_sch uuid; m1 date := date_trunc('month', p_month)::date; x record; k int := 0; v_no int;
begin
  v := public._tw_admin();
  v_sch := public.current_school_id();
  if m1 > date_trunc('month', now() at time zone 'Asia/Kolkata')::date then raise exception 'This month has not come yet'; end if;
  for x in select c.teacher_id, c.data from public._staff_salary_calc(v_sch, m1) c
            where (p_teachers is null or c.teacher_id = any (p_teachers))
              and not exists (select 1 from public.staff_salary_slips sl where sl.teacher_id = c.teacher_id and sl.month = m1 and sl.status = 'final')
  loop
    select coalesce(max(nullif(substring(slip_no from '(\d+)$'), '')::int), 0) + 1 into v_no
      from public.staff_salary_slips where school_id = v_sch and month = m1 and slip_no is not null;
    insert into public.staff_salary_slips (teacher_id, month, data, status, slip_no, finalized_by, finalized_at, updated_by)
    values (x.teacher_id, m1, x.data, 'final', 'SAL/' || to_char(m1, 'YYYY-MM') || '/' || lpad(v_no::text, 3, '0'), v.full_name, now(), v.full_name)
    on conflict (teacher_id, month) do update set data = excluded.data, status = 'final',
       slip_no = coalesce(public.staff_salary_slips.slip_no, excluded.slip_no),
       finalized_by = excluded.finalized_by, finalized_at = excluded.finalized_at, updated_by = excluded.updated_by, updated_at = now();
    k := k + 1;
  end loop;
  perform public._audit('STAFF_SALARY_FINAL', 'staff_salary', to_char(m1, 'YYYY-MM'), jsonb_build_object('slips', k));
  return k;
end $$;

create or replace function public.staff_salary_reopen(p_teacher integer, p_month date)
returns void language plpgsql security definer set search_path = public as $$
declare v public.profiles; n text; m1 date := date_trunc('month', p_month)::date;
begin
  v := public._tw_admin();
  select name into n from public.teacher_directory where id = p_teacher and school_id = public.current_school_id();
  if n is null then raise exception 'Teacher not found'; end if;
  update public.staff_salary_slips set status = 'draft', updated_by = v.full_name, updated_at = now()
   where teacher_id = p_teacher and month = m1 and status = 'final';
  if not found then raise exception 'This salary is not final'; end if;
  perform public._audit('STAFF_SALARY_REOPENED', 'teacher', n, jsonb_build_object('month', to_char(m1, 'YYYY-MM')));
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.fp_machines_list()', 'public.fp_machine_add(text)', 'public.fp_machine_save(bigint, text, boolean)',
                           'public.fp_machine_new_key(bigint)', 'public.fp_machine_delete(bigint)',
                           'public.staff_rules_get()', 'public.staff_rules_save(jsonb)',
                           'public.fp_teachers()', 'public.fp_enroll(bigint, integer, text)', 'public.fp_command_get(bigint)',
                           'public.fp_command_cancel(bigint)', 'public.fp_finger_remove(bigint)',
                           'public.staff_att_day(date)', 'public.staff_att_range(date, date)', 'public.staff_att_fix_save(integer, date, jsonb)',
                           'public.staff_salary_set(integer, numeric)', 'public.staff_salary_month(date)',
                           'public.staff_salary_adjust(integer, date, jsonb)', 'public.staff_salary_finalize(date, integer[])',
                           'public.staff_salary_reopen(integer, date)']
  loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
alter function public._staff_rules(uuid) owner to tenant_fn;
alter function public._staff_days(uuid, date, date) owner to tenant_fn;
alter function public._staff_salary_calc(uuid, date) owner to tenant_fn;
alter function public._fp_new_key() owner to tenant_fn;
alter function public._fp_key_hash(text) owner to tenant_fn;
-- fp_device stays owned by postgres: the machine has no login, so the function
-- finds the school from the machine code and writes only that school's rows.
