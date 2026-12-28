-- =====================================================================
--  67  FULL ADMISSION FORM  (admin / office only)
--  One form for everything: details of the child and the parents, address,
--  previous school, government numbers, RTE yes / no, school bus with route,
--  documents submitted / pending, brothers and sisters.
--  Bus, RTE, documents and siblings go into their own existing tables, so
--  the Bus, RTE, Pending documents and Family pages show them at once.
--  New table student_more only. No existing data is changed.
--  Teachers do not see any of this.
-- =====================================================================
create table if not exists public.student_more (
  student_id         uuid primary key references public.students(id) on delete cascade,
  school_id          uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  admission_class_id smallint references public.classes(id) on delete set null,
  d                  jsonb not null default '{}'::jsonb check (jsonb_typeof(d) = 'object' and pg_column_size(d) < 16000),
  updated_by         text,
  updated_at         timestamptz not null default now()
);
create index if not exists student_more_school_idx on public.student_more (school_id);
alter table public.student_more enable row level security;
revoke all on public.student_more from anon, public;
revoke insert, update, delete on public.student_more from authenticated;
grant select on public.student_more to authenticated;
grant select, insert, update, delete on public.student_more to tenant_fn;
drop trigger if exists a0_tenant_fill on public.student_more;
create trigger a0_tenant_fill before insert on public.student_more for each row execute function public._tenant_fill();
drop trigger if exists a0_tenant_lock on public.student_more;
create trigger a0_tenant_lock before update of school_id on public.student_more for each row execute function public._tenant_lock();
drop trigger if exists a1_student_more_check on public.student_more;
create trigger a1_student_more_check before insert or update of student_id, school_id on public.student_more
  for each row execute function public._student_ids_check();
drop policy if exists student_more_office_select on public.student_more;
create policy student_more_office_select on public.student_more for select to authenticated
  using (public.is_office() and school_id = (select public.current_school_id()));
drop policy if exists tenant_fn_all on public.student_more;
create policy tenant_fn_all on public.student_more for all to tenant_fn
  using (school_id = (select public.current_school_id())) with check (school_id = (select public.current_school_id()));

-- new or old in a session: ticked by the school; without a tick the admission date tells it
create table if not exists public.student_new (
  student_id uuid not null references public.students(id) on delete cascade,
  session    text not null check (session ~ '^20[0-9]{2}-[0-9]{2}$'),
  school_id  uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  is_new     boolean not null,
  updated_by text,
  updated_at timestamptz not null default now(),
  primary key (student_id, session)
);
create index if not exists student_new_school_idx on public.student_new (school_id, session);
alter table public.student_new enable row level security;
revoke all on public.student_new from anon, public;
revoke insert, update, delete on public.student_new from authenticated;
grant select on public.student_new to authenticated;
grant select, insert, update, delete on public.student_new to tenant_fn;
drop trigger if exists a0_tenant_fill on public.student_new;
create trigger a0_tenant_fill before insert on public.student_new for each row execute function public._tenant_fill();
drop trigger if exists a0_tenant_lock on public.student_new;
create trigger a0_tenant_lock before update of school_id on public.student_new for each row execute function public._tenant_lock();
drop trigger if exists a1_student_new_check on public.student_new;
create trigger a1_student_new_check before insert or update of student_id, school_id on public.student_new
  for each row execute function public._student_ids_check();
drop policy if exists student_new_office_select on public.student_new;
create policy student_new_office_select on public.student_new for select to authenticated
  using (public.is_office() and school_id = (select public.current_school_id()));
drop policy if exists tenant_fn_all on public.student_new;
create policy tenant_fn_all on public.student_new for all to tenant_fn
  using (school_id = (select public.current_school_id())) with check (school_id = (select public.current_school_id()));

create or replace function public._stu_is_new(p_student uuid, p_session text)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select is_new from public.student_new where student_id = p_student and session = p_session),
                  (select admission_date >= make_date(left(p_session, 4)::int, 4, 1) and admission_date < make_date(left(p_session, 4)::int + 1, 4, 1)
                     from public.student_ids where student_id = p_student), false)
$$;
revoke all on function public._stu_is_new(uuid, text) from public, anon, authenticated;
grant execute on function public._stu_is_new(uuid, text) to tenant_fn;

-- only the known fields, trimmed; empty ones are left out
create or replace function public._adm_more_clean(p jsonb)
returns jsonb language plpgsql immutable set search_path = public as $$
declare k text; v text; o jsonb := '{}'::jsonb;
begin
  foreach k in array array['name_hi','religion','caste','nationality','mother_tongue','birth_place','blood_group','disability','health_note',
      'father_job','father_edu','mother_job','mother_edu','income','mother_phone','whatsapp_phone','emergency_phone','guardian_name','guardian_relation',
      'tehsil','district','pincode','prev_class','prev_result','prev_tc_no','prev_tc_date','prev_dise',
      'bpl_no','income_cert_no','domicile_no','bank_account','bank_ifsc','bank_holder'] loop
    v := nullif(btrim(coalesce(p->>k, '')), '');
    continue when v is null;
    if char_length(v) > (case when k = 'health_note' then 300 else 120 end) then raise exception 'Too long: %', replace(k, '_', ' '); end if;
    if k in ('mother_phone','whatsapp_phone','emergency_phone') and v !~ '^[0-9+ -]{6,20}$' then raise exception 'Check the %', replace(k, '_', ' '); end if;
    if k = 'pincode' and v !~ '^[1-9][0-9]{5}$' then raise exception 'Pincode should be 6 digits'; end if;
    if k = 'income' and v !~ '^[0-9]{1,9}$' then raise exception 'Income should be only digits'; end if;
    if k = 'bank_account' and v !~ '^[0-9]{6,20}$' then raise exception 'Bank account number should be only digits'; end if;
    if k = 'bank_ifsc' then v := upper(v); if v !~ '^[A-Z]{4}0[A-Z0-9]{6}$' then raise exception 'Check the IFSC code'; end if; end if;
    if k = 'prev_tc_date' then perform v::date; end if;
    o := o || jsonb_build_object(k, v);
  end loop;
  return o;
end $$;
revoke all on function public._adm_more_clean(jsonb) from public, anon, authenticated;
grant execute on function public._adm_more_clean(jsonb) to tenant_fn;

-- the full row (masked rows stay as they were)
create or replace function public._adm_row(p_student uuid, p_full boolean)
returns jsonb language sql stable set search_path = public as $$
  select to_jsonb(s) - 'school_id' - 'created_by' || jsonb_build_object('class_name', k.name, 'class_sort', k.sort_order)
    || case when p_full then coalesce(to_jsonb(x) - 'school_id' - 'student_id', '{}'::jsonb)
              || jsonb_build_object('more', coalesce(m.d, '{}'::jsonb), 'admission_class_id', m.admission_class_id,
                   'admission_class', (select name from public.classes where id = m.admission_class_id))
       else jsonb_build_object('apaar_id', x.apaar_id, 'pen', x.pen, 'sssm_id', x.sssm_id, 'family_id', x.family_id,
              'aadhaar_last4', right(x.aadhaar, 4), 'category', x.category, 'prev_school', x.prev_school, 'admission_date', x.admission_date, 'admitted', x.admitted,
              'has_ids', x.student_id is not null) end
    from public.students s join public.classes k on k.id = s.class_id
    left join public.student_ids x on x.student_id = s.id
    left join public.student_more m on m.student_id = s.id
   where s.id = p_student
$$;

-- lists for the form: next number, bus routes, which village goes on which route, documents
create or replace function public.admission_form_setup()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.current_school_id();
begin
  perform public._adm_office();
  return public.admission_setup() || jsonb_build_object(
    'full', true,
    'routes', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'name', r.name, 'bus_no', r.bus_no,
        'kids', (select count(*) from public.bus_students b join public.students s on s.id = b.student_id where b.route_id = r.id and s.is_active)) order by r.sort, r.name)
      from public.bus_routes r where r.school_id = me and r.is_active), '[]'::jsonb),
    'route_by_place', coalesce((select jsonb_agg(to_jsonb(q)) from (
        select distinct on (place) place, route_id, n, total from (
          select lower(btrim(s.address)) as place, b.route_id, count(*) as n, sum(count(*)) over (partition by lower(btrim(s.address))) as total
            from public.bus_students b join public.students s on s.id = b.student_id join public.bus_routes r on r.id = b.route_id and r.is_active
           where s.school_id = me and s.is_active and btrim(coalesce(s.address, '')) <> '' group by 1, 2) z
        order by place, n desc, route_id) q), '[]'::jsonb),
    'places', coalesce((select jsonb_agg(a order by n desc, a) from (select btrim(address) as a, count(*) as n from public.students
        where school_id = me and is_active and btrim(coalesce(address, '')) <> '' group by 1 order by 2 desc limit 150) p), '[]'::jsonb),
    'documents', coalesce((select jsonb_agg(jsonb_build_object('name', name, 'name_hi', name_hi) order by sort_order, name)
        from public.document_types where school_id = me and is_active), '[]'::jsonb));
end $$;

-- everything of one child for the form
create or replace function public.admission_get(p_student uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.current_school_id();
begin
  perform public._adm_office();
  if not exists (select 1 from public.students where id = p_student and school_id = me) then raise exception 'Student not found'; end if;
  return public._adm_row(p_student, true) || jsonb_build_object(
    'bus', (select jsonb_build_object('route_id', b.route_id, 'route', r.name, 'bus_no', r.bus_no, 'stop', b.stop)
              from public.bus_students b join public.bus_routes r on r.id = b.route_id where b.student_id = p_student),
    'rte', (select jsonb_build_object('start_session', t.start_session, 'app_no', t.app_no, 'doc_type', t.doc_type, 'doc_no', t.doc_no, 'end_session', t.end_session)
              from public.rte_students t where t.student_id = p_student and t.school_id = me limit 1),
    'docs', coalesce((select jsonb_agg(jsonb_build_object('name', doc_name, 'status', status) order by id) from public.student_documents where student_id = p_student), '[]'::jsonb),
    'siblings', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'full_name', s.full_name, 'admission_no', s.admission_no, 'class_name', c.name, 'section', s.section) order by c.sort_order desc, s.full_name)
        from public.student_siblings g join public.student_siblings h on h.family_no = g.family_no and h.school_id = g.school_id and h.student_id <> g.student_id
        join public.students s on s.id = h.student_id join public.classes c on c.id = s.class_id where g.student_id = p_student and g.school_id = me and s.is_active), '[]'::jsonb));
end $$;

-- p_student null = new admission; with p.old = true the child already studies here (a school that starts with the
-- app): not counted as a new admission, the admission date may stay empty. p = the fields of admission_create + more, bus {want, route_id, stop},
-- rte {want, app_no, doc_type, doc_no}, docs [{name, status}], siblings [student ids]
create or replace function public.admission_save(p_student uuid, p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.profiles; me uuid := public.current_school_id(); v_id uuid := p_student; v_new boolean := p_student is null;
        v_isold boolean := p_student is null and coalesce((p->>'old')::boolean, false); v_sess text; v_rcls smallint;
        x jsonb; v_route smallint; v_old smallint; v_name text; v_date date; v_adm smallint; v_oldstop text; v_stop text;
begin
  v := public._adm_office();
  if v_new then
    v_id := (public.admission_create(p)->>'id')::uuid;
    v_adm := (p->>'class_id')::smallint;
    if v_isold then
      if nullif(p->>'admission_date', '')::date > (now() at time zone 'Asia/Kolkata')::date then raise exception 'The admission date is after today'; end if;
      update public.student_ids set admitted = false, admission_date = nullif(p->>'admission_date', '')::date where student_id = v_id;
      v_adm := nullif(p->>'admission_class_id', '')::smallint;
      if v_adm is not null and not exists (select 1 from public.classes where id = v_adm and school_id = me) then raise exception 'Choose the admission class'; end if;
    end if;
  else
    if not exists (select 1 from public.students where id = v_id and school_id = me) then raise exception 'Student not found'; end if;
    if char_length(btrim(coalesce(p->>'full_name', ''))) < 2 then raise exception 'Write the student''s name'; end if;
    if not exists (select 1 from public.classes where id = nullif(p->>'class_id', '')::int and school_id = me) then raise exception 'Choose the class'; end if;
    update public.students set full_name = btrim(p->>'full_name'), class_id = (p->>'class_id')::int, section = nullif(upper(btrim(p->>'section')), ''),
           father_name = nullif(btrim(p->>'father_name'), ''), mother_name = nullif(btrim(p->>'mother_name'), ''), parent_phone = nullif(btrim(p->>'parent_phone'), ''),
           address = nullif(btrim(p->>'address'), ''), medium = coalesce(nullif(p->>'medium', ''), medium),
           date_of_birth = nullif(p->>'date_of_birth', '')::date, gender = nullif(p->>'gender', '') where id = v_id;
    perform public._student_ids_write(v_id, p, false, v.full_name);
    v_adm := nullif(p->>'admission_class_id', '')::smallint;
    if v_adm is not null and not exists (select 1 from public.classes where id = v_adm and school_id = me) then raise exception 'Choose the admission class'; end if;
  end if;
  select full_name into v_name from public.students where id = v_id;
  v_date := coalesce((select admission_date from public.student_ids where student_id = v_id), (now() at time zone 'Asia/Kolkata')::date);

  if v_new then   -- the choice on the form counts, also when the date says something else
    insert into public.student_new (student_id, session, is_new, updated_by)
    values (v_id, public.academic_session_for(case when v_isold then now() else v_date::timestamp at time zone 'Asia/Kolkata' end), not v_isold, v.full_name)
    on conflict (student_id, session) do update set is_new = excluded.is_new, updated_by = excluded.updated_by, updated_at = now();
  end if;
  if p ? 'more' or (v_new and v_adm is not null) then
    insert into public.student_more (student_id, admission_class_id, d, updated_by) values (v_id, v_adm, public._adm_more_clean(coalesce(p->'more', '{}'::jsonb)), v.full_name)
    on conflict (student_id) do update set d = excluded.d, admission_class_id = excluded.admission_class_id, updated_by = excluded.updated_by, updated_at = now();
  end if;

  -- school bus: the child is on the route at once (later only the admin changes it, as before)
  if p ? 'bus' then
    x := p->'bus'; v_route := case when (x->>'want')::boolean then nullif(x->>'route_id', '')::smallint end;
    if (x->>'want')::boolean and v_route is null then raise exception 'Choose the bus route'; end if;
    v_stop := nullif(btrim(coalesce(x->>'stop', '')), '');
    if char_length(coalesce(v_stop, '')) > 60 then raise exception 'The bus stop is too long'; end if;
    select route_id, stop into v_old, v_oldstop from public.bus_students where student_id = v_id;
    if v_route is distinct from v_old or (v_route is not null and v_stop is distinct from v_oldstop) then
      if not v_new and v.role <> 'admin' then raise exception 'Only the admin can change the bus of a student' using errcode = '42501'; end if;
      if v_route is null then delete from public.bus_students where student_id = v_id;
      else
        if not exists (select 1 from public.bus_routes where id = v_route and school_id = me and (is_active or id = v_old)) then raise exception 'Choose the bus route'; end if;
        insert into public.bus_students (student_id, route_id, stop, added_by) values (v_id, v_route, v_stop, v.full_name)
        on conflict (student_id) do update set route_id = excluded.route_id, stop = excluded.stop;
      end if;
    end if;
  end if;

  -- RTE: adds the child to the RTE list; an RTE record is changed or removed only on the RTE page
  x := p->'rte';
  if coalesce((x->>'want')::boolean, false) and not exists (select 1 from public.rte_students where student_id = v_id and school_id = me) then
    if not v_new and v.role <> 'admin' then raise exception 'Only the admin can add a student to the RTE list' using errcode = '42501'; end if;
    v_sess := public.academic_session_for(v_date::timestamp at time zone 'Asia/Kolkata'); v_rcls := coalesce(v_adm, (p->>'class_id')::smallint);
    if v_isold then   -- an old RTE child: the year and class of the RTE admission are asked
      v_sess := coalesce(x->>'start_session', ''); v_rcls := nullif(x->>'start_class_id', '')::smallint;
      if v_sess !~ '^20[0-9]{2}-[0-9]{2}$' or v_sess > public.academic_session_for(now()) then raise exception 'Choose the year of RTE admission'; end if;
      if v_rcls is null or not exists (select 1 from public.classes where id = v_rcls and school_id = me) then raise exception 'Choose the class of RTE admission'; end if;
    end if;
    insert into public.rte_students (student_id, start_session, start_class_id, app_no, doc_type, doc_no, created_by, updated_by)
    values (v_id, v_sess, v_rcls,
            nullif(btrim(x->>'app_no'), ''), nullif(btrim(x->>'doc_type'), ''), nullif(btrim(x->>'doc_no'), ''), v.full_name, v.full_name);
    perform public._audit('RTE_SAVED', 'rte', v_name, jsonb_build_object('from', 'admission form'));
  end if;

  if jsonb_typeof(p->'docs') = 'array' then
    if jsonb_array_length(p->'docs') > 40 then raise exception 'Too many documents'; end if;
    for x in select * from jsonb_array_elements(p->'docs') loop
      continue when btrim(coalesce(x->>'name', '')) = '' or char_length(x->>'name') > 80 or coalesce(x->>'status', '') not in ('pending', 'received');
      insert into public.student_documents as t (student_id, doc_name, status, added_by, received_by, received_at)
      values (v_id, btrim(x->>'name'), x->>'status', v.full_name, case when x->>'status' = 'received' then v.full_name end, case when x->>'status' = 'received' then now() end)
      on conflict (student_id, doc_name) do update set status = excluded.status, received_by = excluded.received_by, received_at = excluded.received_at, updated_at = now()
        where t.status <> excluded.status;
    end loop;
  end if;

  if jsonb_typeof(p->'siblings') = 'array' then
    if jsonb_array_length(p->'siblings') > 10 then raise exception 'Too many brothers and sisters'; end if;
    for x in select * from jsonb_array_elements(p->'siblings') loop perform public.siblings_link((x#>>'{}')::uuid, v_id); end loop;
  end if;
  if not v_new then perform public._audit('STUDENT_UPDATED', 'student', p->>'admission_no', jsonb_build_object('from', 'admission form')); end if;
  return public.admission_get(v_id);
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.admission_form_setup()', 'public.admission_get(uuid)', 'public.admission_save(uuid, jsonb)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
alter function public._adm_more_clean(jsonb) owner to tenant_fn;
alter function public._adm_row(uuid, boolean) owner to tenant_fn;
