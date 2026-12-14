-- =====================================================================
--  38  HALF DAY  (admin / office)
--  A student who goes home in the middle of the school day: date, time,
--  reason and who took the child. Shown on the student's record (Search
--  Student), on a Half Day page, and can be sent to the parent on WhatsApp.
--  Saving also marks the day's attendance as "Half day" (with the reason);
--  cancelling takes that mark back.
--  Teachers' app does not change.
-- =====================================================================

create table if not exists public.half_days (
  id                 bigserial primary key,
  school_id          uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  student_id         uuid not null references public.students(id) on delete cascade,
  date               date not null,
  left_at            time,
  reason             text not null check (char_length(btrim(reason)) between 2 and 300),
  taken_by           text check (taken_by is null or char_length(taken_by) <= 40),
  taken_by_name      text check (taken_by_name is null or char_length(taken_by_name) <= 80),
  class_id           smallint,
  section            text,
  cancelled          boolean not null default false,
  cancel_reason      text check (cancel_reason is null or char_length(cancel_reason) <= 200),
  parent_notified_at timestamptz,
  parent_notified_by text,
  created_by         text,
  created_by_id      uuid,
  created_at         timestamptz not null default now(),
  updated_at         timestamptz not null default now()
);
create unique index if not exists half_days_one_per_day on public.half_days (student_id, date) where not cancelled;
create index if not exists half_days_school_date_idx on public.half_days (school_id, date desc);
create index if not exists half_days_student_idx on public.half_days (student_id, date desc);

alter table public.half_days enable row level security;
revoke all on public.half_days from anon, public;
revoke insert, update, delete on public.half_days from authenticated;
grant select on public.half_days to authenticated;
grant select, insert, update, delete on public.half_days to tenant_fn;
grant usage, select on sequence public.half_days_id_seq to tenant_fn;
drop trigger if exists a0_tenant_fill on public.half_days;
create trigger a0_tenant_fill before insert on public.half_days for each row execute function public._tenant_fill();
drop trigger if exists a0_tenant_lock on public.half_days;
create trigger a0_tenant_lock before update of school_id on public.half_days for each row execute function public._tenant_lock();
drop trigger if exists a1_half_days_check on public.half_days;
create trigger a1_half_days_check before insert or update of student_id, school_id on public.half_days
  for each row execute function public._student_ids_check();
drop policy if exists half_days_office_select on public.half_days;
create policy half_days_office_select on public.half_days for select to authenticated
  using (public.is_office() and school_id = (select public.current_school_id()));
drop policy if exists tenant_fn_all on public.half_days;
create policy tenant_fn_all on public.half_days for all to tenant_fn
  using (school_id = (select public.current_school_id()))
  with check (school_id = (select public.current_school_id()));

-- ---------------------------------------------------------------------
create or replace function public._hd_office()
returns public.profiles language plpgsql stable security definer set search_path = public as $$
declare v public.profiles;
begin
  select * into v from public.profiles where id = auth.uid() and is_active;
  if v.id is null or public.current_school_id() is null or public.my_role() not in ('admin', 'office_staff') then
    raise exception 'Half day is only for admin / office' using errcode = '42501';
  end if;
  return v;
end $$;
revoke all on function public._hd_office() from public, anon, authenticated;
grant execute on function public._hd_office() to tenant_fn;

-- recount one class-day of attendance after a half-day mark changed
create or replace function public._hd_recount(p_class smallint, p_date date)
returns void language plpgsql security definer set search_path = public as $$
begin
  update public.attendance_days d set
    absent   = (select count(*) from public.attendance_marks m where m.class_id = p_class and m.date = p_date and m.status = 'absent'),
    on_leave = (select count(*) from public.attendance_marks m where m.class_id = p_class and m.date = p_date and m.status = 'leave'),
    half_day = (select count(*) from public.attendance_marks m where m.class_id = p_class and m.date = p_date and m.status = 'half'),
    updated_at = now()
   where d.class_id = p_class and d.date = p_date;
end $$;
revoke all on function public._hd_recount(smallint, date) from public, anon, authenticated;
grant execute on function public._hd_recount(smallint, date) to tenant_fn;

create or replace function public._hd_row(h public.half_days)
returns jsonb language sql stable security definer set search_path = public as $$
  select to_jsonb(h) - 'school_id' - 'created_by_id' || jsonb_build_object(
    'full_name', s.full_name, 'admission_no', s.admission_no, 'father_name', s.father_name, 'parent_phone', s.parent_phone,
    'class_name', c.name, 'is_active', s.is_active)
    from public.students s left join public.classes c on c.id = coalesce(h.class_id, s.class_id)
   where s.id = h.student_id
$$;
revoke all on function public._hd_row(public.half_days) from public, anon, authenticated;
grant execute on function public._hd_row(public.half_days) to tenant_fn;

-- save a half day. p = { student_id, date?, left_at? "HH:MM", reason, taken_by?, taken_by_name?, mark_attendance? (default true) }
create or replace function public.halfday_save(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_today date := (now() at time zone 'Asia/Kolkata')::date;
        v_sid uuid; v_date date; v_time time; v_reason text; v_by text; v_byname text; v_cls smallint; v_sec text;
        v_old public.attendance_marks; h public.half_days; v_who text;
begin
  v_me := public._hd_office();
  begin v_sid := (p->>'student_id')::uuid; exception when others then raise exception 'Student not found'; end;
  select class_id, section into v_cls, v_sec from public.students where id = v_sid;
  if v_cls is null then raise exception 'Student not found'; end if;
  v_date := coalesce(nullif(p->>'date', '')::date, v_today);
  if v_date > v_today then raise exception 'Half day cannot be saved for a future date'; end if;
  if v_date < v_today - 60 then raise exception 'Half day can be saved only for the last 60 days'; end if;
  if nullif(btrim(coalesce(p->>'left_at', '')), '') is not null then
    begin v_time := (p->>'left_at')::time; exception when others then raise exception 'Time is not valid'; end;
  end if;
  v_reason := btrim(regexp_replace(coalesce(p->>'reason', ''), '\s+', ' ', 'g'));
  if char_length(v_reason) < 2 then raise exception 'Please write the reason'; end if;
  if char_length(v_reason) > 300 then raise exception 'Reason is too long (300 letters at most)'; end if;
  v_by := nullif(left(btrim(coalesce(p->>'taken_by', '')), 40), '');
  v_byname := nullif(left(btrim(coalesce(p->>'taken_by_name', '')), 80), '');
  select s.full_name into v_who from public.half_days x join public.students s on s.id = x.student_id
   where x.student_id = v_sid and x.date = v_date and not x.cancelled;
  if v_who is not null then raise exception '% already has a half day on this date. Cancel it first to write it again.', v_who; end if;

  insert into public.half_days (student_id, date, left_at, reason, taken_by, taken_by_name, class_id, section, created_by, created_by_id)
  values (v_sid, v_date, v_time, v_reason, v_by, v_byname, v_cls, v_sec, v_me.full_name, v_me.id)
  returning * into h;

  -- the day's attendance: the child came, so the day is a half day
  if coalesce((p->>'mark_attendance')::boolean, true) then
    select * into v_old from public.attendance_marks where student_id = v_sid and date = v_date;
    insert into public.attendance_marks (student_id, date, class_id, status, note, marked_by_name)
    values (v_sid, v_date, v_cls, 'half', left('Half day: ' || v_reason, 200), v_me.full_name)
    on conflict (student_id, date) do update set status = 'half', note = excluded.note,
      marked_by_name = excluded.marked_by_name, updated_at = now();
    perform public._hd_recount(v_cls, v_date);
  end if;
  perform public._audit('HALF_DAY_SAVED', 'student', (select admission_no from public.students where id = v_sid),
    jsonb_build_object('date', v_date, 'reason', v_reason, 'was', v_old.status));
  return public._hd_row(h);
end $$;

-- list for a date range; p_q filters name / adm. no. / reason / who took
create or replace function public.halfday_list(p_from date default null, p_to date default null, p_q text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_today date := (now() at time zone 'Asia/Kolkata')::date; v_q text := nullif(btrim(coalesce(p_q, '')), '');
begin
  perform public._hd_office();
  return coalesce((
    select jsonb_agg(public._hd_row(h) order by h.date desc, h.left_at desc nulls last, h.id desc)
      from public.half_days h join public.students s on s.id = h.student_id
     where h.date between coalesce(p_from, v_today) and coalesce(p_to, coalesce(p_from, v_today))
       and (v_q is null or s.full_name ilike '%' || v_q || '%' or s.admission_no ilike v_q || '%'
            or h.reason ilike '%' || v_q || '%' or coalesce(h.taken_by_name, '') ilike '%' || v_q || '%')), '[]');
end $$;

-- every half day of one student (for the student's record)
create or replace function public.halfday_student(p_student uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
begin
  perform public._hd_office();
  return coalesce((select jsonb_agg(public._hd_row(h) order by h.date desc, h.id desc)
                     from public.half_days h where h.student_id = p_student), '[]');
end $$;

-- cancel (wrong entry). Admin any time; office only what they wrote today.
create or replace function public.halfday_cancel(p_id bigint, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; h public.half_days; v_today date := (now() at time zone 'Asia/Kolkata')::date;
begin
  v_me := public._hd_office();
  select * into h from public.half_days where id = p_id for update;
  if h.id is null or h.cancelled then raise exception 'Half day record not found'; end if;
  if public.my_role() <> 'admin' and (h.created_by_id is distinct from v_me.id or (h.created_at at time zone 'Asia/Kolkata')::date <> v_today) then
    raise exception 'Only admin can cancel this half day' using errcode = '42501';
  end if;
  update public.half_days set cancelled = true, cancel_reason = nullif(left(btrim(coalesce(p_reason, '')), 200), ''), updated_at = now()
   where id = p_id returning * into h;
  delete from public.attendance_marks where student_id = h.student_id and date = h.date and status = 'half' and note like 'Half day:%';
  if found then perform public._hd_recount(h.class_id, h.date); end if;
  perform public._audit('HALF_DAY_CANCELLED', 'student', (select admission_no from public.students where id = h.student_id),
    jsonb_build_object('date', h.date, 'reason', p_reason));
  return public._hd_row(h);
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.halfday_save(jsonb)', 'public.halfday_list(date, date, text)',
                           'public.halfday_student(uuid)', 'public.halfday_cancel(bigint, text)']
  loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
alter function public._hd_office() owner to tenant_fn;
alter function public._hd_recount(smallint, date) owner to tenant_fn;
alter function public._hd_row(public.half_days) owner to tenant_fn;

-- ---------------------------------------------------------------------
--  WhatsApp to the parent (kind "half_day", id = half_days.id)
-- ---------------------------------------------------------------------
alter table public.wa_messages drop constraint if exists wa_messages_kind_check;
alter table public.wa_messages add constraint wa_messages_kind_check
  check (kind in ('complaint', 'monthly', 'summary', 'documents', 'absence', 'fees', 'fee_receipt', 'result', 'exam_tt', 'certificate', 'half_day'));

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
  if p_kind = 'half_day' then
    if p_id !~ '^[0-9]+$' then raise exception 'Half day record not found'; end if;
    update public.half_days set parent_notified_at = now(), parent_notified_by = v_me.full_name
     where id = p_id::bigint and not cancelled returning id::text into v_ref;
    if v_ref is null then raise exception 'Half day record not found'; end if;
    perform public._audit('WHATSAPP_SENT_TO_PARENT', 'half_day', v_ref, '{}'::jsonb);
    return jsonb_build_object('sent_at', now(), 'sent_by', v_me.full_name);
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
  if w.kind = 'half_day' then
    update public.half_days set parent_notified_at = null, parent_notified_by = null where id = w.record_id::bigint;
  elsif w.kind = 'certificate' then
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
