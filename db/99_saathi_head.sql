-- Saathi, what a principal asks: one teacher's days, toppers of every class, complaints of one kind, complaints still open, who paid, a whole class at a glance, birthdays and enquiries of a period, the report of a week or a month.
-- And what a teacher asks about himself: the work that is left, his entries, his subjects in the newest exam.
-- Only reading. Called through saathi_ext, so only for a teacher whose face is known; money only for those ticked for fees; another teacher's month only for the persons ticked as Principal.
create or replace function public._saathi_head(p_school uuid, p jsonb, p_who integer, v_fee boolean, v_boss boolean)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare x text := p->>'x'; d date := (now() at time zone 'Asia/Kolkata')::date; d1 date; d2 date; cid int; tid int; v_ses text := public.academic_session_for(now()); v_from date := make_date(left(public.academic_session_for(now()), 4)::int, 4, 1); er record; kr record; v jsonb; l jsonb := '[]'::jsonb; r jsonb; n int; v_me text;
begin
  begin d1 := nullif(p->>'d', '')::date; d2 := coalesce(nullif(p->>'d2', '')::date, d1); exception when others then return jsonb_build_object('ok', false, 'e', 'what'); end;
  if d1 is not null and (d2 < d1 or d2 - d1 > 370 or d1 < d - 800 or d1 > d + 370) then return jsonb_build_object('ok', false, 'e', 'what'); end if;
  if coalesce(p->>'c', '') ~ '^\d{1,2}$' then select id into cid from public.classes where school_id = p_school and sort_order = (p->>'c')::int and is_active limit 1;
    if cid is null then return jsonb_build_object('ok', false, 'e', 'class'); end if; end if;

  if x = 'staff1' then
    select t.id into tid from public.teacher_directory t where t.school_id = p_school and t.is_active and t.id = case when p->>'t' ~ '^\d{1,9}$' then (p->>'t')::int end;
    if tid is null then return jsonb_build_object('ok', false, 'e', 'what'); end if;
    d1 := least(coalesce(d1, d), d); d2 := least(coalesce(d2, d1), d);
    if d2 > d1 and tid is distinct from p_who and not v_boss then return jsonb_build_object('ok', false, 'e', 'boss1'); end if;
    return (select jsonb_build_object('ok', true, 'd', d1, 'd2', d2, 'work', count(*) filter (where q.status in ('full', 'in', 'out_missing', 'half', 'absent', 'leave')), 'came', count(*) filter (where q.status in ('full', 'in', 'out_missing', 'half')), 'late', count(*) filter (where q.late), 'half', count(*) filter (where q.status = 'half'),
        'leave', count(*) filter (where q.status = 'leave'), 'absent', count(*) filter (where q.status = 'absent'), 'cl', case when tid = p_who then public._staff_rules(p_school)->'cl_per_month' end, 's', case when d1 = d2 then max(q.status) end, 'in', case when d1 = d2 then to_char(max(q.in_t), 'HH24:MI') end, 'out', case when d1 = d2 then to_char(max(q.out_t), 'HH24:MI') end)
      from public._staff_days(p_school, d1, d2) q where q.teacher_id = tid);

  elsif x = 'toppers' then
    for er in select * from public.result_exams e where e.school_id = p_school and e.session = v_ses and case p->>'when' when 'test1' then e.name ~* 'test ?1' when 'test2' then e.name ~* 'test ?2' when 'test3' then e.name ~* 'test ?3' when 'test4' then e.name ~* 'test ?4' when 'half' then e.kind = 'half_yearly' when 'annual' then e.kind = 'annual' else true end order by e.sort desc, e.id desc loop
      l := '[]'::jsonb;
      for kr in select c.id, c.sort_order so from public.classes c where c.school_id = p_school and c.is_active and (cid is null or c.id = cid) order by c.sort_order loop
        v := public._result_calc(er.id, kr.id::smallint, null);
        select jsonb_build_object('so', kr.so, 'n', z->'full_name', 'v', z->'percent') into r from jsonb_array_elements(v) z where z->>'result' in ('pass', 'fail', 'supp') order by (z->>'percent')::numeric desc, z->>'full_name' limit 1;
        if r is not null then l := l || r; end if; r := null;
      end loop;
      exit when jsonb_array_length(l) > 0;
    end loop;
    return jsonb_build_object('ok', true, 'exam', er.name, 'list', l);

  elsif x = 'comp' then
    return (with q as (select z.*, k.sort_order so, s.full_name fn from public.complaints z join public.students s on s.id = z.student_id and s.is_active join public.classes k on k.id = s.class_id
        where z.school_id = p_school and not coalesce(z.is_archived, false) and z.record_type is distinct from 'appreciation' and (nullif(p->>'cat', '') is null or p->>'cat' = any (coalesce(z.categories, array[z.category]))) and (cid is null or s.class_id = cid)
          and case when d1 is null then z.academic_session = v_ses else coalesce(z.complaint_date, (z.created_at at time zone 'Asia/Kolkata')::date) between d1 and d2 end)
      select jsonb_build_object('ok', true, 'n', (select count(*) from q), 'cls', coalesce((select jsonb_agg(jsonb_build_object('so', y.so, 'v', y.v) order by y.v desc, y.so) from (select so, count(*) v from q group by 1) y), '[]'::jsonb),
        'top', coalesce((select jsonb_agg(jsonb_build_object('n', y.fn, 'so', y.so, 'v', y.v) order by y.v desc, y.fn) from (select student_id, fn, so, count(*) v from q group by 1, 2, 3 order by 4 desc, 2 limit 5) y), '[]'::jsonb)));

  elsif x = 'open' then
    return (with q as (select z.*, k.sort_order so, coalesce(z.complaint_date, (z.created_at at time zone 'Asia/Kolkata')::date) dt from public.complaints z join public.students s on s.id = z.student_id and s.is_active join public.classes k on k.id = s.class_id
        where z.school_id = p_school and z.academic_session = v_ses and not coalesce(z.is_archived, false) and z.record_type is distinct from 'appreciation' and z.status in ('Pending', 'Under Review') and (cid is null or s.class_id = cid))
      select jsonb_build_object('ok', true, 'n', (select count(*) from q), 'old', (select count(*) from q where dt < d - 7), 'first', (select min(dt) from q), 'all', (select count(*) from public.complaints z where z.school_id = p_school and z.academic_session = v_ses and not coalesce(z.is_archived, false) and z.record_type is distinct from 'appreciation' and (cid is null or exists (select 1 from public.students s where s.id = z.student_id and s.class_id = cid))),
        'cls', coalesce((select jsonb_agg(jsonb_build_object('so', y.so, 'v', y.v) order by y.v desc, y.so) from (select so, count(*) v from q group by 1) y), '[]'::jsonb),
        'by', coalesce((select jsonb_agg(jsonb_build_object('n', y.n, 'v', y.v) order by y.v desc, y.n) from (select coalesce(reporter_name, teacher_name) n, count(*) v from q group by 1 order by 2 desc limit 5) y), '[]'::jsonb)));

  elsif x in ('paid', 'nofee') then
    if not v_fee then return jsonb_build_object('ok', false, 'e', 'fees'); end if;
    if x = 'paid' then
      d1 := least(coalesce(d1, d), d); d2 := least(coalesce(d2, d1), d);
      return (with q as (select z.student_id, sum(z.amount) a, max(z.id) id from public.fee_payments z join public.students s on s.id = z.student_id where z.school_id = p_school and not z.cancelled and z.paid_on between d1 and d2 and (cid is null or s.class_id = cid) group by 1)
        select jsonb_build_object('ok', true, 'd', d1, 'd2', d2, 'n', (select count(*) from q), 'sum', (select coalesce(sum(a), 0) from q), 'list', coalesce((select jsonb_agg(jsonb_build_object('n', y.full_name, 'so', y.sort_order, 'v', y.a) order by y.id desc) from (select s.full_name, k.sort_order, q.a, q.id from q join public.students s on s.id = q.student_id join public.classes k on k.id = s.class_id order by q.id desc limit 30) y), '[]'::jsonb)));
    end if;
    return (with q as (select s.id, s.full_name fn, k.sort_order so, (public._fee_calc(s.id, v_ses, d)->>'balance_now')::numeric b from public.students s join public.classes k on k.id = s.class_id where s.school_id = p_school and s.is_active and (cid is null or s.class_id = cid) and not exists (select 1 from public.fee_payments z where z.student_id = s.id and z.session = v_ses and not z.cancelled and z.amount > 0)),
      w as (select * from q where b > 0)
      select jsonb_build_object('ok', true, 'n', (select count(*) from w), 'sum', (select coalesce(sum(b), 0) from w), 'cls', coalesce((select jsonb_agg(jsonb_build_object('so', y.so, 'v', y.v) order by y.v desc, y.so) from (select so, count(*) v from w group by 1) y), '[]'::jsonb),
        'list', coalesce((select jsonb_agg(jsonb_build_object('n', y.fn, 'so', y.so, 'v', y.b) order by y.b desc, y.fn) from (select * from w order by b desc, fn limit 15) y), '[]'::jsonb)));

  elsif x = 'klass' then
    if cid is null then return jsonb_build_object('ok', false, 'e', 'needclass'); end if;
    for er in select * from public.result_exams e where e.school_id = p_school and e.session = v_ses order by e.sort desc, e.id desc loop
      v := public._result_calc(er.id, cid::smallint, null);
      select count(*) into n from jsonb_array_elements(v) z where z->>'result' in ('pass', 'fail', 'supp');
      exit when n > 0;
    end loop;
    if n > 0 then
      r := (select jsonb_build_object('exam', er.name, 'n', count(*), 'avg', round(avg((z->>'percent')::numeric)), 'fail', count(*) filter (where z->>'result' = 'fail'), 'weak', count(*) filter (where (z->>'percent')::numeric < 40)) from jsonb_array_elements(v) z where z->>'result' in ('pass', 'fail', 'supp'))
        || jsonb_build_object('top', (select jsonb_build_object('n', z->'full_name', 'v', z->'percent') from jsonb_array_elements(v) z where z->>'result' in ('pass', 'fail', 'supp') order by (z->>'percent')::numeric desc limit 1),
          'sub', (select coalesce(jsonb_agg(jsonb_build_object('s', y.s, 'v', y.p) order by y.p), '[]'::jsonb) from (select u->>'subject' s, round(avg(100 * (u->>'total')::numeric / nullif((u->>'max')::numeric, 0))) p from jsonb_array_elements(v) z, jsonb_array_elements(z->'subjects') u where (u->>'entered')::boolean and not coalesce((u->>'absent')::boolean, false) and not coalesce((u->>'grade_only')::boolean, false) and (u->>'total') is not null group by 1) y where y.p is not null));
    end if;
    return jsonb_build_object('ok', true, 'res', r, 'att', (select round(100.0 * sum(q.present_days) / nullif(sum(q.working_days), 0)) from public.monthly_summary q join public.students s on s.id = q.student_id and s.is_active where s.class_id = cid and q.month >= v_from and q.working_days > 0),
      'low', (select count(*) from (select 1 from public.monthly_summary q join public.students s on s.id = q.student_id and s.is_active where s.class_id = cid and q.month >= v_from and q.working_days > 0 group by s.id having 100.0 * sum(q.present_days) / sum(q.working_days) < 60) y),
      'comp', (select count(*) from public.complaints z join public.students s on s.id = z.student_id and s.is_active where s.class_id = cid and z.academic_session = v_ses and not coalesce(z.is_archived, false) and z.record_type is distinct from 'appreciation'),
      'kind', (select z.category from public.complaints z join public.students s on s.id = z.student_id and s.is_active where s.class_id = cid and z.academic_session = v_ses and not coalesce(z.is_archived, false) and z.record_type is distinct from 'appreciation' group by 1 order by count(*) desc limit 1),
      'fee', case when v_fee then (select jsonb_build_object('n', count(*) filter (where b > 0), 'sum', coalesce(sum(b) filter (where b > 0), 0)) from (select (public._fee_calc(s.id, v_ses, d)->>'balance_now')::numeric b from public.students s where s.class_id = cid and s.is_active) y) end);

  elsif x = 'bday' then
    d1 := coalesce(d1, d); d2 := coalesce(d2, d1); if d2 - d1 > 62 then d2 := d1 + 62; end if;
    return jsonb_build_object('ok', true, 'list', coalesce((select jsonb_agg(jsonb_build_object('n', y.full_name, 'so', y.so, 'd', y.g) order by y.g, y.so, y.full_name) from (select s.full_name, k.sort_order so, g::date g from generate_series(d1, d2, interval '1 day') g join public.students s on s.school_id = p_school and s.is_active and to_char(s.date_of_birth, 'MM-DD') = to_char(g, 'MM-DD') join public.classes k on k.id = s.class_id where cid is null or s.class_id = cid) y), '[]'::jsonb));

  elsif x = 'enq' then
    return (select jsonb_build_object('ok', true, 'n', count(*), 'new', count(*) filter (where status = 'new'), 'called', count(*) filter (where status = 'called'), 'in', count(*) filter (where status = 'admitted'), 'no', count(*) filter (where status = 'not_coming'))
      from public.enquiries where school_id = p_school and not coalesce(removed, false) and case when d1 is null then session = (select max(session) from public.enquiries where school_id = p_school) or created_at > now() - interval '120 days' else (created_at at time zone 'Asia/Kolkata')::date between d1 and d2 end);

  elsif x = 'report' then
    if d1 is null then return jsonb_build_object('ok', false, 'e', 'what'); end if; d2 := least(d2, d); d1 := least(d1, d2);
    return jsonb_build_object('ok', true, 'd', d1, 'd2', d2, 'att', public._saathi_att(p_school, cid, d1, greatest(d2, d1 + 1))->'sum', 'run', (select count(distinct date) from public.attendance_days where school_id = p_school and total > 0 and date between d1 and d2),
      'low', (select jsonb_build_object('so', y.so, 'v', y.v) from (select k.sort_order so, round(100.0 * sum(q.total - coalesce(q.absent, 0) - coalesce(q.on_leave, 0)) / sum(q.total)) v from public.attendance_days q join public.classes k on k.id = q.class_id where q.school_id = p_school and q.date between d1 and d2 and q.total > 0 group by 1 order by 2, 1 limit 1) y),
      'comp', (select jsonb_build_object('n', count(*) filter (where z.record_type is distinct from 'appreciation'), 'g', count(*) filter (where z.record_type = 'appreciation')) from public.complaints z where z.school_id = p_school and not coalesce(z.is_archived, false) and coalesce(z.complaint_date, (z.created_at at time zone 'Asia/Kolkata')::date) between d1 and d2),
      'kind', (select z.category from public.complaints z where z.school_id = p_school and not coalesce(z.is_archived, false) and z.record_type is distinct from 'appreciation' and coalesce(z.complaint_date, (z.created_at at time zone 'Asia/Kolkata')::date) between d1 and d2 group by 1 order by count(*) desc limit 1),
      'late', (select count(*) from public._staff_days(p_school, d1, d2) q join public.teacher_directory t on t.id = q.teacher_id and t.is_active where q.late), 'off', (select count(*) from public._staff_days(p_school, d1, d2) q join public.teacher_directory t on t.id = q.teacher_id and t.is_active where q.status in ('absent', 'leave')),
      'fee', case when v_fee then (select coalesce(sum(z.amount), 0) from public.fee_payments z where z.school_id = p_school and not z.cancelled and z.paid_on between d1 and d2) end,
      'enq', (select count(*) from public.enquiries where school_id = p_school and not coalesce(removed, false) and (created_at at time zone 'Asia/Kolkata')::date between d1 and d2));

  elsif x = 'fails' then
    if cid is null then return jsonb_build_object('ok', false, 'e', 'needclass'); end if;
    for er in select * from public.result_exams e where e.school_id = p_school and e.session = v_ses and case p->>'when' when 'test1' then e.name ~* 'test ?1' when 'test2' then e.name ~* 'test ?2' when 'test3' then e.name ~* 'test ?3' when 'test4' then e.name ~* 'test ?4' when 'half' then e.kind = 'half_yearly' when 'annual' then e.kind = 'annual' else true end order by e.sort desc, e.id desc loop
      v := public._result_calc(er.id, cid::smallint, null);
      select count(*) into n from jsonb_array_elements(v) z where z->>'result' in ('pass', 'fail', 'supp');
      exit when n > 0;
    end loop;
    if coalesce(n, 0) = 0 then return jsonb_build_object('ok', true, 'n', 0, 'list', l); end if;
    return jsonb_build_object('ok', true, 'exam', er.name, 'n', n, 'list', coalesce((select jsonb_agg(jsonb_build_object('n', z->'full_name', 'v', z->'percent', 'r', z->'result',
        'sub', (select coalesce(jsonb_agg(u->'subject'), '[]'::jsonb) from jsonb_array_elements(z->'subjects') u where (u->>'entered')::boolean and not coalesce((u->>'grade_only')::boolean, false) and not coalesce((u->>'pass')::boolean, true))) order by (z->>'percent')::numeric, z->>'full_name')
      from jsonb_array_elements(v) z where z->>'result' in ('fail', 'supp')), '[]'::jsonb));

  elsif x = 'rules' then
    v := public._staff_rules(p_school);
    return jsonb_build_object('ok', true, 'start', coalesce(nullif(v->>'start', ''), '09:00'), 'late', coalesce(nullif(v->>'late_after', ''), '09:10'), 'end', coalesce(nullif(v->>'end', ''), '15:00'));

  -- ---------------- a teacher about himself: always the person whose face is known, never a name that was said
  elsif x in ('mywork', 'mycomp', 'mysub') then
    select t.name into v_me from public.teacher_directory t where t.id = p_who and t.school_id = p_school and t.is_active;
    if v_me is null then return jsonb_build_object('ok', false, 'e', 'face'); end if;
    if x = 'mywork' then
      begin v := public.nb_my_week(v_me, d); exception when others then v := '[]'::jsonb; end;
      return (select jsonb_build_object('ok', true, 'm', case when coalesce(z.marks, true) then q.m_text end, 'ml', case when coalesce(z.marks, true) then q.m_left else 0 end, 'mt', q.m_total, 'p', case when coalesce(z.progress, true) then q.p_text end, 'pl', case when coalesce(z.progress, true) then q.p_left else 0 end, 'pt', q.p_total, 'bad', q.bad, 'good', q.good,
          'nb', coalesce((select jsonb_agg(jsonb_build_object('so', c.sort_order, 's', y->'subject', 'done', y->'done') order by c.sort_order) from jsonb_array_elements(v) y join public.classes c on c.id = (y->>'class_id')::int), '[]'::jsonb), 'nbu', exists (select 1 from public.nb_checks k where k.school_id = p_school and k.week > d - 30))
        from (select 1) o left join public.teacher_reminder_settings z on z.school_id = p_school
        left join lateral public._teacher_work(p_school, d, z.exam_ids, z.months) q on q.id = p_who);
    elsif x = 'mycomp' then
      return (with q as (select w.*, k.sort_order so, st.full_name fn, coalesce(w.complaint_date, (w.created_at at time zone 'Asia/Kolkata')::date) dt from public.complaints w join public.students st on st.id = w.student_id join public.classes k on k.id = st.class_id
          where w.school_id = p_school and not coalesce(w.is_archived, false) and lower(btrim(coalesce(w.reporter_name, w.teacher_name))) = lower(btrim(v_me)) and (w.record_type = 'appreciation') is not distinct from coalesce((p->>'good')::boolean, false)
            and (cid is null or st.class_id = cid) and case when d1 is null then w.academic_session = v_ses else coalesce(w.complaint_date, (w.created_at at time zone 'Asia/Kolkata')::date) between d1 and d2 end)
        select jsonb_build_object('ok', true, 'n', (select count(*) from q), 'open', (select count(*) from q where status in ('Pending', 'Under Review')), 'done', (select count(*) from q where status in ('Resolved', 'Action Taken', 'Noted')), 'last', (select max(dt) from q),
          'list', coalesce((select jsonb_agg(jsonb_build_object('n', y.fn, 'so', y.so, 'k', y.category, 'd', y.dt, 'st', y.status) order by y.dt desc, y.created_at desc) from (select * from q order by dt desc, created_at desc limit 12) y), '[]'::jsonb),
          'top', coalesce((select jsonb_agg(jsonb_build_object('n', y.fn, 'so', y.so, 'v', y.v) order by y.v desc, y.fn) from (select student_id, fn, so, count(*) v from q group by 1, 2, 3 order by 4 desc, 2 limit 5) y), '[]'::jsonb)));
    end if;
    -- the own subjects in the newest exam that has marks (or the one that was named)
    for kr in select c.id, c.sort_order so, g.s from (select z.class_id, z.subject s from public.teaching_assignments z where z.school_id = p_school and lower(btrim(z.teacher_name)) = lower(btrim(v_me)) union select z.class_id, z.subject from public.teaching_extra z where z.school_id = p_school and lower(btrim(z.teacher_name)) = lower(btrim(v_me))) g join public.classes c on c.id = g.class_id and c.is_active where cid is null or c.id = cid order by c.sort_order, g.s limit 24 loop
      for er in select * from public.result_exams e where e.school_id = p_school and e.session = v_ses and case p->>'when' when 'test1' then e.name ~* 'test ?1' when 'test2' then e.name ~* 'test ?2' when 'test3' then e.name ~* 'test ?3' when 'test4' then e.name ~* 'test ?4' when 'half' then e.kind = 'half_yearly' when 'annual' then e.kind = 'annual' else true end order by e.sort desc, e.id desc loop
        r := (with q as (select z->>'full_name' fn, round(100 * (u->>'total')::numeric / (u->>'max')::numeric) pc from jsonb_array_elements(public._result_calc(er.id, kr.id::smallint, null)) z, jsonb_array_elements(z->'subjects') u
            where lower(btrim(u->>'subject')) = lower(btrim(kr.s)) and coalesce((u->>'entered')::boolean, false) and not coalesce((u->>'absent')::boolean, false) and not coalesce((u->>'grade_only')::boolean, false) and coalesce(u->>'max', '') ~ '^[\d.]+$' and (u->>'max')::numeric > 0 and coalesce(u->>'total', '') ~ '^[\d.]+$')
          select case when count(*) > 0 then jsonb_build_object('so', kr.so, 's', kr.s, 'exam', er.name, 'n', count(*), 'avg', round(avg(pc)), 'low', count(*) filter (where pc < 33),
            'weak', (select jsonb_agg(jsonb_build_object('n', y.fn, 'v', y.pc) order by y.pc, y.fn) from (select * from q where pc < 50 order by pc, fn limit 6) y), 'top', (select jsonb_agg(jsonb_build_object('n', y.fn, 'v', y.pc) order by y.pc desc, y.fn) from (select * from q order by pc desc, fn limit 3) y)) end from q);
        exit when r is not null;
      end loop;
      l := l || coalesce(r, jsonb_build_object('so', kr.so, 's', kr.s, 'n', 0)); r := null;
    end loop;
    return jsonb_build_object('ok', true, 'list', l);
  end if;
  return jsonb_build_object('ok', false, 'e', 'what');
end $$;
revoke all on function public._saathi_head(uuid, jsonb, integer, boolean, boolean) from public, anon, authenticated;

do $do$
declare s text; a text; b text;
begin
  select pg_get_functiondef('public.saathi_ext(text, integer, jsonb)'::regprocedure) into s;
  if position('_saathi_head' in s) > 0 then return; end if;
  a := $x$  if a = 'alerts' then return public._saathi_alerts(m.school_id); end if;$x$;
  b := $x$
  if a = 'head' then return public._saathi_head(m.school_id, p, p_who, v_known and coalesce(m.settings->'fees', '[]'::jsonb) @> to_jsonb(p_who), v_known and coalesce(m.settings->'boss', '[]'::jsonb) @> to_jsonb(p_who)); end if;$x$;
  if array_length(string_to_array(s, a), 1) <> 2 then raise exception 'saathi_ext is not as expected'; end if;
  execute replace(s, a, a || b);
end $do$;

-- ---------------------------------------------------------------- names as the microphone hears them, against the register
create or replace function public._saathi_nl(p text) returns text language sql immutable set search_path = public as $$
  select btrim(regexp_replace(
    replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(
      regexp_replace(regexp_replace(lower(coalesce(p, '')), '[^a-z ]', '', 'g'), '(^| )hr', '\1r', 'g'), 'kch', 'ksh'), 'gny', 'gy'),
      'chh', 'c'), 'ch', 'c'), 'sh', 's'), 'kh', 'k'), 'gh', 'g'), 'jh', 'j'), 'th', 't'), 'dh', 'd'), 'bh', 'b'), 'ph', 'f'), 'w', 'v'), 'z', 'j'), 'x', 'ks'), 'q', 'k'), 'aa', 'a'), 'ee', 'i'), 'oo', 'u'), 'ou', 'u'), 'au', 'u'), 'y', 'i'), 'ai', 'e'), 'ei', 'e'),
    '(.)\1+', '\1', 'g')) $$;
create or replace function public._saathi_nm(p text) returns text language sql immutable set search_path = public as $$
  select btrim(regexp_replace(public._saathi_nl(p), '([^aeiou ])a( |$)', '\1\2', 'g')) $$;
-- how well a spoken name (one spelling) fits a name of the register. 1 and more = the same sound; about .56 = the same letters with other vowels (Kritika, Kratika): she asks back then
create or replace function public._saathi_sx(p_reg text, p_q text) returns numeric language sql immutable set search_path = public, extensions as $$
  with r as (select o, l, regexp_replace(l, '([^aeiou])a$', '\1') t, case when length(translate(substr(l, 2), 'aeiouh', '')) > 1 then translate(substr(l, 2), 'aeiouh', '') else translate(substr(l, 2), 'aeiou', '') end k from unnest(string_to_array(public._saathi_nl(p_reg), ' ')) with ordinality z(l, o) where l <> ''),
       q as (select o, l, regexp_replace(l, '([^aeiou])a$', '\1') t, case when length(translate(substr(l, 2), 'aeiouh', '')) > 1 then translate(substr(l, 2), 'aeiouh', '') else translate(substr(l, 2), 'aeiou', '') end k from unnest(string_to_array(public._saathi_nl(p_q), ' ')) with ordinality z(l, o) where l <> ''),
       t1 as (select q.o, (select max(case when r.t = q.t then case when r.l = q.l then 1.07 else 1 end
                 else greatest(similarity(r.t, q.t), case when r.k = q.k and length(r.k) >= 2 and translate(left(r.l, 1), 'eiou', 'aaaa') = translate(left(q.l, 1), 'eiou', 'aaaa') then .56 else 0 end) end - case when q.o = 1 and r.o > 1 then .14 else 0 end) from r) v from q),
       -- the same surname alone is not enough: the first name has to be near too
       a as (select case when count(*) > 1 and max(v) filter (where o = 1) < .36 then least(avg(v), .45) else avg(v) end sx from t1)
  select case when (select string_agg(t, '' order by o) from q) in (select string_agg(t, '') over (order by o) from r) then greatest(1, sx) else sx end::numeric from a $$;
revoke all on function public._saathi_nl(text) from public, anon, authenticated;
revoke all on function public._saathi_nm(text) from public, anon, authenticated;
revoke all on function public._saathi_sx(text, text) from public, anon, authenticated;

do $do$ declare s text; a text; b text := 'sc as (select st.*, (select max(public._saathi_sx(st.full_name, k.z)) from jsonb_array_elements_text(case when jsonb_typeof(N) = ''array'' then (N) else ''[]''::jsonb end) with ordinality k(z, o) where k.o <= 7) sx from st)'; r record; begin
  a := $x$sc as (select st.*, (select max(z.sx) from (select (select avg((select max(case when t = qt then 1 else similarity(t, qt) end - case when qo = 1 and tn > 1 then .12 else 0 end) from unnest(st.w) with ordinality u(t, tn))) from unnest(q.w) with ordinality g(qt, qo)) sx from q where cardinality(q.w) > 0) z) sx from st)$x$;
  for r in select * from (values ('_saathi_kids', 'p_names'), ('saathi_look', 'p->''names''')) v(f, n) loop
    select pg_get_functiondef(p.oid) into s from pg_proc p join pg_namespace ns on ns.oid = p.pronamespace where ns.nspname = 'public' and p.proname = r.f;
    if s like '%_saathi_sx%' then continue; end if;
    if s is null or array_length(string_to_array(s, a), 1) <> 2 then raise exception '% is not as expected', r.f; end if;
    execute replace(s, a, replace(b, '(N)', '(' || r.n || ')')::text);
  end loop;
end $do$;
revoke all on function public._saathi_kids(uuid, jsonb, integer) from public, anon, authenticated;
