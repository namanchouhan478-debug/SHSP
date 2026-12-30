-- 79  MORNING ADVICE to the principal on WhatsApp: at most 7 points, what to do and why. Off until the admin switches it on (Monitoring > Morning Advice).
create table if not exists public.principal_advice_log (
  school_id uuid not null references public.schools(id) on delete cascade, day date not null, keys text[] not null default '{}', points integer not null default 0,
  sent_at timestamptz not null default now(), primary key (school_id, day));
alter table public.principal_advice_log enable row level security;
revoke all on public.principal_advice_log from public, anon, authenticated;
alter table public.daily_report_settings add column if not exists advice_on boolean not null default false, add column if not exists advice_time time not null default '09:00',
  add column if not exists advice_last_on date, add column if not exists advice_last_at timestamptz, add column if not exists advice_try_at timestamptz, add column if not exists advice_error text;

CREATE OR REPLACE FUNCTION public._principal_advice(p_school uuid, p_date date, OUT body text, OUT keys text[], OUT points integer)
 RETURNS record
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  mon text[] := array['जनवरी','फरवरी','मार्च','अप्रैल','मई','जून','जुलाई','अगस्त','सितंबर','अक्टूबर','नवंबर','दिसंबर'];
  dn text[] := array['रविवार','सोमवार','मंगलवार','बुधवार','गुरुवार','शुक्रवार','शनिवार'];
  v_name text; v_ses text; v_admin uuid; d0 date; kal text; it jsonb := '[]'; old text[] := '{}'; r record; e record; s text; s2 text; s3 text; k text[]; n int; n2 int; a numeric; b numeric; x jsonb; i int := 0; ts public.teacher_reminder_settings; good text;
begin
  -- the rules of the teachers' machine are read as the school's admin (only inside this call)
  select id into v_admin from public.profiles where school_id = p_school and role::text = 'admin' and is_active order by id limit 1;
  perform set_config('request.jwt.claim.sub', v_admin::text, true), set_config('request.jwt.claims', jsonb_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  select coalesce(ss.school_name, sc.name) into v_name from public.schools sc left join public.school_settings ss on ss.school_id = sc.id where sc.id = p_school;
  v_ses := public._fee_session(null);
  select max(date) into d0 from public.attendance_days where school_id = p_school and date < p_date;
  kal := case when d0 = p_date - 1 then 'कल' else format('%s %s को', extract(day from d0), mon[extract(month from d0)::int]) end;
  select l.keys into old from public.principal_advice_log l where l.school_id = p_school and l.day < p_date order by l.day desc limit 1;

  -- 1. children who do not come (up to 14 days: they can still be brought back; longer: decide about the name)
  with d as (select ad.class_id, ad.date, row_number() over (partition by ad.class_id order by ad.date desc) rn from public.attendance_days ad where ad.school_id = p_school and ad.date between p_date - 75 and p_date - 1),
  q as (select st.id, st.full_name, st.class_id, st.parent_phone, d.rn, coalesce(m.status = 'absent', false) ab from public.students st join d on d.class_id = st.class_id left join public.attendance_marks m on m.student_id = st.id and m.date = d.date where st.school_id = p_school and st.is_active),
  f as (select id, full_name, class_id, parent_phone, coalesce(min(rn) filter (where not ab), max(rn) + 1) - 1 days from q group by 1, 2, 3, 4),
  l as (select f.*, c.name cls, row_number() over (partition by f.days > 14 order by f.days desc, c.sort_order, f.full_name) z from f join public.classes c on c.id = f.class_id where f.days >= 3)
  select count(*) filter (where days <= 14), count(*) filter (where days > 14),
         string_agg(format('• %s (%s) – %s दिन%s', initcap(full_name), cls, days, coalesce(' · 📞 ' || nullif(right(regexp_replace(coalesce(parent_phone, ''), '\D', '', 'g'), 10), ''), '')), E'\n' order by z) filter (where days <= 14 and z <= 5),
         string_agg(format('%s (%s)', initcap(full_name), cls), ', ' order by z) filter (where days > 14 and z <= 6), array_agg('abs:' || id) filter (where days <= 14 and z <= 5)
    into n, n2, s, s2, k from l;
  if n > 0 then it := it || jsonb_build_object('p', 10, 'k', to_jsonb(k), 't', case when n > 5 then 'सबसे पहले इन 5 बच्चों के घर बात करवाएँ' else 'इन बच्चों के घर बात करवाएँ' end,
    'w', s || format(E'\n%s बच्चे 3 या ज़्यादा दिन से नहीं आ रहे। जितनी जल्दी बात होगी, उतनी जल्दी लौटेंगे।', n)); end if;
  if n2 > 0 then it := it || jsonb_build_object('p', 62, 'k', '["abslong"]'::jsonb, 't', format('%s बच्चे 15 से ज़्यादा दिन से नहीं आए, फ़ैसला लें', n2), 'w', s2 || E'\nपढ़ाई छोड़ दी या लौटेंगे, घर से साफ़ पूछ लें।'); end if;

  -- 2. parents who said they would pay by today
  with p as (select distinct on (f.student_id) f.student_id, f.promise_date, f.created_at from public.fee_followups f where f.school_id = p_school and f.session = v_ses order by f.student_id, f.created_at desc),
  q as (select p.promise_date, coalesce(nullif(btrim(st.father_name), ''), st.full_name) who, c.name cls, c.sort_order, st.id from p join public.students st on st.id = p.student_id and st.is_active join public.classes c on c.id = st.class_id
         where p.promise_date between p_date - 10 and p_date and (public._fee_call_kid(st.id, v_ses)->>'due')::boolean
           and not exists (select 1 from public.fee_payments y where y.student_id = st.id and not y.cancelled and y.paid_on >= (p.created_at at time zone 'Asia/Kolkata')::date)),
  g as (select initcap(who) who, max(promise_date) pd, string_agg(cls, ', ' order by sort_order desc) cls, array_agg('fee:' || id) ks from q group by 1)
  select count(*) filter (where pd = p_date), count(*) filter (where pd < p_date), string_agg(format('%s जी (%s)', who, cls), ', ' order by who) filter (where pd = p_date),
         string_agg(format('%s जी (%s) – %s %s', who, cls, extract(day from pd), mon[extract(month from pd)::int]), ', ' order by pd desc) filter (where pd < p_date) into n, n2, s, s2 from g;
  if n + n2 > 0 then it := it || jsonb_build_object('p', 20, 'k', '["fees"]'::jsonb, 't', case when n > 0 then format('%s परिवार ने आज फीस देने को कहा है, याद दिलवाएँ', n) else 'फीस का वादा निकल गया, फिर से बात करवाएँ' end,
    'w', concat_ws(E'\n', s, case when n2 > 0 then 'तारीख निकल गई: ' || s2 end, case when n > 0 then 'दोपहर तक न आएँ तो ऑफिस से call करवाएँ।' end)); end if;

  -- 3. an exam that is near
  for e in select x1.id, x1.name, min(t.exam_date) d, array_agg(distinct t.class_id) cl from public.exam_timetable t join public.result_exams x1 on x1.id = t.exam_id where t.school_id = p_school and t.exam_date >= p_date group by 1, 2 having min(t.exam_date) <= p_date + 3
             and not exists (select 1 from public.exam_timetable z where z.exam_id = x1.id and z.exam_date < p_date) loop
    select count(*) into n from public.students st where st.class_id = any (e.cl) and st.is_active and not exists (select 1 from public.exam_card_prints c where c.exam_id = e.id and c.student_id = st.id);
    it := it || jsonb_build_object('p', 25, 'k', jsonb_build_array('exam:' || e.id), 't', format('%s %s से शुरू है, तैयारी देख लें', e.name, case when e.d = p_date then 'आज' when e.d = p_date + 1 then 'कल' else format('%s %s', extract(day from e.d), mon[extract(month from e.d)::int]) end),
      'w', case when n > 0 then format('%s बच्चों के admit card अभी print नहीं हुए।', n) else 'सभी admit card print हो चुके हैं ✅' end);
  end loop;

  -- 4. discipline
  select count(*) into n from public.complaints c where c.school_id = p_school and not c.is_archived and c.status in ('Pending', 'Under Review') and c.record_type is distinct from 'appreciation' and c.complaint_date between p_date - 30 and p_date - 2
     and (c.category in ('Misbehaviour', 'Discipline', 'Classroom Disturbance') or c.categories && array['Misbehaviour', 'Discipline', 'Classroom Disturbance']);
  if n > 0 then
    select string_agg(format('%s (%s) – %s बार', initcap(nm), cls, z), ', ' order by z desc, last desc), array_agg('dis:' || sid) into s, k from (select max(c.student_name) nm, max(c.class_name) cls, c.student_id sid, count(*) z, max(c.complaint_date) last from public.complaints c where c.school_id = p_school and not c.is_archived and c.status in ('Pending', 'Under Review')
       and c.record_type is distinct from 'appreciation' and c.complaint_date between p_date - 30 and p_date - 1 and (c.category in ('Misbehaviour', 'Discipline', 'Classroom Disturbance') or c.categories && array['Misbehaviour', 'Discipline', 'Classroom Disturbance']) group by c.student_id order by z desc, last desc limit 3) q;
    it := it || jsonb_build_object('p', 30, 'k', coalesce(to_jsonb(k), '[]'), 't', 'अनुशासन की शिकायतें ख़ुद देखें', 'w', format(E'%s शिकायतें 2 या ज़्यादा दिन से खुली हैं।\nसबसे ज़्यादा: %s\nबच्चे को अकेले में बुलाकर प्यार से बात करें।', n, s));
  end if;

  -- 5. fewer children than usual
  select 100.0 * sum(absent + on_leave) / nullif(sum(total), 0) into a from public.attendance_days where school_id = p_school and date = d0;
  select 100.0 * sum(absent + on_leave) / nullif(sum(total), 0) into b from public.attendance_days where school_id = p_school and date between d0 - 14 and d0 - 1;
  select string_agg(format('%s (%s में से %s नहीं आए)', cls, total, ab), ', ' order by ab::numeric / total desc) into s from (select c.name cls, d.total, d.absent + d.on_leave ab from public.attendance_days d join public.classes c on c.id = d.class_id where d.school_id = p_school and d.date = d0 and d.total >= 8
     and not exists (select 1 from public.class_holidays h where h.class_id = d.class_id and h.date = p_date) order by (d.absent + d.on_leave)::numeric / d.total desc limit 3) q;
  if a >= b + 6 and s is not null then it := it || jsonb_build_object('p', 35, 'k', '["low"]'::jsonb, 't', 'बच्चे कम आ रहे हैं, इन कक्षाओं में एक चक्कर लगाएँ',
    'w', format(E'%s\n%s %s%% बच्चे नहीं आए, पहले औसत %s%% नहीं आते थे। बच्चों से वजह पूछें।', s, kal, round(a), round(b))); end if;

  -- 6. attendance not taken on the last school day
  select string_agg(c.name || coalesce(' – ' || nullif(c.class_teacher, '') || ' जी', ''), ', ' order by c.sort_order), count(*), array_agg('att:' || c.id) into s, n, k from public.classes c where c.school_id = p_school and c.is_active and exists (select 1 from public.students x1 where x1.class_id = c.id and x1.is_active)
     and not exists (select 1 from public.attendance_days d where d.class_id = c.id and d.date = d0) and not exists (select 1 from public.class_holidays h where h.class_id = c.id and h.date = d0);
  if n > 0 then it := it || jsonb_build_object('p', 40, 'k', to_jsonb(k), 't', format('%s कक्षा की उपस्थिति नहीं लगी थी, आज लगवाएँ', n), 'w', kal || ' रह गई: ' || s); end if;

  -- 7. marks and monthly progress whose last day is here
  select * into ts from public.teacher_reminder_settings where school_id = p_school;
  if ts.school_id is not null then
    select sum(m_left), string_agg(name || ' जी (' || m_left || ')', ', ' order by m_left desc, name) filter (where m_left > 0 and z <= 5), sum(p_left), string_agg(name || ' जी (' || p_left || ')', ', ' order by p_left desc, name) filter (where p_left > 0 and y <= 5)
      into n, s, n2, s2 from (select w.*, row_number() over (order by w.m_left desc, w.name) z, row_number() over (order by w.p_left desc, w.name) y from public._teacher_reminder_rows(p_school, p_date, true) w) q;
    if ts.marks and n > 0 and coalesce(ts.marks_by, p_date) <= p_date + 1 then it := it || jsonb_build_object('p', 45, 'k', '["marks"]'::jsonb, 't', 'अंक भरवाने के लिए इन teachers से बात करें', 'w', format(E'%s\nकुल %s विषय बाकी%s।', s, n, case when ts.marks_by < p_date then format(', आख़िरी तारीख %s %s थी', extract(day from ts.marks_by), mon[extract(month from ts.marks_by)::int]) else '' end)); end if;
    if ts.progress and n2 > 0 and coalesce(ts.progress_by, p_date) <= p_date + 2 then it := it || jsonb_build_object('p', 50, 'k', '["progress"]'::jsonb, 't', case when ts.progress_by < p_date then 'मासिक प्रगति की तारीख निकल गई' when ts.progress_by = p_date then 'मासिक प्रगति की आज आख़िरी तारीख है' else format('मासिक प्रगति %s %s तक पूरी करवाएँ', extract(day from ts.progress_by), mon[extract(month from ts.progress_by)::int]) end,
      'w', format(E'%s\nकुल %s विषय बाकी।', s2, n2)); end if;
  end if;

  -- 8. teachers on the last school day (short: names of the absent, only a count of the rest; not the one who gets this message)
  if exists (select 1 from public.staff_punches where school_id = p_school and punched_at > now() - interval '10 days') then
    select string_agg(t.name || ' जी', ', ' order by t.name) filter (where q.status = 'absent'), count(*) filter (where q.late), (array_agg(format('%s जी (%s)', t.name, to_char(q.in_t, 'FMHH12:MI')) order by q.in_t desc) filter (where q.late))[1], count(*) filter (where q.status = 'out_missing')
      into s, n, s2, n2 from public._staff_days(p_school, d0, d0) q join public.teacher_directory t on t.id = q.teacher_id and t.is_active and t.track_activity is not false
     where not exists (select 1 from public.teacher_contacts tc join public.daily_report_settings rs on rs.school_id = p_school where tc.teacher_dir_id = t.id and right(regexp_replace(coalesce(tc.phone, ''), '\D', '', 'g'), 10) = rs.phone);
    if s is not null or n + n2 > 0 then it := it || jsonb_build_object('p', case when s is not null or n > 0 then 55 else 70 end, 'k', '["staff"]'::jsonb, 't', 'Teachers की हाज़िरी पर एक बार बात करें', 'w', concat_ws(E'\n',
        kal || ' नहीं आए: ' || s, case when n = 1 then kal || ' देर से आए: ' || s2 when n > 1 then format('%s %s teachers देर से आए, सबसे देर %s', kal, n, s2) end,
        case when n2 > 0 then format('%s ने जाते समय finger नहीं लगाया, सबको याद दिलाएँ।', n2) end)); end if;
  end if;

  -- 9. homework again and again
  select string_agg(format('%s (%s) – %s बार', initcap(nm), cls, z), ', ' order by z desc), array_agg('hw:' || sid) into s, k from (select max(c.student_name) nm, max(c.class_name) cls, c.student_id sid, count(*) z from public.complaints c where c.school_id = p_school and not c.is_archived and c.record_type is distinct from 'appreciation' and c.complaint_date between p_date - 14 and p_date - 1
      and (c.category = 'Homework Not Completed' or c.categories && array['Homework Not Completed']) group by c.student_id having count(*) >= 5 order by z desc limit 3) q;
  if s is not null then it := it || jsonb_build_object('p', 60, 'k', to_jsonb(k), 't', 'इनके माता-पिता को स्कूल बुलाएँ', 'w', s || E'\n2 हफ़्ते में बार-बार homework नहीं किया।'); end if;

  -- 10. a parent asked about admission and nobody called
  select count(*), string_agg(initcap(q.student_name), ', ') into n, s from (select * from public.enquiries q0 where q0.school_id = p_school and not coalesce(q0.removed, false) and q0.status = 'new' and q0.created_at < now() - interval '20 hours' order by q0.created_at limit 5) q;
  if n > 0 then it := it || jsonb_build_object('p', 28, 'k', '["enquiry"]'::jsonb, 't', format('Admission के लिए %s परिवार को call करवाएँ', n), 'w', s || ' – पूछताछ आई थी, अभी तक बात नहीं हुई।'); end if;

  -- something good
  select format('%s में %s %s में से %s बच्चे आए।', c.name, kal, d.total, d.total - d.absent - d.on_leave) into good from public.attendance_days d join public.classes c on c.id = d.class_id where d.school_id = p_school and d.date = d0 and d.total >= 8 and (d.total - d.absent - d.on_leave)::numeric / d.total >= 0.8
     order by (d.total - d.absent - d.on_leave)::numeric / d.total desc, d.total desc limit 1;

  points := jsonb_array_length(it); keys := '{}';
  body := format(E'*%s*\n🌅 *नमस्ते, आज के लिए मेरी सलाह*\n%s %s, %s\n', v_name, extract(day from p_date), mon[extract(month from p_date)::int], dn[extract(dow from p_date)::int + 1]);
  select string_agg(q.x1, E'\n') into s from (select format('🏖 आज छुट्टी (%s): %s', h.name, case when count(*) > 3 and count(*) = (select count(*) from public.classes z where z.school_id = p_school and z.is_active and z.sort_order between min(c.sort_order) and max(c.sort_order)) then (array_agg(c.name order by c.sort_order))[1] || ' से ' || (array_agg(c.name order by c.sort_order desc))[1] || ' तक' else string_agg(c.name, ', ' order by c.sort_order) end) x1
      from public.class_holidays h join public.classes c on c.id = h.class_id where h.school_id = p_school and h.date = p_date group by h.name) q;
  if s is not null then body := body || s || E'\n'; end if;
  for x in select z.value from jsonb_array_elements(it) z order by (z.value->>'p')::int loop
    i := i + 1;
    if i <= 7 then
      select array_agg(y) into k from jsonb_array_elements_text(x->'k') y;
      body := body || format(E'\n*%s. %s*%s\n%s\n', i, x->>'t', case when k && coalesce(old, '{}') then ' _(कल भी कहा था)_' else '' end, x->>'w');
      keys := keys || coalesce(k, '{}');
    end if;
  end loop;
  if points = 0 then body := body || E'\nआज सब ठीक है 👍 कोई ज़रूरी काम बाकी नहीं।\n'; end if;
  if points > 7 then body := body || format(E'\n_और %s बातें SHSP में देखें।_\n', points - 7); end if;
  if good is not null then body := body || format(E'\n👏 *इनकी तारीफ़ करें:* %s\n', good); end if;
  body := body || E'\n_SHSP के data से बनी सलाह। आख़िरी फ़ैसला आपका।_';
end $function$
;

CREATE OR REPLACE FUNCTION public.principal_advice(p_date date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d date := coalesce(p_date, (now() at time zone 'Asia/Kolkata')::date); me uuid := public.current_school_id(); r public.daily_report_settings; a record;
begin
  perform public._res_office();
  select * into r from public.daily_report_settings where school_id = me;
  select * into a from public._principal_advice(me, d);
  return jsonb_build_object('date', d, 'text', a.body, 'points', a.points, 'on', coalesce(r.advice_on, false), 'phone', r.phone, 'time', to_char(coalesce(r.advice_time, '09:00'), 'HH24:MI'), 'last_at', r.advice_last_at, 'error', r.advice_error);
end $function$
;

CREATE OR REPLACE FUNCTION public.principal_advice_due()
 RETURNS TABLE(school_id uuid, phone text, day date)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with n as (select (now() at time zone 'Asia/Kolkata') t)
  select r.school_id, r.phone, n.t::date from public.daily_report_settings r, n
   where r.advice_on and r.phone is not null and r.advice_last_on is distinct from n.t::date and n.t::time >= r.advice_time and n.t < n.t::date + r.advice_time + interval '2 hours'
     and not public._school_off(r.school_id, n.t::date) and coalesce(r.advice_try_at, '-infinity') < now() - interval '4 minutes'
$function$
;

CREATE OR REPLACE FUNCTION public.principal_advice_mark(p_school uuid, p_day date, p_state text, p_keys text[] DEFAULT '{}'::text[], p_points integer DEFAULT 0)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if p_state = 'try' then update public.daily_report_settings set advice_try_at = now() where school_id = p_school;
  elsif p_state in ('sent', 'maybe') then
    update public.daily_report_settings set advice_last_on = p_day, advice_last_at = now(), advice_error = case when p_state = 'maybe' then 'WhatsApp was slow to answer. Please check that the message came.' end where school_id = p_school;
    insert into public.principal_advice_log (school_id, day, keys, points) values (p_school, p_day, coalesce(p_keys, '{}'), coalesce(p_points, 0)) on conflict (school_id, day) do update set keys = excluded.keys, points = excluded.points, sent_at = now();
  else update public.daily_report_settings set advice_error = left(p_state, 250) where school_id = p_school; end if;
end $function$
;

CREATE OR REPLACE FUNCTION public.principal_advice_save(p_on boolean, p_phone text, p_time text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v public.profiles; ph text := right(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), 10); me uuid := public.current_school_id();
begin
  v := public._tw_admin();
  if ph !~ '^[6-9][0-9]{9}$' then raise exception 'Write a 10-digit mobile number'; end if;
  if p_time !~ '^(0[89]|1[0-2]):[0-5][0-9]$' then raise exception 'Choose a time between 8 am and 12:59 pm'; end if;
  insert into public.daily_report_settings (school_id, phone, advice_on, advice_time, updated_by) values (me, ph, coalesce(p_on, false), p_time::time, v.full_name)
    on conflict (school_id) do update set phone = excluded.phone, advice_on = excluded.advice_on, advice_time = excluded.advice_time, updated_by = excluded.updated_by, updated_at = now(), advice_error = null;
  perform public._audit('MORNING_ADVICE_SETTINGS', 'settings', 'morning advice', jsonb_build_object('on', p_on, 'time', p_time));
end $function$
;

do $$
declare f text; j record;
begin
  foreach f in array array['public.principal_advice(date)', 'public.principal_advice_save(boolean, text, text)'] loop
    execute format('revoke all on function %s from public, anon', f); execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['public._principal_advice(uuid, date)', 'public.principal_advice_due()', 'public.principal_advice_mark(uuid, date, text, text[], integer)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f); execute format('grant execute on function %s to service_role', f);
  end loop;
  select jobid, command into j from cron.job where jobname = 'daily-report';
  if j.jobid is not null and position('principal_advice_due' in j.command) = 0 then
    perform cron.alter_job(job_id := j.jobid, command := replace(j.command, 'where exists (select 1 from public.daily_report_due())', 'where exists (select 1 from public.daily_report_due()) or exists (select 1 from public.principal_advice_due())'));
  end if;
end $$;
