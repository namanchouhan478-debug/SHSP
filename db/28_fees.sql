-- =====================================================================
--  28  FEES MANAGEMENT + FOLLOW-UP  (admin / office only)
--  * fee heads (Tuition, Admission / Annual, Exam, Bus ...), instalments
--    (quarterly by default) and a class-wise fee structure per session
--  * collect fees (cash / UPI / cheque) with receipt numbers, late fine,
--    concessions, cancel a receipt (admin)
--  * dues list, follow-up notes, promises to pay, next follow-up date,
--    WhatsApp reminder and receipt
--  * every school's fees are separate (school_id + row level security)
-- =====================================================================

create table if not exists public.fee_settings (
  school_id       uuid primary key default public.current_school_id() references public.schools(id) on delete cascade,
  next_receipt_no bigint not null default 1,
  fine_mode       text not null default 'none' check (fine_mode in ('none', 'fixed', 'per_day')),
  fine_amount     numeric(10,2) not null default 0 check (fine_amount >= 0),
  fine_grace_days integer not null default 0 check (fine_grace_days between 0 and 365),
  fine_max        numeric(10,2) check (fine_max is null or fine_max >= 0),
  updated_at      timestamptz not null default now(),
  updated_by      text
);

create table if not exists public.fee_heads (
  id         serial primary key,
  school_id  uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  name       text not null check (char_length(btrim(name)) between 2 and 60),
  kind       text not null default 'other' check (kind in ('tuition', 'admission', 'exam', 'bus', 'other')),
  sort       integer not null default 100,
  is_active  boolean not null default true,
  created_at timestamptz not null default now(),
  constraint fee_heads_name_key unique (school_id, name)
);

create table if not exists public.fee_installments (
  id         serial primary key,
  school_id  uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  session    text not null check (session ~ '^[0-9]{4}-[0-9]{2}$'),
  name       text not null check (char_length(btrim(name)) between 1 and 40),
  due_date   date not null,
  sort       integer not null default 100,
  constraint fee_installments_name_key unique (school_id, session, name)
);

create table if not exists public.fee_structure (
  id             serial primary key,
  school_id      uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  session        text not null,
  class_id       smallint not null references public.classes(id) on delete cascade,
  head_id        integer not null references public.fee_heads(id) on delete cascade,
  installment_id integer not null references public.fee_installments(id) on delete cascade,
  amount         numeric(10,2) not null default 0 check (amount >= 0 and amount <= 1000000),
  constraint fee_structure_key unique (class_id, head_id, installment_id)
);

-- one concession per student per session: a % off on chosen heads (all when
-- head_ids is null) and/or a flat yearly amount off
create table if not exists public.fee_concessions (
  id         serial primary key,
  school_id  uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  session    text not null,
  percent    numeric(5,2) not null default 0 check (percent between 0 and 100),
  head_ids   integer[],
  flat_amount numeric(10,2) not null default 0 check (flat_amount >= 0),
  reason     text,
  created_by text,
  updated_at timestamptz not null default now(),
  constraint fee_concessions_key unique (student_id, session)
);

create table if not exists public.fee_payments (
  id                 bigserial primary key,
  school_id          uuid not null default public.current_school_id() references public.schools(id) on delete restrict,
  receipt_no         text not null,
  student_id         uuid not null references public.students(id) on delete restrict,
  session            text not null,
  paid_on            date not null default ((now() at time zone 'Asia/Kolkata')::date),
  amount             numeric(10,2) not null default 0 check (amount >= 0),
  fine               numeric(10,2) not null default 0 check (fine >= 0),
  mode               text not null check (mode in ('cash', 'upi', 'cheque')),
  reference          text check (reference is null or char_length(reference) <= 80),
  note               text check (note is null or char_length(note) <= 300),
  received_by        text,
  received_by_id     uuid,
  created_at         timestamptz not null default now(),
  cancelled          boolean not null default false,
  cancelled_at       timestamptz,
  cancelled_by       text,
  cancel_reason      text,
  parent_notified_at timestamptz,
  parent_notified_by text,
  constraint fee_payments_receipt_key unique (school_id, receipt_no),
  constraint fee_payments_total_check check (amount + fine > 0)
);
create index if not exists fee_payments_student_idx on public.fee_payments (student_id, session);
create index if not exists fee_payments_paid_on_idx on public.fee_payments (school_id, paid_on);

create table if not exists public.fee_followups (
  id             bigserial primary key,
  school_id      uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  student_id     uuid not null references public.students(id) on delete cascade,
  session        text not null,
  kind           text not null check (kind in ('call', 'whatsapp', 'visit', 'note', 'promise')),
  note           text check (note is null or char_length(note) <= 500),
  promise_amount numeric(10,2) check (promise_amount is null or promise_amount > 0),
  promise_date   date,
  next_date      date,
  created_by     text,
  created_at     timestamptz not null default now()
);
create index if not exists fee_followups_student_idx on public.fee_followups (student_id, session, created_at desc);

create index if not exists fee_heads_school_idx on public.fee_heads (school_id);
create index if not exists fee_installments_school_idx on public.fee_installments (school_id, session);
create index if not exists fee_structure_school_idx on public.fee_structure (school_id, session);
create index if not exists fee_concessions_school_idx on public.fee_concessions (school_id, session);
create index if not exists fee_followups_school_idx on public.fee_followups (school_id, session);

-- ---------------------------------------------------------------------
--  school_id is always taken from the parent record (see 27)
-- ---------------------------------------------------------------------
create or replace function public._tenant_fill()
returns trigger language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  case tg_table_name
    when 'complaints', 'monthly_progress', 'monthly_summary', 'attendance_marks', 'attendance_alerts',
         'student_documents', 'ai_summaries', 'bus_students', 'bus_attendance_marks',
         'fee_concessions', 'fee_payments', 'fee_followups' then
      select school_id into v from public.students where id = new.student_id;
    when 'wa_messages' then
      if new.student_id is not null then select school_id into v from public.students where id = new.student_id; end if;
    when 'complaint_status_history', 'admin_remarks' then
      select school_id into v from public.complaints where id = new.complaint_id;
    when 'attendance_days', 'teaching_assignments', 'fee_structure' then
      select school_id into v from public.classes where id = new.class_id;
    when 'bus_attendance_days' then
      select school_id into v from public.bus_routes where id = new.route_id;
    when 'teachers' then
      select school_id into v from public.profiles where id = new.id;
    else
      v := null;
  end case;
  if v is not null then
    if new.school_id is not null and new.school_id <> v then
      raise exception 'This record belongs to another school' using errcode = '42501';
    end if;
    new.school_id := v;
  else
    new.school_id := coalesce(new.school_id, public.current_school_id());
  end if;
  if new.school_id is null and tg_table_name <> 'audit_logs' then
    raise exception 'Please log in again (school not found)' using errcode = '42501';
  end if;
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array['fee_settings','fee_heads','fee_installments','fee_structure','fee_concessions',
                           'fee_payments','fee_followups']
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke insert, update, delete on public.%I from authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to tenant_fn', t);
    execute format('drop trigger if exists a0_tenant_fill on public.%I', t);
    execute format('create trigger a0_tenant_fill before insert on public.%I for each row execute function public._tenant_fill()', t);
    execute format('drop trigger if exists a0_tenant_lock on public.%I', t);
    execute format('create trigger a0_tenant_lock before update of school_id on public.%I for each row execute function public._tenant_lock()', t);
    execute format('drop policy if exists fee_office_select on public.%I', t);
    execute format('create policy fee_office_select on public.%I for select to authenticated
                      using (public.is_office() and school_id = (select public.current_school_id()))', t);
    execute format('drop policy if exists tenant_fn_all on public.%I', t);
    execute format('create policy tenant_fn_all on public.%I for all to tenant_fn
                      using (school_id = (select public.current_school_id()))
                      with check (school_id = (select public.current_school_id()))', t);
  end loop;
end $$;
grant usage, select on all sequences in schema public to tenant_fn;

-- the payment record itself never changes (only cancel / WhatsApp mark)
create or replace function public._fee_payment_lock()
returns trigger language plpgsql set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'A fee receipt cannot be deleted. Cancel it instead.' using errcode = '42501';
  end if;
  if new.receipt_no is distinct from old.receipt_no or new.student_id is distinct from old.student_id
     or new.amount is distinct from old.amount or new.fine is distinct from old.fine
     or new.paid_on is distinct from old.paid_on or new.mode is distinct from old.mode
     or new.session is distinct from old.session or new.created_at is distinct from old.created_at
     or (old.cancelled and not new.cancelled) then
    raise exception 'A fee receipt cannot be changed. Cancel it and make a new one.' using errcode = '42501';
  end if;
  return new;
end $$;
drop trigger if exists trg_fee_payment_lock on public.fee_payments;
create trigger trg_fee_payment_lock before update or delete on public.fee_payments
  for each row execute function public._fee_payment_lock();

-- ---------------------------------------------------------------------
--  helpers
-- ---------------------------------------------------------------------
create or replace function public._fee_office()
returns public.profiles language plpgsql stable security definer set search_path = public as $$
declare v public.profiles;
begin
  select * into v from public.profiles where id = auth.uid() and is_active;
  if v.id is null or public.current_school_id() is null or public.my_role() not in ('admin', 'office_staff') then
    raise exception 'Fees are only for admin / office' using errcode = '42501';
  end if;
  return v;
end $$;
revoke all on function public._fee_office() from public, anon, authenticated;
grant execute on function public._fee_office() to tenant_fn;

create or replace function public._fee_admin()
returns public.profiles language plpgsql stable security definer set search_path = public as $$
declare v public.profiles;
begin
  v := public._fee_office();
  if public.my_role() <> 'admin' then raise exception 'Only the admin can change fee settings' using errcode = '42501'; end if;
  return v;
end $$;
revoke all on function public._fee_admin() from public, anon, authenticated;
grant execute on function public._fee_admin() to tenant_fn;

-- the default heads and quarterly instalments of a school / session
create or replace function public._fee_defaults(p_session text)
returns void language plpgsql security definer set search_path = public as $$
declare v_sch uuid := public.current_school_id(); y int := left(p_session, 4)::int;
begin
  if v_sch is null then return; end if;
  insert into public.fee_settings (school_id) values (v_sch) on conflict (school_id) do nothing;
  if not exists (select 1 from public.fee_heads where school_id = v_sch) then
    insert into public.fee_heads (school_id, name, kind, sort) values
      (v_sch, 'Tuition Fees', 'tuition', 1), (v_sch, 'Admission / Annual Fees', 'admission', 2),
      (v_sch, 'Exam Fees', 'exam', 3), (v_sch, 'Bus Fees', 'bus', 4);
  end if;
  if not exists (select 1 from public.fee_installments where school_id = v_sch and session = p_session) then
    insert into public.fee_installments (school_id, session, name, due_date, sort) values
      (v_sch, p_session, 'Q1 (April)',   make_date(y, 4, 15), 1),
      (v_sch, p_session, 'Q2 (July)',    make_date(y, 7, 15), 2),
      (v_sch, p_session, 'Q3 (October)', make_date(y, 10, 15), 3),
      (v_sch, p_session, 'Q4 (January)', make_date(y + 1, 1, 15), 4);
  end if;
end $$;
revoke all on function public._fee_defaults(text) from public, anon, authenticated;

create or replace function public._fee_session(p_session text)
returns text language sql stable set search_path = public as $$
  select case when p_session ~ '^[0-9]{4}-[0-9]{2}$' then p_session else public.academic_session_for(now()) end
$$;

/** one student's fees for a session, as of a date: instalments with amount
    (after concession), paid (oldest instalment first), balance, fine */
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
      left join public.fee_structure fs on fs.installment_id = i.id and fs.class_id = s.class_id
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
revoke all on function public._fee_calc(uuid, text, date) from public, anon, authenticated;
grant execute on function public._fee_calc(uuid, text, date) to tenant_fn;

-- ---------------------------------------------------------------------
--  setup (admin)
-- ---------------------------------------------------------------------
create or replace function public.fees_setup(p_session text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session);
begin
  perform public._fee_office();
  perform public._fee_defaults(v_s);
  return jsonb_build_object(
    'session', v_s,
    'settings', (select to_jsonb(f) - 'school_id' from public.fee_settings f where f.school_id = public.current_school_id()),
    'heads', coalesce((select jsonb_agg(to_jsonb(h) - 'school_id' order by h.sort, h.name) from public.fee_heads h), '[]'),
    'installments', coalesce((select jsonb_agg(to_jsonb(i) - 'school_id' order by i.due_date, i.sort)
                                from public.fee_installments i where i.session = v_s), '[]'),
    'structure', coalesce((select jsonb_agg(jsonb_build_object('class_id', fs.class_id, 'head_id', fs.head_id,
                                  'installment_id', fs.installment_id, 'amount', fs.amount))
                             from public.fee_structure fs where fs.session = v_s), '[]'),
    'sessions', coalesce((select jsonb_agg(distinct i.session) from public.fee_installments i), '[]'));
end $$;

create or replace function public.fees_save_head(p_id integer, p_name text, p_kind text, p_active boolean default true)
returns integer language plpgsql security definer set search_path = public as $$
declare v_id int;
begin
  perform public._fee_admin();
  if p_id is null then
    insert into public.fee_heads (name, kind, sort, is_active)
    values (btrim(p_name), coalesce(p_kind, 'other'), (select coalesce(max(sort), 0) + 1 from public.fee_heads), coalesce(p_active, true))
    returning id into v_id;
  else
    update public.fee_heads set name = btrim(p_name), kind = coalesce(p_kind, kind), is_active = coalesce(p_active, true)
     where id = p_id returning id into v_id;
    if v_id is null then raise exception 'Fee head not found'; end if;
  end if;
  perform public._audit('FEE_HEAD_SAVED', 'fees', btrim(p_name), '{}'::jsonb);
  return v_id;
end $$;

create or replace function public.fees_save_installment(p_id integer, p_session text, p_name text, p_due date, p_delete boolean default false)
returns integer language plpgsql security definer set search_path = public as $$
declare v_id int; v_s text := public._fee_session(p_session);
begin
  perform public._fee_admin();
  if coalesce(p_delete, false) then
    if exists (select 1 from public.fee_structure where installment_id = p_id and amount > 0) then
      raise exception 'This instalment has fees set in the fee structure. Make those 0 first.';
    end if;
    delete from public.fee_installments where id = p_id;
    return p_id;
  end if;
  if p_due is null then raise exception 'Choose the last date'; end if;
  if p_id is null then
    insert into public.fee_installments (session, name, due_date, sort)
    values (v_s, btrim(p_name), p_due, (select coalesce(max(sort), 0) + 1 from public.fee_installments where session = v_s))
    returning id into v_id;
  else
    update public.fee_installments set name = btrim(p_name), due_date = p_due where id = p_id returning id into v_id;
    if v_id is null then raise exception 'Instalment not found'; end if;
  end if;
  perform public._audit('FEE_INSTALMENT_SAVED', 'fees', v_s || ' ' || btrim(p_name), jsonb_build_object('due', p_due));
  return v_id;
end $$;

-- p_rows: [{head_id, installment_id, amount}] → saved for every class in p_class_ids
create or replace function public.fees_save_structure(p_session text, p_class_ids integer[], p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session); v_n int := 0; c int; r jsonb;
begin
  perform public._fee_admin();
  if coalesce(array_length(p_class_ids, 1), 0) = 0 then raise exception 'Choose a class'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 400 then raise exception 'Bad fee structure'; end if;
  foreach c in array p_class_ids loop
    if not exists (select 1 from public.classes where id = c) then raise exception 'Class not found'; end if;
    for r in select * from jsonb_array_elements(p_rows) loop
      if not exists (select 1 from public.fee_installments where id = (r->>'installment_id')::int and session = v_s) then
        raise exception 'Instalment not found';
      end if;
      if not exists (select 1 from public.fee_heads where id = (r->>'head_id')::int) then raise exception 'Fee head not found'; end if;
      insert into public.fee_structure (session, class_id, head_id, installment_id, amount)
      values (v_s, c, (r->>'head_id')::int, (r->>'installment_id')::int, greatest(coalesce(nullif(r->>'amount', '')::numeric, 0), 0))
      on conflict (class_id, head_id, installment_id) do update set amount = excluded.amount;
      v_n := v_n + 1;
    end loop;
  end loop;
  perform public._audit('FEE_STRUCTURE_SAVED', 'fees', v_s, jsonb_build_object('classes', p_class_ids, 'cells', v_n));
  return jsonb_build_object('saved', v_n);
end $$;

create or replace function public.fees_save_settings(p_fine_mode text, p_fine_amount numeric, p_grace integer, p_fine_max numeric)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles;
begin
  v_me := public._fee_admin();
  insert into public.fee_settings (school_id) values (public.current_school_id()) on conflict (school_id) do nothing;
  update public.fee_settings set fine_mode = coalesce(p_fine_mode, 'none'), fine_amount = greatest(coalesce(p_fine_amount, 0), 0),
         fine_grace_days = greatest(coalesce(p_grace, 0), 0), fine_max = p_fine_max, updated_at = now(), updated_by = v_me.full_name
   where school_id = public.current_school_id();
  perform public._audit('FEE_SETTINGS_SAVED', 'fees', null, jsonb_build_object('fine', p_fine_mode));
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.fees_save_concession(p_student uuid, p_session text, p_percent numeric, p_head_ids integer[],
                                                       p_flat numeric, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_s text := public._fee_session(p_session); v_ref text;
begin
  v_me := public._fee_admin();
  select admission_no into v_ref from public.students where id = p_student;
  if v_ref is null then raise exception 'Student not found'; end if;
  if coalesce(p_percent, 0) = 0 and coalesce(p_flat, 0) = 0 then
    delete from public.fee_concessions where student_id = p_student and session = v_s;
  else
    insert into public.fee_concessions (student_id, session, percent, head_ids, flat_amount, reason, created_by)
    values (p_student, v_s, least(greatest(coalesce(p_percent, 0), 0), 100), nullif(p_head_ids, '{}'),
            greatest(coalesce(p_flat, 0), 0), nullif(btrim(coalesce(p_reason, '')), ''), v_me.full_name)
    on conflict (student_id, session) do update set percent = excluded.percent, head_ids = excluded.head_ids,
      flat_amount = excluded.flat_amount, reason = excluded.reason, created_by = excluded.created_by, updated_at = now();
  end if;
  perform public._audit('FEE_CONCESSION_SAVED', 'student', v_ref, jsonb_build_object('percent', p_percent, 'flat', p_flat));
  return public._fee_calc(p_student, v_s, (now() at time zone 'Asia/Kolkata')::date);
end $$;

-- ---------------------------------------------------------------------
--  one student: fees, payments, follow-ups
-- ---------------------------------------------------------------------
create or replace function public.fees_student(p_student uuid, p_session text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session); v jsonb; v_today date := (now() at time zone 'Asia/Kolkata')::date;
begin
  perform public._fee_office();
  perform public._fee_defaults(v_s);
  v := public._fee_calc(p_student, v_s, v_today);
  if v is null then raise exception 'Student not found'; end if;
  return v || jsonb_build_object(
    'student', (select jsonb_build_object('id', s.id, 'full_name', s.full_name, 'admission_no', s.admission_no,
                  'father_name', s.father_name, 'parent_phone', s.parent_phone, 'class_id', s.class_id, 'class_name', c.name,
                  'section', s.section, 'photo_path', s.photo_path, 'photo_at', s.photo_at)
                from public.students s join public.classes c on c.id = s.class_id where s.id = p_student),
    'concession_row', (select to_jsonb(x) - 'school_id' from public.fee_concessions x where x.student_id = p_student and x.session = v_s),
    'payments', coalesce((select jsonb_agg(to_jsonb(p) - 'school_id' - 'received_by_id' order by p.paid_on desc, p.id desc)
                            from public.fee_payments p where p.student_id = p_student and p.session = v_s), '[]'),
    'followups', coalesce((select jsonb_agg(to_jsonb(f) - 'school_id' order by f.created_at desc)
                             from public.fee_followups f where f.student_id = p_student and f.session = v_s), '[]'));
end $$;

create or replace function public.fees_collect(p_student uuid, p_session text, p_amount numeric, p_fine numeric, p_mode text,
                                               p_reference text default null, p_note text default null, p_paid_on date default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_s text := public._fee_session(p_session); v_no bigint; v_prefix text; v_rec public.fee_payments;
        v_today date := (now() at time zone 'Asia/Kolkata')::date; v_on date := coalesce(p_paid_on, (now() at time zone 'Asia/Kolkata')::date);
begin
  v_me := public._fee_office();
  if not exists (select 1 from public.students where id = p_student) then raise exception 'Student not found'; end if;
  if coalesce(p_amount, 0) < 0 or coalesce(p_fine, 0) < 0 then raise exception 'Amount cannot be negative'; end if;
  if coalesce(p_amount, 0) + coalesce(p_fine, 0) <= 0 then raise exception 'Write the amount received'; end if;
  if coalesce(p_amount, 0) + coalesce(p_fine, 0) > 1000000 then raise exception 'Amount is too large'; end if;
  if p_mode not in ('cash', 'upi', 'cheque') then raise exception 'Choose cash, UPI or cheque'; end if;
  if p_mode in ('upi', 'cheque') and nullif(btrim(coalesce(p_reference, '')), '') is null then
    raise exception 'Write the % number', case p_mode when 'upi' then 'UPI transaction / UTR' else 'cheque' end;
  end if;
  if v_on > v_today then raise exception 'The date cannot be in the future'; end if;
  if v_on < v_today - 366 then raise exception 'The date is too old'; end if;
  perform public._fee_defaults(v_s);
  update public.fee_settings set next_receipt_no = next_receipt_no + 1
   where school_id = public.current_school_id() returning next_receipt_no - 1 into v_no;
  select coalesce(complaint_prefix, 'SCH') into v_prefix from public.school_settings where school_id = public.current_school_id();
  insert into public.fee_payments (receipt_no, student_id, session, paid_on, amount, fine, mode, reference, note,
                                   received_by, received_by_id)
  values (coalesce(v_prefix, 'SCH') || '-R-' || lpad(v_no::text, 5, '0'), p_student, v_s, v_on,
          round(coalesce(p_amount, 0), 2), round(coalesce(p_fine, 0), 2), p_mode,
          nullif(btrim(coalesce(p_reference, '')), ''), nullif(btrim(coalesce(p_note, '')), ''), v_me.full_name, v_me.id)
  returning * into v_rec;
  perform public._audit('FEE_COLLECTED', 'fees', v_rec.receipt_no,
    jsonb_build_object('amount', v_rec.amount, 'fine', v_rec.fine, 'mode', p_mode));
  return jsonb_build_object('payment', to_jsonb(v_rec) - 'school_id' - 'received_by_id',
                            'after', public._fee_calc(p_student, v_s, v_today));
end $$;

create or replace function public.fees_cancel_payment(p_id bigint, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_no text;
begin
  v_me := public._fee_admin();
  if char_length(btrim(coalesce(p_reason, ''))) < 5 then raise exception 'Write why this receipt is cancelled (at least 5 letters)'; end if;
  update public.fee_payments set cancelled = true, cancelled_at = now(), cancelled_by = v_me.full_name,
         cancel_reason = btrim(p_reason)
   where id = p_id and not cancelled returning receipt_no into v_no;
  if v_no is null then raise exception 'Receipt not found or already cancelled'; end if;
  perform public._audit('FEE_RECEIPT_CANCELLED', 'fees', v_no, jsonb_build_object('reason', btrim(p_reason)));
  return jsonb_build_object('receipt_no', v_no, 'cancelled', true);
end $$;

create or replace function public.fees_add_followup(p_student uuid, p_session text, p_kind text, p_note text,
                                                    p_promise_amount numeric default null, p_promise_date date default null,
                                                    p_next_date date default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_s text := public._fee_session(p_session); v_row public.fee_followups;
        v_today date := (now() at time zone 'Asia/Kolkata')::date;
begin
  v_me := public._fee_office();
  if not exists (select 1 from public.students where id = p_student) then raise exception 'Student not found'; end if;
  if p_kind not in ('call', 'whatsapp', 'visit', 'note', 'promise') then raise exception 'Choose what was done'; end if;
  if nullif(btrim(coalesce(p_note, '')), '') is null and p_promise_date is null and p_next_date is null then
    raise exception 'Write a note, a promise or the next follow-up date';
  end if;
  if p_promise_date is not null and p_promise_date < v_today then raise exception 'The promise date cannot be in the past'; end if;
  if p_next_date is not null and p_next_date < v_today then raise exception 'The next follow-up date cannot be in the past'; end if;
  insert into public.fee_followups (student_id, session, kind, note, promise_amount, promise_date, next_date, created_by)
  values (p_student, v_s, case when p_promise_date is not null then 'promise' else p_kind end,
          nullif(btrim(coalesce(p_note, '')), ''), case when p_promise_date is not null then p_promise_amount end,
          p_promise_date, coalesce(p_next_date, p_promise_date), v_me.full_name)
  returning * into v_row;
  return to_jsonb(v_row) - 'school_id';
end $$;

-- ---------------------------------------------------------------------
--  dues + follow-up list (one row per student)
-- ---------------------------------------------------------------------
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
    select s.id, s.full_name, s.admission_no, s.father_name, s.parent_phone, s.section, s.class_id, c.name as class_name, c.sort_order
      from public.students s join public.classes c on c.id = s.class_id
     where s.is_active and (p_class_id is null or s.class_id = p_class_id)
     order by c.sort_order, s.section nulls first, s.full_name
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
--  collection report
-- ---------------------------------------------------------------------
create or replace function public.fees_report(p_from date, p_to date)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public._fee_office();
  if p_from is null or p_to is null or p_to < p_from then raise exception 'Choose the dates'; end if;
  if p_to - p_from > 400 then raise exception 'Choose at most about one year'; end if;
  return jsonb_build_object(
    'from', p_from, 'to', p_to,
    'payments', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'receipt_no', p.receipt_no, 'paid_on', p.paid_on,
        'amount', p.amount, 'fine', p.fine, 'mode', p.mode, 'reference', p.reference, 'received_by', p.received_by,
        'cancelled', p.cancelled, 'cancel_reason', p.cancel_reason, 'cancelled_by', p.cancelled_by, 'session', p.session,
        'student_id', s.id, 'full_name', s.full_name, 'admission_no', s.admission_no, 'class_name', c.name, 'section', s.section,
        'parent_phone', s.parent_phone, 'parent_notified_at', p.parent_notified_at)
        order by p.paid_on desc, p.id desc)
      from public.fee_payments p join public.students s on s.id = p.student_id join public.classes c on c.id = s.class_id
     where p.paid_on between p_from and p_to), '[]'),
    'by_mode', coalesce((select jsonb_object_agg(mode, t) from (select mode, sum(amount + fine) t from public.fee_payments
                          where paid_on between p_from and p_to and not cancelled group by mode) x), '{}'),
    'total', (select coalesce(sum(amount + fine), 0) from public.fee_payments where paid_on between p_from and p_to and not cancelled),
    'fine_total', (select coalesce(sum(fine), 0) from public.fee_payments where paid_on between p_from and p_to and not cancelled));
end $$;

-- ---------------------------------------------------------------------
--  WhatsApp: fee reminder (kind "fees", id = student) and receipt
--  (kind "fee_receipt", id = payment)
-- ---------------------------------------------------------------------
alter table public.wa_messages drop constraint if exists wa_messages_kind_check;
alter table public.wa_messages add constraint wa_messages_kind_check
  check (kind in ('complaint', 'monthly', 'summary', 'documents', 'absence', 'fees', 'fee_receipt'));

create or replace function public.mark_parent_notified(p_kind text, p_id text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_at timestamptz; v_by text; v_ref text; v_sid uuid; v_month date;
        v_type text; v_status text; v_resolved boolean := false; v_n int;
begin
  select * into v_me from public.profiles where id = auth.uid() and is_active;
  if v_me.id is null or public.my_role() not in ('admin','office_staff') then
    raise exception 'Only admin / office can send WhatsApp messages' using errcode = '42501';
  end if;
  if p_kind = 'fees' then
    select admission_no into v_ref from public.students where id = p_id::uuid;
    if v_ref is null then raise exception 'Student not found'; end if;
    insert into public.fee_followups (student_id, session, kind, note, created_by)
    values (p_id::uuid, public.academic_session_for(now()), 'whatsapp', 'Fee reminder sent on WhatsApp', v_me.full_name);
    perform public._audit('WHATSAPP_SENT_TO_PARENT', 'fees', v_ref, '{}'::jsonb);
    return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name);
  end if;
  if p_kind = 'fee_receipt' then
    update public.fee_payments set parent_notified_at = now(), parent_notified_by = v_me.full_name
     where id = p_id::bigint and not cancelled returning receipt_no into v_ref;
    if v_ref is null then raise exception 'Receipt not found'; end if;
    perform public._audit('WHATSAPP_SENT_TO_PARENT', 'fee_receipt', v_ref, '{}'::jsonb);
    return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name);
  end if;
  if p_kind = 'absence' then
    select admission_no into v_ref from public.students where id = p_id::uuid;
    if v_ref is null then raise exception 'Student not found'; end if;
    insert into public.attendance_alerts (student_id, sent_by) values (p_id::uuid, v_me.full_name);
    perform public._audit('WHATSAPP_SENT_TO_PARENT', 'absence', v_ref, '{}'::jsonb);
    return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name);
  end if;
  if p_kind = 'documents' then
    select admission_no into v_ref from public.students where id = p_id::uuid;
    if v_ref is null then raise exception 'Student not found'; end if;
    update public.student_documents set parent_notified_at = now(), parent_notified_by = v_me.full_name,
           notify_count = notify_count + 1, updated_at = now()
     where student_id = p_id::uuid and status = 'pending';
    get diagnostics v_n = row_count;
    if v_n = 0 then raise exception 'No pending documents for this student'; end if;
    perform public._audit('WHATSAPP_SENT_TO_PARENT', 'documents', v_ref, jsonb_build_object('documents', v_n));
    return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name, 'documents', v_n);
  end if;
  if p_kind = 'complaint' then
    select parent_notified_at, parent_notified_by, complaint_no, record_type, status
      into v_at, v_by, v_ref, v_type, v_status
      from public.complaints where id = p_id::uuid and not is_archived for update;
    if v_ref is null then raise exception 'Record not found'; end if;
    if v_at is not null then
      raise exception 'Already sent to parent on % by %', to_char(v_at at time zone 'Asia/Kolkata', 'DD Mon YYYY, HH12:MI AM'), v_by;
    end if;
    if v_type = 'complaint' and v_status is distinct from 'Resolved' then
      update public.complaints set
        parent_notified_at = now(), parent_notified_by = v_me.full_name,
        status = 'Resolved',
        resolution_date = greatest(coalesce(resolution_date, (now() at time zone 'Asia/Kolkata')::date), complaint_date),
        action_taken = coalesce(nullif(btrim(coalesce(action_taken, '')), ''), 'Parent informed on WhatsApp'),
        last_updated_by = auth.uid()
      where id = p_id::uuid;
      v_resolved := true;
    else
      update public.complaints set parent_notified_at = now(), parent_notified_by = v_me.full_name where id = p_id::uuid;
    end if;
    perform public._audit('WHATSAPP_SENT_TO_PARENT', p_kind, v_ref, jsonb_build_object('resolved', v_resolved));
    return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name, 'resolved', v_resolved);
  elsif p_kind = 'monthly' then
    select m.student_id, m.month into v_sid, v_month from public.monthly_progress m where m.id = p_id::bigint;
  elsif p_kind = 'summary' then
    select x.student_id, x.month into v_sid, v_month from public.monthly_summary x where x.id = p_id::bigint;
  else
    raise exception 'Unknown record type';
  end if;
  if v_sid is null then raise exception 'Record not found'; end if;
  select admission_no || ' ' || to_char(v_month, 'YYYY-MM') into v_ref from public.students where id = v_sid;
  insert into public.monthly_summary (student_id, month) values (v_sid, v_month) on conflict (student_id, month) do nothing;
  select parent_notified_at, parent_notified_by into v_at, v_by
    from public.monthly_summary where student_id = v_sid and month = v_month for update;
  if v_at is not null then
    raise exception 'Already sent to parent on % by %', to_char(v_at at time zone 'Asia/Kolkata', 'DD Mon YYYY, HH12:MI AM'), v_by;
  end if;
  update public.monthly_summary set parent_notified_at = now(), parent_notified_by = v_me.full_name, updated_at = now()
   where student_id = v_sid and month = v_month;
  perform public._audit('WHATSAPP_SENT_TO_PARENT', 'monthly', v_ref, '{}'::jsonb);
  return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name);
end $$;

-- a failed WhatsApp send undoes the "sent" mark (fees: nothing to undo)
create or replace function public.wa_failed(p_wamid text, p_error text)
returns void language plpgsql security definer set search_path = public as $$
declare w public.wa_messages; v_sid uuid; v_month date;
begin
  select * into w from public.wa_messages where wamid = p_wamid for update;
  if w.id is null or w.status = 'failed' then return; end if;
  update public.wa_messages set status = 'failed', error = left(p_error, 500), updated_at = now() where id = w.id;
  if w.kind in ('documents', 'absence', 'fees') then return; end if;
  perform set_config('shs.wa_undo', '1', true);
  if w.kind = 'fee_receipt' then
    update public.fee_payments set parent_notified_at = null, parent_notified_by = null where id = w.record_id::bigint;
  elsif w.kind = 'complaint' then
    update public.complaints set parent_notified_at = null, parent_notified_by = null
     where id = w.record_id::uuid;
    if w.resolved and w.prev_status is not null then
      update public.complaints set
        status = w.prev_status,
        resolution_date = case when w.prev_status = 'Resolved' then resolution_date else null end,
        action_taken = case when action_taken = 'Parent informed on WhatsApp' then null else action_taken end
       where id = w.record_id::uuid and status = 'Resolved';
    end if;
  else
    if w.kind = 'monthly' then
      select student_id, month into v_sid, v_month from public.monthly_progress where id = w.record_id::bigint;
    else
      select student_id, month into v_sid, v_month from public.monthly_summary where id = w.record_id::bigint;
    end if;
    update public.monthly_summary set parent_notified_at = null, parent_notified_by = null, updated_at = now()
     where student_id = v_sid and month = v_month;
  end if;
  perform set_config('shs.wa_undo', '', true);
end $$;

-- ---------------------------------------------------------------------
--  run the fee functions as tenant_fn (only the caller's school)
-- ---------------------------------------------------------------------
do $$
declare f text;
begin
  foreach f in array array[
    'public.fees_setup(text)',
    'public.fees_save_head(integer, text, text, boolean)',
    'public.fees_save_installment(integer, text, text, date, boolean)',
    'public.fees_save_structure(text, integer[], jsonb)',
    'public.fees_save_settings(text, numeric, integer, numeric)',
    'public.fees_save_concession(uuid, text, numeric, integer[], numeric, text)',
    'public.fees_student(uuid, text)',
    'public.fees_collect(uuid, text, numeric, numeric, text, text, text, date)',
    'public.fees_cancel_payment(bigint, text)',
    'public.fees_add_followup(uuid, text, text, text, numeric, date, date)',
    'public.fees_dues(text, integer, date, boolean)',
    'public.fees_report(date, date)']
  loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
alter function public._fee_calc(uuid, text, date) owner to tenant_fn;
grant execute on function public._fee_session(text) to tenant_fn, authenticated;
grant execute on function public._fee_defaults(text) to tenant_fn;
