-- 56  TEACHER REMINDER: every teacher gets his own work of the day on WhatsApp (complaints and good remarks written today,
--     marks that are left, monthly progress that is left). Sent by the same clock as the evening report.
drop function if exists public.teacher_reminded(integer);
drop function if exists public.teacher_contacts_list();
drop function if exists public.teacher_contact_save(integer, text);
create table if not exists public.teacher_contacts (
  teacher_dir_id integer primary key references public.teacher_directory(id) on delete cascade,
  school_id   uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  phone       text check (phone is null or phone ~ '^[6-9][0-9]{9}$'),
  updated_at  timestamptz not null default now()
);
alter table public.teacher_contacts drop column if exists reminded_at, drop column if exists reminded_by;
alter table public.teacher_contacts add column if not exists skip boolean not null default false, add column if not exists last_sent_on date,
  add column if not exists last_sent_at timestamptz, add column if not exists last_try_at timestamptz, add column if not exists last_error text;
create table if not exists public.teacher_reminder_settings (
  school_id  uuid primary key default public.current_school_id() references public.schools(id) on delete cascade,
  enabled    boolean not null default false,
  send_times time[] not null default '{15:30}',          -- up to 4 times a day
  who        text not null default 'first' check (who in ('all', 'first', 'left')),  -- first: everybody at the first time, later only those with work left
  exam_ids   integer[],                                  -- null = the exam that is running
  months     date[],                                     -- null = by itself (this month from the 20th, last month till the 10th)
  marks_by   date,                                       -- last day for the marks / for the monthly progress (written in the message)
  progress_by date,
  complaints boolean not null default true,
  marks      boolean not null default true,
  progress   boolean not null default true,
  updated_by text,
  updated_at timestamptz not null default now()
);
alter table public.teacher_reminder_settings drop column if exists send_time, drop column if exists only_left;
alter table public.teacher_reminder_settings add column if not exists send_times time[] not null default '{15:30}', add column if not exists who text not null default 'first', add column if not exists exam_ids integer[], add column if not exists months date[], add column if not exists marks_by date, add column if not exists progress_by date;
-- a message the admin wrote himself for one or more teachers
create table if not exists public.teacher_messages (
  id         bigserial primary key,
  school_id  uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  teacher_dir_id integer not null references public.teacher_directory(id) on delete cascade,
  text       text not null,
  sent_at    timestamptz not null default now(),
  sent_by    text
);
create index if not exists teacher_messages_school on public.teacher_messages (school_id, sent_at desc);
create index if not exists teacher_messages_teacher on public.teacher_messages (teacher_dir_id);
do $$
declare t text;
begin
  foreach t in array array['teacher_contacts', 'teacher_reminder_settings', 'teacher_messages'] loop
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
grant select, update on public.teacher_contacts to service_role;
grant insert on public.teacher_messages to service_role;
grant usage on sequence public.teacher_messages_id_seq to service_role, tenant_fn;

drop function if exists public._teacher_reminder_text(text, date, record, public.teacher_reminder_settings);
drop function if exists public._teacher_work(uuid, date);
drop function if exists public.teacher_reminders_due(integer);
drop function if exists public.teacher_reminder_one(uuid, integer);
drop function if exists public._teacher_reminder_rows(uuid, date);

/** the work of every tracked teacher. p_exams: papers that are not locked and not full. p_months: monthly progress that is not full.
    m_text / p_text are ready lines of the message, one part for every exam / month */
create or replace function public._teacher_work(p_school uuid, p_date date, p_exams integer[], p_months date[])
returns table (id integer, name text, bad int, good int, m_total int, m_left int, m_text text, p_total int, p_left int, p_text text)
language plpgsql stable security definer set search_path = public as $$
declare v_ex integer[] := p_exams; v_mo date[] := p_months; v_day int := extract(day from p_date); v_m date := date_trunc('month', p_date)::date;
  mon text[] := array['जनवरी','फरवरी','मार्च','अप्रैल','मई','जून','जुलाई','अगस्त','सितंबर','अक्टूबर','नवंबर','दिसंबर'];
begin
  if v_mo is null then v_mo := case when v_day <= 10 then array[(v_m - interval '1 month')::date] when v_day >= 20 then array[v_m] else '{}'::date[] end; end if;
  if v_ex is null then
    select array[z.id] into v_ex from (select e.id from public.result_exams e join public.result_subjects r on r.exam_id = e.id join public.result_marks m on m.subject_id = r.id
     where e.school_id = p_school group by e.id, e.session order by e.session desc, count(*) desc limit 1) z;
  end if;
  return query
  with td as (select t.id, t.name, lower(trim(t.name)) k, t.home_class_id from public.teacher_directory t where t.school_id = p_school and t.is_active and t.track_activity is not false),
  asg as (select a.class_id, lower(trim(a.subject)) s, lower(trim(a.teacher_name)) k from public.teaching_assignments a join public.classes c on c.id = a.class_id and c.school_id = p_school
          union select x.class_id, lower(trim(x.subject)), lower(trim(x.teacher_name)) from public.teaching_extra x join public.classes c on c.id = x.class_id and c.school_id = p_school),
  num as (select x.class_id, count(*)::int n from public.students x where x.school_id = p_school and x.is_active group by 1),
  c as (select lower(trim(coalesce(x.reporter_name, x.teacher_name))) k, count(*) filter (where x.record_type is distinct from 'appreciation')::int b, count(*) filter (where x.record_type = 'appreciation')::int g
          from public.complaints x where x.school_id = p_school and x.complaint_date = p_date and not x.is_archived group by 1),
  sheet as (select r.exam_id, e.name en, e.sort eo, r.class_id, c.name cls, c.sort_order so, r.sort, r.subject, lower(trim(r.subject)) s, num.n,
                   (select count(*) from public.result_marks m join public.students x on x.id = m.student_id and x.is_active and x.class_id = r.class_id where m.subject_id = r.id)::int f
              from public.result_subjects r join public.result_exams e on e.id = r.exam_id and e.school_id = p_school join public.classes c on c.id = r.class_id join num on num.class_id = r.class_id
             where r.exam_id = any (v_ex) and not exists (select 1 from public.result_locks lk where lk.exam_id = r.exam_id and lk.class_id = r.class_id)),
  m1 as (select td.id, h.exam_id, h.en, h.eo, h.cls, h.so, count(*)::int t, count(*) filter (where h.f < h.n)::int l,
                string_agg(h.subject || case when h.f > 0 then format(' (%s/%s)', h.f, h.n) else '' end, ', ' order by h.sort) filter (where h.f < h.n) w
           from td join sheet h on exists (select 1 from asg where asg.class_id = h.class_id and asg.s = h.s and asg.k = td.k)
                                or (td.home_class_id = h.class_id and not exists (select 1 from asg where asg.class_id = h.class_id and asg.s = h.s)) group by td.id, h.exam_id, h.en, h.eo, h.cls, h.so),
  m2 as (select m1.id, m1.exam_id, m1.en, m1.eo, sum(m1.t)::int t, sum(m1.l)::int l, string_agg(m1.cls || ': ' || m1.w, E'\n• ' order by m1.so) filter (where m1.l > 0) w from m1 group by 1, 2, 3, 4),
  mk as (select m2.id, sum(m2.t)::int t, sum(m2.l)::int l, string_agg(format(E'📝 *%s के अंक*\n', m2.en) || case when m2.l = 0 then '✅ सभी भर दिए' else format(E'❌ %s विषय बाकी:\n• %s', m2.l, m2.w) end, E'\n\n' order by m2.eo, m2.exam_id) w from m2 group by 1),
  p0 as (select td.id, mo.m, c.name cls, c.sort_order so, a.subject, num.n,
                (select count(distinct mp.student_id) from public.monthly_progress mp join public.students x on x.id = mp.student_id and x.is_active and x.class_id = a.class_id where mp.month = mo.m and mp.subject = a.subject)::int f
           from td join public.teaching_assignments a on lower(trim(a.teacher_name)) = td.k join public.classes c on c.id = a.class_id and c.school_id = p_school join num on num.class_id = a.class_id cross join unnest(v_mo) mo(m)),
  p1 as (select p0.id, p0.m, p0.cls, p0.so, count(*)::int t, count(*) filter (where p0.f < p0.n)::int l,
                string_agg(p0.subject || case when p0.f > 0 then format(' (%s/%s)', p0.f, p0.n) else '' end, ', ' order by p0.subject) filter (where p0.f < p0.n) w from p0 group by 1, 2, 3, 4),
  p2 as (select p1.id, p1.m, sum(p1.t)::int t, sum(p1.l)::int l, string_agg(p1.cls || ': ' || p1.w, E'\n• ' order by p1.so) filter (where p1.l > 0) w from p1 group by 1, 2),
  pr as (select p2.id, sum(p2.t)::int t, sum(p2.l)::int l, string_agg(format(E'📅 *%s की मासिक प्रगति*\n', mon[extract(month from p2.m)::int]) || case when p2.l = 0 then '✅ सभी भर दी' else format(E'❌ %s में से %s विषय बाकी:\n• %s', p2.t, p2.l, p2.w) end, E'\n\n' order by p2.m) w from p2 group by 1)
  select td.id, td.name, coalesce(c.b, 0), coalesce(c.g, 0), coalesce(mk.t, 0), coalesce(mk.l, 0), mk.w, coalesce(pr.t, 0), coalesce(pr.l, 0), pr.w
    from td left join c on c.k = td.k left join mk on mk.id = td.id left join pr on pr.id = td.id order by td.name;
end $$;

/** the line with the last day: "" when no day is set or nothing is left */
create or replace function public._teacher_by_text(p_by date, p_today date, p_left integer)
returns text language sql immutable set search_path = public as $$
  select case when p_by is null or coalesce(p_left, 0) = 0 then ''
    else (select case when p_by < p_today then format(E'\n⚠️ *आखिरी तारीख %s निकल चुकी है, आज ही पूरा करें*', d) when p_by = p_today then format(E'\n⏰ *आज (%s) आखिरी दिन है*', d)
                      when p_by = p_today + 1 then format(E'\n⏰ *कल (%s) तक पूरा करना है*', d) else format(E'\n⏰ *%s तक पूरा करना है*', d) end
            from (select extract(day from p_by)::int || ' ' || (array['जनवरी','फरवरी','मार्च','अप्रैल','मई','जून','जुलाई','अगस्त','सितंबर','अक्टूबर','नवंबर','दिसंबर'])[extract(month from p_by)::int] d) z) end
$$;

/** every teacher with number, what is left and the message (Hindi) */
create or replace function public._teacher_reminder_rows(p_school uuid, p_date date)
returns table (id integer, name text, phone text, skip boolean, last_sent_on date, last_sent_at timestamptz, last_try_at timestamptz, last_error text, bad int, good int, m_total int, m_left int, p_total int, p_left int, todo boolean, body text)
language plpgsql stable security definer set search_path = public as $$
declare s public.teacher_reminder_settings; v_name text; w record; v_left boolean; v_none boolean;
  mon text[] := array['जनवरी','फरवरी','मार्च','अप्रैल','मई','जून','जुलाई','अगस्त','सितंबर','अक्टूबर','नवंबर','दिसंबर'];
begin
  select * into s from public.teacher_reminder_settings x where x.school_id = p_school;
  if s.school_id is null then s.complaints := true; s.marks := true; s.progress := true; end if;
  select coalesce(ss.school_name, sc.name) into v_name from public.schools sc left join public.school_settings ss on ss.school_id = sc.id where sc.id = p_school;
  for w in select t.*, c.phone ph, c.skip sk, c.last_sent_on so, c.last_sent_at sa, c.last_try_at ta, c.last_error le
             from public._teacher_work(p_school, p_date, s.exam_ids, s.months) t left join public.teacher_contacts c on c.teacher_dir_id = t.id and c.school_id = p_school order by t.name loop
    v_left := (s.marks and w.m_left > 0) or (s.progress and w.p_left > 0); v_none := s.complaints and w.bad + w.good = 0;
    id := w.id; name := w.name; phone := w.ph; skip := coalesce(w.sk, false); last_sent_on := w.so; last_sent_at := w.sa; last_try_at := w.ta; last_error := w.le;
    bad := w.bad; good := w.good; m_total := w.m_total; m_left := w.m_left; p_total := w.p_total; p_left := w.p_left; todo := v_left or v_none;
    body := format(E'*%s*\n\nनमस्ते *%s जी*,\nआपके काम की जानकारी (%s %s):\n', v_name, w.name, extract(day from p_date), mon[extract(month from p_date)::int])
      || case when not s.complaints then '' when v_none then E'\n🗣 *आज की शिकायत / अच्छे काम*\n❌ आज अभी तक कुछ भी नहीं डाला\n👉 कृपया आज की शिकायत या अच्छा काम ऐप में ज़रूर डालें\n'
              else format(E'\n🗣 *आज की शिकायत / अच्छे काम*\n🔴 शिकायत: *%s*\n🟢 अच्छे काम: *%s*\n', w.bad, w.good) end
      || case when s.marks and w.m_text is not null then E'\n' || w.m_text || public._teacher_by_text(s.marks_by, p_date, w.m_left) || E'\n' else '' end
      || case when s.progress and w.p_text is not null then E'\n' || w.p_text || public._teacher_by_text(s.progress_by, p_date, w.p_left) || E'\n' else '' end
      || E'\n' || case when v_left then 'कृपया बाकी काम जल्द से जल्द SHSP ऐप में भर दें। 🙏' when v_none then 'धन्यवाद 🙏' else 'बहुत बढ़िया! आपका काम पूरा है। धन्यवाद 👏' end;
    return next;
  end loop;
end $$;

-- the page of the admin / office
create or replace function public.teacher_reminders()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d date := (now() at time zone 'Asia/Kolkata')::date; s public.teacher_reminder_settings; me uuid := public.current_school_id(); v_ses text := public.academic_session_for(now());
begin
  perform public._res_office();
  select * into s from public.teacher_reminder_settings where school_id = me;
  return jsonb_build_object('date', d, 'enabled', coalesce(s.enabled, false), 'who', coalesce(s.who, 'first'),
    'times', (select jsonb_agg(to_char(t, 'HH24:MI') order by t) from unnest(coalesce(s.send_times, '{15:30}'::time[])) t),
    'complaints', coalesce(s.complaints, true), 'marks', coalesce(s.marks, true), 'progress', coalesce(s.progress, true),
    'marks_by', s.marks_by, 'progress_by', s.progress_by, 'exam_ids', to_jsonb(s.exam_ids), 'months', (select jsonb_agg(to_char(m, 'YYYY-MM') order by m) from unnest(s.months) m),
    'exams', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'name', e.name, 'open', exists (select 1 from public.result_subjects r where r.exam_id = e.id
                          and not exists (select 1 from public.result_locks l where l.exam_id = r.exam_id and l.class_id = r.class_id))) order by e.sort, e.id) from public.result_exams e where e.school_id = me and e.session = v_ses), '[]'),
    'all_months', (select jsonb_agg(to_char(g, 'YYYY-MM') order by g) from generate_series(make_date(left(v_ses, 4)::int, 4, 1), d, interval '1 month') g),
    'sent', coalesce((select jsonb_agg(q.j order by q.at desc) from (select max(x.sent_at) at, jsonb_build_object('text', x.text, 'at', max(x.sent_at), 'by', max(x.sent_by), 'to', string_agg(t.name, ', ' order by t.name)) j
                          from public.teacher_messages x join public.teacher_directory t on t.id = x.teacher_dir_id where x.school_id = me group by x.text, (x.sent_at at time zone 'Asia/Kolkata')::date order by 1 desc limit 10) q), '[]'),
    'rows', coalesce((select jsonb_agg(to_jsonb(r) - 'last_try_at' || jsonb_build_object('sent_today', r.last_sent_on is not distinct from d) order by r.name) from public._teacher_reminder_rows(me, d) r), '[]'));
end $$;

create or replace function public.teacher_reminder_save(p jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare v public.profiles; me uuid := public.current_school_id(); v_t time[]; v_e integer[]; v_m date[]; i int;
begin
  v := public._tw_admin();
  if exists (select 1 from jsonb_array_elements_text(coalesce(p->'times', '[]')) x where x !~ '^(0[8-9]|1[0-9]|20):[0-5][0-9]$') then raise exception 'Choose times between 8 am and 8:59 pm'; end if;
  select array_agg(distinct x::time order by x::time) into v_t from jsonb_array_elements_text(coalesce(p->'times', '[]')) x;
  if coalesce(cardinality(v_t), 0) = 0 then raise exception 'Add at least one time'; end if;
  if cardinality(v_t) > 4 then raise exception 'At most 4 times a day'; end if;
  for i in 2..cardinality(v_t) loop if v_t[i] - v_t[i - 1] < interval '1 hour' then raise exception 'Keep at least 1 hour between two times'; end if; end loop;
  if not (coalesce((p->>'complaints')::boolean, false) or coalesce((p->>'marks')::boolean, false) or coalesce((p->>'progress')::boolean, false)) then raise exception 'Choose at least one thing to write in the message'; end if;
  if jsonb_typeof(p->'exam_ids') = 'array' then
    select array_agg(e.id) into v_e from public.result_exams e where e.school_id = me and e.id in (select x::int from jsonb_array_elements_text(p->'exam_ids') x);
    if v_e is null and coalesce((p->>'marks')::boolean, false) then raise exception 'Choose the exam, or Automatic'; end if;
  end if;
  if jsonb_typeof(p->'months') = 'array' then
    select array_agg(distinct (x || '-01')::date) into v_m from jsonb_array_elements_text(p->'months') x where x ~ '^\d{4}-(0[1-9]|1[0-2])$' and (x || '-01')::date between now() - interval '13 months' and now();
    if v_m is null and coalesce((p->>'progress')::boolean, false) then raise exception 'Choose the month, or Automatic'; end if;
  end if;
  insert into public.teacher_reminder_settings (school_id, enabled, send_times, who, exam_ids, months, marks_by, progress_by, complaints, marks, progress, updated_by)
  values (me, coalesce((p->>'enabled')::boolean, false), v_t, coalesce(p->>'who', 'first'), v_e, v_m, nullif(p->>'marks_by', '')::date, nullif(p->>'progress_by', '')::date, coalesce((p->>'complaints')::boolean, false), coalesce((p->>'marks')::boolean, false), coalesce((p->>'progress')::boolean, false), v.full_name)
  on conflict (school_id) do update set enabled = excluded.enabled, send_times = excluded.send_times, who = excluded.who, exam_ids = excluded.exam_ids, months = excluded.months, marks_by = excluded.marks_by, progress_by = excluded.progress_by,
    complaints = excluded.complaints, marks = excluded.marks, progress = excluded.progress, updated_by = excluded.updated_by, updated_at = now();
  perform public._audit('TEACHER_REMINDER_SETTINGS', 'settings', 'teacher reminder', p);
end $$;

create or replace function public.teacher_contact_save(p_teacher integer, p_phone text, p_skip boolean default false)
returns void language plpgsql security definer set search_path = public as $$
declare n text; me uuid := public.current_school_id(); v_ph text := nullif(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), '');
begin
  perform public._res_office();
  select name into n from public.teacher_directory where id = p_teacher and school_id = me;
  if n is null then raise exception 'Teacher not found'; end if;
  if v_ph is not null then
    v_ph := right(v_ph, 10);
    if v_ph !~ '^[6-9][0-9]{9}$' then raise exception '%: write a 10-digit mobile number', n; end if;
  end if;
  insert into public.teacher_contacts (teacher_dir_id, school_id, phone, skip) values (p_teacher, me, v_ph, coalesce(p_skip, false))
    on conflict (teacher_dir_id) do update set phone = excluded.phone, skip = excluded.skip, last_error = null, updated_at = now();
  perform public._audit('TEACHER_PHONE_SAVED', 'teacher', n, jsonb_build_object('has_number', v_ph is not null, 'skip', p_skip));
end $$;

-- who has to get the message now: a few at a time, on a working day (somebody's attendance is there). Every time of the day
-- is tried for 2 hours; whoever already got a message (also by hand) in the 20 minutes before it, or after it, is left out
create or replace function public.teacher_reminders_due(p_limit integer default 6)
returns table (school_id uuid, teacher_id integer, phone text, body text, day date) language sql stable security definer set search_path = public as $$
  with n as (select (now() at time zone 'Asia/Kolkata') t),
  s as (select x.school_id, x.who, n.t::date d, (select max(z) from unnest(x.send_times) z where n.t::date + z <= n.t and n.t < n.t::date + z + interval '2 hours') slot, (select min(z) from unnest(x.send_times) z) first
          from n, public.teacher_reminder_settings x where x.enabled and extract(dow from n.t) <> 0
           and not exists (select 1 from public.attendance_holidays h where h.school_id = x.school_id and h.date = n.t::date)
           and exists (select 1 from public.attendance_days a where a.school_id = x.school_id and a.date = n.t::date))
  select s.school_id, r.id, r.phone, r.body, s.d from (select * from s where slot is not null) s cross join lateral public._teacher_reminder_rows(s.school_id, s.d) r
   where r.phone is not null and not r.skip and coalesce(r.last_sent_at, '-infinity') < ((s.d + s.slot) at time zone 'Asia/Kolkata') - interval '20 minutes'
     and coalesce(r.last_try_at, '-infinity') < now() - interval '4 minutes' and (r.todo or s.who = 'all' or (s.who = 'first' and s.slot = s.first))
   order by r.last_try_at nulls first, r.name limit greatest(1, least(p_limit, 10))
$$;
-- one teacher, for the button "Send now"
create or replace function public.teacher_reminder_one(p_school uuid, p_teacher integer)
returns table (phone text, body text, day date) language sql stable security definer set search_path = public as $$
  select r.phone, r.body, (now() at time zone 'Asia/Kolkata')::date from public._teacher_reminder_rows(p_school, (now() at time zone 'Asia/Kolkata')::date) r where r.id = p_teacher
$$;

-- the admin's own words for one teacher
create or replace function public.teacher_message_one(p_school uuid, p_teacher integer, p_text text)
returns table (phone text, body text) language sql stable security definer set search_path = public as $$
  select c.phone, format(E'*%s*\n\nनमस्ते *%s जी*,\n\n%s\n\nधन्यवाद 🙏', coalesce(ss.school_name, sc.name), t.name, btrim(p_text))
    from public.teacher_directory t join public.schools sc on sc.id = t.school_id left join public.school_settings ss on ss.school_id = sc.id
    left join public.teacher_contacts c on c.teacher_dir_id = t.id and c.school_id = t.school_id where t.id = p_teacher and t.school_id = p_school and t.is_active
$$;

do $$
declare f text;
begin
  foreach f in array array['public._teacher_work(uuid, date, integer[], date[])', 'public._teacher_by_text(date, date, integer)', 'public._teacher_reminder_rows(uuid, date)', 'public.teacher_reminders_due(integer)', 'public.teacher_reminder_one(uuid, integer)', 'public.teacher_message_one(uuid, integer, text)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
  grant execute on function public._teacher_reminder_rows(uuid, date) to tenant_fn;
  grant execute on function public.teacher_reminders_due(integer), public.teacher_reminder_one(uuid, integer), public.teacher_message_one(uuid, integer, text) to service_role;
  foreach f in array array['public.teacher_reminders()', 'public.teacher_reminder_save(jsonb)', 'public.teacher_contact_save(integer, text, boolean)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- the clock (UTC) now also works in the morning (7:30 am till 2 am in India) and wakes the sender when a report OR a teacher is due
do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.alter_job(j.jobid, schedule => '*/5 2-20 * * *',
      command => case when j.command like '%teacher_reminders_due%' then j.command else j.command || ' or exists (select 1 from public.teacher_reminders_due(1))' end)
      from cron.job j where j.jobname = 'daily-report';
  end if;
end $$;
