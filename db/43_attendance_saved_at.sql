-- =====================================================================
--  43  ATTENDANCE SAVED WITHOUT INTERNET
--  The app can save attendance on the phone without internet and send it
--  later. The time rule (e.g. 9–11 AM, today only) is then checked against
--  the time the teacher pressed Save on the phone (p_saved_at), not the
--  time it reached the server. That time is accepted only if it is within
--  the last 3 days (and not in the future); otherwise "now" is used as before.
--  Everything else is the same as before. Older apps (no p_saved_at) work
--  exactly as before.
-- =====================================================================

drop function if exists public.save_attendance(int, date, jsonb, text);

create or replace function public.save_attendance(p_class_id int, p_date date, p_marks jsonb, p_teacher text default null,
                                                  p_saved_at timestamptz default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles;
        v_at timestamptz := case when p_saved_at is not null and p_saved_at <= now() + interval '5 minutes'
                                      and p_saved_at >= now() - interval '3 days' then least(p_saved_at, now()) else now() end;
        v_today date := (v_at at time zone 'Asia/Kolkata')::date;
        v_name text; v_total int; v_a int; v_l int; v_h int; v_bad int; v_sch uuid := public.current_school_id();
begin
  select * into v_me from public.profiles where id = auth.uid() and is_active;
  if v_me.id is null or v_sch is null or v_me.role not in ('admin', 'office_staff', 'teacher') then
    raise exception 'Please log in again' using errcode = '42501';
  end if;
  if p_date is null or p_date > v_today then raise exception 'Attendance cannot be saved for a future date'; end if;
  if extract(dow from p_date) = 0 then raise exception 'Sunday is a holiday — no attendance.'; end if;
  if exists (select 1 from public.attendance_holidays h where h.date = p_date and h.school_id = v_sch) then
    raise exception '% is a holiday (%) — no attendance.', to_char(p_date, 'DD Mon'),
      (select h.name from public.attendance_holidays h where h.date = p_date and h.school_id = v_sch);
  end if;
  if v_me.role = 'teacher' then
    declare v_s time; v_e time; v_open timestamptz; v_t time := (v_at at time zone 'Asia/Kolkata')::time;
    begin
      select att_start, att_end, att_open_until into v_s, v_e, v_open from public.school_settings where school_id = v_sch;
      if not coalesce(v_open > v_at, false) then
        if p_date <> v_today then
          raise exception 'Old dates can be filled only when the admin opens attendance.';
        end if;
        if v_t < coalesce(v_s, '09:00') or v_t >= coalesce(v_e, '11:00') then
          raise exception 'Attendance can be filled only from % to %. Ask the admin to open it.',
            to_char(coalesce(v_s, '09:00'), 'FMHH12:MI AM'), to_char(coalesce(v_e, '11:00'), 'FMHH12:MI AM');
        end if;
      end if;
    end;
  end if;
  if v_me.role = 'teacher' and p_date < make_date(extract(year from v_today)::int - case when extract(month from v_today) < 4 then 1 else 0 end, 4, 1) then
    raise exception 'Teachers can save attendance only for this session (from 1 April). Ask the office for older days.';
  end if;
  if not exists (select 1 from public.classes where id = p_class_id and school_id = v_sch) then raise exception 'Class not found'; end if;
  v_name := coalesce(nullif(btrim(coalesce(p_teacher, '')), ''), v_me.full_name);

  select count(*) into v_bad from jsonb_array_elements(coalesce(p_marks, '[]'::jsonb)) e
   where not exists (select 1 from public.students s where s.id = (e->>'student_id')::uuid and s.class_id = p_class_id and s.is_active)
      or coalesce(e->>'status', '') not in ('absent','leave','half');
  if v_bad > 0 then raise exception 'Some students are not in this class. Please reload and try again.'; end if;

  delete from public.attendance_marks where class_id = p_class_id and date = p_date;
  insert into public.attendance_marks (student_id, date, class_id, status, note, marked_by_name)
  select (e->>'student_id')::uuid, p_date, p_class_id, e->>'status', nullif(left(btrim(coalesce(e->>'note', '')), 200), ''), v_name
    from jsonb_array_elements(coalesce(p_marks, '[]'::jsonb)) e
  on conflict (student_id, date) do update set status = excluded.status, note = excluded.note,
    class_id = excluded.class_id, marked_by_name = excluded.marked_by_name, updated_at = now();

  select count(*) into v_total from public.students where class_id = p_class_id and is_active;
  select count(*) filter (where status = 'absent'), count(*) filter (where status = 'leave'), count(*) filter (where status = 'half')
    into v_a, v_l, v_h from public.attendance_marks where class_id = p_class_id and date = p_date;
  insert into public.attendance_days (class_id, date, total, absent, on_leave, half_day, marked_by, marked_by_name)
  values (p_class_id, p_date, v_total, v_a, v_l, v_h, v_me.id, v_name)
  on conflict (class_id, date) do update set total = excluded.total, absent = excluded.absent, on_leave = excluded.on_leave,
    half_day = excluded.half_day, marked_by = excluded.marked_by, marked_by_name = excluded.marked_by_name, updated_at = now();

  perform public._audit('ATTENDANCE_SAVED', 'class', p_class_id::text || ' ' || p_date::text,
    jsonb_build_object('absent', v_a, 'leave', v_l, 'half', v_h, 'by', v_name,
                       'saved_on_phone', case when v_at < now() - interval '2 minutes' then to_char(v_at at time zone 'Asia/Kolkata', 'DD Mon HH24:MI') end));
  return jsonb_build_object('total', v_total, 'absent', v_a, 'leave', v_l, 'half', v_h, 'present', v_total - v_a - v_l);
end $$;

alter function public.save_attendance(int, date, jsonb, text, timestamptz) owner to tenant_fn;
revoke all on function public.save_attendance(int, date, jsonb, text, timestamptz) from public, anon;
grant execute on function public.save_attendance(int, date, jsonb, text, timestamptz) to authenticated;
