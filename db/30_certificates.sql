-- =====================================================================
--  30  CERTIFICATES  (admin / office only)
--  Certificates for students for games, sports day, cultural programmes,
--  competitions (1st / 2nd / 3rd / participation / special award) and
--  class toppers from the result.
--  * an "event" (e.g. Annual Sports Day 2026) with its date, design and
--    optional own sentence; students added one by one or many at once
--  * every certificate gets a serial number (e.g. SHS/CERT/2026-27/0001),
--    print count, cancel (admin), WhatsApp congratulations to parents
--  * principal's signature and school seal pictures are kept in the
--    database (office only), not in a public bucket
--  Teachers do not use any of this (their app does not change).
-- =====================================================================

create table if not exists public.cert_settings (
  school_id  uuid primary key default public.current_school_id() references public.schools(id) on delete cascade,
  next_no    integer not null default 1,
  sign_name  text check (sign_name is null or char_length(sign_name) <= 80),
  sign_data  text check (sign_data is null or (sign_data ~ '^data:image/(png|jpeg|webp);base64,' and length(sign_data) <= 400000)),
  seal_data  text check (seal_data is null or (seal_data ~ '^data:image/(png|jpeg|webp);base64,' and length(seal_data) <= 400000)),
  updated_at timestamptz not null default now(),
  updated_by text
);

create table if not exists public.cert_events (
  id          serial primary key,
  school_id   uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  session     text not null check (session ~ '^[0-9]{4}-[0-9]{2}$'),
  name        text not null check (char_length(btrim(name)) between 2 and 100),
  kind        text not null default 'sports' check (kind in ('sports', 'cultural', 'academic', 'other')),
  event_date  date,
  venue       text check (venue is null or char_length(venue) <= 100),
  design      text not null default 'elegant' check (design in ('diagonal', 'waves', 'luxe', 'vintage', 'blueborder', 'ribbon', 'elegant', 'gold', 'sports', 'cultural', 'national', 'kids', 'merit', 'participation', 'simple')),
  line_hi     text check (line_hi is null or char_length(line_hi) <= 400),
  line_en     text check (line_en is null or char_length(line_en) <= 400),
  created_by  text,
  created_at  timestamptz not null default now()
);
create index if not exists cert_events_school_idx on public.cert_events (school_id, session);

create table if not exists public.certificates (
  id                 bigserial primary key,
  school_id          uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  event_id           integer not null references public.cert_events(id) on delete restrict,
  student_id         uuid not null references public.students(id) on delete restrict,
  serial_no          text not null,
  position           text not null default 'participation' check (position in ('first', 'second', 'third', 'participation', 'special')),
  title              text check (title is null or char_length(title) <= 60),
  item               text check (item is null or char_length(item) <= 80),
  issued_by          text,
  issued_at          timestamptz not null default now(),
  print_count        integer not null default 0,
  last_printed_at    timestamptz,
  cancelled          boolean not null default false,
  cancelled_by       text,
  cancel_reason      text,
  parent_notified_at timestamptz,
  parent_notified_by text,
  constraint certificates_serial_key unique (school_id, serial_no),
  constraint certificates_special_check check (position <> 'special' or char_length(btrim(coalesce(title, ''))) > 0)
);
create unique index if not exists certificates_one_key on public.certificates (event_id, student_id, coalesce(item, '')) where not cancelled;
create index if not exists certificates_event_idx on public.certificates (event_id);
create index if not exists certificates_student_idx on public.certificates (student_id);

-- ---------------------------------------------------------------------
--  school_id is always taken from the parent record (see 27 – 29)
-- ---------------------------------------------------------------------
create or replace function public._tenant_fill()
returns trigger language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  case tg_table_name
    when 'complaints', 'monthly_progress', 'monthly_summary', 'attendance_marks', 'attendance_alerts',
         'student_documents', 'ai_summaries', 'bus_students', 'bus_attendance_marks',
         'fee_concessions', 'fee_payments', 'fee_followups', 'result_marks', 'result_students', 'certificates', 'student_sessions' then
      select school_id into v from public.students where id = new.student_id;
    when 'wa_messages' then
      if new.student_id is not null then select school_id into v from public.students where id = new.student_id; end if;
    when 'complaint_status_history', 'admin_remarks' then
      select school_id into v from public.complaints where id = new.complaint_id;
    when 'attendance_days', 'teaching_assignments', 'fee_structure', 'result_subjects', 'result_locks', 'exam_timetable' then
      select school_id into v from public.classes where id = new.class_id;
    when 'bus_attendance_days' then
      select school_id into v from public.bus_routes where id = new.route_id;
    when 'teachers' then
      select school_id into v from public.profiles where id = new.id;
    else
      v := null;
  end case;
  if v is not null then
    if new.school_id is not null and new.school_id <> v then
      raise exception 'This record belongs to another school' using errcode = '42501';
    end if;
    new.school_id := v;
  else
    new.school_id := coalesce(new.school_id, public.current_school_id());
  end if;
  if new.school_id is null and tg_table_name <> 'audit_logs' then
    raise exception 'Please log in again (school not found)' using errcode = '42501';
  end if;
  return new;
end $$;

create or replace function public._cert_event_check()
returns trigger language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  select school_id into v from public.cert_events where id = new.event_id;
  if v is null or v <> new.school_id then
    raise exception 'This record belongs to another school' using errcode = '42501';
  end if;
  return new;
end $$;

do $$
declare t text;
begin
  foreach t in array array['cert_settings','cert_events','certificates'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon', t);
    execute format('revoke insert, update, delete on public.%I from authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to tenant_fn', t);
    execute format('drop trigger if exists a0_tenant_fill on public.%I', t);
    execute format('create trigger a0_tenant_fill before insert on public.%I for each row execute function public._tenant_fill()', t);
    execute format('drop trigger if exists a0_tenant_lock on public.%I', t);
    execute format('create trigger a0_tenant_lock before update of school_id on public.%I for each row execute function public._tenant_lock()', t);
    execute format('drop policy if exists cert_office_select on public.%I', t);
    execute format('create policy cert_office_select on public.%I for select to authenticated
                      using (public.is_office() and school_id = (select public.current_school_id()))', t);
    execute format('drop policy if exists tenant_fn_all on public.%I', t);
    execute format('create policy tenant_fn_all on public.%I for all to tenant_fn
                      using (school_id = (select public.current_school_id()))
                      with check (school_id = (select public.current_school_id()))', t);
  end loop;
end $$;
drop trigger if exists a1_event_check on public.certificates;
create trigger a1_event_check before insert or update of event_id on public.certificates
  for each row execute function public._cert_event_check();
grant usage, select on all sequences in schema public to tenant_fn;

-- ---------------------------------------------------------------------
--  helpers
-- ---------------------------------------------------------------------
create or replace function public._cert_office()
returns public.profiles language plpgsql stable security definer set search_path = public as $$
declare v public.profiles;
begin
  select * into v from public.profiles where id = auth.uid() and is_active;
  if v.id is null or public.current_school_id() is null or public.my_role() not in ('admin', 'office_staff') then
    raise exception 'Certificates are only for admin / office' using errcode = '42501';
  end if;
  return v;
end $$;
revoke all on function public._cert_office() from public, anon, authenticated;
grant execute on function public._cert_office() to tenant_fn;

-- the certificates of one event (or the given ids) with the student details for printing
create or replace function public._cert_rows(p_event integer, p_ids bigint[] default null)
returns jsonb language sql stable set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', c.id, 'event_id', c.event_id, 'serial_no', c.serial_no, 'position', c.position, 'title', c.title, 'item', c.item,
      'issued_by', c.issued_by, 'issued_at', c.issued_at, 'print_count', c.print_count, 'last_printed_at', c.last_printed_at,
      'cancelled', c.cancelled, 'cancel_reason', c.cancel_reason, 'parent_notified_at', c.parent_notified_at,
      'student_id', s.id, 'full_name', s.full_name, 'admission_no', s.admission_no, 'father_name', s.father_name,
      'mother_name', s.mother_name, 'gender', s.gender, 'section', s.section, 'class_name', k.name, 'class_sort', k.sort_order,
      'parent_phone', s.parent_phone, 'photo_path', s.photo_path, 'photo_at', s.photo_at)
      order by c.cancelled, case c.position when 'first' then 1 when 'second' then 2 when 'third' then 3 when 'special' then 4 else 5 end,
               coalesce(c.item, ''), k.sort_order, s.full_name), '[]'::jsonb)
    from public.certificates c join public.students s on s.id = c.student_id join public.classes k on k.id = s.class_id
   where (p_event is null or c.event_id = p_event) and (p_ids is null or c.id = any (p_ids))
$$;
revoke all on function public._cert_rows(integer, bigint[]) from public, anon, authenticated;
grant execute on function public._cert_rows(integer, bigint[]) to tenant_fn;

-- next serial number(s): <prefix>/CERT/<session>/0001
create or replace function public._cert_serial(p_session text)
returns text language plpgsql security definer set search_path = public as $$
declare v_no int; v_pre text;
begin
  insert into public.cert_settings (school_id) values (public.current_school_id()) on conflict (school_id) do nothing;
  update public.cert_settings set next_no = next_no + 1 where school_id = public.current_school_id() returning next_no - 1 into v_no;
  select coalesce(nullif(complaint_prefix, ''), 'SHS') into v_pre from public.school_settings order by id limit 1;
  return format('%s/CERT/%s/%s', v_pre, p_session, lpad(v_no::text, 4, '0'));
end $$;
revoke all on function public._cert_serial(text) from public, anon, authenticated;
grant execute on function public._cert_serial(text) to tenant_fn;

-- ---------------------------------------------------------------------
--  settings, events
-- ---------------------------------------------------------------------
create or replace function public.certs_setup(p_session text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session);
begin
  perform public._cert_office();
  insert into public.cert_settings (school_id) values (public.current_school_id()) on conflict (school_id) do nothing;
  return jsonb_build_object(
    'session', v_s,
    'settings', (select jsonb_build_object('sign_name', x.sign_name, 'sign_data', x.sign_data, 'seal_data', x.seal_data, 'next_no', x.next_no)
                   from public.cert_settings x where x.school_id = public.current_school_id()),
    'events', coalesce((select jsonb_agg(to_jsonb(e) - 'school_id' || jsonb_build_object(
                    'count', (select count(*) from public.certificates c where c.event_id = e.id and not c.cancelled),
                    'printed', (select count(*) from public.certificates c where c.event_id = e.id and not c.cancelled and c.print_count > 0))
                  order by e.event_date desc nulls first, e.id desc)
                 from public.cert_events e where e.session = v_s), '[]'));
end $$;

create or replace function public.certs_save_settings(p_sign_name text, p_sign_data text, p_seal_data text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles;
begin
  v_me := public._cert_office();
  if public.my_role() <> 'admin' then raise exception 'Only the admin can change the signature / seal' using errcode = '42501'; end if;
  insert into public.cert_settings (school_id) values (public.current_school_id()) on conflict (school_id) do nothing;
  update public.cert_settings set sign_name = nullif(btrim(coalesce(p_sign_name, '')), ''),
         sign_data = nullif(p_sign_data, ''), seal_data = nullif(p_seal_data, ''), updated_at = now(), updated_by = v_me.full_name
   where school_id = public.current_school_id();
  perform public._audit('CERT_SETTINGS_SAVED', 'certificate', null, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.certs_save_event(p_id integer, p_session text, p_name text, p_kind text, p_date date,
                                                   p_venue text, p_design text, p_line_hi text, p_line_en text,
                                                   p_delete boolean default false)
returns integer language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_id int; v_s text := public._fee_session(p_session);
begin
  v_me := public._cert_office();
  if coalesce(p_delete, false) then
    if exists (select 1 from public.certificates where event_id = p_id and not cancelled) then
      raise exception 'This event has certificates. Cancel them first.';
    end if;
    delete from public.certificates where event_id = p_id and cancelled;
    delete from public.cert_events where id = p_id returning id into v_id;
    if v_id is null then raise exception 'Event not found'; end if;
    perform public._audit('CERT_EVENT_DELETED', 'certificate', p_id::text, '{}'::jsonb);
    return v_id;
  end if;
  if char_length(btrim(coalesce(p_name, ''))) < 2 then raise exception 'Write the name of the programme / competition'; end if;
  if p_id is null then
    insert into public.cert_events (session, name, kind, event_date, venue, design, line_hi, line_en, created_by)
    values (v_s, btrim(p_name), coalesce(p_kind, 'sports'), p_date, nullif(btrim(coalesce(p_venue, '')), ''), coalesce(p_design, 'gold'),
            nullif(btrim(coalesce(p_line_hi, '')), ''), nullif(btrim(coalesce(p_line_en, '')), ''), v_me.full_name)
    returning id into v_id;
  else
    update public.cert_events set name = btrim(p_name), kind = coalesce(p_kind, kind), event_date = p_date,
           venue = nullif(btrim(coalesce(p_venue, '')), ''), design = coalesce(p_design, design),
           line_hi = nullif(btrim(coalesce(p_line_hi, '')), ''), line_en = nullif(btrim(coalesce(p_line_en, '')), '')
     where id = p_id returning id into v_id;
    if v_id is null then raise exception 'Event not found'; end if;
  end if;
  perform public._audit('CERT_EVENT_SAVED', 'certificate', btrim(p_name), '{}'::jsonb);
  return v_id;
end $$;

-- ---------------------------------------------------------------------
--  certificates
-- ---------------------------------------------------------------------
create or replace function public.certs_list(p_event integer)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public._cert_office();
  if not exists (select 1 from public.cert_events where id = p_event) then raise exception 'Event not found'; end if;
  return jsonb_build_object(
    'event', (select to_jsonb(e) - 'school_id' from public.cert_events e where e.id = p_event),
    'rows', public._cert_rows(p_event, null));
end $$;

-- p_rows: [{student_id, position, title, item}] — the same student + item in an
-- event is updated, not repeated
create or replace function public.certs_add(p_event integer, p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; e public.cert_events; r jsonb; v_sid uuid; v_pos text; v_item text; v_title text;
        v_id bigint; v_new int := 0; v_upd int := 0;
begin
  v_me := public._cert_office();
  select * into e from public.cert_events where id = p_event;
  if e.id is null then raise exception 'Event not found'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 1000 then raise exception 'Bad list'; end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    v_sid := (r->>'student_id')::uuid;
    if not exists (select 1 from public.students where id = v_sid) then raise exception 'Student not found'; end if;
    v_pos := coalesce(nullif(r->>'position', ''), 'participation');
    v_item := nullif(btrim(coalesce(r->>'item', '')), '');
    v_title := nullif(btrim(coalesce(r->>'title', '')), '');
    if v_pos = 'special' and v_title is null then raise exception 'Write the award name for a special award'; end if;
    select id into v_id from public.certificates
     where event_id = p_event and student_id = v_sid and coalesce(item, '') = coalesce(v_item, '') and not cancelled;
    if v_id is not null then
      update public.certificates set position = v_pos, title = v_title where id = v_id;
      v_upd := v_upd + 1;
    else
      insert into public.certificates (event_id, student_id, serial_no, position, title, item, issued_by)
      values (p_event, v_sid, public._cert_serial(e.session), v_pos, v_title, v_item, v_me.full_name);
      v_new := v_new + 1;
    end if;
  end loop;
  perform public._audit('CERTIFICATES_ADDED', 'certificate', e.name, jsonb_build_object('new', v_new, 'updated', v_upd));
  return jsonb_build_object('added', v_new, 'updated', v_upd);
end $$;

create or replace function public.certs_update(p_id bigint, p_position text, p_title text, p_item text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_n int;
begin
  perform public._cert_office();
  update public.certificates set position = coalesce(nullif(p_position, ''), position), title = nullif(btrim(coalesce(p_title, '')), ''),
         item = nullif(btrim(coalesce(p_item, '')), '')
   where id = p_id and not cancelled;
  get diagnostics v_n = row_count;
  if v_n = 0 then raise exception 'Certificate not found'; end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.certs_cancel(p_id bigint, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_no text;
begin
  v_me := public._cert_office();
  if public.my_role() <> 'admin' then raise exception 'Only the admin can cancel a certificate' using errcode = '42501'; end if;
  if char_length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'Write the reason'; end if;
  update public.certificates set cancelled = true, cancelled_by = v_me.full_name, cancel_reason = btrim(p_reason)
   where id = p_id and not cancelled returning serial_no into v_no;
  if v_no is null then raise exception 'Certificate not found'; end if;
  perform public._audit('CERTIFICATE_CANCELLED', 'certificate', v_no, jsonb_build_object('reason', p_reason));
  return jsonb_build_object('ok', true);
end $$;

-- marks the certificates as printed and returns them (with the school's signature / seal)
create or replace function public.certs_print(p_ids bigint[])
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public._cert_office();
  if coalesce(array_length(p_ids, 1), 0) = 0 or array_length(p_ids, 1) > 1000 then raise exception 'Choose the certificates'; end if;
  update public.certificates set print_count = print_count + 1, last_printed_at = now() where id = any (p_ids) and not cancelled;
  return jsonb_build_object('rows', public._cert_rows(null, p_ids));
end $$;

-- every certificate of the session (register / search)
create or replace function public.certs_register(p_session text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session);
begin
  perform public._cert_office();
  return coalesce((select jsonb_agg(x || jsonb_build_object('event_name', e.name, 'event_date', e.event_date) order by x->>'serial_no')
                     from jsonb_array_elements(public._cert_rows(null, null)) x
                     join public.cert_events e on e.id = (x->>'event_id')::int
                    where e.session = v_s), '[]');
end $$;

-- class toppers (rank 1 – 3 of every class) of an exam → a new "academic" event
create or replace function public.certs_import_toppers(p_exam integer, p_design text default 'merit')
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; ex public.result_exams; v_ev int; c record; x jsonb; v_rows jsonb := '[]'::jsonb; v_name text;
begin
  v_me := public._cert_office();
  select * into ex from public.result_exams where id = p_exam;
  if ex.id is null then raise exception 'Exam not found'; end if;
  for c in select id from public.classes where is_active order by sort_order loop
    for x in select * from jsonb_array_elements(coalesce(public._result_calc(p_exam, c.id::smallint, null), '[]')) loop
      if (x->>'rank')::int between 1 and 3 then
        v_rows := v_rows || jsonb_build_object('student_id', x->>'student_id',
          'position', case (x->>'rank')::int when 1 then 'first' when 2 then 'second' else 'third' end);
      end if;
    end loop;
  end loop;
  if jsonb_array_length(v_rows) = 0 then raise exception 'No ranks yet in this exam (lock / complete the marks first).'; end if;
  v_name := case ex.kind when 'annual' then 'Annual Examination ' || ex.session when 'half_yearly' then 'Half Yearly Examination ' || ex.session
                         when 'quarterly' then 'Quarterly Examination ' || ex.session else ex.name end;
  select id into v_ev from public.cert_events where session = ex.session and kind = 'academic' and name = v_name;
  if v_ev is null then
    insert into public.cert_events (session, name, kind, event_date, design, line_en, created_by)
    values (ex.session, v_name, 'academic', coalesce(ex.result_date, (now() at time zone 'Asia/Kolkata')::date),
            coalesce(p_design, 'merit'), '{class}, for securing the {position} in the {event}.', v_me.full_name)
    returning id into v_ev;
  end if;
  perform public.certs_add(v_ev, v_rows);
  return jsonb_build_object('event_id', v_ev, 'students', jsonb_array_length(v_rows));
end $$;

-- ---------------------------------------------------------------------
--  WhatsApp congratulations (kind "certificate", id = certificate id)
-- ---------------------------------------------------------------------
alter table public.wa_messages drop constraint if exists wa_messages_kind_check;
alter table public.wa_messages add constraint wa_messages_kind_check
  check (kind in ('complaint', 'monthly', 'summary', 'documents', 'absence', 'fees', 'fee_receipt', 'result', 'exam_tt', 'certificate'));

create or replace function public.mark_parent_notified(p_kind text, p_id text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_at timestamptz; v_by text; v_ref text; v_sid uuid; v_month date;
        v_type text; v_status text; v_resolved boolean := false; v_n int;
begin
  select * into v_me from public.profiles where id = auth.uid() and is_active;
  if v_me.id is null or public.my_role() not in ('admin','office_staff') then
    raise exception 'Only admin / office can send WhatsApp messages' using errcode = '42501';
  end if;
  if p_kind in ('result', 'exam_tt') then
    return public._result_wa_mark(p_kind, p_id, v_me.full_name);
  end if;
  if p_kind = 'certificate' then
    if p_id !~ '^[0-9]+$' then raise exception 'Certificate not found'; end if;
    update public.certificates set parent_notified_at = now(), parent_notified_by = v_me.full_name
     where id = p_id::bigint and not cancelled returning serial_no into v_ref;
    if v_ref is null then raise exception 'Certificate not found'; end if;
    perform public._audit('WHATSAPP_SENT_TO_PARENT', 'certificate', v_ref, '{}'::jsonb);
    return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name);
  end if;
  if p_kind = 'fees' then
    select admission_no into v_ref from public.students where id = p_id::uuid;
    if v_ref is null then raise exception 'Student not found'; end if;
    insert into public.fee_followups (student_id, session, kind, note, created_by)
    values (p_id::uuid, public.academic_session_for(now()), 'whatsapp', 'Fee reminder sent on WhatsApp', v_me.full_name);
    perform public._audit('WHATSAPP_SENT_TO_PARENT', 'fees', v_ref, '{}'::jsonb);
    return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name);
  end if;
  if p_kind = 'fee_receipt' then
    update public.fee_payments set parent_notified_at = now(), parent_notified_by = v_me.full_name
     where id = p_id::bigint and not cancelled returning receipt_no into v_ref;
    if v_ref is null then raise exception 'Receipt not found'; end if;
    perform public._audit('WHATSAPP_SENT_TO_PARENT', 'fee_receipt', v_ref, '{}'::jsonb);
    return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name);
  end if;
  if p_kind = 'absence' then
    select admission_no into v_ref from public.students where id = p_id::uuid;
    if v_ref is null then raise exception 'Student not found'; end if;
    insert into public.attendance_alerts (student_id, sent_by) values (p_id::uuid, v_me.full_name);
    perform public._audit('WHATSAPP_SENT_TO_PARENT', 'absence', v_ref, '{}'::jsonb);
    return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name);
  end if;
  if p_kind = 'documents' then
    select admission_no into v_ref from public.students where id = p_id::uuid;
    if v_ref is null then raise exception 'Student not found'; end if;
    update public.student_documents set parent_notified_at = now(), parent_notified_by = v_me.full_name,
           notify_count = notify_count + 1, updated_at = now()
     where student_id = p_id::uuid and status = 'pending';
    get diagnostics v_n = row_count;
    if v_n = 0 then raise exception 'No pending documents for this student'; end if;
    perform public._audit('WHATSAPP_SENT_TO_PARENT', 'documents', v_ref, jsonb_build_object('documents', v_n));
    return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name, 'documents', v_n);
  end if;
  if p_kind = 'complaint' then
    select parent_notified_at, parent_notified_by, complaint_no, record_type, status
      into v_at, v_by, v_ref, v_type, v_status
      from public.complaints where id = p_id::uuid and not is_archived for update;
    if v_ref is null then raise exception 'Record not found'; end if;
    if v_at is not null then
      raise exception 'Already sent to parent on % by %', to_char(v_at at time zone 'Asia/Kolkata', 'DD Mon YYYY, HH12:MI AM'), v_by;
    end if;
    if v_type = 'complaint' and v_status is distinct from 'Resolved' then
      update public.complaints set
        parent_notified_at = now(), parent_notified_by = v_me.full_name,
        status = 'Resolved',
        resolution_date = greatest(coalesce(resolution_date, (now() at time zone 'Asia/Kolkata')::date), complaint_date),
        action_taken = coalesce(nullif(btrim(coalesce(action_taken, '')), ''), 'Parent informed on WhatsApp'),
        last_updated_by = auth.uid()
      where id = p_id::uuid;
      v_resolved := true;
    else
      update public.complaints set parent_notified_at = now(), parent_notified_by = v_me.full_name where id = p_id::uuid;
    end if;
    perform public._audit('WHATSAPP_SENT_TO_PARENT', p_kind, v_ref, jsonb_build_object('resolved', v_resolved));
    return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name, 'resolved', v_resolved);
  elsif p_kind = 'monthly' then
    select m.student_id, m.month into v_sid, v_month from public.monthly_progress m where m.id = p_id::bigint;
  elsif p_kind = 'summary' then
    select x.student_id, x.month into v_sid, v_month from public.monthly_summary x where x.id = p_id::bigint;
  else
    raise exception 'Unknown record type';
  end if;
  if v_sid is null then raise exception 'Record not found'; end if;
  select admission_no || ' ' || to_char(v_month, 'YYYY-MM') into v_ref from public.students where id = v_sid;
  insert into public.monthly_summary (student_id, month) values (v_sid, v_month) on conflict (student_id, month) do nothing;
  select parent_notified_at, parent_notified_by into v_at, v_by
    from public.monthly_summary where student_id = v_sid and month = v_month for update;
  if v_at is not null then
    raise exception 'Already sent to parent on % by %', to_char(v_at at time zone 'Asia/Kolkata', 'DD Mon YYYY, HH12:MI AM'), v_by;
  end if;
  update public.monthly_summary set parent_notified_at = now(), parent_notified_by = v_me.full_name, updated_at = now()
   where student_id = v_sid and month = v_month;
  perform public._audit('WHATSAPP_SENT_TO_PARENT', 'monthly', v_ref, '{}'::jsonb);
  return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name);
end $$;

-- a failed WhatsApp send undoes the "sent" mark
create or replace function public.wa_failed(p_wamid text, p_error text)
returns void language plpgsql security definer set search_path = public as $$
declare w public.wa_messages; v_sid uuid; v_month date;
begin
  select * into w from public.wa_messages where wamid = p_wamid for update;
  if w.id is null or w.status = 'failed' then return; end if;
  update public.wa_messages set status = 'failed', error = left(p_error, 500), updated_at = now() where id = w.id;
  if w.kind in ('documents', 'absence', 'fees') then return; end if;
  perform set_config('shs.wa_undo', '1', true);
  if w.kind = 'certificate' then
    update public.certificates set parent_notified_at = null, parent_notified_by = null where id = w.record_id::bigint;
  elsif w.kind = 'result' then
    update public.result_students set parent_notified_at = null, parent_notified_by = null
     where exam_id = split_part(w.record_id, ':', 1)::int and student_id = split_part(w.record_id, ':', 2)::uuid;
  elsif w.kind = 'exam_tt' then
    update public.result_students set tt_notified_at = null
     where exam_id = split_part(w.record_id, ':', 1)::int and student_id = split_part(w.record_id, ':', 2)::uuid;
  elsif w.kind = 'fee_receipt' then
    update public.fee_payments set parent_notified_at = null, parent_notified_by = null where id = w.record_id::bigint;
  elsif w.kind = 'complaint' then
    update public.complaints set parent_notified_at = null, parent_notified_by = null
     where id = w.record_id::uuid;
    if w.resolved and w.prev_status is not null then

      update public.complaints set
        status = w.prev_status,
        resolution_date = case when w.prev_status = 'Resolved' then resolution_date else null end,
        action_taken = case when action_taken = 'Parent informed on WhatsApp' then null else action_taken end
       where id = w.record_id::uuid and status = 'Resolved';
    end if;
  else
    if w.kind = 'monthly' then
      select student_id, month into v_sid, v_month from public.monthly_progress where id = w.record_id::bigint;
    else
      select student_id, month into v_sid, v_month from public.monthly_summary where id = w.record_id::bigint;
    end if;
    update public.monthly_summary set parent_notified_at = null, parent_notified_by = null, updated_at = now()
     where student_id = v_sid and month = v_month;
  end if;
  perform set_config('shs.wa_undo', '', true);
end $$;

-- ---------------------------------------------------------------------
--  run the certificate functions as tenant_fn (only the caller's school)
-- ---------------------------------------------------------------------
do $$
declare f text;
begin
  foreach f in array array[
    'public.certs_setup(text)',
    'public.certs_save_settings(text, text, text)',
    'public.certs_save_event(integer, text, text, text, date, text, text, text, text, boolean)',
    'public.certs_list(integer)',
    'public.certs_add(integer, jsonb)',
    'public.certs_update(bigint, text, text, text)',
    'public.certs_cancel(bigint, text)',
    'public.certs_print(bigint[])',
    'public.certs_register(text)',
    'public.certs_import_toppers(integer, text)']
  loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
alter function public._cert_rows(integer, bigint[]) owner to tenant_fn;
alter function public._cert_serial(text) owner to tenant_fn;
