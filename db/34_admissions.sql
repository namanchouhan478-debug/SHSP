-- =====================================================================
--  34  NEW ADMISSION  (admin / office only)
--  A new-admission form: makes the student (students table, as before) and
--  keeps the student's ID / document numbers in a table of their own that
--  only admin and office can read (teachers never):
--    APAAR ID, PEN, SSSM (Samagra member) ID, Family (Samagra) ID,
--    student / father / mother Aadhaar, birth certificate no.,
--    caste certificate no., category (ST / SC / OBC / General),
--    previous school, admission date.
--  The ID numbers can also be filled later for students already in the app.
--  Teachers do not use any of this (their app does not change).
-- =====================================================================

create table if not exists public.student_ids (
  student_id      uuid primary key references public.students(id) on delete cascade,
  school_id       uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  apaar_id        text check (apaar_id is null or apaar_id ~ '^[0-9]{6,15}$'),
  pen             text check (pen is null or pen ~ '^[0-9]{6,15}$'),
  sssm_id         text check (sssm_id is null or sssm_id ~ '^[0-9]{6,15}$'),
  family_id       text check (family_id is null or family_id ~ '^[0-9]{6,15}$'),
  aadhaar         text check (aadhaar is null or aadhaar ~ '^[2-9][0-9]{11}$'),
  father_aadhaar  text check (father_aadhaar is null or father_aadhaar ~ '^[2-9][0-9]{11}$'),
  mother_aadhaar  text check (mother_aadhaar is null or mother_aadhaar ~ '^[2-9][0-9]{11}$'),
  birth_cert_no   text check (birth_cert_no is null or char_length(birth_cert_no) <= 40),
  caste_cert_no   text check (caste_cert_no is null or char_length(caste_cert_no) <= 40),
  category        text check (category is null or category in ('ST', 'SC', 'OBC', 'General')),
  prev_school     text check (prev_school is null or char_length(prev_school) <= 150),
  admission_date  date,
  admitted        boolean not null default false,   -- made with the new-admission form
  created_by      text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  updated_by      text
);
alter table public.student_ids add column if not exists category text
  check (category is null or category in ('ST', 'SC', 'OBC', 'General'));
create index if not exists student_ids_school_idx on public.student_ids (school_id, admission_date);

create or replace function public._student_ids_check()
returns trigger language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  select school_id into v from public.students where id = new.student_id;
  if v is null or v <> new.school_id then
    raise exception 'This record belongs to another school' using errcode = '42501';
  end if;
  return new;
end $$;

alter table public.student_ids enable row level security;
revoke all on public.student_ids from anon;
revoke insert, update, delete on public.student_ids from authenticated;
grant select on public.student_ids to authenticated;
grant select, insert, update, delete on public.student_ids to tenant_fn;
drop trigger if exists a0_tenant_fill on public.student_ids;
create trigger a0_tenant_fill before insert on public.student_ids for each row execute function public._tenant_fill();
drop trigger if exists a0_tenant_lock on public.student_ids;
create trigger a0_tenant_lock before update of school_id on public.student_ids for each row execute function public._tenant_lock();
drop trigger if exists a1_student_ids_check on public.student_ids;
create trigger a1_student_ids_check before insert or update of student_id, school_id on public.student_ids
  for each row execute function public._student_ids_check();
drop policy if exists student_ids_office_select on public.student_ids;
create policy student_ids_office_select on public.student_ids for select to authenticated
  using (public.is_office() and school_id = (select public.current_school_id()));
drop policy if exists tenant_fn_all on public.student_ids;
create policy tenant_fn_all on public.student_ids for all to tenant_fn
  using (school_id = (select public.current_school_id()))
  with check (school_id = (select public.current_school_id()));

-- ---------------------------------------------------------------------
create or replace function public._adm_office()
returns public.profiles language plpgsql stable security definer set search_path = public as $$
declare v public.profiles;
begin
  select * into v from public.profiles where id = auth.uid() and is_active;
  if v.id is null or public.current_school_id() is null or public.my_role() not in ('admin', 'office_staff') then
    raise exception 'Admissions are only for admin / office' using errcode = '42501';
  end if;
  return v;
end $$;
revoke all on function public._adm_office() from public, anon, authenticated;
grant execute on function public._adm_office() to tenant_fn;

-- digits only (spaces / dashes removed); null when empty
create or replace function public._digits(p text)
returns text language sql immutable as $$ select nullif(regexp_replace(coalesce(p, ''), '[\s-]', '', 'g'), '') $$;
grant execute on function public._digits(text) to tenant_fn, authenticated;

-- writes the ID numbers of one student (all keys are written; empty = none)
create or replace function public._student_ids_write(p_student uuid, p jsonb, p_admitted boolean, p_by text)
returns void language plpgsql security definer set search_path = public as $$
declare
  v_apaar text := public._digits(p->>'apaar_id'); v_pen text := public._digits(p->>'pen');
  v_sssm text := public._digits(p->>'sssm_id'); v_fam text := public._digits(p->>'family_id');
  v_cat text := nullif(btrim(coalesce(p->>'category', '')), '');
  v_a text := public._digits(p->>'aadhaar'); v_fa text := public._digits(p->>'father_aadhaar'); v_ma text := public._digits(p->>'mother_aadhaar');
begin
  if v_apaar is not null and v_apaar !~ '^[0-9]{6,15}$' then raise exception 'APAAR ID should be only digits'; end if;
  if v_pen is not null and v_pen !~ '^[0-9]{6,15}$' then raise exception 'PEN should be only digits'; end if;
  if v_sssm is not null and v_sssm !~ '^[0-9]{6,15}$' then raise exception 'SSSM ID should be only digits'; end if;
  if v_fam is not null and v_fam !~ '^[0-9]{6,15}$' then raise exception 'Family ID should be only digits'; end if;
  if v_a is not null and v_a !~ '^[2-9][0-9]{11}$' then raise exception 'Student Aadhaar must be 12 digits'; end if;
  if v_fa is not null and v_fa !~ '^[2-9][0-9]{11}$' then raise exception 'Father Aadhaar must be 12 digits'; end if;
  if v_ma is not null and v_ma !~ '^[2-9][0-9]{11}$' then raise exception 'Mother Aadhaar must be 12 digits'; end if;
  if char_length(coalesce(p->>'birth_cert_no', '')) > 40 or char_length(coalesce(p->>'caste_cert_no', '')) > 40 then raise exception 'Certificate number is too long'; end if;
  if v_cat is not null and v_cat not in ('ST', 'SC', 'OBC', 'General') then raise exception 'Category should be ST, SC, OBC or General'; end if;
  if char_length(coalesce(p->>'prev_school', '')) > 150 then raise exception 'Previous school name is too long'; end if;
  insert into public.student_ids as x (student_id, apaar_id, pen, sssm_id, family_id, aadhaar, father_aadhaar, mother_aadhaar,
                                       birth_cert_no, caste_cert_no, category, prev_school, admission_date, admitted, created_by, updated_by)
  values (p_student, v_apaar, v_pen, v_sssm, v_fam, v_a, v_fa, v_ma,
          nullif(btrim(p->>'birth_cert_no'), ''), nullif(btrim(p->>'caste_cert_no'), ''), v_cat, nullif(btrim(p->>'prev_school'), ''),
          nullif(p->>'admission_date', '')::date, p_admitted, p_by, p_by)
  on conflict (student_id) do update set apaar_id = excluded.apaar_id, pen = excluded.pen, sssm_id = excluded.sssm_id,
    family_id = excluded.family_id, aadhaar = excluded.aadhaar, father_aadhaar = excluded.father_aadhaar, mother_aadhaar = excluded.mother_aadhaar,
    birth_cert_no = excluded.birth_cert_no, caste_cert_no = excluded.caste_cert_no,
    category = case when p ? 'category' then excluded.category else x.category end, prev_school = excluded.prev_school,
    admission_date = coalesce(excluded.admission_date, x.admission_date), admitted = x.admitted or excluded.admitted,
    updated_at = now(), updated_by = excluded.updated_by;
end $$;
revoke all on function public._student_ids_write(uuid, jsonb, boolean, text) from public, anon, authenticated;
grant execute on function public._student_ids_write(uuid, jsonb, boolean, text) to tenant_fn;

-- one student with the ID numbers (masked = only last 4 of Aadhaar)
create or replace function public._adm_row(p_student uuid, p_full boolean)
returns jsonb language sql stable set search_path = public as $$
  select to_jsonb(s) - 'school_id' - 'created_by' || jsonb_build_object('class_name', k.name, 'class_sort', k.sort_order)
    || case when p_full then coalesce(to_jsonb(x) - 'school_id' - 'student_id', '{}'::jsonb)
       else jsonb_build_object('apaar_id', x.apaar_id, 'pen', x.pen, 'sssm_id', x.sssm_id, 'family_id', x.family_id,
              'aadhaar_last4', right(x.aadhaar, 4), 'category', x.category, 'prev_school', x.prev_school, 'admission_date', x.admission_date, 'admitted', x.admitted,
              'has_ids', x.student_id is not null) end
    from public.students s join public.classes k on k.id = s.class_id
    left join public.student_ids x on x.student_id = s.id
   where s.id = p_student
$$;
revoke all on function public._adm_row(uuid, boolean) from public, anon, authenticated;
grant execute on function public._adm_row(uuid, boolean) to tenant_fn;

-- ---------------------------------------------------------------------
-- the next free admission number (biggest number + 1) and the session
create or replace function public.admission_setup()
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public._adm_office();
  return jsonb_build_object(
    'next_no', coalesce((select max((regexp_match(admission_no, '^([0-9]{1,9})$'))[1]::bigint) from public.students), 0) + 1,
    'session', public.academic_session_for(now()));
end $$;

-- p: student fields (admission_no, full_name, father_name, mother_name, date_of_birth, gender, class_id, section,
--    medium, parent_phone, address) + ID fields (see _student_ids_write) + admission_date
create or replace function public.admission_create(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_id uuid; v_no text := upper(btrim(coalesce(p->>'admission_no', '')));
begin
  v_me := public._adm_office();
  if v_no = '' then raise exception 'Write the admission number'; end if;
  if exists (select 1 from public.students where admission_no = v_no) then
    raise exception 'Admission number % is already given to another student', v_no;
  end if;
  if char_length(btrim(coalesce(p->>'full_name', ''))) < 2 then raise exception 'Write the student''s name'; end if;
  if not exists (select 1 from public.classes where id = nullif(p->>'class_id', '')::int and is_active) then raise exception 'Choose the class'; end if;
  insert into public.students (admission_no, full_name, class_id, section, father_name, mother_name, parent_phone, address, medium,
                               date_of_birth, gender, created_by)
  values (v_no, btrim(p->>'full_name'), (p->>'class_id')::int, nullif(upper(btrim(p->>'section')), ''), nullif(btrim(p->>'father_name'), ''),
          nullif(btrim(p->>'mother_name'), ''), nullif(btrim(p->>'parent_phone'), ''), nullif(btrim(p->>'address'), ''),
          coalesce(nullif(p->>'medium', ''), 'English'), nullif(p->>'date_of_birth', '')::date, nullif(p->>'gender', ''), v_me.id)
  returning id into v_id;
  perform public._student_ids_write(v_id, p || jsonb_build_object('admission_date',
            coalesce(nullif(p->>'admission_date', ''), ((now() at time zone 'Asia/Kolkata')::date)::text)), true, v_me.full_name);
  return public._adm_row(v_id, true);
end $$;

-- the ID numbers of any student (fill them later for old students)
create or replace function public.student_ids_get(p_student uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public._adm_office();
  if not exists (select 1 from public.students where id = p_student) then raise exception 'Student not found'; end if;
  return public._adm_row(p_student, true);
end $$;

create or replace function public.student_ids_save(p_student uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles;
begin
  v_me := public._adm_office();
  if not exists (select 1 from public.students where id = p_student) then raise exception 'Student not found'; end if;
  perform public._student_ids_write(p_student, p, false, v_me.full_name);
  return public._adm_row(p_student, true);
end $$;

-- register: students admitted with the form in the session + students whose IDs were filled
create or replace function public.admission_register(p_session text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session); v_from date; v_to date;
begin
  perform public._adm_office();
  v_from := make_date(left(v_s, 4)::int, 4, 1); v_to := (v_from + interval '1 year')::date;
  return coalesce((select jsonb_agg(public._adm_row(x.student_id, false) order by x.admission_date desc nulls last, x.created_at desc)
    from public.student_ids x
   where (x.admitted and x.admission_date >= v_from and x.admission_date < v_to)
      or (not x.admitted and x.updated_at >= v_from and x.updated_at < v_to)), '[]');
end $$;

-- every ID number of the students of some classes (admin / office Excel for portal work)
create or replace function public.student_ids_export(p_classes int[])
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public._adm_office();
  return coalesce((select jsonb_agg(public._adm_row(s.id, true) order by k.sort_order, s.section nulls first, s.full_name)
    from public.students s join public.classes k on k.id = s.class_id
   where s.is_active and (p_classes is null or s.class_id = any (p_classes))), '[]');
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.admission_setup()', 'public.admission_create(jsonb)', 'public.student_ids_get(uuid)',
                           'public.student_ids_save(uuid, jsonb)', 'public.admission_register(text)', 'public.student_ids_export(int[])']
  loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
alter function public._adm_row(uuid, boolean) owner to tenant_fn;
alter function public._student_ids_write(uuid, jsonb, boolean, text) owner to tenant_fn;
