-- =====================================================================
--  33  STAFF PRIVATE DETAILS  (admin only)
--  Aadhaar number, PAN number, bank name, account number and IFSC of
--  teachers / staff. Kept in a table of their own that only the admin can
--  read (office staff can see the staff list for ID cards, but never this).
--  Lists show only the last 4 digits; the full values are given only to
--  the admin's edit form and the admin's Excel.
-- =====================================================================

create table if not exists public.staff_private (
  staff_id     integer primary key references public.id_staff(id) on delete cascade,
  school_id    uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  aadhaar      text check (aadhaar is null or aadhaar ~ '^[2-9][0-9]{11}$'),
  pan          text check (pan is null or pan ~ '^[A-Z]{5}[0-9]{4}[A-Z]$'),
  bank_name    text check (bank_name is null or char_length(bank_name) <= 80),
  bank_account text check (bank_account is null or bank_account ~ '^[0-9]{6,18}$'),
  ifsc         text check (ifsc is null or ifsc ~ '^[A-Z]{4}0[A-Z0-9]{6}$'),
  updated_at   timestamptz not null default now(),
  updated_by   text
);

create or replace function public._staff_private_check()
returns trigger language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  select school_id into v from public.id_staff where id = new.staff_id;
  if v is null or v <> new.school_id then
    raise exception 'This record belongs to another school' using errcode = '42501';
  end if;
  return new;
end $$;

alter table public.staff_private enable row level security;
revoke all on public.staff_private from anon;
revoke insert, update, delete on public.staff_private from authenticated;
grant select on public.staff_private to authenticated;
grant select, insert, update, delete on public.staff_private to tenant_fn;
drop trigger if exists a0_tenant_fill on public.staff_private;
create trigger a0_tenant_fill before insert on public.staff_private for each row execute function public._tenant_fill();
drop trigger if exists a0_tenant_lock on public.staff_private;
create trigger a0_tenant_lock before update of school_id on public.staff_private for each row execute function public._tenant_lock();
drop trigger if exists a1_staff_private_check on public.staff_private;
create trigger a1_staff_private_check before insert or update of staff_id, school_id on public.staff_private
  for each row execute function public._staff_private_check();
drop policy if exists private_admin_select on public.staff_private;
create policy private_admin_select on public.staff_private for select to authenticated
  using (public.my_role() = 'admin' and school_id = (select public.current_school_id()));
drop policy if exists tenant_fn_all on public.staff_private;
create policy tenant_fn_all on public.staff_private for all to tenant_fn
  using (school_id = (select public.current_school_id()))
  with check (school_id = (select public.current_school_id()));

-- the staff list of the letters page now also says which private details are filled (last 4 digits only)
create or replace function public.letters_setup()
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public._letters_admin();
  return jsonb_build_object(
    'sign', (select jsonb_build_object('sign_name', x.sign_name, 'sign_data', x.sign_data, 'seal_data', x.seal_data)
               from public.cert_settings x where x.school_id = public.current_school_id()),
    'staff', coalesce((select jsonb_agg(to_jsonb(t) - 'school_id' - 'photo_data' - 'updated_by' || jsonb_build_object(
                    'aadhaar_last4', right(p.aadhaar, 4), 'pan_last4', right(p.pan, 4),
                    'bank_last4', right(p.bank_account, 4), 'bank_name', p.bank_name, 'has_ifsc', p.ifsc is not null)
                  order by t.is_active desc, case when t.designation ilike 'principal%' then 0 when t.designation ilike '%teacher%' then 1 else 2 end, t.name)
                from public.id_staff t left join public.staff_private p on p.staff_id = t.id), '[]'),
    'letters', public._letter_rows(null));
end $$;

-- full private details of one staff member (edit form)
create or replace function public.staff_private_get(p_staff integer)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public._letters_admin();
  return coalesce((select to_jsonb(p) - 'school_id' from public.staff_private p where p.staff_id = p_staff), jsonb_build_object('staff_id', p_staff));
end $$;

-- p: {staff_id, aadhaar, pan, bank_name, bank_account, ifsc}; spaces are removed, letters made capital
create or replace function public.staff_private_save(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_id int := (p->>'staff_id')::int;
        v_a text := nullif(regexp_replace(coalesce(p->>'aadhaar', ''), '[\s-]', '', 'g'), '');
        v_pan text := nullif(upper(regexp_replace(coalesce(p->>'pan', ''), '\s', '', 'g')), '');
        v_acc text := nullif(regexp_replace(coalesce(p->>'bank_account', ''), '[\s-]', '', 'g'), '');
        v_ifsc text := nullif(upper(regexp_replace(coalesce(p->>'ifsc', ''), '\s', '', 'g')), '');
        v_bank text := nullif(btrim(coalesce(p->>'bank_name', '')), '');
begin
  v_me := public._letters_admin();
  if not exists (select 1 from public.id_staff where id = v_id) then raise exception 'Staff member not found'; end if;
  if v_a is not null and v_a !~ '^[2-9][0-9]{11}$' then raise exception 'Aadhaar number must be 12 digits'; end if;
  if v_pan is not null and v_pan !~ '^[A-Z]{5}[0-9]{4}[A-Z]$' then raise exception 'PAN number is not right (like ABCDE1234F)'; end if;
  if v_acc is not null and v_acc !~ '^[0-9]{6,18}$' then raise exception 'Bank account number must be 6 to 18 digits'; end if;
  if v_ifsc is not null and v_ifsc !~ '^[A-Z]{4}0[A-Z0-9]{6}$' then raise exception 'IFSC is not right (like SBIN0001234)'; end if;
  if char_length(coalesce(v_bank, '')) > 80 then raise exception 'Bank name is too long'; end if;
  insert into public.staff_private (staff_id, aadhaar, pan, bank_name, bank_account, ifsc, updated_by)
  values (v_id, v_a, v_pan, v_bank, v_acc, v_ifsc, v_me.full_name)
  on conflict (staff_id) do update set aadhaar = excluded.aadhaar, pan = excluded.pan, bank_name = excluded.bank_name,
    bank_account = excluded.bank_account, ifsc = excluded.ifsc, updated_at = now(), updated_by = excluded.updated_by;
  return jsonb_build_object('ok', true, 'aadhaar_last4', right(v_a, 4), 'pan_last4', right(v_pan, 4), 'bank_last4', right(v_acc, 4));
end $$;

-- everything for the admin's staff Excel (bank list for salary etc.)
create or replace function public.staff_private_all()
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public._letters_admin();
  return coalesce((select jsonb_agg(jsonb_build_object(
      'name', t.name, 'designation', t.designation, 'subject', t.subject, 'gender', t.gender, 'rel_type', t.rel_type, 'rel_name', t.rel_name,
      'date_of_birth', t.date_of_birth, 'phone', t.phone, 'address', t.address, 'qualification', t.qualification, 'diploma', t.diploma, 'joined_on', t.joined_on,
      'left_on', t.left_on, 'is_active', t.is_active, 'aadhaar', p.aadhaar, 'pan', p.pan, 'bank_name', p.bank_name,
      'bank_account', p.bank_account, 'ifsc', p.ifsc)
      order by t.is_active desc, t.name)
    from public.id_staff t left join public.staff_private p on p.staff_id = t.id), '[]');
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.letters_setup()', 'public.staff_private_get(integer)', 'public.staff_private_save(jsonb)', 'public.staff_private_all()']
  loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
