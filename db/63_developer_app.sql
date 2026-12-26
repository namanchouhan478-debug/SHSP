-- 63: SHSP Developer app. Money of each client school (bills and payments) and
-- the list of schools that asked for a demo. Both tables are locked: only the
-- developer account reaches them, through the functions below.

create table if not exists public.dev_ledger (
  id            bigint generated always as identity primary key,
  school_id     uuid not null references public.schools(id) on delete restrict,
  kind          text not null check (kind in ('bill', 'payment')),
  amount        integer not null check (amount > 0 and amount <= 10000000),
  entry_date    date not null default ((now() at time zone 'Asia/Kolkata')::date),
  due_date      date,
  period_to     date,
  mode          text check (mode in ('cash', 'upi', 'bank', 'cheque')),
  note          text check (char_length(note) <= 300),
  receipt_no    text unique,
  ref           uuid not null unique,
  created_by    uuid,
  created_at    timestamptz not null default now(),
  cancelled_at  timestamptz,
  cancel_reason text,
  check ((kind = 'payment') = (receipt_no is not null)),
  check (kind = 'payment' or mode is null)
);
create index if not exists dev_ledger_school on public.dev_ledger (school_id, entry_date);

create table if not exists public.dev_leads (
  id           bigint generated always as identity primary key,
  school_name  text not null check (char_length(school_name) between 2 and 120),
  contact_name text check (char_length(contact_name) <= 80),
  phone        text check (phone ~ '^[6-9][0-9]{9}$'),
  place        text check (char_length(place) <= 120),
  students     integer check (students between 0 and 100000),
  status       text not null default 'new' check (status in ('new', 'talking', 'demo_done', 'trial', 'won', 'lost')),
  next_on      date,
  log          jsonb not null default '[]'::jsonb,
  ref          uuid not null unique,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

alter table public.dev_ledger enable row level security;
alter table public.dev_leads  enable row level security;
revoke all on public.dev_ledger, public.dev_leads from public, anon, authenticated;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'tenant_fn') then
    revoke all on public.dev_ledger, public.dev_leads from tenant_fn;
  end if;
end $$;

-- everything the Money and Demo screens need
create or replace function public.dev_book()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public._dev_check();
  return jsonb_build_object(
    'profile', coalesce((select value from public.app_config where key = 'dev_profile'), '{}'::jsonb),
    'ledger', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'school_id', l.school_id, 'kind', l.kind,
        'amount', l.amount, 'date', l.entry_date, 'due', l.due_date, 'period_to', l.period_to, 'mode', l.mode,
        'note', l.note, 'receipt', l.receipt_no, 'cancelled', l.cancelled_at is not null, 'reason', l.cancel_reason)
        order by l.entry_date desc, l.id desc) from public.dev_ledger l), '[]'::jsonb),
    'leads', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'school_name', d.school_name,
        'contact_name', d.contact_name, 'phone', d.phone, 'place', d.place, 'students', d.students, 'status', d.status,
        'next_on', d.next_on, 'log', d.log, 'created_at', d.created_at)
        order by d.created_at desc) from public.dev_leads d), '[]'::jsonb));
end $$;

-- a bill (what the school has to pay) or a payment (what came in).
-- p_ref: made once by the app, so a second tap never saves the same money twice.
create or replace function public.dev_money_add(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_dev public.profiles; v public.dev_ledger; v_ref uuid := (p->>'ref')::uuid; v_no text; v_y text;
        v_day date := (now() at time zone 'Asia/Kolkata')::date; v_date date; v_to date := nullif(p->>'period_to', '')::date;
begin
  v_dev := public._dev_check();
  if v_ref is null then raise exception 'Please close and open this form again'; end if;
  if coalesce(p->>'kind', '') not in ('bill', 'payment') then raise exception 'Bill or payment?'; end if;
  if coalesce(p->>'amount', '') !~ '^[0-9]{1,8}$' or (p->>'amount')::int <= 0 then raise exception 'Write the amount in rupees'; end if;
  if not exists (select 1 from public.schools where id = (p->>'school_id')::uuid) then raise exception 'School not found'; end if;
  perform pg_advisory_xact_lock(hashtext('dev_ledger'));
  select * into v from public.dev_ledger where ref = v_ref;
  if v.id is not null then return jsonb_build_object('id', v.id, 'receipt', v.receipt_no, 'again', true); end if;
  v_date := coalesce(nullif(p->>'date', '')::date, v_day);
  if v_date > v_day then raise exception 'The date cannot be in the future'; end if;
  if p->>'kind' = 'payment' then
    v_y := to_char(v_date, 'YYYY');
    select 'R-' || v_y || '-' || lpad((coalesce(max(substring(receipt_no from '[0-9]+$')::int), 0) + 1)::text, 4, '0') into v_no
      from public.dev_ledger where receipt_no like 'R-' || v_y || '-%';
  end if;
  insert into public.dev_ledger (school_id, kind, amount, entry_date, due_date, period_to, mode, note, receipt_no, ref, created_by)
  values ((p->>'school_id')::uuid, p->>'kind', (p->>'amount')::int, v_date,
          case when p->>'kind' = 'bill' then coalesce(nullif(p->>'due', '')::date, v_date) end,
          case when p->>'kind' = 'bill' then v_to end,
          case when p->>'kind' = 'payment' then coalesce(nullif(p->>'mode', ''), 'cash') end,
          nullif(btrim(coalesce(p->>'note', '')), ''), v_no, v_ref, v_dev.id)
  returning * into v;
  -- a bill for a period also moves the school's "paid until" date, never backwards
  if v.kind = 'bill' and v_to is not null then
    update public.schools set paid_until = v_to, updated_at = now()
     where id = v.school_id and (paid_until is null or paid_until < v_to);
  end if;
  return jsonb_build_object('id', v.id, 'receipt', v.receipt_no);
end $$;

-- nothing is deleted: a wrong entry is cancelled and stays visible with the reason
create or replace function public.dev_money_cancel(p_id bigint, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public._dev_check();
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Write the reason'; end if;
  update public.dev_ledger set cancelled_at = now(), cancel_reason = left(btrim(p_reason), 200)
   where id = p_id and cancelled_at is null;
  if not found then raise exception 'This entry was not found or is already cancelled'; end if;
end $$;

create or replace function public.dev_lead_save(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_id bigint := nullif(p->>'id', '')::bigint; v public.dev_leads; v_note text := left(nullif(btrim(coalesce(p->>'note', '')), ''), 500);
        v_phone text := right(regexp_replace(coalesce(p->>'phone', ''), '\D', '', 'g'), 10); v_log jsonb := '[]'::jsonb;
begin
  perform public._dev_check();
  if char_length(btrim(coalesce(p->>'school_name', ''))) < 2 then raise exception 'Write the school name'; end if;
  if v_phone <> '' and v_phone !~ '^[6-9][0-9]{9}$' then raise exception 'The mobile number must have 10 digits'; end if;
  if v_note is not null then v_log := jsonb_build_array(jsonb_build_object('at', now(), 'text', v_note)); end if;
  if v_id is null then
    if nullif(p->>'ref', '') is null then raise exception 'Please close and open this form again'; end if;
    insert into public.dev_leads (school_name, contact_name, phone, place, students, status, next_on, log, ref)
    values (btrim(p->>'school_name'), nullif(btrim(coalesce(p->>'contact_name', '')), ''), nullif(v_phone, ''),
            nullif(btrim(coalesce(p->>'place', '')), ''), nullif(p->>'students', '')::int, coalesce(nullif(p->>'status', ''), 'new'),
            nullif(p->>'next_on', '')::date, v_log, (p->>'ref')::uuid)
    on conflict (ref) do nothing returning * into v;
    if v.id is null then select * into v from public.dev_leads where ref = (p->>'ref')::uuid; end if;
  else
    update public.dev_leads set school_name = btrim(p->>'school_name'), contact_name = nullif(btrim(coalesce(p->>'contact_name', '')), ''),
      phone = nullif(v_phone, ''), place = nullif(btrim(coalesce(p->>'place', '')), ''), students = nullif(p->>'students', '')::int,
      status = coalesce(nullif(p->>'status', ''), status), next_on = nullif(p->>'next_on', '')::date,
      log = v_log || log, updated_at = now()
     where id = v_id returning * into v;
    if v.id is null then raise exception 'This school was not found'; end if;
  end if;
  return jsonb_build_object('id', v.id);
end $$;

create or replace function public.dev_lead_delete(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public._dev_check();
  delete from public.dev_leads where id = p_id;
end $$;

-- the developer's own name, mobile and UPI id for receipts and reminders
create or replace function public.dev_profile_save(p jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare v_dev public.profiles;
begin
  v_dev := public._dev_check();
  insert into public.app_config (key, value, updated_at, updated_by)
  values ('dev_profile', jsonb_build_object('company', left(btrim(coalesce(p->>'company', '')), 80), 'name', left(btrim(coalesce(p->>'name', '')), 80),
          'phone', left(btrim(coalesce(p->>'phone', '')), 20), 'upi', left(btrim(coalesce(p->>'upi', '')), 80)), now(), v_dev.full_name)
  on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = excluded.updated_by;
end $$;

revoke all on function public.dev_book(), public.dev_money_add(jsonb), public.dev_money_cancel(bigint, text),
  public.dev_lead_save(jsonb), public.dev_lead_delete(bigint), public.dev_profile_save(jsonb) from public, anon;
grant execute on function public.dev_book(), public.dev_money_add(jsonb), public.dev_money_cancel(bigint, text),
  public.dev_lead_save(jsonb), public.dev_lead_delete(bigint), public.dev_profile_save(jsonb) to authenticated;
