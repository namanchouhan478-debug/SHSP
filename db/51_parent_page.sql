-- 51  PARENTS' PAGE: a QR on the student's ID card + a 4-digit PIN of the family → the parent sees the child's
--     attendance, fees, marks, monthly progress and what the school has already told home. Read only.
--     The page never talks to the tables: only the server (edge function parent-page) may call parent_login / parent_view.

-- 1. secret code of each student card (goes in the QR). A cancelled card stops working.
create or replace function public._qr_token() returns text language sql volatile set search_path = public as $$
  select substr(md5(gen_random_uuid()::text || gen_random_uuid()::text), 1, 16) $$;
alter table public.id_cards add column if not exists qr_token text;
alter table public.id_cards alter column qr_token set default public._qr_token();
update public.id_cards set qr_token = public._qr_token() where qr_token is null and student_id is not null;
create unique index if not exists id_cards_qr_key on public.id_cards (qr_token);
grant execute on function public._qr_token() to tenant_fn;

-- 2. PIN (only its hash is kept), phones that are logged in, what parents may see
create table if not exists public.parent_pins (
  student_id uuid primary key references public.students(id) on delete cascade,
  school_id  uuid not null default public.current_school_id() references public.schools(id),
  pin_hash   text not null,
  ver        integer not null default 1,
  made_by    text,
  made_at    timestamptz not null default now(),
  fails      integer not null default 0,
  locked_until timestamptz,
  last_open  timestamptz,
  opens      integer not null default 0
);
create table if not exists public.parent_devices (
  id         bigint generated always as identity primary key,
  school_id  uuid not null default public.current_school_id() references public.schools(id),
  student_id uuid not null references public.students(id) on delete cascade,
  key_hash   text not null unique,
  ver        integer not null,
  created_at timestamptz not null default now(),
  last_seen  timestamptz not null default now()
);
create index if not exists parent_devices_student on public.parent_devices (student_id);
create table if not exists public.parent_page_settings (
  school_id  uuid primary key default public.current_school_id() references public.schools(id) on delete cascade,
  enabled    boolean not null default true,
  show_fees  boolean not null default true,
  show_complaints boolean not null default true,
  exam_ids   integer[] not null default '{}',
  updated_by text,
  updated_at timestamptz not null default now()
);
do $$
declare t text;
begin
  foreach t in array array['parent_pins','parent_devices','parent_page_settings'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, public, authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to tenant_fn', t);
    execute format('drop trigger if exists a0_tenant_fill on public.%I', t);
    execute format('create trigger a0_tenant_fill before insert on public.%I for each row execute function public._tenant_fill()', t);
    execute format('drop trigger if exists a0_tenant_lock on public.%I', t);
    execute format('create trigger a0_tenant_lock before update of school_id on public.%I for each row execute function public._tenant_lock()', t);
    execute format('drop policy if exists tenant_fn_all on public.%I', t);
    execute format('create policy tenant_fn_all on public.%I for all to tenant_fn using (school_id = (select public.current_school_id()))
                      with check (school_id = (select public.current_school_id()))', t);
  end loop;
end $$;

-- a random PIN that is not easy to guess (no 1111, 1234, 4321, 1998, 2015 …)
create or replace function public._pin_new() returns text language plpgsql volatile security definer set search_path = public, extensions as $$
declare p text; b bytea;
begin
  loop
    b := gen_random_bytes(4);
    p := lpad((((get_byte(b,0)::bigint << 24) + (get_byte(b,1) << 16) + (get_byte(b,2) << 8) + get_byte(b,3)) % 10000)::text, 4, '0');
    exit when p !~ '^(.)\1\1\1$' and p !~ '^(..)\1$' and p !~ '^(19|20)' and position(p in '01234567890') = 0 and position(p in '09876543210') = 0;
  end loop;
  return p;
end $$;
create or replace function public._pin_hash(p text) returns text language sql volatile security definer set search_path = public, extensions as $$ select crypt(p, gen_salt('bf', 7)) $$;
revoke all on function public._pin_new() from public, anon, authenticated;
revoke all on function public._pin_hash(text) from public, anon, authenticated;
grant execute on function public._pin_new(), public._pin_hash(text) to tenant_fn;

-- who counts as one family for the PIN and the parents' page: children of one sibling group who also share the mobile number or
-- the father's first name. (A group can hold children of different homes; those must never see each other's data.)
create or replace function public._parent_family(p_student uuid)
returns uuid[] language sql stable security definer set search_path = public as $$
  with recursive g as (
    select s.id, nullif(right(regexp_replace(coalesce(s.parent_phone, ''), '\D', '', 'g'), 10), '') ph, nullif(lower(split_part(btrim(coalesce(s.father_name, '')), ' ', 1)), '') fa
      from public.student_siblings me join public.student_siblings o on o.school_id = me.school_id and o.family_no = me.family_no
      join public.students s on s.id = o.student_id and s.is_active
     where me.student_id = p_student),
  f as (select id, ph, fa from g where id = p_student
        union select g.id, g.ph, g.fa from f join g on g.ph = f.ph or g.fa = f.fa)
  select coalesce((select array_agg(id order by id) from f), array[p_student]) $$;
revoke all on function public._parent_family(uuid) from public, anon, authenticated;
grant execute on function public._parent_family(uuid) to tenant_fn;

-- 3. office: list, make, settings -------------------------------------------------
create or replace function public.parent_pins_list(p_class integer default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public._id_office();
  return coalesce((select jsonb_agg(jsonb_build_object('student_id', s.id, 'full_name', s.full_name, 'father_name', s.father_name, 'admission_no', s.admission_no,
      'class_id', c.id, 'class_name', c.name, 'section', s.section, 'parent_phone', s.parent_phone, 'family_no', case when cardinality(g.fam) > 1 then g.fam[1] end,
      'has_pin', p.student_id is not null, 'made_at', p.made_at, 'last_open', p.last_open, 'opens', coalesce(p.opens, 0),
      'locked', coalesce(p.locked_until > now(), false),
      'card_printed', exists (select 1 from public.id_cards k where k.student_id = s.id and not k.cancelled and k.print_count > 0))
      order by c.sort_order, s.section nulls first, s.full_name)
    from public.students s join public.classes c on c.id = s.class_id
    cross join lateral (select public._parent_family(s.id) as fam) g
    left join public.parent_pins p on p.student_id = s.id
   where s.is_active and s.school_id = public.current_school_id() and (p_class is null or c.id = p_class)), '[]'::jsonb);
end $$;

-- makes the PIN of the families of these children. p_new = false: a family that has a PIN keeps it (a child who joined later gets the same one).
-- returns only the new PINs, once: [{pin, phone, students: [{full_name, class_name, section, admission_no}]}]
create or replace function public.parent_pins_make(p_students uuid[], p_new boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.profiles; me uuid := public.current_school_id(); r record; v_ids uuid[]; v_old text; v_pin text; v_hash text; v_out jsonb := '[]'::jsonb; done uuid[] := '{}'; n int := 0;
begin
  v := public._id_office();
  if coalesce(array_length(p_students, 1), 0) = 0 or array_length(p_students, 1) > 800 then raise exception 'Choose the students'; end if;
  for r in select s.id from public.students s join public.classes c on c.id = s.class_id
            where s.id = any (p_students) and s.school_id = me and s.is_active order by c.sort_order, s.section nulls first, s.full_name loop
    continue when r.id = any (done);
    v_ids := public._parent_family(r.id);
    done := done || v_ids;
    if not coalesce(p_new, false) then
      select pin_hash into v_old from public.parent_pins where student_id = any (v_ids) order by made_at desc limit 1;
      if v_old is not null then
        insert into public.parent_pins (student_id, pin_hash, made_by) select x, v_old, v.full_name from unnest(v_ids) x on conflict (student_id) do nothing;
        continue;
      end if;
    end if;
    v_pin := public._pin_new(); v_hash := public._pin_hash(v_pin); n := n + 1;
    insert into public.parent_pins (student_id, pin_hash, made_by) select x, v_hash, v.full_name from unnest(v_ids) x
      on conflict (student_id) do update set pin_hash = excluded.pin_hash, ver = parent_pins.ver + 1, made_by = excluded.made_by, made_at = now(), fails = 0, locked_until = null;
    delete from public.parent_devices where student_id = any (v_ids);
    v_out := v_out || jsonb_build_object('pin', v_pin,
      'students', (select jsonb_agg(jsonb_build_object('student_id', s.id, 'full_name', s.full_name, 'class_name', c.name, 'section', s.section, 'admission_no', s.admission_no, 'father_name', s.father_name, 'parent_phone', s.parent_phone)
                     order by c.sort_order desc, s.full_name) from public.students s join public.classes c on c.id = s.class_id where s.id = any (v_ids)));
  end loop;
  perform public._audit('PARENT_PINS_MADE', 'student', n::text, jsonb_build_object('families', n, 'new', p_new));
  return v_out;
end $$;

create or replace function public.parent_settings_get()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public._id_office();
  return jsonb_build_object('settings', coalesce((select to_jsonb(x) - 'school_id' from public.parent_page_settings x where x.school_id = public.current_school_id()),
      '{"enabled":true,"show_fees":true,"show_complaints":true,"exam_ids":[]}'::jsonb),
    'exams', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'name', e.name) order by e.sort, e.id) from public.result_exams e
                        where e.school_id = public.current_school_id() and e.session = public.academic_session_for(now())), '[]'::jsonb));
end $$;
create or replace function public.parent_settings_save(p jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare v public.profiles; e int[];
begin
  v := public._tw_admin();
  select coalesce(array_agg(x::int), '{}') into e from jsonb_array_elements_text(coalesce(p->'exam_ids', '[]'::jsonb)) x
   where exists (select 1 from public.result_exams r where r.id = x::int and r.school_id = public.current_school_id());
  insert into public.parent_page_settings (enabled, show_fees, show_complaints, exam_ids, updated_by)
  values (coalesce((p->>'enabled')::boolean, true), coalesce((p->>'show_fees')::boolean, true), coalesce((p->>'show_complaints')::boolean, true), e, v.full_name)
  on conflict (school_id) do update set enabled = excluded.enabled, show_fees = excluded.show_fees, show_complaints = excluded.show_complaints, exam_ids = excluded.exam_ids, updated_by = excluded.updated_by, updated_at = now();
  perform public._audit('PARENT_PAGE_SETTINGS', 'settings', 'parents page', p);
end $$;

-- the card code goes with the card when it is printed
create or replace function public._id_student_rows(p_session text, p_classes int[], p_ids uuid[])
returns jsonb language sql stable set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'student_id', s.id, 'full_name', s.full_name, 'admission_no', s.admission_no, 'father_name', s.father_name,
      'mother_name', s.mother_name, 'gender', s.gender, 'date_of_birth', s.date_of_birth, 'parent_phone', s.parent_phone,
      'address', s.address, 'section', s.section, 'class_id', s.class_id, 'class_name', k.name, 'class_sort', k.sort_order,
      'photo_path', s.photo_path, 'photo_at', s.photo_at, 'qr_token', c.qr_token,
      'card_id', c.id, 'card_no', c.card_no, 'print_count', coalesce(c.print_count, 0), 'last_printed_at', c.last_printed_at)
      order by k.sort_order, s.section nulls first, s.full_name), '[]'::jsonb)
    from public.students s join public.classes k on k.id = s.class_id
    left join public.id_cards c on c.student_id = s.id and c.session = p_session and not c.cancelled
   where s.is_active
     and (p_classes is null or s.class_id = any (p_classes))
     and (p_ids is null or s.id = any (p_ids))
$$;

-- 4. the parents' side (server only) ------------------------------------------------
create or replace function public._parent_card(p_token text)
returns public.id_cards language sql stable security definer set search_path = public as $$
  select k.* from public.id_cards k join public.students s on s.id = k.student_id join public.schools h on h.id = k.school_id
    left join public.parent_page_settings x on x.school_id = k.school_id
   where k.qr_token = p_token and length(p_token) = 16 and not k.cancelled and s.is_active and h.status = 'active' and coalesce(x.enabled, true) $$;

create or replace function public.parent_login(p_token text, p_pin text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare k public.id_cards; p public.parent_pins; v_key text; v_school jsonb;
begin
  k := public._parent_card(p_token);
  if k.id is null then return jsonb_build_object('ok', false, 'why', 'card'); end if;
  v_school := coalesce((select jsonb_build_object('school', school_name, 'phone', phone) from public.school_settings where school_id = k.school_id limit 1), '{}'::jsonb);
  select * into p from public.parent_pins where student_id = k.student_id for update;
  if p.student_id is null then return jsonb_build_object('ok', false, 'why', 'nopin') || v_school; end if;
  if p.locked_until > now() then return jsonb_build_object('ok', false, 'why', 'locked', 'minutes', ceil(extract(epoch from p.locked_until - now()) / 60)) || v_school; end if;
  if coalesce(p_pin, '') !~ '^[0-9]{4}$' then return jsonb_build_object('ok', false, 'why', 'ask') || v_school; end if;
  if crypt(p_pin, p.pin_hash) <> p.pin_hash then
    if p.fails + 1 >= 5 then
      update public.parent_pins set fails = 0, locked_until = now() + interval '1 hour' where student_id = p.student_id;
      return jsonb_build_object('ok', false, 'why', 'locked', 'minutes', 60) || v_school;
    end if;
    update public.parent_pins set fails = fails + 1 where student_id = p.student_id;
    return jsonb_build_object('ok', false, 'why', 'wrong', 'left', 4 - p.fails) || v_school;
  end if;
  v_key := encode(gen_random_bytes(24), 'hex');
  update public.parent_pins set fails = 0, locked_until = null, opens = opens + 1, last_open = now() where student_id = p.student_id;
  insert into public.parent_devices (school_id, student_id, key_hash, ver) values (k.school_id, k.student_id, encode(sha256(convert_to(v_key, 'UTF8')), 'hex'), p.ver);
  return jsonb_build_object('ok', true, 'key', v_key);
end $$;

create or replace function public.parent_view(p_token text, p_key text, p_student uuid default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare k public.id_cards; d public.parent_devices; st public.students; x public.parent_page_settings; me uuid; v_ses text; v_today date := (now() at time zone 'Asia/Kolkata')::date;
        v_from date; fee jsonb; v_kids jsonb; v_exams jsonb := '[]'::jsonb; e record; r jsonb; v_id uuid;
begin
  k := public._parent_card(p_token);
  if k.id is null then return jsonb_build_object('ok', false, 'why', 'card'); end if;
  select v.* into d from public.parent_devices v join public.parent_pins p on p.student_id = v.student_id and p.ver = v.ver
   where v.key_hash = encode(sha256(convert_to(coalesce(p_key, ''), 'UTF8')), 'hex') and v.student_id = k.student_id and v.last_seen > now() - interval '180 days';
  if d.id is null then return jsonb_build_object('ok', false, 'why', 'ask'); end if;
  me := k.school_id;
  select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.full_name, 'class', c.name) order by c.sort_order desc, s.full_name) into v_kids
    from public.students s join public.classes c on c.id = s.class_id
   where s.school_id = me and s.is_active and s.id = any (public._parent_family(k.student_id));
  v_id := coalesce(p_student, k.student_id);
  if not exists (select 1 from jsonb_array_elements(v_kids) j where (j->>'id')::uuid = v_id) then v_id := k.student_id; end if;
  select * into st from public.students where id = v_id;
  select * into x from public.parent_page_settings where school_id = me;
  v_ses := public.academic_session_for(now()); v_from := make_date(left(v_ses, 4)::int, 4, 1);
  if d.last_seen < now() - interval '30 minutes' then update public.parent_pins set opens = opens + 1, last_open = now() where student_id = k.student_id; end if;
  update public.parent_devices set last_seen = now() where id = d.id;
  if coalesce(x.show_fees, true) then
    fee := public._fee_calc(st.id, v_ses, v_today);
    fee := jsonb_build_object('total', fee->'year_total', 'paid', fee->'paid', 'due', fee->'balance_now',
      'inst', (select coalesce(jsonb_agg(jsonb_build_object('name', i->'name', 'date', i->'due_date', 'amount', i->'amount', 'paid', i->'paid', 'balance', i->'balance', 'is_due', i->'is_due')), '[]') from jsonb_array_elements(fee->'installments') i),
      'receipts', (select coalesce(jsonb_agg(jsonb_build_object('no', y.receipt_no, 'date', y.paid_on, 'amount', y.amount + y.fine, 'mode', y.mode) order by y.paid_on desc, y.id desc), '[]')
                     from public.fee_payments y where y.student_id = st.id and y.session = v_ses and not y.cancelled));
  end if;
  for e in select * from public.result_exams where school_id = me and session = v_ses and id = any (coalesce(x.exam_ids, '{}')) order by sort desc, id desc loop
    r := public._result_calc(e.id, st.class_id, st.id)->0;
    if r is null or not exists (select 1 from jsonb_array_elements(r->'subjects') s where (s->>'entered')::boolean) then continue; end if;
    v_exams := v_exams || jsonb_build_object('name', e.name, 'total', r->'total', 'max', r->'max_total', 'percent', case when r->>'result' = 'incomplete' then null else r->'percent' end, 'result', r->'result',
      'subjects', (select jsonb_agg(jsonb_build_object('s', s->'subject', 'm', s->'total', 'x', s->'max', 'g', case when (s->>'grade_only')::boolean then s->'grade' end, 'ab', s->'absent', 'in', s->'entered')) from jsonb_array_elements(r->'subjects') s));
  end loop;
  return jsonb_build_object('ok', true, 'today', v_today, 'session', v_ses,
    'school', (select jsonb_build_object('name', school_name, 'phone', phone) from public.school_settings where school_id = me limit 1),
    'kids', v_kids,
    'student', jsonb_build_object('id', st.id, 'name', st.full_name, 'father', st.father_name, 'class', (select name from public.classes where id = st.class_id), 'photo_path', st.photo_path,
       'roll', (select roll_no from public.student_rolls where student_id = st.id and session = v_ses)),
    'days', (select coalesce(jsonb_agg(jsonb_build_object('d', a.date, 's', case when m.status = 'absent' then 'a' when m.status = 'leave' then 'l' else 'p' end) order by a.date), '[]')
               from public.attendance_days a left join public.attendance_marks m on m.student_id = st.id and m.date = a.date
              where a.school_id = me and a.class_id = st.class_id and a.date between v_from and v_today),
    'months', (select coalesce(jsonb_agg(jsonb_build_object('m', y.month, 'w', y.working_days, 'p', y.present_days, 'pr', y.principal_remark) order by y.month desc), '[]')
                 from public.monthly_summary y where y.student_id = st.id and y.month >= v_from),
    'holidays', (select coalesce(jsonb_agg(jsonb_build_object('d', h.date, 'n', h.name)), '[]') from public.attendance_holidays h where h.school_id = me and h.date >= v_from),
    'fees', fee, 'exams', v_exams,
    'progress', (select coalesce(jsonb_agg(jsonb_build_object('m', q.month, 's', q.subject, 'b', q.behaviour, 'st', q.studies) order by q.month desc, q.subject), '[]')
                   from public.monthly_progress q where q.student_id = st.id and q.month >= v_from and (q.behaviour is not null or q.studies is not null)),
    -- complaints: only those already sent home. The teacher's own words and name are never sent.
    'notes', case when coalesce(x.show_complaints, true) then (select coalesce(jsonb_agg(jsonb_build_object('t', case when c.record_type = 'appreciation' then 'g' else 'c' end,
                    'c', coalesce(to_jsonb(c.categories), jsonb_build_array(c.category)), 's', coalesce(to_jsonb(c.subjects), '[]'), 'd', coalesce(c.complaint_date, c.created_at::date)) order by c.created_at desc), '[]')
                    from public.complaints c where c.student_id = st.id and c.academic_session = v_ses and not coalesce(c.is_archived, false) and (c.record_type = 'appreciation' or c.parent_notified_at is not null)) end,
    'papers', (select coalesce(jsonb_agg(jsonb_build_object('e', z.name, 'd', t.exam_date, 'f', t.start_time, 'o', t.end_time, 's', t.subject) order by t.exam_date, t.start_time), '[]')
                 from public.exam_timetable t join public.result_exams z on z.id = t.exam_id where z.school_id = me and z.session = v_ses and t.class_id = st.class_id and t.exam_date >= v_today));
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.parent_pins_list(integer)', 'public.parent_pins_make(uuid[], boolean)', 'public.parent_settings_get()', 'public.parent_settings_save(jsonb)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['public._parent_card(text)', 'public.parent_login(text, text)', 'public.parent_view(text, text, uuid)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end $$;
