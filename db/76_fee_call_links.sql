-- =====================================================================
--  76  FEES CALLING LINK
--  The admin gives a teacher a link + 4-digit PIN. The teacher sees the families whose fees are pending
--  (brothers and sisters together), which installment is paid or pending, and writes what the parent said.
--  NO AMOUNT EVER LEAVES THE DATABASE THROUGH THE LINK.
--    fee_call_links     one link for one teacher; ends by itself after some days, or when the admin stops it
--    fee_call_families  the families given to that link and the last answer
--  For the link (no login):   fee_call_open(token, pin)   fee_call_save(token, pin, family, p)
--  For the admin:             fee_call_home, fee_call_make, fee_call_one, fee_call_stop
--  What the teacher writes also goes to fee_followups, so it is seen in Dues & follow-up. No old table is changed.
-- =====================================================================
create table if not exists public.fee_call_links (
  id           bigint generated always as identity primary key,
  school_id    uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  session      text not null check (session ~ '^20[0-9]{2}-[0-9]{2}$'),
  token        text not null unique check (token ~ '^[0-9a-f]{24}$'),
  pin          text not null check (pin ~ '^[0-9]{4}$'),
  teacher_name text not null check (char_length(teacher_name) between 2 and 80),
  phone        text check (phone is null or phone ~ '^[6-9][0-9]{9}$'),
  classes      integer[] not null default '{}',
  expires_at   timestamptz not null,
  stopped_at   timestamptz,
  fails        integer not null default 0,
  locked_until timestamptz,
  opens        integer not null default 0,
  last_open    timestamptz,
  created_by   text,
  created_at   timestamptz not null default now()
);
create index if not exists fee_call_links_school on public.fee_call_links (school_id, session, created_at desc);
create table if not exists public.fee_call_families (
  id           bigint generated always as identity primary key,
  school_id    uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  link_id      bigint not null references public.fee_call_links(id) on delete cascade,
  students     uuid[] not null check (cardinality(students) between 1 and 12),
  sort         integer not null default 0,
  result       text check (result in ('talk', 'no_answer', 'says_paid', 'wrong_number')),
  note         text check (char_length(note) <= 300),
  promise_date date,
  result_at    timestamptz,
  saves        integer not null default 0
);
create index if not exists fee_call_families_link on public.fee_call_families (link_id, sort);

do $$
declare t text;
begin
  foreach t in array array['fee_call_links', 'fee_call_families'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant select, insert, update on public.%I to tenant_fn', t);
    execute format('drop policy if exists %I on public.%I', t || '_t', t);
    execute format('create policy %I on public.%I to tenant_fn using (school_id = public.current_school_id()) with check (school_id = public.current_school_id())', t || '_t', t);
  end loop;
end $$;

-- the state of each installment of one child, without any amount:
--   b pending   h partly pending   j paid   w the last date has not come   n no fees
create or replace function public._fee_call_kid(p_student uuid, p_session text)
returns jsonb language sql stable security definer set search_path = public as $$
  with f as (select public._fee_calc(p_student, p_session, (now() at time zone 'Asia/Kolkata')::date) as v),
  i as (select e, o from f, jsonb_array_elements(f.v->'installments') with ordinality x(e, o))
  select jsonb_build_object(
    'st', coalesce((select string_agg(case when (e->>'amount')::numeric <= 0 then 'n' when (e->>'balance')::numeric <= 0 then 'j'
                                           when not (e->>'is_due')::boolean then 'w' when (e->>'paid')::numeric > 0 then 'h' else 'b' end, '' order by o)
                      from i where not coalesce((e->>'old')::boolean, false)), ''),
    'old', exists (select 1 from i where coalesce((e->>'old')::boolean, false) and (e->>'balance')::numeric > 0),
    'due', exists (select 1 from i where (e->>'is_due')::boolean and (e->>'balance')::numeric > 0))
$$;
revoke all on function public._fee_call_kid(uuid, text) from public, anon, authenticated;
grant execute on function public._fee_call_kid(uuid, text) to tenant_fn;

-- ---------------------------------------------------------------------
--  FOR THE LINK (no login)
-- ---------------------------------------------------------------------
create or replace function public._fee_call_check(p_token text, p_pin text)
returns table (why text, link bigint) language plpgsql volatile security definer set search_path = public as $$
declare k public.fee_call_links;
begin
  if coalesce(p_token, '') !~ '^[0-9a-f]{24}$' then return query select 'bad'::text, null::bigint; return; end if;
  select l.* into k from public.fee_call_links l join public.schools s on s.id = l.school_id and s.status = 'active' where l.token = p_token for update of l;
  if k.id is null then return query select 'bad'::text, null::bigint; return; end if;
  if k.stopped_at is not null or k.expires_at < now() then return query select 'over'::text, null::bigint; return; end if;
  if k.locked_until > now() then return query select 'wait'::text, null::bigint; return; end if;
  if coalesce(p_pin, '') = '' then return query select 'pin'::text, null::bigint; return; end if;
  if p_pin <> k.pin then
    update public.fee_call_links set fails = case when fails >= 4 then 0 else fails + 1 end,
      locked_until = case when fails >= 4 then now() + interval '15 minutes' end where id = k.id;
    return query select case when k.fails >= 4 then 'wait' else 'wrong' end::text, null::bigint; return;
  end if;
  if k.fails > 0 or k.locked_until is not null then update public.fee_call_links set fails = 0, locked_until = null where id = k.id; end if;
  return query select null::text, k.id;
end $$;
revoke all on function public._fee_call_check(text, text) from public, anon, authenticated;

create or replace function public.fee_call_open(p_token text, p_pin text default null)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare chk record; k public.fee_call_links;
begin
  select * into chk from public._fee_call_check(p_token, p_pin);
  if chk.why is not null then return jsonb_build_object('ok', false, 'why', chk.why); end if;
  update public.fee_call_links set opens = opens + 1, last_open = now() where id = chk.link returning * into k;
  return jsonb_build_object('ok', true, 'teacher', k.teacher_name, 'till', (k.expires_at at time zone 'Asia/Kolkata')::date,
    'school', (select coalesce(st.school_name, s.name) from public.schools s left join public.school_settings st on st.school_id = s.id where s.id = k.school_id),
    'inst', coalesce((select jsonb_agg(i.due_date order by i.due_date, i.sort) from public.fee_installments i where i.school_id = k.school_id and i.session = k.session), '[]'::jsonb),
    'fam', coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'result', f.result, 'note', f.note, 'promise', f.promise_date, 'at', f.result_at, 'father', q.father, 'phone', q.phone, 'kids', q.kids, 'due', q.due) order by f.sort, f.id)
      from public.fee_call_families f
      cross join lateral (
        select (array_agg(btrim(s.father_name) order by c.sort_order desc) filter (where nullif(btrim(s.father_name), '') is not null))[1] as father,
               (array_agg(p.n order by c.sort_order desc) filter (where p.n ~ '^[6-9][0-9]{9}$'))[1] as phone,
               bool_or((v.x->>'due')::boolean) as due,
               jsonb_agg(jsonb_build_object('name', s.full_name, 'class', c.name, 'section', s.section, 'st', v.x->>'st', 'old', v.x->'old') order by c.sort_order desc, s.full_name) as kids
          from public.students s join public.classes c on c.id = s.class_id
          cross join lateral (select right(regexp_replace(coalesce(s.parent_phone, ''), '\D', '', 'g'), 10) as n) p
          cross join lateral (select public._fee_call_kid(s.id, k.session) as x) v
         where s.id = any (f.students) and s.is_active and s.school_id = k.school_id) q
     where f.link_id = k.id and q.kids is not null), '[]'::jsonb));
end $$;

create or replace function public.fee_call_save(p_token text, p_pin text, p_family bigint, p jsonb)
returns jsonb language plpgsql volatile security definer set search_path = public as $$
declare chk record; k public.fee_call_links; f public.fee_call_families; v_kind text; v_note text; v_date date; v_today date := (now() at time zone 'Asia/Kolkata')::date; v_txt text;
begin
  select * into chk from public._fee_call_check(p_token, p_pin);
  if chk.why is not null then return jsonb_build_object('ok', false, 'why', chk.why); end if;
  select * into k from public.fee_call_links where id = chk.link;
  if p is null or jsonb_typeof(p) <> 'object' or pg_column_size(p) > 3000 then return jsonb_build_object('ok', false, 'why', 'form'); end if;
  select * into f from public.fee_call_families where id = p_family and link_id = k.id for update;
  v_kind := p->>'kind';
  if f.id is null or v_kind is null or v_kind not in ('talk', 'no_answer', 'says_paid', 'wrong_number') then return jsonb_build_object('ok', false, 'why', 'form'); end if;
  if f.saves >= 40 then return jsonb_build_object('ok', false, 'why', 'many'); end if;
  v_note := nullif(left(btrim(regexp_replace(regexp_replace(coalesce(p->>'note', ''), '[[:cntrl:]<>]', ' ', 'g'), '\s+', ' ', 'g')), 300), '');
  if v_kind = 'talk' and coalesce(p->>'date', '') <> '' then
    begin v_date := (p->>'date')::date; exception when others then return jsonb_build_object('ok', false, 'why', 'date'); end;
    if v_date < v_today or v_date > v_today + 200 then return jsonb_build_object('ok', false, 'why', 'date'); end if;
  end if;
  if v_kind = 'talk' and v_date is null and v_note is null then return jsonb_build_object('ok', false, 'why', 'empty'); end if;
  -- the same answer pressed twice
  if f.result_at > now() - interval '2 minutes' and f.result = v_kind and f.note is not distinct from v_note and f.promise_date is not distinct from v_date then return jsonb_build_object('ok', true); end if;
  v_txt := concat_ws(' ', case v_kind when 'no_answer' then 'No answer.' when 'says_paid' then 'Says the fees are already paid.' when 'wrong_number' then 'Wrong number.' end, v_note);
  update public.fee_call_families set result = v_kind, note = v_note, promise_date = v_date, result_at = now(), saves = saves + 1 where id = f.id;
  insert into public.fee_followups (school_id, student_id, session, kind, note, promise_date, next_date, created_by)
  select k.school_id, s.id, k.session, case when v_date is not null then 'promise' else 'call' end, nullif(v_txt, ''), v_date,
         case when v_date is not null then v_date when v_kind = 'no_answer' then v_today + 1 end, left(k.teacher_name, 70) || ' (link)'
    from public.students s where s.id = any (f.students) and s.is_active and s.school_id = k.school_id and (public._fee_call_kid(s.id, k.session)->>'due')::boolean;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.fee_call_open(text, text), public.fee_call_save(text, text, bigint, jsonb) from public;
grant execute on function public.fee_call_open(text, text), public.fee_call_save(text, text, bigint, jsonb) to anon, authenticated;

-- ---------------------------------------------------------------------
--  FOR THE ADMIN
-- ---------------------------------------------------------------------
-- the families with fees due: the class is of the eldest child whose fees are due; taken = already in a link that is working
create or replace function public._fee_call_due(p_session text)
returns table (students uuid[], class_id integer, so integer, phone boolean, taken boolean) language plpgsql stable set search_path = public as $$
declare me uuid := public.current_school_id(); r record; v uuid[]; seen uuid[] := '{}'; busy uuid[];
begin
  select coalesce(array_agg(x), '{}') into busy from public.fee_call_links l join public.fee_call_families f on f.link_id = l.id cross join lateral unnest(f.students) x
   where l.school_id = me and l.session = p_session and l.stopped_at is null and l.expires_at > now();
  for r in select s.id, c.id as cid, c.sort_order as o from public.students s join public.classes c on c.id = s.class_id
            where s.school_id = me and s.is_active and (public._fee_call_kid(s.id, p_session)->>'due')::boolean order by c.sort_order desc, s.section nulls first, s.full_name loop
    continue when r.id = any (seen);
    v := (public._parent_family(r.id))[1:12];
    if not r.id = any (v) then v := array[r.id]; end if;
    seen := seen || v;
    students := v; class_id := r.cid; so := r.o; taken := v && busy;
    phone := exists (select 1 from public.students s where s.id = any (v) and right(regexp_replace(coalesce(s.parent_phone, ''), '\D', '', 'g'), 10) ~ '^[6-9][0-9]{9}$');
    return next;
  end loop;
end $$;

create or replace function public.fee_call_home(p_session text default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid; v_s text := public._fee_session(p_session);
begin
  perform public._tw_admin(); me := public.current_school_id();
  return jsonb_build_object('session', v_s,
    'due', coalesce((select jsonb_agg(jsonb_build_object('class_id', q.class_id, 'name', c.name, 'free', q.free, 'taken', q.tk, 'nophone', q.np) order by c.sort_order)
                       from (select d.class_id, count(*) filter (where not d.taken and d.phone) as free, count(*) filter (where d.taken) as tk, count(*) filter (where not d.phone) as np
                               from public._fee_call_due(v_s) d group by 1) q join public.classes c on c.id = q.class_id), '[]'::jsonb),
    'receipts', (select count(distinct p.student_id) from public.fee_payments p where p.school_id = me and p.session = v_s and not p.cancelled),
    'old', (select count(*) from public.fee_opening o where o.school_id = me and o.session = v_s and o.paid > 0),
    'teachers', coalesce((select jsonb_agg(jsonb_build_object('name', t.name, 'phone', nullif(right(regexp_replace(coalesce(tc.phone, ''), '\D', '', 'g'), 10), '')) order by t.name)
                       from public.teacher_directory t left join public.teacher_contacts tc on tc.teacher_dir_id = t.id where t.school_id = me and t.is_active), '[]'::jsonb),
    'links', coalesce((select jsonb_agg(jsonb_build_object('id', l.id, 'token', l.token, 'pin', l.pin, 'teacher', l.teacher_name, 'phone', l.phone, 'at', l.created_at, 'till', l.expires_at,
                         'state', case when l.stopped_at is not null then 'stopped' when l.expires_at < now() then 'over' else 'on' end, 'last_open', l.last_open,
                         'classes', (select string_agg(c.name, ', ' order by c.sort_order) from public.classes c where c.id = any (l.classes)), 'n', q.n, 'done', q.done, 'pay', q.pay, 'paid', q.paid, 'no', q.no, 'wrong', q.wr) order by l.created_at desc)
                       from public.fee_call_links l cross join lateral (select count(*) as n, count(result) as done, count(*) filter (where promise_date is not null) as pay, count(*) filter (where result = 'says_paid') as paid,
                              count(*) filter (where result = 'no_answer') as no, count(*) filter (where result = 'wrong_number') as wr from public.fee_call_families f where f.link_id = l.id) q
                      where l.school_id = me and l.session = v_s), '[]'::jsonb));
end $$;

create or replace function public.fee_call_make(p_session text, p_teacher text, p_phone text, p_classes integer[], p_limit integer, p_days integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a public.profiles; me uuid; v_s text := public._fee_session(p_session); v_name text := btrim(regexp_replace(coalesce(p_teacher, ''), '\s+', ' ', 'g')); v_ph text; v_id bigint; n int; v_pin text;
begin
  a := public._tw_admin(); me := public.current_school_id();
  if char_length(v_name) not between 2 and 80 then raise exception 'Choose the teacher'; end if;
  if coalesce(cardinality(p_classes), 0) = 0 then raise exception 'Choose the class'; end if;
  if p_days is null or p_days not between 1 and 60 then raise exception 'Choose the days'; end if;
  if p_limit is not null and p_limit not between 1 and 500 then raise exception 'Families must be 1 to 500'; end if;
  v_ph := right(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g'), 10); if v_ph !~ '^[6-9][0-9]{9}$' then v_ph := null; end if;
  perform pg_advisory_xact_lock(hashtextextended('feecall' || me::text, 0));
  v_pin := public._pin_new();
  insert into public.fee_call_links (session, token, pin, teacher_name, phone, classes, expires_at, created_by)
  values (v_s, substr(replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', ''), 5, 24), v_pin, v_name, v_ph, p_classes,
          ((((now() at time zone 'Asia/Kolkata')::date + p_days + 1)::timestamp) at time zone 'Asia/Kolkata') - interval '1 second', a.full_name) returning id into v_id;
  insert into public.fee_call_families (link_id, students, sort)
  select v_id, x.students, x.rn from (select d.students, row_number() over (order by d.so, d.students) as rn from public._fee_call_due(v_s) d where d.class_id = any (p_classes) and not d.taken and d.phone) x
   where p_limit is null or x.rn <= p_limit;
  get diagnostics n = row_count;
  if n = 0 then raise exception 'No family is left in these classes'; end if;
  perform public._audit('FEE_CALL_LINK_MADE', 'fees', v_name, jsonb_build_object('families', n, 'days', p_days));
  return jsonb_build_object('id', v_id, 'families', n);
end $$;

create or replace function public.fee_call_one(p_id bigint)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare k public.fee_call_links;
begin
  perform public._tw_admin();
  select * into k from public.fee_call_links where id = p_id and school_id = public.current_school_id();
  if k.id is null then raise exception 'Link not found'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('father', q.father, 'phone', q.phone, 'kids', q.kids, 'due', q.due, 'result', f.result, 'note', f.note, 'promise', f.promise_date, 'at', f.result_at) order by f.sort)
    from public.fee_call_families f cross join lateral (
      select max(s.father_name) as father, max(s.parent_phone) as phone, string_agg(s.full_name || ' (' || c.name || ')', ', ' order by c.sort_order desc) as kids, bool_or((public._fee_call_kid(s.id, k.session)->>'due')::boolean) as due
        from public.students s join public.classes c on c.id = s.class_id where s.id = any (f.students) and s.is_active) q
   where f.link_id = k.id and q.kids is not null), '[]'::jsonb);
end $$;

create or replace function public.fee_call_stop(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
declare v text;
begin
  perform public._tw_admin();
  update public.fee_call_links set stopped_at = now() where id = p_id and school_id = public.current_school_id() and stopped_at is null returning teacher_name into v;
  if v is null then raise exception 'Link not found'; end if;
  perform public._audit('FEE_CALL_LINK_STOPPED', 'fees', v, '{}'::jsonb);
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.fee_call_home(text)', 'public.fee_call_make(text, text, text, integer[], integer, integer)', 'public.fee_call_one(bigint)', 'public.fee_call_stop(bigint)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  revoke all on function public._fee_call_due(text) from public, anon, authenticated;
  grant execute on function public._fee_call_due(text) to tenant_fn;
end $$;
