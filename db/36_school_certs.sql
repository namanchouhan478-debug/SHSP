-- =====================================================================
--  36  TC, CHARACTER CERTIFICATE, BONAFIDE CERTIFICATE  (admin / office)
--  * Transfer certificate (school leaving certificate) with TC number,
--    filled from the student record, admission IDs (34), last final result
--    and fees; a TC can mark the student as left
--  * Character certificate and Bonafide (studying) certificate
--  * Hindi or English; register; reprint keeps the number; only the admin
--    can cancel (and then may bring the student back to the class list)
--  Teachers do not use any of this (their app does not change).
-- =====================================================================

create table if not exists public.school_certs (
  id              bigserial primary key,
  school_id       uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  student_id      uuid not null references public.students(id) on delete restrict,
  kind            text not null check (kind in ('tc', 'character', 'bonafide')),
  cert_no         text not null,
  issue_date      date not null default ((now() at time zone 'Asia/Kolkata')::date),
  lang            text not null default 'en' check (lang in ('en', 'hi')),
  data            jsonb not null default '{}'::jsonb check (jsonb_typeof(data) = 'object' and length(data::text) <= 20000),
  marked_left     boolean not null default false,
  created_by      text,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  print_count     integer not null default 0,
  last_printed_at timestamptz,
  cancelled       boolean not null default false,
  cancelled_by    text,
  cancel_reason   text,
  constraint school_certs_no_key unique (school_id, cert_no)
);
create unique index if not exists school_certs_one_tc on public.school_certs (student_id) where kind = 'tc' and not cancelled;
create index if not exists school_certs_student_idx on public.school_certs (student_id);

create table if not exists public.school_cert_seq (
  school_id uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  kind      text not null,
  session   text not null,
  next_no   integer not null default 1,
  primary key (school_id, kind, session)
);

create or replace function public._school_cert_check()
returns trigger language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  select school_id into v from public.students where id = new.student_id;
  if v is null or v <> new.school_id then
    raise exception 'This record belongs to another school' using errcode = '42501';
  end if;
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array['school_certs','school_cert_seq'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke insert, update, delete on public.%I from authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to tenant_fn', t);
    execute format('drop trigger if exists a0_tenant_fill on public.%I', t);
    execute format('create trigger a0_tenant_fill before insert on public.%I for each row execute function public._tenant_fill()', t);
    execute format('drop trigger if exists a0_tenant_lock on public.%I', t);
    execute format('create trigger a0_tenant_lock before update of school_id on public.%I for each row execute function public._tenant_lock()', t);
    execute format('drop policy if exists scert_office_select on public.%I', t);
    execute format('create policy scert_office_select on public.%I for select to authenticated
                      using (public.is_office() and school_id = (select public.current_school_id()))', t);
    execute format('drop policy if exists tenant_fn_all on public.%I', t);
    execute format('create policy tenant_fn_all on public.%I for all to tenant_fn
                      using (school_id = (select public.current_school_id()))
                      with check (school_id = (select public.current_school_id()))', t);
  end loop;
end $$;
drop trigger if exists a1_school_cert_check on public.school_certs;
create trigger a1_school_cert_check before insert or update of student_id, school_id on public.school_certs
  for each row execute function public._school_cert_check();
grant usage, select on all sequences in schema public to tenant_fn;

-- ---------------------------------------------------------------------
create or replace function public._scert_office()
returns public.profiles language plpgsql stable security definer set search_path = public as $$
declare v public.profiles;
begin
  select * into v from public.profiles where id = auth.uid() and is_active;
  if v.id is null or public.current_school_id() is null or public.my_role() not in ('admin', 'office_staff') then
    raise exception 'TC and certificates are only for admin / office' using errcode = '42501';
  end if;
  return v;
end $$;
revoke all on function public._scert_office() from public, anon, authenticated;
grant execute on function public._scert_office() to tenant_fn;

create or replace function public._scert_number(p_kind text, p_date date)
returns text language plpgsql security definer set search_path = public as $$
declare v_no int; v_pre text; v_s text := public.academic_session_for(p_date::timestamptz + interval '12 hours');
begin
  insert into public.school_cert_seq (school_id, kind, session) values (public.current_school_id(), p_kind, v_s)
  on conflict (school_id, kind, session) do nothing;
  update public.school_cert_seq set next_no = next_no + 1
   where school_id = public.current_school_id() and kind = p_kind and session = v_s returning next_no - 1 into v_no;
  select coalesce(nullif(complaint_prefix, ''), 'SHS') into v_pre from public.school_settings order by id limit 1;
  return format('%s/%s/%s/%s', v_pre, case p_kind when 'tc' then 'TC' when 'character' then 'CC' else 'BC' end, v_s, lpad(v_no::text, 3, '0'));
end $$;
revoke all on function public._scert_number(text, date) from public, anon, authenticated;
grant execute on function public._scert_number(text, date) to tenant_fn;

create or replace function public._scert_rows(p_ids bigint[], p_student uuid)
returns jsonb language sql stable set search_path = public as $$
  select coalesce(jsonb_agg(to_jsonb(c) - 'school_id' || jsonb_build_object('full_name', s.full_name, 'admission_no', s.admission_no,
            'class_name', k.name, 'section', s.section, 'is_active', s.is_active)
           order by c.issue_date desc, c.id desc), '[]'::jsonb)
    from public.school_certs c join public.students s on s.id = c.student_id join public.classes k on k.id = s.class_id
   where (p_ids is null or c.id = any (p_ids)) and (p_student is null or c.student_id = p_student)
$$;
revoke all on function public._scert_rows(bigint[], uuid) from public, anon, authenticated;
grant execute on function public._scert_rows(bigint[], uuid) to tenant_fn;

-- ---------------------------------------------------------------------
create or replace function public.scert_setup()
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public._scert_office();
  return jsonb_build_object(
    'session', public.academic_session_for(now()),
    'sign', (select jsonb_build_object('sign_name', x.sign_name, 'sign_data', x.sign_data, 'seal_data', x.seal_data)
               from public.cert_settings x where x.school_id = public.current_school_id()));
end $$;

-- students by name / admission no. — also those who have left (for a TC after passing out)
create or replace function public.scert_search(p_q text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_q text := btrim(coalesce(p_q, ''));
begin
  perform public._scert_office();
  if char_length(v_q) < 1 then return '[]'::jsonb; end if;
  return coalesce((select jsonb_agg(x) from (
      select jsonb_build_object('id', s.id, 'full_name', s.full_name, 'admission_no', s.admission_no, 'father_name', s.father_name,
               'class_name', k.name, 'section', s.section, 'is_active', s.is_active) as x
        from public.students s join public.classes k on k.id = s.class_id
       where s.full_name ilike '%' || v_q || '%' or s.admission_no ilike v_q || '%' or s.father_name ilike '%' || v_q || '%'
       order by s.is_active desc, (s.admission_no = upper(v_q)) desc, s.full_name limit 15) q), '[]');
end $$;

-- everything needed to fill a TC / certificate for one student
create or replace function public.scert_prefill(p_student uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare st public.students; v_exam public.result_exams; v_row jsonb; v_fee jsonb; v_cls smallint; v_s text := public.academic_session_for(now());
begin
  perform public._scert_office();
  select * into st from public.students where id = p_student;
  if st.id is null then raise exception 'Student not found'; end if;
  -- the latest final exam the student has a result in
  for v_exam in select * from public.result_exams where is_final order by session desc loop
    v_cls := public._stu_class(p_student, v_exam.session);
    select x into v_row from jsonb_array_elements(coalesce(public._result_calc(v_exam.id, v_cls, p_student), '[]'::jsonb)) x limit 1;
    exit when v_row is not null and coalesce(v_row->>'result', 'incomplete') <> 'incomplete';
    v_row := null;
  end loop;
  begin
    v_fee := public._fee_calc(p_student, v_s, (now() at time zone 'Asia/Kolkata')::date);
  exception when others then v_fee := null;
  end;
  return jsonb_build_object(
    'student', to_jsonb(st) - 'school_id' - 'created_by' || jsonb_build_object('class_name', (select name from public.classes where id = st.class_id)),
    'ids', (select to_jsonb(x) - 'school_id' - 'student_id' from public.student_ids x where x.student_id = p_student),
    'last_result', case when v_row is null then null else jsonb_build_object('session', v_exam.session, 'exam', v_exam.name,
                     'class_name', v_row->>'class_name', 'section', v_row->>'section', 'result', v_row->>'result', 'percent', v_row->'percent',
                     'division', v_row->'division') end,
    'history', coalesce((select jsonb_agg(jsonb_build_object('session', h.session, 'class_name', k.name, 'section', h.section, 'outcome', h.outcome,
                     'to_class', (select name from public.classes where id = h.to_class_id)) order by h.session)
                   from public.student_sessions h join public.classes k on k.id = h.class_id where h.student_id = p_student), '[]'),
    'fees', case when v_fee is null then null else jsonb_build_object('session', v_s, 'balance_now', v_fee->'balance_now', 'balance_year', v_fee->'balance_year', 'paid', v_fee->'paid') end,
    'certs', public._scert_rows(null, p_student));
end $$;

-- p: {id?, student_id, kind, issue_date, lang, data, mark_left}
create or replace function public.scert_save(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_id bigint := nullif(p->>'id', '')::bigint; v_kind text := p->>'kind'; v_sid uuid := (p->>'student_id')::uuid;
        v_date date := coalesce(nullif(p->>'issue_date', '')::date, (now() at time zone 'Asia/Kolkata')::date);
        v_lang text := coalesce(nullif(p->>'lang', ''), 'en'); v_data jsonb := coalesce(p->'data', '{}'::jsonb);
        v_left boolean := coalesce((p->>'mark_left')::boolean, false); v_marked boolean := false;
begin
  v_me := public._scert_office();
  if v_kind not in ('tc', 'character', 'bonafide') then raise exception 'Choose the certificate'; end if;
  if v_lang not in ('en', 'hi') then raise exception 'Choose Hindi or English'; end if;
  if jsonb_typeof(v_data) <> 'object' or length(v_data::text) > 20000 then raise exception 'The certificate is too long'; end if;
  if v_id is null then
    if not exists (select 1 from public.students where id = v_sid) then raise exception 'Student not found'; end if;
    if v_kind = 'tc' and exists (select 1 from public.school_certs where student_id = v_sid and kind = 'tc' and not cancelled) then
      raise exception 'A TC is already issued to this student. Print it again from the register, or ask the admin to cancel it.';
    end if;
    if v_kind = 'tc' and v_left and exists (select 1 from public.students where id = v_sid and is_active) then
      update public.students set is_active = false, updated_at = now() where id = v_sid;
      v_marked := true;
    end if;
    insert into public.school_certs (student_id, kind, cert_no, issue_date, lang, data, marked_left, created_by)
    values (v_sid, v_kind, public._scert_number(v_kind, v_date), v_date, v_lang, v_data, v_marked, v_me.full_name)
    returning id into v_id;
    perform public._audit('CERT_ISSUED', 'student', (select admission_no from public.students where id = v_sid), jsonb_build_object('kind', v_kind));
  else
    update public.school_certs set issue_date = v_date, lang = v_lang, data = v_data, updated_at = now()
     where id = v_id and not cancelled;
    if not found then raise exception 'Certificate not found or cancelled'; end if;
  end if;
  return public._scert_rows(array[v_id], null)->0;
end $$;

create or replace function public.scert_print(p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public._scert_office();
  update public.school_certs set print_count = print_count + 1, last_printed_at = now() where id = p_id and not cancelled;
  if not found then raise exception 'Certificate not found or cancelled'; end if;
  return public._scert_rows(array[p_id], null)->0;
end $$;

create or replace function public.scert_list(p_session text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session); v_from date; v_to date;
begin
  perform public._scert_office();
  v_from := make_date(left(v_s, 4)::int, 4, 1); v_to := (v_from + interval '1 year')::date;
  return coalesce((select jsonb_agg(x order by (x->>'issue_date') desc, (x->>'id')::bigint desc)
    from jsonb_array_elements(public._scert_rows(null, null)) x
   where (x->>'issue_date')::date >= v_from and (x->>'issue_date')::date < v_to), '[]');
end $$;

-- admin only; p_back: bring the student back to the class list (if this TC had marked him / her as left)
create or replace function public.scert_cancel(p_id bigint, p_reason text, p_back boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; c public.school_certs;
begin
  v_me := public._scert_office();
  if public.my_role() <> 'admin' then raise exception 'Only the admin can cancel a TC / certificate' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Write the reason'; end if;
  update public.school_certs set cancelled = true, cancelled_by = v_me.full_name, cancel_reason = left(btrim(p_reason), 200)
   where id = p_id and not cancelled returning * into c;
  if c.id is null then raise exception 'Not found or already cancelled'; end if;
  if coalesce(p_back, false) and c.marked_left then
    update public.students set is_active = true, updated_at = now() where id = c.student_id;
  end if;
  perform public._audit('CERT_CANCELLED', 'student', c.cert_no, jsonb_build_object('reason', p_reason));
  return jsonb_build_object('ok', true);
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.scert_setup()', 'public.scert_search(text)', 'public.scert_prefill(uuid)', 'public.scert_save(jsonb)',
                           'public.scert_print(bigint)', 'public.scert_list(text)', 'public.scert_cancel(bigint, text, boolean)']
  loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
alter function public._scert_number(text, date) owner to tenant_fn;
alter function public._scert_rows(bigint[], uuid) owner to tenant_fn;
