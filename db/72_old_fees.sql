-- =====================================================================
--  72  OLD FEES  (a school that starts with the app in the middle of a session)
--  For each child of the session:
--    paid      already paid for this session before the app (no receipt is made)
--    prev_due  balance of the last session
--  Both go into the fees of the child. They are not in "Collection", not in
--  today's money and not in School Accounts, because no money came today.
--  When the totals match the register the admin locks it.
-- =====================================================================
create table if not exists public.fee_opening (
  student_id uuid not null references public.students(id) on delete cascade,
  session    text not null,
  school_id  uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  paid       numeric(10,2) not null default 0 check (paid between 0 and 1000000),
  prev_due   numeric(10,2) not null default 0 check (prev_due between 0 and 1000000),
  note       text check (note is null or char_length(note) <= 200),
  updated_by text,
  updated_at timestamptz not null default now(),
  primary key (student_id, session)
);
create index if not exists fee_opening_school on public.fee_opening (school_id, session);
create table if not exists public.fee_opening_lock (
  school_id uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  session   text not null,
  locked    boolean not null default false,
  by_name   text,
  at        timestamptz not null default now(),
  primary key (school_id, session)
);
alter table public.fee_opening enable row level security;
alter table public.fee_opening_lock enable row level security;
revoke all on public.fee_opening, public.fee_opening_lock from public, anon, authenticated;
grant select, insert, update, delete on public.fee_opening, public.fee_opening_lock to tenant_fn;
drop policy if exists fee_opening_t on public.fee_opening;
create policy fee_opening_t on public.fee_opening to tenant_fn using (school_id = public.current_school_id()) with check (school_id = public.current_school_id());
drop policy if exists fee_opening_lock_t on public.fee_opening_lock;
create policy fee_opening_lock_t on public.fee_opening_lock to tenant_fn using (school_id = public.current_school_id()) with check (school_id = public.current_school_id());

do $$
declare d text; n text; k text;
begin
  d := pg_get_functiondef('public._fee_calc(uuid,text,date)'::regprocedure);
  if position('fee_opening' in d) = 0 then
    n := replace(d, 'v_new boolean;', 'v_new boolean; v_op numeric := 0; v_prev numeric := 0; v_pp numeric := 0; v_start date;');
    -- new money pays the last session's balance first; money paid before the app belongs to this session
    n := replace(n, 'v_left := v_paid;', $q$select coalesce(max(o.paid), 0), coalesce(max(o.prev_due), 0) into v_op, v_prev from public.fee_opening o where o.student_id = p_student and o.session = p_session;
  v_pp := least(v_paid, v_prev);
  v_left := v_paid - v_pp + v_op;
  v_paid := v_paid + v_op;$q$);
    n := replace(n, '  return jsonb_build_object(''student_id'', s.id,', $q$  if v_prev > 0 then
    v_d := least(v_left, v_prev - v_pp); v_pp := v_pp + v_d; v_left := v_left - v_d; v_bal := v_prev - v_pp;
    v_start := make_date(left(p_session, 4)::int, 4, 1);
    v_year := v_year + v_prev; v_bal_year := v_bal_year + v_bal;
    if v_start <= p_asof then v_due := v_due + v_prev; v_bal_now := v_bal_now + v_bal; end if;
    v_rows := jsonb_build_array(jsonb_build_object('id', 0, 'name', 'Last session''s balance', 'due_date', v_start, 'amount', v_prev,
      'gross', v_prev, 'paid', v_pp, 'balance', v_bal, 'is_due', v_start <= p_asof, 'overdue', v_bal > 0 and p_asof > v_start,
      'days_late', greatest(p_asof - v_start, 0), 'fine', 0, 'heads', '[]'::jsonb, 'old', true)) || v_rows;
  end if;

  return jsonb_build_object('student_id', s.id, 'old_paid', v_op, 'old_due', v_prev,$q$);
    foreach k in array array['v_op numeric', 'v_left := v_paid - v_pp + v_op', 'if v_prev > 0 then', '''old_paid'''] loop
      if position(k in n) = 0 then raise exception '_fee_calc is not as expected; nothing changed'; end if;
    end loop;
    execute n;
  end if;
  -- the fees page of one child also shows who wrote the old fees
  d := pg_get_functiondef('public.fees_student(uuid,text)'::regprocedure);
  if position('fee_opening' in d) = 0 then
    n := replace(d, '''concession_row'',', $q$'opening', (select jsonb_build_object('paid', o.paid, 'prev_due', o.prev_due, 'note', o.note, 'by', o.updated_by, 'at', o.updated_at) from public.fee_opening o where o.student_id = p_student and o.session = v_s),
    'concession_row',$q$);
    if n = d then raise exception 'fees_student is not as expected; nothing changed'; end if;
    execute n;
  end if;
end $$;

create or replace function public.fees_opening_list(p_session text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session); me uuid := public.current_school_id(); v_today date := (now() at time zone 'Asia/Kolkata')::date;
begin
  perform public._fee_office();
  perform public._fee_defaults(v_s);
  return jsonb_build_object('session', v_s,
    'lock', (select jsonb_build_object('locked', l.locked, 'by', l.by_name, 'at', l.at) from public.fee_opening_lock l where l.school_id = me and l.session = v_s),
    'students', coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'full_name', q.full_name, 'admission_no', q.admission_no, 'father_name', q.father_name,
        'class_id', q.class_id, 'class_name', q.class_name, 'section', q.section, 'is_new', q.f->'is_new',
        'fee', (q.f->>'year_total')::numeric - (q.f->>'old_due')::numeric, 'concession', q.f->'concession',
        'receipts', (q.f->>'paid')::numeric - (q.f->>'old_paid')::numeric, 'paid', q.f->'old_paid', 'prev_due', q.f->'old_due',
        'note', o.note, 'by', o.updated_by, 'at', o.updated_at) order by q.sort_order, q.section nulls first, q.full_name)
      from (select s.id, s.full_name, s.admission_no, s.father_name, s.section, c.id as class_id, c.name as class_name, c.sort_order, public._fee_calc(s.id, v_s, v_today) as f
              from public.students s join public.classes c on c.id = s.class_id where s.school_id = me and s.is_active
             offset 0) q   -- offset 0: the fees of each child are worked out once, not once for every column
      left join public.fee_opening o on o.student_id = q.id and o.session = v_s), '[]'::jsonb));
end $$;

-- p_rows [{id, paid, prev_due, note}]; both 0 = remove the line
create or replace function public.fees_opening_save(p_session text, p_rows jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare v public.profiles; v_s text := public._fee_session(p_session); me uuid := public.current_school_id(); x jsonb; s public.students; o public.fee_opening;
        a numeric; b numeric; t text; k int := 0; v_ch jsonb := '[]';
begin
  v := public._fee_office();
  perform pg_advisory_xact_lock(hashtext('feeopen' || me::text || v_s));
  if exists (select 1 from public.fee_opening_lock l where l.school_id = me and l.session = v_s and l.locked) then
    raise exception 'Old fees are locked. The admin can unlock them';
  end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 3000 then raise exception 'Bad list'; end if;
  for x in select * from jsonb_array_elements(p_rows) loop
    select * into s from public.students where id = (x->>'id')::uuid and school_id = me;
    if not found then raise exception 'Student not found'; end if;
    a := round(coalesce((x->>'paid')::numeric, 0), 2); b := round(coalesce((x->>'prev_due')::numeric, 0), 2); t := nullif(btrim(coalesce(x->>'note', '')), '');
    if a < 0 or b < 0 or a > 1000000 or b > 1000000 then raise exception 'Check the amount of %', s.full_name; end if;
    o := null; select * into o from public.fee_opening where student_id = s.id and session = v_s;
    if coalesce(o.paid, 0) = a and coalesce(o.prev_due, 0) = b and coalesce(o.note, '') = coalesce(t, '') then continue; end if;
    if a = 0 and b = 0 then delete from public.fee_opening where student_id = s.id and session = v_s;
    else
      insert into public.fee_opening (student_id, session, school_id, paid, prev_due, note, updated_by) values (s.id, v_s, me, a, b, left(t, 200), v.full_name)
      on conflict (student_id, session) do update set paid = excluded.paid, prev_due = excluded.prev_due, note = excluded.note, updated_by = excluded.updated_by, updated_at = now();
    end if;
    k := k + 1;
    v_ch := v_ch || jsonb_build_object('no', s.admission_no, 'paid', jsonb_build_array(coalesce(o.paid, 0), a), 'last', jsonb_build_array(coalesce(o.prev_due, 0), b));
  end loop;
  if k > 0 then perform public._audit('OLD_FEES_SAVED', 'fees', v_s, jsonb_build_object('children', k, 'changes', v_ch)); end if;
  return k;
end $$;

create or replace function public.fees_opening_lock(p_session text, p_lock boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.profiles; v_s text := public._fee_session(p_session); me uuid := public.current_school_id();
begin
  v := public._fee_admin();
  insert into public.fee_opening_lock (school_id, session, locked, by_name) values (me, v_s, coalesce(p_lock, true), v.full_name)
  on conflict (school_id, session) do update set locked = excluded.locked, by_name = excluded.by_name, at = now();
  perform public._audit(case when coalesce(p_lock, true) then 'OLD_FEES_LOCKED' else 'OLD_FEES_UNLOCKED' end, 'fees', v_s,
    (select jsonb_build_object('children', count(*), 'paid', coalesce(sum(paid), 0), 'last', coalesce(sum(prev_due), 0)) from public.fee_opening where school_id = me and session = v_s));
  return jsonb_build_object('locked', coalesce(p_lock, true), 'by', v.full_name, 'at', now());
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.fees_opening_list(text)', 'public.fees_opening_save(text, jsonb)', 'public.fees_opening_lock(text, boolean)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
