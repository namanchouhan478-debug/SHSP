-- 49  MONITORING: the evening report of the school on WhatsApp (principal), sent by itself every working day.
create table if not exists public.daily_report_settings (
  school_id   uuid primary key default public.current_school_id() references public.schools(id) on delete cascade,
  enabled     boolean not null default false,
  phone       text check (phone is null or phone ~ '^[6-9][0-9]{9}$'),
  send_time   time not null default '19:00',
  last_sent_on date,
  last_sent_at timestamptz,
  last_try_at timestamptz,
  last_error  text,
  updated_by  text,
  updated_at  timestamptz not null default now()
);
alter table public.daily_report_settings enable row level security;
revoke all on public.daily_report_settings from anon, public, authenticated;
grant select, insert, update, delete on public.daily_report_settings to tenant_fn;
grant select, update on public.daily_report_settings to service_role;
drop policy if exists tenant_fn_all on public.daily_report_settings;
create policy tenant_fn_all on public.daily_report_settings for all to tenant_fn
  using (school_id = (select public.current_school_id())) with check (school_id = (select public.current_school_id()));

-- the text of one day's report (Hindi). Only the server and daily_report() below may call it.
create or replace function public._daily_report_text(p_school uuid, p_date date)
returns text language plpgsql stable security definer set search_path = public as $$
declare
  t text; v_name text; n_all int; n_tot int; n_abs int; n_leave int; n_half int; a int; b int; s text; s2 text; v_exam record; v_m date := date_trunc('month', p_date)::date;
  mon text[] := array['जनवरी','फरवरी','मार्च','अप्रैल','मई','जून','जुलाई','अगस्त','सितंबर','अक्टूबर','नवंबर','दिसंबर'];
  dn text[] := array['रविवार','सोमवार','मंगलवार','बुधवार','गुरुवार','शुक्रवार','शनिवार'];
  num numeric; num2 numeric; v_none text;
begin
  select coalesce(ss.school_name, sc.name) into v_name from public.schools sc left join public.school_settings ss on ss.school_id = sc.id where sc.id = p_school;
  t := format(E'*%s*\n📊 *आज की रिपोर्ट*\n%s %s %s, %s\n', v_name, extract(day from p_date), mon[extract(month from p_date)::int], extract(year from p_date), dn[extract(dow from p_date)::int + 1]);

  -- 1. children
  select count(*) into n_all from public.students where school_id = p_school and is_active;
  select coalesce(sum(total), 0), coalesce(sum(absent), 0), coalesce(sum(on_leave), 0), coalesce(sum(half_day), 0) into n_tot, n_abs, n_leave, n_half
    from public.attendance_days where school_id = p_school and date = p_date;
  t := t || E'\n👦 *बच्चों की उपस्थिति*\n';
  if n_tot > 0 then
    t := t || format(E'आए: *%s* / %s (%s%%)\nनहीं आए: *%s*%s%s\n', n_tot - n_abs - n_leave, n_tot, round(100.0 * (n_tot - n_abs - n_leave) / n_tot), n_abs + n_leave,
      case when n_leave > 0 then format(' (%s छुट्टी लेकर)', n_leave) else '' end, case when n_half > 0 then format(E'\nआधे दिन: %s', n_half) else '' end);
    select string_agg(format('%s: %s/%s', c.name, d.absent + d.on_leave, d.total), E'\n' order by (d.absent + d.on_leave)::numeric / greatest(d.total, 1) desc, c.sort_order) into s
      from (select * from public.attendance_days where school_id = p_school and date = p_date and absent + on_leave > 0
             order by (absent + on_leave)::numeric / greatest(total, 1) desc limit 5) d join public.classes c on c.id = d.class_id;
    if s is not null then t := t || E'_सबसे ज़्यादा नहीं आए (नहीं आए/कुल):_\n' || s || E'\n'; end if;
  end if;
  select string_agg(c.name || coalesce(' – ' || nullif(c.class_teacher, ''), ''), E'\n• ' order by c.sort_order), count(*) into s, a from public.classes c
   where c.school_id = p_school and c.is_active and exists (select 1 from public.students x where x.class_id = c.id and x.is_active)
     and not exists (select 1 from public.attendance_days d where d.class_id = c.id and d.date = p_date);
  if a > 0 then t := t || format(E'❌ *उपस्थिति नहीं लगी (%s):*\n• %s\n', a, s); else t := t || E'✅ सभी कक्षाओं की उपस्थिति लगी\n'; end if;

  -- 2. absent 3 or more days in a row
  with d as (select ad.class_id, ad.date, row_number() over (partition by ad.class_id order by ad.date desc) rn
               from public.attendance_days ad where ad.school_id = p_school and ad.date between p_date - 60 and p_date),
  x as (select st.id sid, d.rn, coalesce(m.status = 'absent', false) ab from public.students st join d on d.class_id = st.class_id
          left join public.attendance_marks m on m.student_id = st.id and m.date = d.date where st.school_id = p_school and st.is_active),
  f as (select sid, coalesce(min(rn) filter (where not ab), max(rn) + 1) - 1 k from x group by sid),
  l as (select st.full_name, c.name cls, f.k, row_number() over (order by f.k desc, c.sort_order, st.full_name) i
          from f join public.students st on st.id = f.sid join public.classes c on c.id = st.class_id where f.k >= 3)
  select string_agg(format('%s. %s (%s) – %s दिन', i, full_name, cls, k), E'\n' order by i) filter (where i <= 40), count(*) into s, a from l;
  t := t || format(E'\n🔴 *3 या ज़्यादा दिन से नहीं आ रहे: %s*\n', a);
  if a > 0 then t := t || s || E'\n'; end if;
  if a > 40 then t := t || format(E'… और %s बच्चे (ऐप में देखें)\n', a - 40); end if;

  -- 3. complaints: which teacher wrote how many today, who wrote none, and who did nothing at all in the app
  select count(*) filter (where complaint_date = p_date and record_type is distinct from 'appreciation'), count(*) filter (where complaint_date = p_date and record_type = 'appreciation'),
         count(*) filter (where status <> 'Resolved' and record_type is distinct from 'appreciation') into a, b, num2 from public.complaints where school_id = p_school and not is_archived;
  t := t || format(E'\n🗣 *आज की शिकायतें: %s* · अच्छे काम: %s\n', a, b);
  with q as (select td.name, k.c, k.g,
                    (exists (select 1 from public.attendance_days d where d.school_id = p_school and d.date = p_date and lower(trim(d.marked_by_name)) = lower(trim(td.name)))
                     or exists (select 1 from public.monthly_progress mp where mp.school_id = p_school and (mp.updated_at at time zone 'Asia/Kolkata')::date = p_date and lower(trim(mp.teacher_name)) = lower(trim(td.name)))
                     or exists (select 1 from public.result_marks m where m.school_id = p_school and (m.updated_at at time zone 'Asia/Kolkata')::date = p_date and lower(trim(m.updated_by)) = lower(trim(td.name)))) w
               from public.teacher_directory td cross join lateral (select count(*) filter (where x.record_type is distinct from 'appreciation') c, count(*) filter (where x.record_type = 'appreciation') g
                      from public.complaints x where x.school_id = p_school and x.complaint_date = p_date and not x.is_archived and lower(trim(coalesce(x.reporter_name, x.teacher_name))) = lower(trim(td.name))) k
              where td.school_id = p_school and td.is_active and td.track_activity is not false)
  select string_agg(format('• %s: %s', name, concat_ws(', ', case when c > 0 then c || ' शिकायत' end, case when g > 0 then g || ' अच्छा काम' end)), E'\n' order by c desc, g desc, name) filter (where c + g > 0),
         string_agg(name, ', ' order by name) filter (where c + g = 0 and w), string_agg(name, ', ' order by name) filter (where c + g = 0 and not w),
         count(*) filter (where c + g = 0 and w), count(*) filter (where c + g = 0 and not w) into s, s2, v_none, a, b from q;
  if s is not null then t := t || s || E'\n'; end if;
  if a > 0 then t := t || format(E'➖ *शिकायत नहीं डाली, पर दूसरा काम किया (%s):* %s\n', a, s2); end if;
  if b > 0 then t := t || format(E'❌ *आज ऐप में कुछ भी नहीं किया (%s):* %s\n', b, v_none); end if;
  t := t || format(E'कुल खुली शिकायतें: %s\n', num2);

  -- 4. work that is left
  t := t || E'\n👩‍🏫 *बाकी काम*\n';
  select e.id, e.name into v_exam from public.result_exams e join public.result_subjects r on r.exam_id = e.id join public.result_marks m on m.subject_id = r.id
   where e.school_id = p_school group by e.id, e.name, e.session order by e.session desc, count(*) desc limit 1;
  if v_exam.id is not null then
    with r as (select r.subject, c.name cls, c.sort_order so, r.sort, coalesce((select array_agg(distinct z.n) from (select ta.teacher_name n from public.teaching_assignments ta where ta.class_id = c.id and lower(ta.subject) = lower(r.subject)
                         union select tx.teacher_name from public.teaching_extra tx where tx.class_id = c.id and lower(tx.subject) = lower(r.subject)) z),
                        (select array_agg(td.name order by td.name) from public.teacher_directory td where td.is_active and td.home_class_id = c.id)) g,
                      (select count(*) from public.students x where x.class_id = c.id and x.is_active) n,
                      (select count(*) from public.result_marks m join public.students x on x.id = m.student_id and x.is_active and x.class_id = c.id where m.subject_id = r.id) k
                 from public.result_subjects r join public.classes c on c.id = r.class_id where r.exam_id = v_exam.id
                  and not exists (select 1 from public.result_locks lk where lk.exam_id = r.exam_id and lk.class_id = r.class_id)),
    u as (select coalesce(nullif(array_to_string(g, ', '), ''), 'शिक्षक तय नहीं') who, string_agg(cls || ' ' || subject || case when k > 0 then format(' (%s/%s)', k, n) else '' end, ', ' order by so, sort) w, count(*) c from r where k < n group by 1)
    select string_agg(format('• %s: %s', who, w), E'\n' order by c desc, who), sum(c) into s, a from u;
    if a > 0 then t := t || format(E'📝 *%s के अंक बाकी (%s विषय):*\n%s\n', v_exam.name, a, s); else t := t || format(E'📝 %s के सभी अंक भरे गए ✅\n', v_exam.name); end if;
  end if;

  if extract(day from p_date) <= 10 then v_m := (v_m - interval '1 month')::date; end if;
  with w as (select ta.teacher_name, (select count(*) from public.students x where x.class_id = ta.class_id and x.is_active) n,
                    (select count(distinct mp.student_id) from public.monthly_progress mp join public.students x on x.id = mp.student_id and x.is_active and x.class_id = ta.class_id
                      where mp.month = v_m and mp.subject = ta.subject) k
               from public.teaching_assignments ta join public.classes c on c.id = ta.class_id
              where c.school_id = p_school and exists (select 1 from public.teacher_directory td where td.school_id = p_school and td.is_active and td.track_activity is not false and lower(td.name) = lower(ta.teacher_name))),
  z as (select teacher_name, count(*) filter (where k < n) l, count(*) c from w group by 1)
  select sum(c - l), sum(c), string_agg(format('%s (%s)', teacher_name, l), ', ' order by l desc, teacher_name) filter (where l > 0) into a, b, s from z;
  if b > 0 then
    t := t || format(E'📅 *%s की मासिक प्रगति:* %s में से %s विषय पूरे\n', mon[extract(month from v_m)::int], b, a);
    if s is not null then t := t || 'किसके कितने विषय बाकी: ' || s || E'\n'; end if;
  end if;

  -- 5. fees
  select coalesce(sum(amount + fine), 0), count(*) into num, a from public.fee_payments where school_id = p_school and paid_on = p_date and not cancelled;
  t := t || format(E'\n💰 *आज फीस आई:* ₹%s (%s रसीद)\n', to_char(num, 'FM99,99,99,990'), a);
  return t || E'\n_SHSP ऐप से अपने आप भेजी गई_';
end $$;
revoke all on function public._daily_report_text(uuid, date) from public, anon, authenticated;
grant execute on function public._daily_report_text(uuid, date) to tenant_fn, service_role;

-- admin: settings and the text of a day
create or replace function public.daily_report(p_date date default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d date := coalesce(p_date, (now() at time zone 'Asia/Kolkata')::date); r public.daily_report_settings;
begin
  perform public._res_office();
  select * into r from public.daily_report_settings where school_id = public.current_school_id();
  return jsonb_build_object('date', d, 'text', public._daily_report_text(public.current_school_id(), d), 'enabled', coalesce(r.enabled, false), 'phone', r.phone,
    'send_time', to_char(coalesce(r.send_time, '19:00'), 'HH24:MI'), 'last_sent_at', r.last_sent_at, 'last_error', r.last_error);
end $$;

create or replace function public.daily_report_save(p_enabled boolean, p_phone text, p_time text)
returns void language plpgsql security definer set search_path = public as $$
declare v public.profiles; ph text := right(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), 10);
begin
  v := public._tw_admin();
  if ph !~ '^[6-9][0-9]{9}$' then raise exception 'Write a 10-digit mobile number'; end if;
  if p_time !~ '^(1[4-9]|2[0-2]):[0-5][0-9]$' then raise exception 'Choose a time between 2 pm and 10:59 pm'; end if;
  insert into public.daily_report_settings (school_id, enabled, phone, send_time, updated_by) values (public.current_school_id(), coalesce(p_enabled, false), ph, p_time::time, v.full_name)
    on conflict (school_id) do update set enabled = excluded.enabled, phone = excluded.phone, send_time = excluded.send_time, updated_by = excluded.updated_by, updated_at = now(), last_error = null;
  perform public._audit('DAILY_REPORT_SETTINGS', 'settings', 'daily report', jsonb_build_object('enabled', p_enabled, 'time', p_time));
end $$;

-- the schools whose report has to go now (not on Sundays and holidays; tried again for 3 hours if WhatsApp was not reachable)
create or replace function public.daily_report_due()
returns table (school_id uuid, phone text, report_date date) language sql stable security definer set search_path = public as $$
  with n as (select (now() at time zone 'Asia/Kolkata') t)
  select r.school_id, r.phone, n.t::date from public.daily_report_settings r, n
   where r.enabled and r.phone is not null and r.last_sent_on is distinct from n.t::date
     and n.t::time >= r.send_time and n.t < n.t::date + r.send_time + interval '3 hours'
     and extract(dow from n.t) <> 0 and coalesce(r.last_try_at, '-infinity') < now() - interval '4 minutes'
     and not exists (select 1 from public.attendance_holidays h where h.school_id = r.school_id and h.date = n.t::date)
$$;
revoke all on function public.daily_report_due() from public, anon, authenticated;
grant execute on function public.daily_report_due() to service_role;

do $$
declare f text;
begin
  foreach f in array array['public.daily_report(date)', 'public.daily_report_save(boolean, text, text)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
