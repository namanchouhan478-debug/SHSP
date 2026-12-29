-- =====================================================================
--  75  ADMISSION ENQUIRY
--  enquiries        one row for each child whose parents asked about admission
--  enquiry_talks    what was said, with the date and time put by the database
--  enquiry_settings form open / closed, villages, messages
--  Parents fill the form from a link or QR without login:
--     enquiry_form(code)       what the form shows
--     enquiry_submit(code, p)  saves one enquiry; gives nothing back but ok
--  Everything else is for the admin only. No old table is changed. Safe to run again.
-- =====================================================================
create table if not exists public.enquiry_settings (
  school_id  uuid primary key default public.current_school_id() references public.schools(id) on delete cascade,
  is_open    boolean not null default true,
  name_hi    text check (name_hi is null or char_length(name_hi) <= 120),
  phone      text check (phone is null or phone ~ '^[0-9+ -]{6,20}$'),
  villages   text[] not null default '{}' check (cardinality(villages) <= 60),
  msgs       jsonb not null default '{}'::jsonb check (pg_column_size(msgs) < 12000),
  updated_by text,
  updated_at timestamptz not null default now()
);
create table if not exists public.enquiries (
  id           bigint generated always as identity primary key,
  school_id    uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  session      text not null check (session ~ '^20[0-9]{2}-[0-9]{2}$'),
  student_name text check (char_length(student_name) <= 80),
  father_name  text not null check (char_length(father_name) between 2 and 80),
  phone        text not null check (phone ~ '^[6-9][0-9]{9}$'),
  village      text not null check (char_length(village) between 2 and 60),
  class_id     smallint not null references public.classes(id),
  is_new       boolean not null default true,
  prev_school  text check (char_length(prev_school) <= 120),
  source       text not null default 'form' check (source in ('form', 'admin')),
  status       text not null default 'new' check (status in ('new', 'called', 'admitted', 'not_coming')),
  student_id   uuid references public.students(id) on delete set null,
  removed      boolean not null default false,
  ip_hash      text,
  created_by   text,
  created_at   timestamptz not null default now()
);
create index if not exists enquiries_school_idx on public.enquiries (school_id, session, created_at desc);
create index if not exists enquiries_phone_idx on public.enquiries (school_id, phone);
create table if not exists public.enquiry_talks (
  id         bigint generated always as identity primary key,
  school_id  uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  enquiry_id bigint not null references public.enquiries(id) on delete cascade,
  kind       text not null check (kind in ('form', 'called', 'no_answer', 'not_coming', 'whatsapp', 'admitted')),
  note       text check (char_length(note) <= 500),
  by_name    text,
  at         timestamptz not null default now()
);
create index if not exists enquiry_talks_idx on public.enquiry_talks (enquiry_id, at desc);

do $$
declare t text;
begin
  foreach t in array array['enquiry_settings', 'enquiries', 'enquiry_talks'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant select, insert, update on public.%I to tenant_fn', t);
    execute format('drop policy if exists %I on public.%I', t || '_t', t);
    execute format('create policy %I on public.%I to tenant_fn using (school_id = public.current_school_id()) with check (school_id = public.current_school_id())', t || '_t', t);
  end loop;
end $$;

-- from October parents ask for the session that starts next April
create or replace function public._enq_session()
returns text language sql stable set search_path = public as $$
  select y || '-' || lpad(((y + 1) % 100)::text, 2, '0')
    from (select extract(year from d)::int + case when extract(month from d) >= 10 then 1 else 0 end as y
            from (select (now() at time zone 'Asia/Kolkata')::date as d) a) b
$$;
create or replace function public._enq_txt(v text, n integer)
returns text language sql immutable set search_path = public as $$
  select nullif(left(btrim(regexp_replace(regexp_replace(coalesce(v, ''), '[[:cntrl:]<>]', ' ', 'g'), '\s+', ' ', 'g')), n), '')
$$;
create or replace function public._enq_phone(v text)
returns text language sql immutable set search_path = public as $$
  select case when d ~ '^[6-9][0-9]{9}$' then d end
    from (select regexp_replace(regexp_replace(coalesce(v, ''), '[^0-9]', '', 'g'), '^(0|91)([0-9]{10})$', '\2') as d) x
$$;

-- ---------------------------------------------------------------------
--  FOR PARENTS (no login)
-- ---------------------------------------------------------------------
create or replace function public.enquiry_form(p_code text)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare s record; x public.enquiry_settings;
begin
  select sc.id, sc.features, coalesce(st.school_name, sc.name) as name, st.phone into s
    from public.schools sc left join public.school_settings st on st.school_id = sc.id
   where sc.code = upper(btrim(left(coalesce(p_code, ''), 20))) and sc.status = 'active';
  if s.id is null or coalesce((s.features->>'admissions')::boolean, true) = false then return jsonb_build_object('ok', false); end if;
  select * into x from public.enquiry_settings where school_id = s.id;
  return jsonb_build_object('ok', true, 'open', coalesce(x.is_open, false), 'school', s.name, 'name_hi', x.name_hi, 'phone', coalesce(x.phone, s.phone),
    'session', public._enq_session(), 'villages', to_jsonb(coalesce(x.villages, '{}')),
    'classes', (select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name) order by c.sort_order) from public.classes c where c.sort_order >= 1));
end $$;

create or replace function public.enquiry_submit(p_code text, p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_school uuid; x public.enquiry_settings; v_name text; v_father text; v_phone text; v_village text; v_class smallint; v_prev text; v_ses text := public._enq_session();
        h jsonb; v_ip text; v_id bigint;
begin
  if p is null or jsonb_typeof(p) <> 'object' or pg_column_size(p) > 3000 then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  select sc.id into v_school from public.schools sc
   where sc.code = upper(btrim(left(coalesce(p_code, ''), 20))) and sc.status = 'active' and coalesce((sc.features->>'admissions')::boolean, true);
  if v_school is null then return jsonb_build_object('ok', false, 'why', 'bad'); end if;
  select * into x from public.enquiry_settings where school_id = v_school;
  if not coalesce(x.is_open, false) then return jsonb_build_object('ok', false, 'why', 'closed'); end if;
  -- a box that people cannot see; only a machine fills it
  if coalesce(p->>'web', '') <> '' then return jsonb_build_object('ok', true); end if;
  v_name := public._enq_txt(p->>'student', 80); v_father := public._enq_txt(p->>'father', 80); v_phone := public._enq_phone(p->>'phone');
  v_village := public._enq_txt(p->>'village', 60); v_prev := public._enq_txt(p->>'prev', 120);
  if coalesce(p->>'class', '') ~ '^[0-9]{1,3}$' then select c.id into v_class from public.classes c where c.id = (p->>'class')::smallint and c.sort_order >= 1; end if;
  if v_name is null or char_length(v_name) < 2 then return jsonb_build_object('ok', false, 'why', 'student'); end if;
  if v_father is null or char_length(v_father) < 2 then return jsonb_build_object('ok', false, 'why', 'father'); end if;
  if v_phone is null then return jsonb_build_object('ok', false, 'why', 'phone'); end if;
  if v_village is null or char_length(v_village) < 2 then return jsonb_build_object('ok', false, 'why', 'village'); end if;
  if v_class is null then return jsonb_build_object('ok', false, 'why', 'class'); end if;
  perform pg_advisory_xact_lock(hashtextextended('enq' || v_school::text, 0));
  -- the same child again: not a second enquiry
  select e.id into v_id from public.enquiries e
   where e.school_id = v_school and e.session = v_ses and e.phone = v_phone and not e.removed
     and lower(coalesce(e.student_name, '')) = lower(coalesce(v_name, '')) and e.class_id = v_class limit 1;
  if v_id is not null then
    if not exists (select 1 from public.enquiry_talks t where t.enquiry_id = v_id and t.kind = 'form' and t.at > now() - interval '12 hours') then
      insert into public.enquiry_talks (school_id, enquiry_id, kind, note, by_name) values (v_school, v_id, 'form', 'Filled the form again.', 'Form');
    end if;
    return jsonb_build_object('ok', true);
  end if;
  -- limits against false entries (many houses can share one internet address)
  begin h := nullif(current_setting('request.headers', true), '')::jsonb; exception when others then h := null; end;
  v_ip := nullif(btrim(coalesce(h->>'cf-connecting-ip', split_part(coalesce(h->>'x-forwarded-for', ''), ',', 1))), '');
  if v_ip is not null then v_ip := left(encode(sha256(convert_to(v_ip || v_school::text || (now() at time zone 'Asia/Kolkata')::date::text, 'UTF8')), 'hex'), 24); end if;
  if (select count(*) from public.enquiries e where e.school_id = v_school and e.phone = v_phone and e.created_at > now() - interval '1 day') >= 6
     or (v_ip is not null and (select count(*) from public.enquiries e where e.school_id = v_school and e.ip_hash = v_ip and e.created_at > now() - interval '1 hour') >= 25)
     or (select count(*) from public.enquiries e where e.school_id = v_school and e.source = 'form' and e.created_at > now() - interval '1 day') >= 300
  then return jsonb_build_object('ok', false, 'why', 'many'); end if;
  insert into public.enquiries (school_id, session, student_name, father_name, phone, village, class_id, is_new, prev_school, source, ip_hash)
  values (v_school, v_ses, v_name, v_father, v_phone, v_village, v_class, coalesce(p->>'new', 'yes') <> 'no', v_prev, 'form', v_ip) returning id into v_id;
  insert into public.enquiry_talks (school_id, enquiry_id, kind, note, by_name) values (v_school, v_id, 'form', 'Enquiry filled from the link.', 'Form');
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.enquiry_form(text), public.enquiry_submit(text, jsonb) from public;
grant execute on function public.enquiry_form(text), public.enquiry_submit(text, jsonb) to anon, authenticated;

-- ---------------------------------------------------------------------
--  FOR THE ADMIN
-- ---------------------------------------------------------------------
create or replace function public.enq_home(p_session text default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid; v_ses text := coalesce(nullif(p_session, ''), public._enq_session());
begin
  perform public._tw_admin(); me := public.current_school_id();
  return jsonb_build_object('session', v_ses, 'now', public._enq_session(),
    'sessions', (select jsonb_agg(z.s order by z.s desc) from (select public._enq_session() as s union select e.session from public.enquiries e where e.school_id = me and not e.removed) z),
    'code', (public.my_school()->>'code'),
    'settings', (select to_jsonb(x) - 'school_id' from public.enquiry_settings x where x.school_id = me),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'student', e.student_name, 'father', e.father_name, 'phone', e.phone, 'village', e.village,
        'class_id', e.class_id, 'class', c.name, 'is_new', e.is_new, 'prev', e.prev_school, 'source', e.source, 'status', e.status, 'student_id', e.student_id, 'at', e.created_at,
        'talk', (select jsonb_build_object('at', t.at, 'kind', t.kind, 'note', t.note, 'by', t.by_name) from public.enquiry_talks t where t.enquiry_id = e.id and t.kind <> 'form' order by t.at desc, t.id desc limit 1))
        order by e.created_at desc, e.id desc)
      from public.enquiries e join public.classes c on c.id = e.class_id where e.school_id = me and e.session = v_ses and not e.removed), '[]'::jsonb));
end $$;

create or replace function public.enq_new_count()
returns integer language plpgsql stable security definer set search_path = public as $$
begin
  perform public._tw_admin();
  return (select count(*) from public.enquiries e where e.school_id = public.current_school_id() and e.session = public._enq_session() and e.status = 'new' and not e.removed)::int;
end $$;

create or replace function public.enq_one(p_id bigint)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare e public.enquiries; me uuid;
begin
  perform public._tw_admin(); me := public.current_school_id();
  select * into e from public.enquiries where id = p_id and school_id = me and not removed;
  if e.id is null then raise exception 'Enquiry not found'; end if;
  return jsonb_build_object('id', e.id, 'student', e.student_name, 'father', e.father_name, 'phone', e.phone, 'village', e.village, 'class_id', e.class_id,
    'class', (select c.name from public.classes c where c.id = e.class_id), 'is_new', e.is_new, 'prev', e.prev_school, 'source', e.source, 'status', e.status, 'student_id', e.student_id,
    'session', e.session, 'at', e.created_at, 'by', e.created_by,
    'talks', coalesce((select jsonb_agg(jsonb_build_object('at', t.at, 'kind', t.kind, 'note', t.note, 'by', t.by_name) order by t.at desc, t.id desc) from public.enquiry_talks t where t.enquiry_id = e.id), '[]'::jsonb),
    'family', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.full_name, 'class', c.name) order by c.sort_order, s.full_name)
       from public.students s join public.classes c on c.id = s.class_id where s.school_id = me and s.is_active and right(regexp_replace(coalesce(s.parent_phone, ''), '[^0-9]', '', 'g'), 10) = e.phone), '[]'::jsonb));
end $$;

create or replace function public.enq_save(p_id bigint, p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare a public.profiles; me uuid; v_id bigint := p_id; v_father text; v_phone text; v_village text; v_class smallint;
begin
  a := public._tw_admin(); me := public.current_school_id();
  v_father := public._enq_txt(p->>'father', 80); v_phone := public._enq_phone(p->>'phone'); v_village := public._enq_txt(p->>'village', 60);
  if coalesce(p->>'class_id', '') ~ '^[0-9]{1,3}$' then select c.id into v_class from public.classes c where c.id = (p->>'class_id')::smallint; end if;
  if coalesce(char_length(public._enq_txt(p->>'student', 80)), 0) < 2 then raise exception 'Write the student''s name'; end if;
  if v_father is null or char_length(v_father) < 2 then raise exception 'Write the father''s name'; end if;
  if v_phone is null then raise exception 'Mobile number should be 10 digits'; end if;
  if v_village is null or char_length(v_village) < 2 then raise exception 'Choose the village'; end if;
  if v_class is null then raise exception 'Choose the class'; end if;
  if p_id is null then
    insert into public.enquiries (school_id, session, student_name, father_name, phone, village, class_id, is_new, prev_school, source, created_by)
    values (me, public._enq_session(), public._enq_txt(p->>'student', 80), v_father, v_phone, v_village, v_class, coalesce((p->>'is_new')::boolean, true), public._enq_txt(p->>'prev', 120), 'admin', a.full_name)
    returning id into v_id;
    insert into public.enquiry_talks (school_id, enquiry_id, kind, note, by_name) values (me, v_id, 'form', 'Enquiry written in the school.', a.full_name);
  else
    update public.enquiries set student_name = public._enq_txt(p->>'student', 80), father_name = v_father, phone = v_phone, village = v_village, class_id = v_class,
           is_new = coalesce((p->>'is_new')::boolean, is_new), prev_school = public._enq_txt(p->>'prev', 120)
     where id = p_id and school_id = me and not removed;
    if not found then raise exception 'Enquiry not found'; end if;
  end if;
  return v_id;
end $$;

-- the date, the time and the name are put here, never by the phone
create or replace function public.enq_talk(p_id bigint, p_kind text, p_note text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a public.profiles; me uuid; v text := public._enq_txt(p_note, 500); e public.enquiries;
begin
  a := public._tw_admin(); me := public.current_school_id();
  if p_kind not in ('called', 'no_answer', 'not_coming', 'whatsapp') then raise exception 'Choose what happened'; end if;
  if p_kind in ('called', 'not_coming') and v is null then raise exception 'Write what they said'; end if;
  select * into e from public.enquiries where id = p_id and school_id = me and not removed for update;
  if e.id is null then raise exception 'Enquiry not found'; end if;
  insert into public.enquiry_talks (school_id, enquiry_id, kind, note, by_name)
  values (me, p_id, p_kind, coalesce(v, case p_kind when 'no_answer' then 'Did not pick up the phone.' end), a.full_name);
  if e.status <> 'admitted' and p_kind in ('called', 'not_coming') then update public.enquiries set status = p_kind where id = p_id; end if;
  return public.enq_one(p_id);
end $$;

create or replace function public.enq_admitted(p_id bigint, p_student uuid)
returns void language plpgsql security definer set search_path = public as $$
declare a public.profiles; me uuid; s public.students;
begin
  a := public._tw_admin(); me := public.current_school_id();
  select * into s from public.students where id = p_student and school_id = me;
  if s.id is null then raise exception 'Student not found'; end if;
  update public.enquiries set status = 'admitted', student_id = s.id where id = p_id and school_id = me and not removed;
  if not found then raise exception 'Enquiry not found'; end if;
  insert into public.enquiry_talks (school_id, enquiry_id, kind, note, by_name) values (me, p_id, 'admitted', 'Admission done. Admission No. ' || coalesce(s.admission_no, '-'), a.full_name);
end $$;

-- a false entry goes out of the list and the report (it is kept in the database)
create or replace function public.enq_remove(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
begin
  perform public._tw_admin();
  update public.enquiries set removed = true where id = p_id and school_id = public.current_school_id() and student_id is null;
  if not found then raise exception 'This enquiry cannot be removed'; end if;
  perform public._audit('ENQUIRY_REMOVED', 'enquiry', p_id::text, '{}'::jsonb);
end $$;

create or replace function public.enq_settings_save(p jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare a public.profiles; me uuid; v_v text[]; v_m jsonb := '{}'::jsonb; k text; t text;
begin
  a := public._tw_admin(); me := public.current_school_id();
  insert into public.enquiry_settings (school_id, updated_by) values (me, a.full_name) on conflict (school_id) do nothing;
  if p ? 'is_open' then update public.enquiry_settings set is_open = (p->>'is_open')::boolean where school_id = me; end if;
  if p ? 'villages' then
    select coalesce(array_agg(z.v order by z.o), '{}') into v_v from (select distinct on (lower(q.v)) q.v, q.o from (select public._enq_txt(x.value, 60) as v, x.ordinality as o from jsonb_array_elements_text(p->'villages') with ordinality x) q where q.v is not null order by lower(q.v), q.o) z;
    if cardinality(v_v) > 60 then raise exception 'Too many villages'; end if;
    update public.enquiry_settings set villages = v_v where school_id = me;
  end if;
  if p ? 'name_hi' then update public.enquiry_settings set name_hi = public._enq_txt(p->>'name_hi', 120) where school_id = me; end if;
  if p ? 'phone' then
    t := nullif(btrim(coalesce(p->>'phone', '')), '');
    if t is not null and t !~ '^[0-9+ -]{6,20}$' then raise exception 'Check the phone number'; end if;
    update public.enquiry_settings set phone = t where school_id = me;
  end if;
  if p ? 'msgs' then
    foreach k in array array['thanks', 'visit', 'papers', 'share'] loop
      t := left(btrim(coalesce(p->'msgs'->>k, '')), 1500);
      if t <> '' then v_m := v_m || jsonb_build_object(k, t); end if;
    end loop;
    update public.enquiry_settings set msgs = v_m where school_id = me;
  end if;
  update public.enquiry_settings set updated_by = a.full_name, updated_at = now() where school_id = me;
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.enq_home(text)', 'public.enq_new_count()', 'public.enq_one(bigint)', 'public.enq_save(bigint, jsonb)', 'public.enq_talk(bigint, text, text)',
                           'public.enq_admitted(bigint, uuid)', 'public.enq_remove(bigint)', 'public.enq_settings_save(jsonb)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['public._enq_session()', 'public._enq_txt(text, integer)', 'public._enq_phone(text)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to tenant_fn', f);
  end loop;
end $$;

-- the first school: villages of its old form
insert into public.enquiry_settings (school_id, name_hi, villages)
select id, 'सरस्वती हाई स्कूल पिरझालर', array['Pirjhalar', 'Sohad', 'Talavali', 'Bhand Talavali', 'Doulatpur', 'Dotadi', 'Pancholi', 'Ralayta', 'Lakheshra', 'Umariya']
  from public.schools where code = 'SHS' on conflict (school_id) do nothing;
