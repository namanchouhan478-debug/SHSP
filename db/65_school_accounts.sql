-- =====================================================================
--  65  SCHOOL ACCOUNTS (admin only): income, expense, teacher salary paid,
--      advances, dues to shops, month lock, report
--   acc_settings : from which day the accounts run, cash and bank on that day, locked till
--   acc_entries  : every rupee that moved (never deleted, only cancelled with a reason)
--        in  = income (besides fees)      out     = expense
--        adv_out = advance given to a teacher (not an expense yet)
--        adv_in  = advance returned in cash
--        adv_cut on a salary = the part of the salary taken against the advance
--   acc_dues     : not paid yet (udhaar) -> paid later with acc_due_pay
--   acc_bills    : photo of a bill
--  Fees come in by themselves from fee_payments (nothing is copied).
--  Safe to run again.
-- =====================================================================
create table if not exists public.acc_settings (
  school_id   uuid primary key default public.current_school_id() references public.schools(id) on delete cascade,
  start_date  date not null,
  open_cash   numeric(12,2) not null default 0,
  open_bank   numeric(12,2) not null default 0,
  lock_until  date,
  updated_by  text,
  updated_at  timestamptz not null default now()
);
create table if not exists public.acc_dues (
  id            bigint generated always as identity primary key,
  school_id     uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  party         text not null check (char_length(btrim(party)) between 1 and 120),
  head          text not null check (char_length(btrim(head)) between 1 and 60),
  note          text check (note is null or char_length(note) <= 300),
  on_date       date not null,
  amount        numeric(12,2) not null check (amount > 0 and amount <= 100000000),
  created_by    text not null,
  created_at    timestamptz not null default now(),
  cancelled     boolean not null default false,
  cancelled_by  text,
  cancelled_at  timestamptz,
  cancel_reason text
);
create table if not exists public.acc_entries (
  id            bigint generated always as identity primary key,
  school_id     uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  kind          text not null check (kind in ('in', 'out', 'adv_out', 'adv_in')),
  on_date       date not null,
  amount        numeric(12,2) not null check (amount >= 0 and amount <= 100000000),
  adv_cut       numeric(12,2) not null default 0 check (adv_cut >= 0),
  head          text not null check (char_length(btrim(head)) between 1 and 60),
  party         text check (party is null or char_length(party) <= 120),
  note          text check (note is null or char_length(note) <= 300),
  mode          text not null check (mode in ('cash', 'upi', 'bank')),
  teacher_id    integer references public.teacher_directory(id) on delete restrict,
  salary_month  date check (salary_month is null or extract(day from salary_month) = 1),
  due_id        bigint references public.acc_dues(id) on delete restrict,
  created_by    text not null,
  created_at    timestamptz not null default now(),
  cancelled     boolean not null default false,
  cancelled_by  text,
  cancelled_at  timestamptz,
  cancel_reason text,
  constraint acc_entries_money check (amount + adv_cut > 0),
  constraint acc_entries_adv check (adv_cut = 0 or (kind = 'out' and salary_month is not null)),
  constraint acc_entries_teacher check (kind not in ('adv_out', 'adv_in') or teacher_id is not null)
);
create index if not exists acc_entries_day_idx on public.acc_entries (school_id, on_date);
create index if not exists acc_entries_due_idx on public.acc_entries (due_id) where due_id is not null;
create index if not exists acc_entries_teacher_idx on public.acc_entries (teacher_id) where teacher_id is not null;
create index if not exists acc_dues_school_idx on public.acc_dues (school_id);
create unique index if not exists acc_salary_once on public.acc_entries (teacher_id, salary_month) where salary_month is not null and not cancelled;
create table if not exists public.acc_bills (
  entry_id   bigint primary key references public.acc_entries(id) on delete cascade,
  school_id  uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  photo      text not null check (photo like 'data:image/jpeg;base64,%' and char_length(photo) <= 450000)
);
create index if not exists acc_bills_school_idx on public.acc_bills (school_id);

do $$
declare t text;
begin
  foreach t in array array['acc_settings', 'acc_dues', 'acc_entries', 'acc_bills'] loop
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
-- nobody reads or writes these tables directly: only through the functions below (admin check inside)
revoke delete on public.acc_entries, public.acc_dues from tenant_fn;

-- ---------------------------------------------------------------------
--  helpers
-- ---------------------------------------------------------------------
create or replace function public._acc_today() returns date language sql stable set search_path = public as $$
  select (now() at time zone 'Asia/Kolkata')::date
$$;
-- may money be written on this day?
create or replace function public._acc_open(p_date date) returns public.acc_settings
language plpgsql stable security definer set search_path = public as $$
declare s public.acc_settings;
begin
  select * into s from public.acc_settings where school_id = public.current_school_id();
  if s.school_id is null then raise exception 'First set the day the accounts start from'; end if;
  if p_date is null then raise exception 'Choose the date'; end if;
  if p_date > public._acc_today() then raise exception 'The date cannot be after today'; end if;
  if p_date < s.start_date then raise exception 'The accounts start from %. Choose a later date.', to_char(s.start_date, 'DD Mon YYYY'); end if;
  if s.lock_until is not null and p_date <= s.lock_until then raise exception 'Accounts are locked till %. Open the month first.', to_char(s.lock_until, 'DD Mon YYYY'); end if;
  return s;
end $$;
create or replace function public._acc_money(p text, p_zero boolean default false) returns numeric
language plpgsql immutable set search_path = public as $$
declare n numeric;
begin
  begin n := round(coalesce(nullif(btrim(p), '')::numeric, 0), 2); exception when others then raise exception 'The amount is not valid'; end;
  if n = 'NaN'::numeric or n < 0 or n > 100000000 or (n = 0 and not p_zero) then raise exception 'Write the amount'; end if;
  return n;
end $$;
create or replace function public._acc_date(p text) returns date
language plpgsql immutable set search_path = public as $$
begin
  return nullif(btrim(p), '')::date;
exception when others then raise exception 'The date is not valid'; end $$;

-- every money line between two days: fees (from receipts) + the entries
create or replace function public._acc_rows(p_from date, p_to date)
returns table (src text, id bigint, on_date date, at timestamptz, kind text, head text, party text, note text, mode text,
               amount numeric, adv_cut numeric, by_name text, salary_month date, due_id bigint, bill boolean,
               cancelled boolean, cancelled_by text, cancel_reason text)
language sql stable security definer set search_path = public as $$
  select 'fee', f.id, f.paid_on, f.created_at, 'in', 'Fees', st.full_name, f.receipt_no || coalesce(' · ' || c.name, ''),
         case f.mode when 'cheque' then 'bank' else f.mode end, f.amount + f.fine, 0::numeric, f.received_by, null::date, null::bigint, false, false, null, null
    from public.fee_payments f join public.students st on st.id = f.student_id left join public.classes c on c.id = st.class_id
   where f.school_id = public.current_school_id() and not f.cancelled and f.paid_on between p_from and p_to
  union all
  select 'entry', e.id, e.on_date, e.created_at, e.kind, e.head, coalesce(e.party, td.name), e.note, e.mode, e.amount, e.adv_cut, e.created_by,
         e.salary_month, e.due_id, exists (select 1 from public.acc_bills b where b.entry_id = e.id), e.cancelled, e.cancelled_by, e.cancel_reason
    from public.acc_entries e left join public.teacher_directory td on td.id = e.teacher_id
   where e.school_id = public.current_school_id() and e.on_date between p_from and p_to
$$;
create or replace function public._acc_adv_left(p_teacher integer) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(sum(case kind when 'adv_out' then amount when 'adv_in' then -amount else -adv_cut end), 0)
    from public.acc_entries where school_id = public.current_school_id() and teacher_id = p_teacher and not cancelled
$$;

-- ---------------------------------------------------------------------
--  settings and month lock
-- ---------------------------------------------------------------------
create or replace function public.acc_settings_save(p_start date, p_cash numeric, p_bank numeric)
returns void language plpgsql security definer set search_path = public as $$
declare v public.profiles; s public.acc_settings; n int;
begin
  v := public._tw_admin();
  select * into s from public.acc_settings where school_id = public.current_school_id();
  if p_start is null or p_start > public._acc_today() then raise exception 'The start day cannot be after today'; end if;
  if p_start < public._acc_today() - 800 then raise exception 'The start day is too old'; end if;
  if p_cash is null or p_bank is null or p_cash < 0 or p_cash > 1000000000 or abs(p_bank) > 1000000000 then raise exception 'Write the cash and the bank balance'; end if;
  if s.lock_until is not null then raise exception 'A month is locked. Open it first to change the start.'; end if;
  select count(*) into n from public.acc_entries where school_id = public.current_school_id() and not cancelled and on_date < p_start;
  if n > 0 then raise exception '% entries are older than this day. Choose an earlier start day.', n; end if;
  insert into public.acc_settings (school_id, start_date, open_cash, open_bank, updated_by) values (public.current_school_id(), p_start, round(p_cash, 2), round(p_bank, 2), v.full_name)
  on conflict (school_id) do update set start_date = excluded.start_date, open_cash = excluded.open_cash, open_bank = excluded.open_bank, updated_by = excluded.updated_by, updated_at = now();
  perform public._audit('ACCOUNTS_START', 'accounts', p_start::text, jsonb_build_object('cash', p_cash, 'bank', p_bank));
end $$;

-- lock: everything up to the end of that month. open: that month and the ones after it.
create or replace function public.acc_lock(p_month date, p_on boolean)
returns date language plpgsql security definer set search_path = public as $$
declare v public.profiles; s public.acc_settings; m1 date := date_trunc('month', p_month)::date; m2 date := (date_trunc('month', p_month) + interval '1 month - 1 day')::date; r date;
begin
  v := public._tw_admin();
  select * into s from public.acc_settings where school_id = public.current_school_id() for update;
  if s.school_id is null then raise exception 'First set the day the accounts start from'; end if;
  if p_on then
    if m2 >= public._acc_today() then raise exception 'This month is not over yet'; end if;
    if m2 < s.start_date then raise exception 'The accounts had not started in this month'; end if;
    r := greatest(coalesce(s.lock_until, m2), m2);
  else
    if s.lock_until is null or s.lock_until < m1 then raise exception 'This month is not locked'; end if;
    r := case when m1 <= s.start_date then null else m1 - 1 end;
  end if;
  update public.acc_settings set lock_until = r, updated_by = v.full_name, updated_at = now() where school_id = s.school_id;
  perform public._audit(case when p_on then 'ACCOUNTS_LOCKED' else 'ACCOUNTS_OPENED' end, 'accounts', to_char(m1, 'YYYY-MM'), jsonb_build_object('locked_till', r));
  return r;
end $$;

-- ---------------------------------------------------------------------
--  income / expense.  p = { kind: in|out, amount, head, party, note, mode: cash|upi|bank|due, date, bill }
--  mode 'due' (expense only) = not paid yet
-- ---------------------------------------------------------------------
create or replace function public.acc_entry_save(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.profiles; d date; a numeric; v_id bigint; h text := btrim(coalesce(p->>'head', '')); pt text := nullif(btrim(coalesce(p->>'party', '')), ''); nt text := nullif(btrim(coalesce(p->>'note', '')), ''); b text := nullif(p->>'bill', '');
begin
  v := public._tw_admin();
  d := public._acc_date(p->>'date'); a := public._acc_money(p->>'amount');
  perform public._acc_open(d);
  if coalesce(p->>'kind', '') not in ('in', 'out') then raise exception 'Choose income or expense'; end if;
  if char_length(h) not between 1 and 60 then raise exception 'Choose what it is for'; end if;
  if char_length(pt) > 120 or char_length(nt) > 300 then raise exception 'The text is too long'; end if;
  if p->>'mode' = 'due' then
    if p->>'kind' <> 'out' then raise exception 'Choose cash, UPI or bank'; end if;
    if pt is null then raise exception 'Write who has to be paid'; end if;
    insert into public.acc_dues (party, head, note, on_date, amount, created_by) values (pt, h, nt, d, a, v.full_name) returning id into v_id;
    perform public._audit('ACCOUNTS_DUE', 'accounts', v_id::text, jsonb_build_object('amount', a, 'party', pt, 'head', h));
    return jsonb_build_object('due', v_id);
  end if;
  if coalesce(p->>'mode', '') not in ('cash', 'upi', 'bank') then raise exception 'Choose cash, UPI or bank'; end if;
  insert into public.acc_entries (kind, on_date, amount, head, party, note, mode, created_by)
  values (p->>'kind', d, a, h, pt, nt, p->>'mode', v.full_name) returning id into v_id;
  if b is not null then insert into public.acc_bills (entry_id, photo) values (v_id, b); end if;
  perform public._audit(case p->>'kind' when 'in' then 'ACCOUNTS_INCOME' else 'ACCOUNTS_EXPENSE' end, 'accounts', v_id::text, jsonb_build_object('amount', a, 'head', h, 'party', pt, 'mode', p->>'mode', 'date', d));
  return jsonb_build_object('id', v_id);
end $$;

create or replace function public.acc_entry_cancel(p_id bigint, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare v public.profiles; e public.acc_entries;
begin
  v := public._tw_admin();
  select * into e from public.acc_entries where id = p_id and school_id = public.current_school_id() for update;
  if e.id is null then raise exception 'Entry not found'; end if;
  if e.cancelled then raise exception 'This entry is already cancelled'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Write why it is cancelled'; end if;
  perform public._acc_open(e.on_date);
  if e.kind = 'adv_out' then
    perform 1 from public.teacher_directory where id = e.teacher_id for update;
    if public._acc_adv_left(e.teacher_id) < e.amount then raise exception 'Part of this advance was already returned or cut from a salary. Cancel that first.'; end if;
  end if;
  update public.acc_entries set cancelled = true, cancelled_by = v.full_name, cancelled_at = now(), cancel_reason = left(btrim(p_reason), 200) where id = p_id;
  perform public._audit('ACCOUNTS_CANCELLED', 'accounts', p_id::text, jsonb_build_object('amount', e.amount, 'head', e.head, 'reason', left(btrim(p_reason), 200)));
end $$;

create or replace function public.acc_due_pay(p_due bigint, p_amount numeric, p_mode text, p_date date, p_note text default null)
returns numeric language plpgsql security definer set search_path = public as $$
declare v public.profiles; u public.acc_dues; paid numeric; a numeric := round(p_amount, 2);
begin
  v := public._tw_admin();
  select * into u from public.acc_dues where id = p_due and school_id = public.current_school_id() for update;
  if u.id is null or u.cancelled then raise exception 'This due was not found'; end if;
  perform public._acc_open(p_date);
  if p_date < u.on_date then raise exception 'It was taken on %. It cannot be paid before that.', to_char(u.on_date, 'DD Mon YYYY'); end if;
  if coalesce(p_mode, '') not in ('cash', 'upi', 'bank') then raise exception 'Choose cash, UPI or bank'; end if;
  select coalesce(sum(amount), 0) into paid from public.acc_entries where due_id = p_due and not cancelled;
  if a is null or a <= 0 then raise exception 'Write the amount'; end if;
  if a > u.amount - paid then raise exception 'Only % is left to pay', u.amount - paid; end if;
  insert into public.acc_entries (kind, on_date, amount, head, party, note, mode, due_id, created_by)
  values ('out', p_date, a, u.head, u.party, nullif(left(btrim(coalesce(p_note, u.note, '')), 300), ''), p_mode, p_due, v.full_name);
  perform public._audit('ACCOUNTS_DUE_PAID', 'accounts', p_due::text, jsonb_build_object('amount', a, 'party', u.party, 'mode', p_mode));
  return u.amount - paid - a;
end $$;

create or replace function public.acc_due_cancel(p_due bigint, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare v public.profiles; u public.acc_dues;
begin
  v := public._tw_admin();
  select * into u from public.acc_dues where id = p_due and school_id = public.current_school_id() for update;
  if u.id is null or u.cancelled then raise exception 'This due was not found'; end if;
  if exists (select 1 from public.acc_entries where due_id = p_due and not cancelled) then raise exception 'Some of it is already paid. Cancel that payment first.'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Write why it is cancelled'; end if;
  perform public._acc_open(u.on_date);
  update public.acc_dues set cancelled = true, cancelled_by = v.full_name, cancelled_at = now(), cancel_reason = left(btrim(p_reason), 200) where id = p_due;
  perform public._audit('ACCOUNTS_DUE_CANCELLED', 'accounts', p_due::text, jsonb_build_object('amount', u.amount, 'party', u.party, 'reason', p_reason));
end $$;

-- p_back false = advance given, true = returned in cash / UPI
create or replace function public.acc_advance(p_teacher integer, p_amount numeric, p_mode text, p_date date, p_back boolean, p_note text default null)
returns numeric language plpgsql security definer set search_path = public as $$
declare v public.profiles; n text; a numeric := round(p_amount, 2); lf numeric;
begin
  v := public._tw_admin();
  select name into n from public.teacher_directory where id = p_teacher and school_id = public.current_school_id() for update;
  if n is null then raise exception 'Choose the teacher'; end if;
  perform public._acc_open(p_date);
  if a is null or a <= 0 or a > 10000000 then raise exception 'Write the amount'; end if;
  if coalesce(p_mode, '') not in ('cash', 'upi', 'bank') then raise exception 'Choose cash, UPI or bank'; end if;
  lf := public._acc_adv_left(p_teacher);
  if p_back and a > lf then raise exception 'Only % is left from the advance of %', lf, n; end if;
  insert into public.acc_entries (kind, on_date, amount, head, note, mode, teacher_id, created_by)
  values (case when p_back then 'adv_in' else 'adv_out' end, p_date, a, case when p_back then 'Advance returned' else 'Advance given' end,
          nullif(left(btrim(coalesce(p_note, '')), 300), ''), p_mode, p_teacher, v.full_name);
  perform public._audit(case when p_back then 'ADVANCE_RETURNED' else 'ADVANCE_GIVEN' end, 'teacher', n, jsonb_build_object('amount', a, 'mode', p_mode, 'date', p_date));
  return lf + case when p_back then -a else a end;
end $$;

-- ---------------------------------------------------------------------
--  teacher salary: how much comes from Teacher Attendance → Salary; here it is marked as PAID
-- ---------------------------------------------------------------------
create or replace function public.acc_salary_pay(p_teacher integer, p_month date, p_expect numeric, p_adv_cut numeric, p_mode text, p_date date, p_note text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.profiles; n text; m1 date := date_trunc('month', p_month)::date; sl public.staff_salary_slips; v_net numeric; lf numeric; ac numeric := round(coalesce(p_adv_cut, 0), 2);
begin
  v := public._tw_admin();
  select name into n from public.teacher_directory where id = p_teacher and school_id = public.current_school_id() for update;
  if n is null then raise exception 'Teacher not found'; end if;
  perform public._acc_open(p_date);
  if coalesce(p_mode, '') not in ('cash', 'upi', 'bank') then raise exception 'Choose cash, UPI or bank'; end if;
  if exists (select 1 from public.acc_entries where teacher_id = p_teacher and salary_month = m1 and not cancelled) then raise exception 'The % salary of % is already paid', to_char(m1, 'Mon YYYY'), n; end if;
  if (m1 + interval '1 month')::date > public._acc_today() then raise exception 'This month is not over yet. Pay the salary after the month ends, or give an advance.'; end if;
  if p_date < (m1 + interval '1 month')::date then raise exception 'The payment day must be after the month'; end if;
  if not exists (select 1 from public.staff_salary_slips where teacher_id = p_teacher and month = m1 and status = 'final') then
    perform public.staff_salary_finalize(m1, array[p_teacher]);   -- the attendance of that month is locked for this teacher from now on
  end if;
  select * into sl from public.staff_salary_slips where teacher_id = p_teacher and month = m1 and status = 'final';
  if sl.id is null then raise exception 'No salary is set for %', n; end if;
  v_net := round(coalesce((sl.data->>'monthly')::numeric, 0) - coalesce((sl.data->>'cut')::numeric, 0) - sl.other_cut + sl.extra, 2);
  if v_net <= 0 then raise exception 'Nothing is to be paid to % for this month', n; end if;
  if p_expect is not null and round(p_expect, 2) <> v_net then raise exception 'The salary has changed (now %). Please open it again.', v_net; end if;
  lf := public._acc_adv_left(p_teacher);
  if ac < 0 or ac > v_net then raise exception 'The advance cut is not valid'; end if;
  if ac > lf then raise exception 'Only % is left from the advance', lf; end if;
  insert into public.acc_entries (kind, on_date, amount, adv_cut, head, note, mode, teacher_id, salary_month, created_by)
  values ('out', p_date, v_net - ac, ac, 'Salary', nullif(left(btrim(coalesce(p_note, '')), 300), ''), p_mode, p_teacher, m1, v.full_name);
  perform public._audit('SALARY_PAID', 'teacher', n, jsonb_build_object('month', to_char(m1, 'YYYY-MM'), 'paid', v_net - ac, 'advance_cut', ac, 'mode', p_mode, 'date', p_date));
  return jsonb_build_object('paid', v_net - ac, 'advance_left', lf - ac, 'slip_no', sl.slip_no);
end $$;

-- a paid salary cannot be opened again (cancel the payment first)
create or replace function public.staff_salary_reopen(p_teacher integer, p_month date)
returns void language plpgsql security definer set search_path = public as $$
declare v public.profiles; n text; m1 date := date_trunc('month', p_month)::date;
begin
  v := public._tw_admin();
  select name into n from public.teacher_directory where id = p_teacher and school_id = public.current_school_id();
  if n is null then raise exception 'Teacher not found'; end if;
  if exists (select 1 from public.acc_entries where school_id = public.current_school_id() and teacher_id = p_teacher and salary_month = m1 and not cancelled) then
    raise exception 'This salary is already paid. Cancel the payment in School Accounts first.';
  end if;
  update public.staff_salary_slips set status = 'draft', updated_by = v.full_name, updated_at = now()
   where teacher_id = p_teacher and month = m1 and status = 'final';
  if not found then raise exception 'This salary is not final'; end if;
  perform public._audit('STAFF_SALARY_REOPENED', 'teacher', n, jsonb_build_object('month', to_char(m1, 'YYYY-MM')));
end $$;

create or replace function public.acc_salary(p_month date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare m1 date := date_trunc('month', p_month)::date;
begin
  perform public._tw_admin();
  return jsonb_build_object(
    'paid', coalesce((select jsonb_agg(jsonb_build_object('teacher_id', e.teacher_id, 'id', e.id, 'amount', e.amount, 'adv_cut', e.adv_cut, 'on_date', e.on_date, 'mode', e.mode, 'by', e.created_by, 'note', e.note))
              from public.acc_entries e where e.school_id = public.current_school_id() and e.salary_month = m1 and not e.cancelled), '[]'::jsonb),
    'advance', coalesce((select jsonb_object_agg(q.teacher_id, q.l) from (select teacher_id, public._acc_adv_left(teacher_id) as l from public.acc_entries
              where school_id = public.current_school_id() and teacher_id is not null group by teacher_id) q where q.l > 0), '{}'::jsonb));
end $$;

-- ---------------------------------------------------------------------
--  screens
-- ---------------------------------------------------------------------
create or replace function public.acc_home(p_date date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare s public.acc_settings; d date := coalesce(p_date, public._acc_today()); m1 date; r jsonb;
begin
  perform public._tw_admin();
  select * into s from public.acc_settings where school_id = public.current_school_id();
  if s.school_id is null then return jsonb_build_object('settings', null); end if;
  m1 := greatest(date_trunc('month', d)::date, s.start_date);
  with a as (select x.*, case when x.kind in ('in', 'adv_in') then x.amount else -x.amount end as mv from public._acc_rows(s.start_date, d) x where not x.cancelled)
  select jsonb_build_object(
    'cash', s.open_cash + coalesce(sum(mv) filter (where mode = 'cash'), 0), 'bank', s.open_bank + coalesce(sum(mv) filter (where mode <> 'cash'), 0),
    'day_in', coalesce(sum(amount) filter (where on_date = d and kind = 'in'), 0), 'day_out', coalesce(sum(amount + adv_cut) filter (where on_date = d and kind = 'out'), 0),
    'day_adv', coalesce(sum(amount) filter (where on_date = d and kind = 'adv_out'), 0),
    'm_in', coalesce(sum(amount) filter (where on_date >= m1 and kind = 'in'), 0), 'm_out', coalesce(sum(amount + adv_cut) filter (where on_date >= m1 and kind = 'out'), 0))
    into r from a;
  return r || jsonb_build_object('date', d, 'settings', jsonb_build_object('start_date', s.start_date, 'open_cash', s.open_cash, 'open_bank', s.open_bank, 'lock_until', s.lock_until),
    'heads', coalesce((select jsonb_agg(jsonb_build_object('head', q.head, 'amount', q.a) order by q.a desc) from (
               select x.head, sum(x.amount + x.adv_cut) as a from public._acc_rows(m1, d) x where x.kind = 'out' and not x.cancelled group by 1) q), '[]'::jsonb),
    'rows', case when d < s.start_date then '[]'::jsonb else coalesce((select jsonb_agg(to_jsonb(x) order by x.at) from public._acc_rows(d, d) x), '[]'::jsonb) end);
end $$;

create or replace function public.acc_ledger(p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare s public.acc_settings; f date;
begin
  perform public._tw_admin();
  select * into s from public.acc_settings where school_id = public.current_school_id();
  if s.school_id is null then raise exception 'First set the day the accounts start from'; end if;
  if p_to < p_from or p_to - p_from > 400 then raise exception 'Choose the dates again'; end if;
  f := greatest(p_from, s.start_date);
  return jsonb_build_object('from', f, 'to', p_to,
    'open_cash', s.open_cash + coalesce((select sum(case when kind in ('in', 'adv_in') then amount else -amount end) from public._acc_rows(s.start_date, f - 1) where not cancelled and mode = 'cash'), 0),
    'open_bank', s.open_bank + coalesce((select sum(case when kind in ('in', 'adv_in') then amount else -amount end) from public._acc_rows(s.start_date, f - 1) where not cancelled and mode <> 'cash'), 0),
    'rows', coalesce((select jsonb_agg(to_jsonb(x) order by x.on_date, x.at) from public._acc_rows(f, p_to) x), '[]'::jsonb));
end $$;

create or replace function public.acc_report(p_session text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare s public.acc_settings; a date; b date;
begin
  perform public._tw_admin();
  if coalesce(p_session, '') !~ '^\d{4}-\d{2}$' then raise exception 'Choose the session'; end if;
  select * into s from public.acc_settings where school_id = public.current_school_id();
  if s.school_id is null then return jsonb_build_object('settings', null); end if;
  a := greatest(make_date(left(p_session, 4)::int, 4, 1), s.start_date);
  b := least(make_date(left(p_session, 4)::int + 1, 3, 31), public._acc_today());
  if b < a then return jsonb_build_object('start_date', s.start_date, 'lock_until', s.lock_until, 'months', '[]'::jsonb, 'heads', '[]'::jsonb, 'in_heads', '[]'::jsonb); end if;
  return jsonb_build_object('start_date', s.start_date, 'lock_until', s.lock_until,
    'months', (select jsonb_agg(jsonb_build_object('month', to_char(g.m, 'YYYY-MM'), 'income', coalesce(q.i, 0), 'fees', coalesce(q.f, 0), 'expense', coalesce(q.o, 0), 'salary', coalesce(q.sal, 0)) order by g.m)
                 from (select generate_series(date_trunc('month', a), date_trunc('month', b), interval '1 month')::date as m) g
                 left join (select date_trunc('month', on_date)::date as m, sum(amount) filter (where kind = 'in') as i, sum(amount) filter (where src = 'fee') as f,
                                   sum(amount + adv_cut) filter (where kind = 'out') as o, sum(amount + adv_cut) filter (where kind = 'out' and head = 'Salary') as sal
                              from public._acc_rows(a, b) where not cancelled group by 1) q on q.m = g.m),
    'heads', coalesce((select jsonb_agg(jsonb_build_object('head', h.head, 'amount', h.t) order by h.t desc) from (select head, sum(amount + adv_cut) as t from public._acc_rows(a, b) where kind = 'out' and not cancelled group by 1) h), '[]'::jsonb),
    'in_heads', coalesce((select jsonb_agg(jsonb_build_object('head', h.head, 'amount', h.t) order by h.t desc) from (select head, sum(amount) as t from public._acc_rows(a, b) where kind = 'in' and not cancelled group by 1) h), '[]'::jsonb));
end $$;

create or replace function public.acc_dues_list()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare sch uuid;
begin
  perform public._tw_admin();
  sch := public.current_school_id();
  return jsonb_build_object(
    'pay', coalesce((select jsonb_agg(jsonb_build_object('id', u.id, 'party', u.party, 'head', u.head, 'note', u.note, 'on_date', u.on_date, 'amount', u.amount, 'paid', q.p, 'by', u.created_by) order by (u.amount > q.p) desc, u.on_date)
              from public.acc_dues u cross join lateral (select coalesce(sum(e.amount), 0) as p from public.acc_entries e where e.due_id = u.id and not e.cancelled) q
             where u.school_id = sch and not u.cancelled and (u.amount > q.p or u.on_date > public._acc_today() - 60)), '[]'::jsonb),
    'advance', coalesce((select jsonb_agg(jsonb_build_object('teacher_id', td.id, 'name', td.name, 'given', q.g, 'back', q.b, 'left', q.g - q.b, 'since', q.d) order by (q.g > q.b) desc, td.name)
              from (select teacher_id, sum(amount) filter (where kind = 'adv_out') as g, coalesce(sum(case when kind = 'adv_in' then amount when kind = 'out' then adv_cut end), 0) as b, min(on_date) filter (where kind = 'adv_out') as d
                      from public.acc_entries where school_id = sch and teacher_id is not null and not cancelled group by 1) q
              join public.teacher_directory td on td.id = q.teacher_id where q.g > 0), '[]'::jsonb));
end $$;

create or replace function public.acc_bill(p_id bigint)
returns text language plpgsql stable security definer set search_path = public as $$
begin
  perform public._tw_admin();
  return (select photo from public.acc_bills where entry_id = p_id and school_id = public.current_school_id());
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.acc_settings_save(date, numeric, numeric)', 'public.acc_lock(date, boolean)', 'public.acc_entry_save(jsonb)', 'public.acc_entry_cancel(bigint, text)',
                           'public.acc_due_pay(bigint, numeric, text, date, text)', 'public.acc_due_cancel(bigint, text)', 'public.acc_advance(integer, numeric, text, date, boolean, text)',
                           'public.acc_salary_pay(integer, date, numeric, numeric, text, date, text)', 'public.staff_salary_reopen(integer, date)', 'public.acc_salary(date)',
                           'public.acc_home(date)', 'public.acc_ledger(date, date)', 'public.acc_report(text)', 'public.acc_dues_list()', 'public.acc_bill(bigint)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['public._acc_today()', 'public._acc_open(date)', 'public._acc_money(text, boolean)', 'public._acc_date(text)', 'public._acc_rows(date, date)', 'public._acc_adv_left(integer)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to tenant_fn', f);
  end loop;
end $$;
