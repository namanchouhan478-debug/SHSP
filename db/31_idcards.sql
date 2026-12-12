-- =====================================================================
--  31  ID CARDS  (admin / office only)
--  Identity cards for students and for teachers / staff.
--  * student cards use the details already in the app (photo, class,
--    admission no., father, date of birth, parent mobile, address)
--  * a staff list of its own (teachers can be copied in from the teacher
--    list; other staff such as peon or driver are added by hand), with a
--    small photo kept in the database (office only)
--  * every card gets a number per session (SHS/ID/2026-27/0001, staff
--    SHS/ST/2026-27/001); printing again keeps the number and counts the
--    reprint; the admin can cancel a card (a new number is given next time)
--  * the principal's signature is the one saved under Certificates
--  Teachers do not use any of this (their app does not change).
-- =====================================================================

create table if not exists public.id_settings (
  school_id  uuid primary key default public.current_school_id() references public.schools(id) on delete cascade,
  next_no    integer not null default 1,
  staff_next integer not null default 1,
  updated_at timestamptz not null default now()
);

create table if not exists public.id_staff (
  id            serial primary key,
  school_id     uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  name          text not null check (char_length(btrim(name)) between 2 and 80),
  designation   text not null default 'Teacher' check (char_length(btrim(designation)) between 2 and 60),
  subject       text check (subject is null or char_length(subject) <= 60),
  phone         text check (phone is null or phone ~ '^[0-9+ -]{6,20}$'),
  date_of_birth date,
  address       text check (address is null or char_length(address) <= 200),
  employee_code text check (employee_code is null or char_length(employee_code) <= 30),
  joined_on     date,
  photo_data    text check (photo_data is null or (photo_data ~ '^data:image/(png|jpeg|webp);base64,' and length(photo_data) <= 250000)),
  teacher_dir_id integer,
  is_active     boolean not null default true,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  updated_by    text
);
create unique index if not exists id_staff_teacher_key on public.id_staff (school_id, teacher_dir_id) where teacher_dir_id is not null;

create table if not exists public.id_cards (
  id              bigserial primary key,
  school_id       uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  session         text not null check (session ~ '^[0-9]{4}-[0-9]{2}$'),
  student_id      uuid references public.students(id) on delete restrict,
  staff_id        integer references public.id_staff(id) on delete restrict,
  card_no         text not null,
  issued_by       text,
  issued_at       timestamptz not null default now(),
  print_count     integer not null default 0,
  last_printed_at timestamptz,
  cancelled       boolean not null default false,
  cancelled_by    text,
  cancel_reason   text,
  constraint id_cards_no_key unique (school_id, card_no),
  constraint id_cards_who_check check ((student_id is null) <> (staff_id is null))
);
create unique index if not exists id_cards_student_key on public.id_cards (session, student_id) where student_id is not null and not cancelled;
create unique index if not exists id_cards_staff_key on public.id_cards (session, staff_id) where staff_id is not null and not cancelled;
create index if not exists id_cards_school_session_idx on public.id_cards (school_id, session);

-- the student / staff member must belong to the card's school
create or replace function public._idcard_check()
returns trigger language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  if new.student_id is not null then select school_id into v from public.students where id = new.student_id;
  else select school_id into v from public.id_staff where id = new.staff_id; end if;
  if v is null or v <> new.school_id then
    raise exception 'This record belongs to another school' using errcode = '42501';
  end if;
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array['id_settings','id_staff','id_cards'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke insert, update, delete on public.%I from authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to tenant_fn', t);
    execute format('drop trigger if exists a0_tenant_fill on public.%I', t);
    execute format('create trigger a0_tenant_fill before insert on public.%I for each row execute function public._tenant_fill()', t);
    execute format('drop trigger if exists a0_tenant_lock on public.%I', t);
    execute format('create trigger a0_tenant_lock before update of school_id on public.%I for each row execute function public._tenant_lock()', t);
    execute format('drop policy if exists id_office_select on public.%I', t);
    execute format('create policy id_office_select on public.%I for select to authenticated
                      using (public.is_office() and school_id = (select public.current_school_id()))', t);
    execute format('drop policy if exists tenant_fn_all on public.%I', t);
    execute format('create policy tenant_fn_all on public.%I for all to tenant_fn
                      using (school_id = (select public.current_school_id()))
                      with check (school_id = (select public.current_school_id()))', t);
  end loop;
end $$;
drop trigger if exists a1_idcard_check on public.id_cards;
create trigger a1_idcard_check before insert or update of student_id, staff_id, school_id on public.id_cards
  for each row execute function public._idcard_check();
grant usage, select on all sequences in schema public to tenant_fn;

-- ---------------------------------------------------------------------
--  helpers
-- ---------------------------------------------------------------------
create or replace function public._id_office()
returns public.profiles language plpgsql stable security definer set search_path = public as $$
declare v public.profiles;
begin
  select * into v from public.profiles where id = auth.uid() and is_active;
  if v.id is null or public.current_school_id() is null or public.my_role() not in ('admin', 'office_staff') then
    raise exception 'ID cards are only for admin / office' using errcode = '42501';
  end if;
  return v;
end $$;
revoke all on function public._id_office() from public, anon, authenticated;
grant execute on function public._id_office() to tenant_fn;

-- next card number: <prefix>/ID/<session>/0001 (students) or <prefix>/ST/<session>/001 (staff)
create or replace function public._id_number(p_session text, p_staff boolean)
returns text language plpgsql security definer set search_path = public as $$
declare v_no int; v_pre text;
begin
  insert into public.id_settings (school_id) values (public.current_school_id()) on conflict (school_id) do nothing;
  if p_staff then
    update public.id_settings set staff_next = staff_next + 1, updated_at = now() where school_id = public.current_school_id() returning staff_next - 1 into v_no;
  else
    update public.id_settings set next_no = next_no + 1, updated_at = now() where school_id = public.current_school_id() returning next_no - 1 into v_no;
  end if;
  select coalesce(nullif(complaint_prefix, ''), 'SHS') into v_pre from public.school_settings order by id limit 1;
  return case when p_staff then format('%s/ST/%s/%s', v_pre, p_session, lpad(v_no::text, 3, '0'))
              else format('%s/ID/%s/%s', v_pre, p_session, lpad(v_no::text, 4, '0')) end;
end $$;
revoke all on function public._id_number(text, boolean) from public, anon, authenticated;
grant execute on function public._id_number(text, boolean) to tenant_fn;

-- students (of the given classes, or the given ids) with their card of the session
create or replace function public._id_student_rows(p_session text, p_classes int[], p_ids uuid[])
returns jsonb language sql stable set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'student_id', s.id, 'full_name', s.full_name, 'admission_no', s.admission_no, 'father_name', s.father_name,
      'mother_name', s.mother_name, 'gender', s.gender, 'date_of_birth', s.date_of_birth, 'parent_phone', s.parent_phone,
      'address', s.address, 'section', s.section, 'class_id', s.class_id, 'class_name', k.name, 'class_sort', k.sort_order,
      'photo_path', s.photo_path, 'photo_at', s.photo_at,
      'card_id', c.id, 'card_no', c.card_no, 'print_count', coalesce(c.print_count, 0), 'last_printed_at', c.last_printed_at)
      order by k.sort_order, s.section nulls first, s.full_name), '[]'::jsonb)
    from public.students s join public.classes k on k.id = s.class_id
    left join public.id_cards c on c.student_id = s.id and c.session = p_session and not c.cancelled
   where s.is_active
     and (p_classes is null or s.class_id = any (p_classes))
     and (p_ids is null or s.id = any (p_ids))
$$;
revoke all on function public._id_student_rows(text, int[], uuid[]) from public, anon, authenticated;
grant execute on function public._id_student_rows(text, int[], uuid[]) to tenant_fn;

create or replace function public._id_staff_rows(p_session text, p_ids int[], p_photos boolean)
returns jsonb language sql stable set search_path = public as $$
  select coalesce(jsonb_agg(to_jsonb(t) - 'school_id' - 'photo_data' - 'updated_by'
      || jsonb_build_object('has_photo', t.photo_data is not null,
                            'photo_data', case when p_photos then t.photo_data end,
                            'card_id', c.id, 'card_no', c.card_no, 'print_count', coalesce(c.print_count, 0), 'last_printed_at', c.last_printed_at)
      order by t.is_active desc, case when t.designation ilike 'principal%' then 0 when t.designation ilike '%teacher%' then 1 else 2 end, t.name), '[]'::jsonb)
    from public.id_staff t
    left join public.id_cards c on c.staff_id = t.id and c.session = p_session and not c.cancelled
   where (p_ids is null and t.is_active) or t.id = any (p_ids)
$$;
revoke all on function public._id_staff_rows(text, int[], boolean) from public, anon, authenticated;
grant execute on function public._id_staff_rows(text, int[], boolean) to tenant_fn;

-- ---------------------------------------------------------------------
--  setup / lists
-- ---------------------------------------------------------------------
create or replace function public.idcards_setup(p_session text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session);
begin
  perform public._id_office();
  insert into public.id_settings (school_id) values (public.current_school_id()) on conflict (school_id) do nothing;
  return jsonb_build_object(
    'session', v_s,
    'sign', (select jsonb_build_object('sign_name', x.sign_name, 'sign_data', x.sign_data)
               from public.cert_settings x where x.school_id = public.current_school_id()),
    'classes', coalesce((select jsonb_agg(jsonb_build_object('class_id', k.id, 'class_name', k.name,
                    'students', (select count(*) from public.students s where s.class_id = k.id and s.is_active),
                    'no_photo', (select count(*) from public.students s where s.class_id = k.id and s.is_active and s.photo_path is null),
                    'cards', (select count(*) from public.id_cards c join public.students s on s.id = c.student_id
                               where s.class_id = k.id and s.is_active and c.session = v_s and not c.cancelled and c.print_count > 0))
                  order by k.sort_order) from public.classes k where k.is_active), '[]'),
    'staff', (select count(*) from public.id_staff where is_active),
    'staff_no_photo', (select count(*) from public.id_staff where is_active and photo_data is null));
end $$;

create or replace function public.idcards_students(p_classes int[], p_session text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public._id_office();
  return public._id_student_rows(public._fee_session(p_session), p_classes, null);
end $$;

create or replace function public.idcards_staff(p_session text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public._id_office();
  return public._id_staff_rows(public._fee_session(p_session), null, false);
end $$;

-- one staff member with the photo (for the edit form)
create or replace function public.idcards_staff_one(p_id integer)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public._id_office();
  return (select to_jsonb(t) - 'school_id' from public.id_staff t where t.id = p_id);
end $$;

-- ---------------------------------------------------------------------
--  staff list
-- ---------------------------------------------------------------------
-- p: {id?, name, designation, subject, phone, date_of_birth, address, employee_code, joined_on, photo_data, is_active}
-- photo_data: a data:image string to set, "" to remove, absent / null to keep
create or replace function public.idcards_save_staff(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_id int := nullif(p->>'id', '')::int; v_photo text := p->>'photo_data';
begin
  v_me := public._id_office();
  if char_length(btrim(coalesce(p->>'name', ''))) not between 2 and 80 then raise exception 'Write the name'; end if;
  if nullif(btrim(p->>'phone'), '') is not null and btrim(p->>'phone') !~ '^[0-9+ -]{6,20}$' then raise exception 'The mobile number is not right'; end if;
  if v_photo is not null and v_photo <> '' and (v_photo !~ '^data:image/(png|jpeg|webp);base64,' or length(v_photo) > 250000) then
    raise exception 'The photo is too big or not a picture'; end if;
  if v_id is null then
    insert into public.id_staff (name, designation, subject, phone, date_of_birth, address, employee_code, joined_on, photo_data, updated_by)
    values (btrim(p->>'name'), coalesce(nullif(btrim(p->>'designation'), ''), 'Teacher'), nullif(btrim(p->>'subject'), ''),
            nullif(btrim(p->>'phone'), ''), nullif(p->>'date_of_birth', '')::date, nullif(btrim(p->>'address'), ''),
            nullif(btrim(p->>'employee_code'), ''), nullif(p->>'joined_on', '')::date, nullif(v_photo, ''), v_me.full_name)
    returning id into v_id;
  else
    update public.id_staff set
      name = btrim(p->>'name'), designation = coalesce(nullif(btrim(p->>'designation'), ''), 'Teacher'),
      subject = nullif(btrim(p->>'subject'), ''), phone = nullif(btrim(p->>'phone'), ''),
      date_of_birth = nullif(p->>'date_of_birth', '')::date, address = nullif(btrim(p->>'address'), ''),
      employee_code = nullif(btrim(p->>'employee_code'), ''), joined_on = nullif(p->>'joined_on', '')::date,
      photo_data = case when v_photo is null then photo_data else nullif(v_photo, '') end,
      is_active = coalesce((p->>'is_active')::boolean, is_active),
      updated_at = now(), updated_by = v_me.full_name
     where id = v_id;
    if not found then raise exception 'Staff member not found'; end if;
  end if;
  return public._id_staff_rows(public._fee_session(null), array[v_id], false)->0;
end $$;

-- copies the active teachers of the teacher list that are not in the staff list yet
create or replace function public.idcards_import_teachers()
returns integer language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_n int;
begin
  v_me := public._id_office();
  insert into public.id_staff (name, designation, subject, teacher_dir_id, updated_by)
  select btrim(d.name), 'Teacher', nullif(btrim(d.subject), ''), d.id, v_me.full_name
    from public.teacher_directory d
   where d.is_active and char_length(btrim(coalesce(d.name, ''))) >= 2
     and not exists (select 1 from public.id_staff t where t.teacher_dir_id = d.id)
     and not exists (select 1 from public.id_staff t where lower(btrim(t.name)) = lower(btrim(d.name)));
  get diagnostics v_n = row_count;
  return v_n;
end $$;

-- ---------------------------------------------------------------------
--  printing (gives a card number to those without one) and register
-- ---------------------------------------------------------------------
create or replace function public.idcards_print_students(p_student_ids uuid[], p_session text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_s text := public._fee_session(p_session); v_id uuid;
begin
  v_me := public._id_office();
  if coalesce(array_length(p_student_ids, 1), 0) = 0 or array_length(p_student_ids, 1) > 1500 then raise exception 'Choose the students'; end if;
  for v_id in select s.id from public.students s join public.classes k on k.id = s.class_id
               where s.id = any (p_student_ids) and s.is_active
                 and not exists (select 1 from public.id_cards c where c.student_id = s.id and c.session = v_s and not c.cancelled)
               order by k.sort_order, s.section nulls first, s.full_name loop
    insert into public.id_cards (session, student_id, card_no, issued_by) values (v_s, v_id, public._id_number(v_s, false), v_me.full_name);
  end loop;
  update public.id_cards set print_count = print_count + 1, last_printed_at = now()
   where student_id = any (p_student_ids) and session = v_s and not cancelled;
  return public._id_student_rows(v_s, null, p_student_ids);
end $$;

create or replace function public.idcards_print_staff(p_staff_ids int[], p_session text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_s text := public._fee_session(p_session); v_id int;
begin
  v_me := public._id_office();
  if coalesce(array_length(p_staff_ids, 1), 0) = 0 or array_length(p_staff_ids, 1) > 300 then raise exception 'Choose the staff'; end if;
  for v_id in select t.id from public.id_staff t
               where t.id = any (p_staff_ids) and t.is_active
                 and not exists (select 1 from public.id_cards c where c.staff_id = t.id and c.session = v_s and not c.cancelled)
               order by t.name loop
    insert into public.id_cards (session, staff_id, card_no, issued_by) values (v_s, v_id, public._id_number(v_s, true), v_me.full_name);
  end loop;
  update public.id_cards set print_count = print_count + 1, last_printed_at = now()
   where staff_id = any (p_staff_ids) and session = v_s and not cancelled;
  return public._id_staff_rows(v_s, p_staff_ids, true);
end $$;

create or replace function public.idcards_register(p_session text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session);
begin
  perform public._id_office();
  return coalesce((select jsonb_agg(jsonb_build_object(
        'id', c.id, 'card_no', c.card_no, 'issued_at', c.issued_at, 'issued_by', c.issued_by, 'print_count', c.print_count,
        'last_printed_at', c.last_printed_at, 'cancelled', c.cancelled, 'cancel_reason', c.cancel_reason, 'cancelled_by', c.cancelled_by,
        'kind', case when c.student_id is null then 'staff' else 'student' end,
        'name', coalesce(s.full_name, t.name), 'admission_no', s.admission_no, 'class_name', k.name, 'section', s.section,
        'designation', t.designation)
      order by c.student_id is null, c.card_no)
    from public.id_cards c
    left join public.students s on s.id = c.student_id left join public.classes k on k.id = s.class_id
    left join public.id_staff t on t.id = c.staff_id
   where c.session = v_s), '[]');
end $$;

-- admin only: a lost / wrong card is cancelled; the next print gives a new number
create or replace function public.idcards_cancel(p_id bigint, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles;
begin
  v_me := public._id_office();
  if public.my_role() <> 'admin' then raise exception 'Only the admin can cancel an ID card' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Write the reason'; end if;
  update public.id_cards set cancelled = true, cancelled_by = v_me.full_name, cancel_reason = left(btrim(p_reason), 200)
   where id = p_id and not cancelled;
  if not found then raise exception 'Card not found or already cancelled'; end if;
  return jsonb_build_object('ok', true);
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.idcards_setup(text)',
    'public.idcards_students(int[], text)',
    'public.idcards_staff(text)',
    'public.idcards_staff_one(integer)',
    'public.idcards_save_staff(jsonb)',
    'public.idcards_import_teachers()',
    'public.idcards_print_students(uuid[], text)',
    'public.idcards_print_staff(int[], text)',
    'public.idcards_register(text)',
    'public.idcards_cancel(bigint, text)']
  loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
alter function public._id_number(text, boolean) owner to tenant_fn;
alter function public._id_student_rows(text, int[], uuid[]) owner to tenant_fn;
alter function public._id_staff_rows(text, int[], boolean) owner to tenant_fn;
