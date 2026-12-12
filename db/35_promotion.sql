-- =====================================================================
--  35  PROMOTION — closing a session (admin only)
--  At the end of the session the admin moves every class up:
--    pass → next class, fail → same class (detained), last class → passed out.
--  Before a student's class changes, the class and section of the closing
--  session are kept in student_sessions (made in 29), so last year's
--  results, marksheets and fee dues stay with last year's class.
--  A promotion can be undone student by student.
--  This file also makes the fee calculation (28) use the class of the
--  session it is working on.
--  Teachers do not use any of this (their app does not change).
-- =====================================================================

create table if not exists public.student_sessions (
  student_id  uuid not null references public.students(id) on delete cascade,
  session     text not null check (session ~ '^[0-9]{4}-[0-9]{2}$'),
  school_id   uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  class_id    smallint not null references public.classes(id) on delete restrict,
  section     text,
  outcome     text not null default 'promoted' check (outcome in ('promoted', 'detained', 'passed_out', 'left')),
  to_class_id smallint references public.classes(id) on delete set null,
  to_section  text,
  was_active  boolean not null default true,
  done_by     text,
  done_at     timestamptz not null default now(),
  primary key (student_id, session)
);

-- ---------------------------------------------------------------------
--  fees: the class of the session being worked on
-- ---------------------------------------------------------------------
create or replace function public._fee_calc(p_student uuid, p_session text, p_asof date)
returns jsonb language plpgsql stable set search_path = public as $$
declare
  s public.students; c public.fee_concessions; st public.fee_settings;
  v_bus boolean; v_paid numeric := 0; v_left numeric; v_flat numeric; r record;
  v_rows jsonb := '[]'::jsonb; v_amt numeric; v_alloc numeric; v_bal numeric; v_fine numeric;
  v_year numeric := 0; v_due numeric := 0; v_bal_now numeric := 0; v_bal_year numeric := 0; v_fine_total numeric := 0;
  v_gross numeric := 0; v_conc numeric := 0; v_days int; v_d numeric;
begin
  select * into s from public.students where id = p_student;
  if s.id is null then return null; end if;
  select * into c from public.fee_concessions where student_id = p_student and session = p_session;
  select * into st from public.fee_settings where school_id = s.school_id;
  v_bus := exists (select 1 from public.bus_students where student_id = p_student);
  select coalesce(sum(amount), 0) into v_paid from public.fee_payments
   where student_id = p_student and session = p_session and not cancelled;
  v_left := v_paid;
  v_flat := coalesce(c.flat_amount, 0);

  for r in
    select i.id, i.name, i.due_date,
           coalesce(sum(fs.amount) filter (where h.id is not null), 0) as gross,
           coalesce(sum(fs.amount * case when c.id is not null and (c.head_ids is null or h.id = any (c.head_ids))
                                         then c.percent / 100 else 0 end) filter (where h.id is not null), 0) as pct_off,
           coalesce(jsonb_agg(jsonb_build_object('head', h.name, 'amount', fs.amount) order by h.sort, h.name)
                    filter (where h.id is not null and fs.amount > 0), '[]'::jsonb) as heads
      from public.fee_installments i
      left join public.fee_structure fs on fs.installment_id = i.id and fs.class_id = public._stu_class(p_student, p_session)
      left join public.fee_heads h on h.id = fs.head_id and h.is_active and (h.kind <> 'bus' or v_bus)
     where i.school_id = s.school_id and i.session = p_session
     group by i.id, i.name, i.due_date, i.sort
     order by i.due_date, i.sort
  loop
    v_amt := round(r.gross - r.pct_off, 2);
    v_gross := v_gross + r.gross; v_conc := v_conc + r.pct_off;
    if v_flat > 0 and v_amt > 0 then               -- flat concession: earliest instalments first
      v_d := least(v_flat, v_amt);
      v_conc := v_conc + v_d; v_amt := v_amt - v_d; v_flat := v_flat - v_d;
    end if;
    v_alloc := least(v_left, v_amt); v_left := v_left - v_alloc;
    v_bal := v_amt - v_alloc;
    v_fine := 0;
    v_days := p_asof - (r.due_date + coalesce(st.fine_grace_days, 0));
    if v_bal > 0 and v_days > 0 and coalesce(st.fine_mode, 'none') <> 'none' then
      v_fine := case st.fine_mode when 'fixed' then st.fine_amount else st.fine_amount * v_days end;
      if st.fine_max is not null then v_fine := least(v_fine, st.fine_max); end if;
    end if;
    v_year := v_year + v_amt; v_bal_year := v_bal_year + v_bal;
    if r.due_date <= p_asof then v_due := v_due + v_amt; v_bal_now := v_bal_now + v_bal; end if;
    v_fine_total := v_fine_total + v_fine;
    v_rows := v_rows || jsonb_build_object('id', r.id, 'name', r.name, 'due_date', r.due_date, 'amount', v_amt,
      'gross', r.gross, 'paid', v_alloc, 'balance', v_bal, 'is_due', r.due_date <= p_asof,
      'overdue', v_bal > 0 and v_days > 0, 'days_late', greatest(v_days, 0), 'fine', v_fine, 'heads', r.heads);
  end loop;

  return jsonb_build_object('student_id', s.id, 'session', p_session, 'as_of', p_asof, 'on_bus', v_bus,
    'gross', v_gross, 'concession', round(v_conc, 2), 'year_total', v_year, 'due_now', v_due, 'paid', v_paid,
    'balance_now', v_bal_now, 'balance_year', v_bal_year, 'advance', greatest(v_paid - v_year, 0),
    'fine', v_fine_total, 'installments', v_rows);
end $$;

create or replace function public.fees_dues(p_session text default null, p_class_id integer default null,
                                            p_asof date default null, p_all boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session); v_today date := (now() at time zone 'Asia/Kolkata')::date;
        v_asof date := coalesce(p_asof, (now() at time zone 'Asia/Kolkata')::date); r record; v jsonb; v_out jsonb := '[]'::jsonb;
        f public.fee_followups; pr public.fee_followups; v_paid_since numeric; v_last_pay date;
begin
  perform public._fee_office();
  perform public._fee_defaults(v_s);
  for r in
    select s.id, s.full_name, s.admission_no, s.father_name, s.parent_phone,
           case when h.student_id is not null then h.section else s.section end as section, c.id as class_id, c.name as class_name, c.sort_order
      from public.students s
      left join public.student_sessions h on h.student_id = s.id and h.session = v_s
      join public.classes c on c.id = coalesce(h.class_id, s.class_id)
     where (h.student_id is not null or s.is_active) and (p_class_id is null or c.id = p_class_id)
     order by c.sort_order, 6 nulls first, s.full_name
  loop
    v := public._fee_calc(r.id, v_s, v_asof);
    if not coalesce(p_all, false) and (v->>'balance_now')::numeric <= 0 then continue; end if;
    select * into f from public.fee_followups x where x.student_id = r.id and x.session = v_s order by x.created_at desc limit 1;
    select * into pr from public.fee_followups x where x.student_id = r.id and x.session = v_s and x.promise_date is not null
     order by x.created_at desc limit 1;
    v_paid_since := 0;
    if pr.id is not null then
      select coalesce(sum(amount), 0) into v_paid_since from public.fee_payments
       where student_id = r.id and session = v_s and not cancelled and created_at >= pr.created_at;
    end if;
    select max(paid_on) into v_last_pay from public.fee_payments where student_id = r.id and session = v_s and not cancelled;
    v_out := v_out || jsonb_build_object(
      'student_id', r.id, 'full_name', r.full_name, 'admission_no', r.admission_no, 'father_name', r.father_name,
      'parent_phone', r.parent_phone, 'class_id', r.class_id, 'class_name', r.class_name, 'section', r.section,
      'year_total', v->'year_total', 'due_now', v->'due_now', 'paid', v->'paid', 'balance_now', v->'balance_now',
      'balance_year', v->'balance_year', 'fine', v->'fine', 'concession', v->'concession',
      'overdue_installments', (select count(*) from jsonb_array_elements(v->'installments') e where (e->>'overdue')::boolean),
      'oldest_due', (select min((e->>'due_date')::date) from jsonb_array_elements(v->'installments') e
                      where (e->>'is_due')::boolean and (e->>'balance')::numeric > 0),
      'last_payment', v_last_pay,
      'last_followup', case when f.id is null then null else jsonb_build_object('kind', f.kind, 'note', f.note, 'at', f.created_at, 'by', f.created_by) end,
      'next_date', (select x.next_date from public.fee_followups x where x.student_id = r.id and x.session = v_s
                     and x.next_date is not null order by x.created_at desc limit 1),
      'promise', case when pr.id is null then null else jsonb_build_object('amount', pr.promise_amount, 'date', pr.promise_date,
                   'kept', v_paid_since >= coalesce(pr.promise_amount, 0.01),
                   'broken', pr.promise_date < v_today and v_paid_since < coalesce(pr.promise_amount, 0.01)) end);
  end loop;
  return jsonb_build_object('session', v_s, 'as_of', v_asof, 'rows', v_out);
end $$;

-- ---------------------------------------------------------------------
create or replace function public._promo_admin()
returns public.profiles language plpgsql stable security definer set search_path = public as $$
declare v public.profiles;
begin
  select * into v from public.profiles where id = auth.uid() and is_active;
  if v.id is null or public.current_school_id() is null or public.my_role() <> 'admin' then
    raise exception 'Only the admin can promote students' using errcode = '42501';
  end if;
  return v;
end $$;
revoke all on function public._promo_admin() from public, anon, authenticated;
grant execute on function public._promo_admin() to tenant_fn;

create or replace function public._next_session(p_session text)
returns text language sql immutable as $$
  select format('%s-%s', left(p_session, 4)::int + 1, lpad(((left(p_session, 4)::int + 2) % 100)::text, 2, '0'))
$$;

-- the class after this one (by order), null for the last class
create or replace function public._next_class(p_class integer)
returns smallint language sql stable set search_path = public as $$
  select k2.id from public.classes k join public.classes k2 on k2.is_active and k2.sort_order > k.sort_order
   where k.id = p_class order by k2.sort_order limit 1
$$;

-- every class of the session with how many students are done
create or replace function public.promotion_status(p_session text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session);
begin
  perform public._promo_admin();
  return jsonb_build_object('session', v_s, 'next_session', public._next_session(v_s),
    'final_exam', (select jsonb_build_object('id', e.id, 'name', e.name) from public.result_exams e where e.session = v_s and e.is_final limit 1),
    'classes', coalesce((select jsonb_agg(jsonb_build_object('class_id', k.id, 'class_name', k.name, 'next_class_id', public._next_class(k.id),
                 'next_class_name', (select name from public.classes where id = public._next_class(k.id)),
                 'students', (select count(*) from public._class_students(k.id, v_s)),
                 'done', (select count(*) from public.student_sessions h where h.session = v_s and h.class_id = k.id))
               order by k.sort_order) from public.classes k where k.is_active), '[]'));
end $$;

-- the students of a class with the final result and what should happen to them
create or replace function public.promotion_preview(p_session text, p_class integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session); v_exam int; v_res jsonb := '[]'::jsonb; v_next smallint := public._next_class(p_class);
begin
  perform public._promo_admin();
  if not exists (select 1 from public.classes where id = p_class) then raise exception 'Class not found'; end if;
  select id into v_exam from public.result_exams where session = v_s and is_final limit 1;
  if v_exam is not null then v_res := coalesce(public._result_calc(v_exam, p_class::smallint, null), '[]'::jsonb); end if;
  return jsonb_build_object(
    'session', v_s, 'next_session', public._next_session(v_s), 'class_id', p_class,
    'class_name', (select name from public.classes where id = p_class),
    'next_class_id', v_next, 'next_class_name', (select name from public.classes where id = v_next),
    'final_exam', (select jsonb_build_object('id', e.id, 'name', e.name) from public.result_exams e where e.id = v_exam),
    'rows', coalesce((select jsonb_agg(jsonb_build_object(
        'student_id', s.id, 'full_name', s.full_name, 'admission_no', s.admission_no, 'father_name', s.father_name,
        'section', public._stu_section(s.id, v_s), 'is_active', s.is_active,
        'result', r->>'result', 'percent', r->'percent', 'failed_subjects', r->'failed_subjects',
        'done', h.outcome, 'done_to_class', (select name from public.classes where id = h.to_class_id), 'done_to_section', h.to_section,
        'suggest', case when coalesce(r->>'result', '') = 'fail' then 'detained'
                        when v_next is null then 'passed_out' else 'promoted' end)
        order by public._stu_section(s.id, v_s) nulls first, s.full_name)
      from public.students s
      left join public.student_sessions h on h.student_id = s.id and h.session = v_s
      left join lateral (select x from jsonb_array_elements(v_res) x where x->>'student_id' = s.id::text limit 1) rr(r) on true
     where s.id in (select public._class_students(p_class, v_s))), '[]'));
end $$;

-- p_rows: [{student_id, outcome: promoted | detained | passed_out | left, to_class_id, to_section}]
create or replace function public.promotion_apply(p_session text, p_class integer, p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_s text := public._fee_session(p_session); r jsonb; st public.students; v_out text;
        v_to smallint; v_sec text; v_n int := 0; v_skip int := 0;
begin
  v_me := public._promo_admin();
  if jsonb_typeof(coalesce(p_rows, '[]')) <> 'array' or jsonb_array_length(coalesce(p_rows, '[]')) > 2000 then raise exception 'Bad list'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    select * into st from public.students where id = (r->>'student_id')::uuid;
    if st.id is null or st.class_id <> p_class then v_skip := v_skip + 1; continue; end if;
    if exists (select 1 from public.student_sessions where student_id = st.id and session = v_s) then v_skip := v_skip + 1; continue; end if;
    v_out := r->>'outcome';
    if v_out not in ('promoted', 'detained', 'passed_out', 'left') then raise exception 'Choose what happens to %', st.full_name; end if;
    v_to := case when v_out = 'promoted' then nullif(r->>'to_class_id', '')::smallint when v_out = 'detained' then st.class_id end;
    if v_out = 'promoted' and not exists (select 1 from public.classes where id = v_to and is_active) then
      raise exception 'Choose the new class of %', st.full_name;
    end if;
    v_sec := case when v_out in ('promoted', 'detained') then coalesce(nullif(upper(btrim(r->>'to_section')), ''), st.section) end;
    insert into public.student_sessions (student_id, session, class_id, section, outcome, to_class_id, to_section, was_active, done_by)
    values (st.id, v_s, st.class_id, st.section, v_out, v_to, v_sec, st.is_active, v_me.full_name);
    if v_out in ('promoted', 'detained') then
      update public.students set class_id = v_to, section = v_sec, updated_at = now() where id = st.id;
    else
      update public.students set is_active = false, updated_at = now() where id = st.id;
    end if;
    v_n := v_n + 1;
  end loop;
  perform public._audit('STUDENTS_PROMOTED', 'student', p_class::text, jsonb_build_object('session', v_s, 'done', v_n, 'skipped', v_skip));
  return jsonb_build_object('done', v_n, 'skipped', v_skip);
end $$;

-- puts students back as they were before the promotion of that session
create or replace function public.promotion_undo(p_session text, p_students uuid[])
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_s text := public._fee_session(p_session); h public.student_sessions; v_n int := 0;
begin
  v_me := public._promo_admin();
  for h in select * from public.student_sessions where session = v_s and student_id = any (p_students) loop
    if exists (select 1 from public.student_sessions x where x.student_id = h.student_id and x.session > v_s) then
      raise exception 'A later session is already closed for this student; undo that first';
    end if;
    update public.students set class_id = h.class_id, section = h.section, is_active = h.was_active, updated_at = now() where id = h.student_id;
    delete from public.student_sessions where student_id = h.student_id and session = v_s;
    v_n := v_n + 1;
  end loop;
  perform public._audit('PROMOTION_UNDONE', 'student', v_s, jsonb_build_object('students', v_n));
  return jsonb_build_object('undone', v_n);
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.promotion_status(text)', 'public.promotion_preview(text, integer)',
                           'public.promotion_apply(text, integer, jsonb)', 'public.promotion_undo(text, uuid[])']
  loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
