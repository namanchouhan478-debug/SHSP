-- =====================================================================
--  32  STAFF LETTERS  (admin only)
--  Appointment letter, joining certificate, experience certificate and
--  relieving letter for teachers / staff, in Hindi or English.
--  * uses the staff list of 31 (ID cards) with a few more details:
--    gender, father / husband name, qualification, diploma, classes taught,
--    left on
--  * every letter gets a number (SHS/APT/2026-27/001, JOIN, EXP, REL), a
--    date and the values it was printed with (kept, so a reprint is the
--    same letter); salary is kept only in the letter, which only the admin
--    can read
--  * the principal's signature and seal are the ones saved under Certificates
--  Teachers do not use any of this (their app does not change).
-- =====================================================================

alter table public.id_staff add column if not exists gender text check (gender is null or gender in ('male', 'female'));
alter table public.id_staff add column if not exists rel_type text check (rel_type is null or rel_type in ('father', 'husband'));
alter table public.id_staff add column if not exists rel_name text check (rel_name is null or char_length(rel_name) <= 80);
alter table public.id_staff add column if not exists qualification text check (qualification is null or char_length(qualification) <= 120);
alter table public.id_staff add column if not exists classes_taught text check (classes_taught is null or char_length(classes_taught) <= 120);
alter table public.id_staff add column if not exists left_on date;
alter table public.id_staff add column if not exists diploma text check (diploma is null or char_length(diploma) <= 120);

create table if not exists public.staff_letters (
  id              bigserial primary key,
  school_id       uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  staff_id        integer not null references public.id_staff(id) on delete restrict,
  kind            text not null check (kind in ('appointment', 'joining', 'experience', 'relieving')),
  letter_no       text not null,
  letter_date     date not null default ((now() at time zone 'Asia/Kolkata')::date),
  lang            text not null default 'en' check (lang in ('en', 'hi')),
  data            jsonb not null default '{}'::jsonb check (jsonb_typeof(data) = 'object' and length(data::text) <= 20000),
  created_by      text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  print_count     integer not null default 0,
  last_printed_at timestamptz,
  cancelled       boolean not null default false,
  cancelled_by    text,
  cancel_reason   text,
  constraint staff_letters_no_key unique (school_id, letter_no)
);
create index if not exists staff_letters_staff_idx on public.staff_letters (staff_id);

create table if not exists public.staff_letter_seq (
  school_id uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  kind      text not null,
  session   text not null,
  next_no   integer not null default 1,
  primary key (school_id, kind, session)
);

-- the staff member must belong to the letter's school
create or replace function public._staff_letter_check()
returns trigger language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  select school_id into v from public.id_staff where id = new.staff_id;
  if v is null or v <> new.school_id then
    raise exception 'This record belongs to another school' using errcode = '42501';
  end if;
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array['staff_letters','staff_letter_seq'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke insert, update, delete on public.%I from authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to tenant_fn', t);
    execute format('drop trigger if exists a0_tenant_fill on public.%I', t);
    execute format('create trigger a0_tenant_fill before insert on public.%I for each row execute function public._tenant_fill()', t);
    execute format('drop trigger if exists a0_tenant_lock on public.%I', t);
    execute format('create trigger a0_tenant_lock before update of school_id on public.%I for each row execute function public._tenant_lock()', t);
    execute format('drop policy if exists letters_admin_select on public.%I', t);
    execute format('create policy letters_admin_select on public.%I for select to authenticated
                      using (public.my_role() = ''admin'' and school_id = (select public.current_school_id()))', t);
    execute format('drop policy if exists tenant_fn_all on public.%I', t);
    execute format('create policy tenant_fn_all on public.%I for all to tenant_fn
                      using (school_id = (select public.current_school_id()))
                      with check (school_id = (select public.current_school_id()))', t);
  end loop;
end $$;
drop trigger if exists a1_staff_letter_check on public.staff_letters;
create trigger a1_staff_letter_check before insert or update of staff_id, school_id on public.staff_letters
  for each row execute function public._staff_letter_check();
grant usage, select on all sequences in schema public to tenant_fn;

-- ---------------------------------------------------------------------
--  the staff form saves the new details too (only the keys it sends)
-- ---------------------------------------------------------------------
create or replace function public.idcards_save_staff(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_id int := nullif(p->>'id', '')::int; v_photo text := p->>'photo_data';
begin
  v_me := public._id_office();
  if char_length(btrim(coalesce(p->>'name', ''))) not between 2 and 80 then raise exception 'Write the name'; end if;
  if nullif(btrim(p->>'phone'), '') is not null and btrim(p->>'phone') !~ '^[0-9+ -]{6,20}$' then raise exception 'The mobile number is not right'; end if;
  if v_photo is not null and v_photo <> '' and (v_photo !~ '^data:image/(png|jpeg|webp);base64,' or length(v_photo) > 250000) then
    raise exception 'The photo is too big or not a picture'; end if;
  if p ? 'gender' and nullif(p->>'gender', '') is not null and p->>'gender' not in ('male', 'female') then raise exception 'Choose male or female'; end if;
  if p ? 'rel_type' and nullif(p->>'rel_type', '') is not null and p->>'rel_type' not in ('father', 'husband') then raise exception 'Choose father or husband'; end if;
  if v_id is null then
    insert into public.id_staff (name, designation, subject, phone, date_of_birth, address, employee_code, joined_on, photo_data, updated_by,
                                 gender, rel_type, rel_name, qualification, classes_taught, left_on, diploma)
    values (btrim(p->>'name'), coalesce(nullif(btrim(p->>'designation'), ''), 'Teacher'), nullif(btrim(p->>'subject'), ''),
            nullif(btrim(p->>'phone'), ''), nullif(p->>'date_of_birth', '')::date, nullif(btrim(p->>'address'), ''),
            nullif(btrim(p->>'employee_code'), ''), nullif(p->>'joined_on', '')::date, nullif(v_photo, ''), v_me.full_name,
            nullif(p->>'gender', ''), nullif(p->>'rel_type', ''), nullif(btrim(p->>'rel_name'), ''), nullif(btrim(p->>'qualification'), ''),
            nullif(btrim(p->>'classes_taught'), ''), nullif(p->>'left_on', '')::date, nullif(btrim(p->>'diploma'), ''))
    returning id into v_id;
  else
    update public.id_staff set
      name = btrim(p->>'name'), designation = coalesce(nullif(btrim(p->>'designation'), ''), 'Teacher'),
      subject = nullif(btrim(p->>'subject'), ''), phone = nullif(btrim(p->>'phone'), ''),
      date_of_birth = nullif(p->>'date_of_birth', '')::date, address = nullif(btrim(p->>'address'), ''),
      employee_code = nullif(btrim(p->>'employee_code'), ''), joined_on = nullif(p->>'joined_on', '')::date,
      photo_data = case when v_photo is null then photo_data else nullif(v_photo, '') end,
      is_active = coalesce((p->>'is_active')::boolean, is_active),
      gender = case when p ? 'gender' then nullif(p->>'gender', '') else gender end,
      rel_type = case when p ? 'rel_type' then nullif(p->>'rel_type', '') else rel_type end,
      rel_name = case when p ? 'rel_name' then nullif(btrim(p->>'rel_name'), '') else rel_name end,
      qualification = case when p ? 'qualification' then nullif(btrim(p->>'qualification'), '') else qualification end,
      classes_taught = case when p ? 'classes_taught' then nullif(btrim(p->>'classes_taught'), '') else classes_taught end,
      left_on = case when p ? 'left_on' then nullif(p->>'left_on', '')::date else left_on end,
      diploma = case when p ? 'diploma' then nullif(btrim(p->>'diploma'), '') else diploma end,
      updated_at = now(), updated_by = v_me.full_name
     where id = v_id;
    if not found then raise exception 'Staff member not found'; end if;
  end if;
  return public._id_staff_rows(public._fee_session(null), array[v_id], false)->0;
end $$;

-- ---------------------------------------------------------------------
--  helpers
-- ---------------------------------------------------------------------
create or replace function public._letters_admin()
returns public.profiles language plpgsql stable security definer set search_path = public as $$
declare v public.profiles;
begin
  select * into v from public.profiles where id = auth.uid() and is_active;
  if v.id is null or public.current_school_id() is null or public.my_role() <> 'admin' then
    raise exception 'Staff letters are only for the admin' using errcode = '42501';
  end if;
  return v;
end $$;
revoke all on function public._letters_admin() from public, anon, authenticated;
grant execute on function public._letters_admin() to tenant_fn;

-- next number: <prefix>/APT|JOIN|EXP|REL/<session>/001
create or replace function public._letter_number(p_kind text, p_date date)
returns text language plpgsql security definer set search_path = public as $$
declare v_no int; v_pre text; v_s text := public.academic_session_for(p_date::timestamptz + interval '12 hours');
begin
  insert into public.staff_letter_seq (school_id, kind, session) values (public.current_school_id(), p_kind, v_s)
  on conflict (school_id, kind, session) do nothing;
  update public.staff_letter_seq set next_no = next_no + 1
   where school_id = public.current_school_id() and kind = p_kind and session = v_s returning next_no - 1 into v_no;
  select coalesce(nullif(complaint_prefix, ''), 'SHS') into v_pre from public.school_settings order by id limit 1;
  return format('%s/%s/%s/%s', v_pre,
    case p_kind when 'appointment' then 'APT' when 'joining' then 'JOIN' when 'experience' then 'EXP' else 'REL' end,
    v_s, lpad(v_no::text, 3, '0'));
end $$;
revoke all on function public._letter_number(text, date) from public, anon, authenticated;
grant execute on function public._letter_number(text, date) to tenant_fn;

create or replace function public._letter_rows(p_ids bigint[])
returns jsonb language sql stable set search_path = public as $$
  select coalesce(jsonb_agg(to_jsonb(l) - 'school_id' || jsonb_build_object('staff_name', t.name, 'designation', t.designation)
      order by l.letter_date desc, l.id desc), '[]'::jsonb)
    from public.staff_letters l join public.id_staff t on t.id = l.staff_id
   where p_ids is null or l.id = any (p_ids)
$$;
revoke all on function public._letter_rows(bigint[]) from public, anon, authenticated;
grant execute on function public._letter_rows(bigint[]) to tenant_fn;

-- ---------------------------------------------------------------------
--  the page
-- ---------------------------------------------------------------------
create or replace function public.letters_setup()
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public._letters_admin();
  return jsonb_build_object(
    'sign', (select jsonb_build_object('sign_name', x.sign_name, 'sign_data', x.sign_data, 'seal_data', x.seal_data)
               from public.cert_settings x where x.school_id = public.current_school_id()),
    'staff', coalesce((select jsonb_agg(to_jsonb(t) - 'school_id' - 'photo_data' - 'updated_by'
                  order by t.is_active desc, case when t.designation ilike 'principal%' then 0 when t.designation ilike '%teacher%' then 1 else 2 end, t.name)
                from public.id_staff t), '[]'),
    'letters', public._letter_rows(null));
end $$;

-- p: {id?, staff_id, kind, letter_date, lang, data}; a new letter gets its number,
-- an existing one keeps it
create or replace function public.letters_save(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_id bigint := nullif(p->>'id', '')::bigint; v_kind text := p->>'kind';
        v_date date := coalesce(nullif(p->>'letter_date', '')::date, (now() at time zone 'Asia/Kolkata')::date);
        v_lang text := coalesce(nullif(p->>'lang', ''), 'en'); v_data jsonb := coalesce(p->'data', '{}'::jsonb);
begin
  v_me := public._letters_admin();
  if v_kind not in ('appointment', 'joining', 'experience', 'relieving') then raise exception 'Choose the letter'; end if;
  if v_lang not in ('en', 'hi') then raise exception 'Choose Hindi or English'; end if;
  if jsonb_typeof(v_data) <> 'object' or length(v_data::text) > 20000 then raise exception 'The letter is too long'; end if;
  if v_id is null then
    if not exists (select 1 from public.id_staff where id = (p->>'staff_id')::int) then raise exception 'Staff member not found'; end if;
    insert into public.staff_letters (staff_id, kind, letter_no, letter_date, lang, data, created_by)
    values ((p->>'staff_id')::int, v_kind, public._letter_number(v_kind, v_date), v_date, v_lang, v_data, v_me.full_name)
    returning id into v_id;
  else
    update public.staff_letters set letter_date = v_date, lang = v_lang, data = v_data, updated_at = now()
     where id = v_id and not cancelled;
    if not found then raise exception 'Letter not found or cancelled'; end if;
  end if;
  return public._letter_rows(array[v_id])->0;
end $$;

create or replace function public.letters_print(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public._letters_admin();
  update public.staff_letters set print_count = print_count + 1, last_printed_at = now() where id = p_id and not cancelled;
  if not found then raise exception 'Letter not found or cancelled'; end if;
  return public._letter_rows(array[p_id])->0;
end $$;

create or replace function public.letters_cancel(p_id bigint, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles;
begin
  v_me := public._letters_admin();
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Write the reason'; end if;
  update public.staff_letters set cancelled = true, cancelled_by = v_me.full_name, cancel_reason = left(btrim(p_reason), 200)
   where id = p_id and not cancelled;
  if not found then raise exception 'Letter not found or already cancelled'; end if;
  return jsonb_build_object('ok', true);
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.idcards_save_staff(jsonb)',
    'public.letters_setup()',
    'public.letters_save(jsonb)',
    'public.letters_print(bigint)',
    'public.letters_cancel(bigint, text)']
  loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
alter function public._letter_number(text, date) owner to tenant_fn;
alter function public._letter_rows(bigint[]) owner to tenant_fn;
