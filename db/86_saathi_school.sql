-- =====================================================================
--  86  SAATHI KNOWS THE SCHOOL
--  _saathi_facts : counts, holidays, exams, who teaches what, today's attendance. No child's name, no fees, no marks.
--  saathi_ai     : the AI server asks here whether a question really comes from a Saathi machine, and counts
--                  the questions of the day. What it gives back for the AI holds no person's name at all.
-- =====================================================================
alter table public.saathi_machines add column if not exists ai_day date;
alter table public.saathi_machines add column if not exists ai_n integer not null default 0;

create or replace function public._saathi_facts(p_school uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d date := (now() at time zone 'Asia/Kolkata')::date; r jsonb;
begin
  select jsonb_build_object(
    'd', d,
    'name', ss.school_name, 'name_hi', (select e.name_hi from public.enquiry_settings e where e.school_id = p_school),
    'type', ss.school_type, 'address', ss.address, 'phone', ss.phone, 'udise', ss.udise_code)
    into r from public.school_settings ss where ss.school_id = p_school limit 1;
  r := coalesce(r, '{}'::jsonb) || jsonb_build_object('d', d,
    'cls', coalesce((select jsonb_agg(jsonb_build_object('n', c.name, 'so', c.sort_order, 'ct', nullif(btrim(c.class_teacher), ''),
               'b', (select count(*) from public.students s where s.class_id = c.id and s.is_active and s.gender = 'Male'),
               'g', (select count(*) from public.students s where s.class_id = c.id and s.is_active and s.gender = 'Female'),
               't', (select count(*) from public.students s where s.class_id = c.id and s.is_active),
               'off', (select h.name from public.class_holidays h where h.class_id = c.id and h.date = d),
               'att', (select jsonb_build_object('t', a.total, 'a', coalesce(a.absent, 0), 'l', coalesce(a.on_leave, 0)) from public.attendance_days a where a.class_id = c.id and a.date = d)) order by c.sort_order)
             from public.classes c where c.school_id = p_school and c.is_active), '[]'::jsonb),
    'med', coalesce((select jsonb_object_agg(z.m, z.n) from (select coalesce(nullif(s.medium, ''), '-') m, count(*) n from public.students s where s.school_id = p_school and s.is_active group by 1) z), '{}'::jsonb),
    'hol', coalesce((select jsonb_agg(jsonb_build_object('d', h.date, 'n', h.name) order by h.date) from public.attendance_holidays h where h.school_id = p_school and h.date between d and d + 120), '[]'::jsonb),
    'off', public._staff_rules(p_school)->'weekly_off',
    'exam', coalesce((select jsonb_agg(jsonb_build_object('d', x.exam_date, 's', x.subject, 'c', x.so, 'st', to_char(x.start_time, 'HH24:MI'), 'e', x.en) order by x.exam_date, x.so)
               from (select t.exam_date, t.subject, c.sort_order so, t.start_time, e.name en from public.exam_timetable t join public.classes c on c.id = t.class_id join public.result_exams e on e.id = t.exam_id
                      where t.school_id = p_school and t.exam_date >= d order by t.exam_date limit 60) x), '[]'::jsonb),
    'teach', coalesce((select jsonb_agg(distinct jsonb_build_object('t', x.teacher_name, 'c', c.sort_order, 's', x.subject))
               from (select teacher_name, class_id, subject from public.teaching_assignments where school_id = p_school
                     union select teacher_name, class_id, subject from public.teaching_extra where school_id = p_school) x join public.classes c on c.id = x.class_id), '[]'::jsonb),
    'bus', coalesce((select jsonb_agg(b.name order by b.sort, b.id) from public.bus_routes b where b.school_id = p_school and b.is_active), '[]'::jsonb),
    'docs', coalesce((select jsonb_agg(coalesce(nullif(t.name_hi, ''), t.name) order by t.sort_order) from public.document_types t where t.school_id = p_school and t.is_active), '[]'::jsonb),
    'staff', coalesce((select jsonb_agg(jsonb_build_object('n', t.name, 's', case
               when fx.status is not null then fx.status
               when exists (select 1 from public.staff_punches p where p.teacher_id = t.id and p.punched_at >= (d::timestamp at time zone 'Asia/Kolkata')) then 'in'
               when t.track_activity is not false and exists (select 1 from public.fp_fingers f where f.teacher_id = t.id) then 'not_in' else 'none' end) order by t.name)
             from public.teacher_directory t left join public.staff_att_fixes fx on fx.teacher_id = t.id and fx.date = d where t.school_id = p_school and t.is_active), '[]'::jsonb));
  return r;
end $$;
revoke all on function public._saathi_facts(uuid) from public, anon, authenticated;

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
    r := r || jsonb_build_object('name', m.name, 'teachers', public._saathi_teachers(m.school_id), 'facts', public._saathi_facts(m.school_id),
      'qa', coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'q', to_jsonb(q.asks), 'a', q.answer, 'au', q.audio) order by q.id) from public.saathi_qa q where q.school_id = m.school_id and q.is_active), '[]'::jsonb));
  end if;
  return r;
end $$;
revoke all on function public.saathi_device(text, text, jsonb) from public;
grant execute on function public.saathi_device(text, text, jsonb) to anon, authenticated;

create or replace function public.saathi_ai(p_key text, p_ask boolean default true)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m public.saathi_machines; d date := (now() at time zone 'Asia/Kolkata')::date; f jsonb; v_n int;
begin
  if p_key is null or char_length(p_key) > 60 then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  select * into m from public.saathi_machines where key_hash = public._fp_key_hash(p_key) and is_active;
  if m.id is null or not exists (select 1 from public.schools s where s.id = m.school_id and s.status = 'active') then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  if not p_ask then return jsonb_build_object('ok', true); end if;
  update public.saathi_machines set ai_n = case when ai_day = d then ai_n else 0 end + 1, ai_day = d
   where id = m.id and (ai_day is distinct from d or ai_n < 100) returning ai_n into v_n;
  if v_n is null then return jsonb_build_object('ok', false, 'e', 'limit'); end if;
  f := public._saathi_facts(m.school_id);
  -- no person's name goes to the AI
  return jsonb_build_object('ok', true, 'n', v_n, 'facts', f - 'staff' - 'teach' - 'cls' || jsonb_build_object(
    'teachers', (select count(*) from public.teacher_directory t where t.school_id = m.school_id and t.is_active),
    'cls', (select jsonb_agg(c - 'ct') from jsonb_array_elements(f->'cls') c)));
end $$;
revoke all on function public.saathi_ai(text, boolean) from public;
grant execute on function public.saathi_ai(text, boolean) to anon, authenticated;
notify pgrst, 'reload schema';
