-- =====================================================================
--  64  NOTEBOOK CHECK (weekly) + SYLLABUS (once a session)
--   nb_plan         : class + subject: how many chapters in the book, and
--                     whether its copies are checked every week
--   nb_checks       : one weekly check of a class and subject (who, when, chapters done)
--   nb_marks        : children whose copy was incomplete / not brought (the rest are done)
--   nb_excused      : a teacher who was on leave the whole week
--   syllabus_status : child + session: received / some books left / not received
--   syllabus_log    : every change of it (who and when)
--  Teachers share one login, so they never read these tables themselves; they
--  get one class sheet at a time from nb_sheet(). Admin and office read all.
--  Safe to run again.
-- =====================================================================
create table if not exists public.nb_plan (
  id          bigint generated always as identity primary key,
  school_id   uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  session     text not null check (session ~ '^\d{4}-\d{2}$'),
  class_id    integer not null references public.classes(id) on delete cascade,
  subject     text not null check (char_length(btrim(subject)) between 1 and 60),
  chapters    integer check (chapters between 1 and 200),
  weekly      boolean,
  updated_by  text,
  updated_at  timestamptz not null default now(),
  constraint nb_plan_key unique (school_id, session, class_id, subject)
);
create table if not exists public.nb_checks (
  id           bigint generated always as identity primary key,
  school_id    uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  session      text not null,
  class_id     integer not null references public.classes(id) on delete cascade,
  subject      text not null check (char_length(btrim(subject)) between 1 and 60),
  week         date not null check (extract(isodow from week) = 1),
  teacher_name text not null check (char_length(teacher_name) between 1 and 120),
  total        integer not null default 0,
  incomplete   integer not null default 0,
  no_copy      integer not null default 0,
  chapters     integer check (chapters between 0 and 200),
  chapter_note text check (chapter_note is null or char_length(chapter_note) <= 200),
  late         boolean not null default false,
  first_at     timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  updated_by   text,
  constraint nb_checks_key unique (school_id, class_id, subject, week)
);
create index if not exists nb_checks_week_idx on public.nb_checks (school_id, week);
create table if not exists public.nb_marks (
  check_id    bigint not null references public.nb_checks(id) on delete cascade,
  school_id   uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  student_id  uuid not null references public.students(id) on delete cascade,
  status      text not null check (status in ('incomplete', 'no_copy')),
  comment     text check (comment is null or char_length(comment) <= 200),
  primary key (check_id, student_id)
);
create index if not exists nb_marks_student_idx on public.nb_marks (student_id);
create index if not exists nb_marks_school_idx on public.nb_marks (school_id);
create table if not exists public.nb_excused (
  id           bigint generated always as identity primary key,
  school_id    uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  week         date not null check (extract(isodow from week) = 1),
  teacher_name text not null,
  reason       text not null check (char_length(btrim(reason)) between 1 and 120),
  by_name      text,
  at           timestamptz not null default now(),
  constraint nb_excused_key unique (school_id, week, teacher_name)
);
create table if not exists public.syllabus_status (
  id           bigint generated always as identity primary key,
  school_id    uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  student_id   uuid not null references public.students(id) on delete cascade,
  session      text not null check (session ~ '^\d{4}-\d{2}$'),
  status       text not null check (status in ('yes', 'some', 'no')),
  received_on  date,
  comment      text check (comment is null or char_length(comment) <= 200),
  entered_by   text not null,
  updated_at   timestamptz not null default now(),
  constraint syllabus_status_key unique (student_id, session)
);
create index if not exists syllabus_status_school_idx on public.syllabus_status (school_id, session);
create table if not exists public.syllabus_log (
  id           bigint generated always as identity primary key,
  school_id    uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  student_id   uuid not null references public.students(id) on delete cascade,
  session      text not null,
  status       text not null,
  received_on  date,
  comment      text,
  entered_by   text not null,
  at           timestamptz not null default now()
);
create index if not exists syllabus_log_student_idx on public.syllabus_log (student_id, session);
create index if not exists syllabus_log_school_idx on public.syllabus_log (school_id);
create index if not exists nb_plan_class_idx on public.nb_plan (class_id);
create index if not exists nb_checks_class_idx on public.nb_checks (class_id);

do $$
declare t text;
begin
  foreach t in array array['nb_plan', 'nb_checks', 'nb_marks', 'nb_excused', 'syllabus_status', 'syllabus_log'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, public, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to tenant_fn', t);
    execute format('drop trigger if exists a0_tenant_fill on public.%I', t);
    execute format('create trigger a0_tenant_fill before insert on public.%I for each row execute function public._tenant_fill()', t);
    execute format('drop trigger if exists a0_tenant_lock on public.%I', t);
    execute format('create trigger a0_tenant_lock before update of school_id on public.%I for each row execute function public._tenant_lock()', t);
    execute format('drop policy if exists tenant_fn_all on public.%I', t);
    execute format('create policy tenant_fn_all on public.%I for all to tenant_fn
                      using (school_id = (select public.current_school_id()))
                      with check (school_id = (select public.current_school_id()))', t);
    execute format('drop policy if exists office_select on public.%I', t);
    execute format('create policy office_select on public.%I for select to authenticated
                      using ((select public.my_role()) in (''admin'', ''office_staff'') and school_id = (select public.current_school_id()))', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
--  helpers
-- ---------------------------------------------------------------------
create or replace function public._nb_session(p date) returns text language sql immutable set search_path = public as $$
  select case when extract(month from p) >= 4 then extract(year from p)::int || '-' || right((extract(year from p)::int + 1)::text, 2)
              else (extract(year from p)::int - 1) || '-' || right(extract(year from p)::int::text, 2) end
$$;
create or replace function public._nb_today() returns date language sql stable set search_path = public as $$
  select (now() at time zone 'Asia/Kolkata')::date
$$;
create or replace function public._nb_user(p_office boolean default false) returns public.profiles
language plpgsql stable security definer set search_path = public as $$
declare v public.profiles;
begin
  select * into v from public.profiles where id = auth.uid() and is_active;
  if v.id is null or public.current_school_id() is null
     or coalesce(public.my_role(), '') not in ('admin', 'office_staff', 'teacher')
     or (p_office and public.my_role() = 'teacher') then
    raise exception 'You do not have permission to do this' using errcode = '42501';
  end if;
  return v;
end $$;

-- class + subject + teacher whose copies must be checked every week.
-- From the timetable; Computer, GK and extra subjects only when the admin switches them on.
create or replace function public._nb_expected(p_session text)
returns table (class_id integer, subject text, teacher_name text, weekly boolean, chapters integer)
language sql stable security definer set search_path = public as $$
  select a.class_id, a.subject, a.teacher_name, coalesce(p.weekly, a.dflt), p.chapters
    from (select ta.class_id, ta.subject, min(ta.teacher_name) as teacher_name, ta.subject not in ('Computer', 'GK') as dflt
            from public.teaching_assignments ta where ta.school_id = public.current_school_id() group by 1, 2
          union all
          select te.class_id, te.subject, min(te.teacher_name), false
            from public.teaching_extra te where te.school_id = public.current_school_id() group by 1, 2) a
    join public.classes c on c.id = a.class_id and c.is_active
    left join public.nb_plan p on p.school_id = public.current_school_id() and p.session = p_session and p.class_id = a.class_id and p.subject = a.subject
$$;

-- ---------------------------------------------------------------------
--  one class, one subject, one week (every login)
-- ---------------------------------------------------------------------
create or replace function public.nb_sheet(p_class integer, p_subject text, p_week date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare wk date := date_trunc('week', coalesce(p_week, public._nb_today()))::date; s text; v public.nb_checks; pv public.nb_checks; sch uuid;
begin
  perform public._nb_user();
  sch := public.current_school_id();
  if not exists (select 1 from public.classes where id = p_class and school_id = sch) then raise exception 'Class not found'; end if;
  s := public._nb_session(wk);
  select * into v from public.nb_checks where school_id = sch and class_id = p_class and subject = p_subject and week = wk;
  select * into pv from public.nb_checks where school_id = sch and class_id = p_class and subject = p_subject and week < wk and session = s order by week desc limit 1;
  return jsonb_build_object('week', wk, 'session', s,
    'check', case when v.id is not null then to_jsonb(v) - 'school_id' end,
    'marks', coalesce((select jsonb_agg(jsonb_build_object('student_id', m.student_id, 'status', m.status, 'comment', m.comment)) from public.nb_marks m where m.check_id = v.id), '[]'::jsonb),
    'prev', case when pv.id is not null then jsonb_build_object('week', pv.week, 'chapters', pv.chapters, 'teacher', pv.teacher_name) end,
    'prev_marks', coalesce((select jsonb_agg(jsonb_build_object('student_id', m.student_id, 'status', m.status, 'comment', m.comment)) from public.nb_marks m where m.check_id = pv.id), '[]'::jsonb),
    'chapters_total', (select p.chapters from public.nb_plan p where p.school_id = sch and p.session = s and p.class_id = p_class and p.subject = p_subject),
    'syllabus', coalesce((select jsonb_agg(jsonb_build_object('student_id', y.student_id, 'status', y.status, 'received_on', y.received_on, 'comment', y.comment, 'entered_by', y.entered_by, 'at', y.updated_at))
                  from public.syllabus_status y join public.students st on st.id = y.student_id where y.school_id = sch and y.session = s and st.class_id = p_class), '[]'::jsonb));
end $$;

-- the teacher's own list for a week: what is done, what is left (never another teacher's)
create or replace function public.nb_my_week(p_teacher text, p_week date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare wk date := date_trunc('week', coalesce(p_week, public._nb_today()))::date;
begin
  perform public._nb_user();
  return coalesce((select jsonb_agg(jsonb_build_object('class_id', e.class_id, 'subject', e.subject, 'done', k.id is not null, 'late', coalesce(k.late, false)) order by c.sort_order, e.subject)
    from public._nb_expected(public._nb_session(wk)) e join public.classes c on c.id = e.class_id
    left join public.nb_checks k on k.school_id = public.current_school_id() and k.class_id = e.class_id and k.subject = e.subject and k.week = wk
   where e.teacher_name = p_teacher and e.weekly), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------------
--  save the check (and the syllabus rows that were changed on the same page)
--  p = { class_id, subject, week, teacher, chapters, reason, saved_at,
--        marks: [{student_id, status, comment}], syllabus: [{student_id, status, received_on, comment}], only_syllabus }
-- ---------------------------------------------------------------------
create or replace function public.nb_save(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare me public.profiles; sch uuid; v_role text; v_cls int; v_sub text; wk date; wk0 date; v_today date := public._nb_today(); s text; v_t text;
        v_at timestamptz := now(); v_total int; v_plan int; v_ch int; v_prev int; v_reason text; v_id bigint; v_late boolean; v_i int; v_n int; v_syl int := 0;
        x record; o public.syllabus_status; v_on date; v_c text;
begin
  me := public._nb_user();
  sch := public.current_school_id(); v_role := public.my_role();
  begin
    v_cls := (p->>'class_id')::int; wk := date_trunc('week', (p->>'week')::date)::date; v_ch := nullif(p->>'chapters', '')::int;
    v_at := least(now(), greatest(now() - interval '4 days', coalesce(nullif(p->>'saved_at', '')::timestamptz, now())));
  exception when others then raise exception 'Something on the page is not valid. Please open it again.'; end;
  v_sub := btrim(coalesce(p->>'subject', '')); v_t := btrim(coalesce(p->>'teacher', ''));
  if not exists (select 1 from public.classes where id = v_cls and school_id = sch) then raise exception 'Class not found'; end if;
  if v_role = 'teacher' then
    if not exists (select 1 from public.teacher_directory where school_id = sch and name = v_t and is_active) then raise exception 'Please select your name first'; end if;
  elsif v_t = '' then v_t := me.full_name; end if;
  wk0 := date_trunc('week', v_today)::date;
  if wk is null then raise exception 'Choose the week'; end if;
  if wk > wk0 then raise exception 'This week has not come yet'; end if;
  s := public._nb_session(wk);

  if not coalesce((p->>'only_syllabus')::boolean, false) then
    if char_length(v_sub) not between 1 and 60 then raise exception 'Choose the subject'; end if;
    if v_role = 'teacher' and wk < wk0 - 7 then raise exception 'Only this week and the last week can be filled. Ask the admin for older weeks.'; end if;
    if jsonb_typeof(coalesce(p->'marks', '[]'::jsonb)) <> 'array' then raise exception 'The list is not valid'; end if;
    if exists (select 1 from jsonb_array_elements(coalesce(p->'marks', '[]'::jsonb)) e
                where e->>'status' not in ('incomplete', 'no_copy')
                   or not exists (select 1 from public.students st where st.id = (e->>'student_id')::uuid and st.school_id = sch and st.class_id = v_cls)) then
      raise exception 'The student list has changed. Please open the class again.';
    end if;
    select chapters into v_plan from public.nb_plan where school_id = sch and session = s and class_id = v_cls and subject = v_sub;
    select chapters into v_prev from public.nb_checks where school_id = sch and class_id = v_cls and subject = v_sub and session = s and week < wk and chapters is not null order by week desc limit 1;
    v_ch := coalesce(v_ch, v_prev);
    v_reason := nullif(left(btrim(coalesce(p->>'reason', '')), 200), '');
    if v_ch is not null and (v_ch < 0 or v_ch > coalesce(v_plan, 200)) then
      raise exception 'Chapters finished cannot be more than %', coalesce(v_plan, 200);
    end if;
    if v_ch < v_prev and v_reason is null then raise exception 'Last time it was % chapters. Write why it is less now.', v_prev; end if;
    select count(*) into v_total from public.students where class_id = v_cls and school_id = sch and is_active;
    if v_total = 0 then raise exception 'No students in this class'; end if;
    v_late := (v_at at time zone 'Asia/Kolkata')::date > wk + 5;
    insert into public.nb_checks (school_id, session, class_id, subject, week, teacher_name, total, chapters, chapter_note, late, first_at, updated_at, updated_by)
    values (sch, s, v_cls, v_sub, wk, v_t, v_total, v_ch, case when v_ch < v_prev then v_reason end, v_late, v_at, v_at, me.full_name)
    on conflict (school_id, class_id, subject, week) do update set teacher_name = excluded.teacher_name, total = excluded.total,
       chapters = excluded.chapters, chapter_note = excluded.chapter_note, updated_at = excluded.updated_at, updated_by = excluded.updated_by
    returning id into v_id;
    delete from public.nb_marks where check_id = v_id;
    insert into public.nb_marks (check_id, school_id, student_id, status, comment)
    select distinct on ((e->>'student_id')::uuid) v_id, sch, (e->>'student_id')::uuid, e->>'status', nullif(left(btrim(coalesce(e->>'comment', '')), 200), '')
      from jsonb_array_elements(coalesce(p->'marks', '[]'::jsonb)) e;
    select count(*) filter (where status = 'incomplete'), count(*) filter (where status = 'no_copy') into v_i, v_n from public.nb_marks where check_id = v_id;
    update public.nb_checks set incomplete = v_i, no_copy = v_n where id = v_id;
    perform public._audit('NOTEBOOK_CHECK', 'class', v_cls || ' ' || v_sub || ' ' || wk, jsonb_build_object('by', v_t, 'incomplete', v_i, 'no_copy', v_n, 'chapters', v_ch, 'late', v_late));
  end if;

  for x in select * from jsonb_to_recordset(case when jsonb_typeof(p->'syllabus') = 'array' then p->'syllabus' else '[]'::jsonb end)
             as r(student_id uuid, status text, received_on text, comment text)
  loop
    if x.status is null or x.status not in ('yes', 'some', 'no') then raise exception 'Choose Yes, Some or No for the syllabus'; end if;
    if not exists (select 1 from public.students st where st.id = x.student_id and st.school_id = sch and st.class_id = v_cls) then
      raise exception 'The student list has changed. Please open the class again.';
    end if;
    begin v_on := nullif(x.received_on, '')::date; exception when others then raise exception 'The syllabus date is not valid'; end;
    v_on := case when x.status = 'no' then null else coalesce(v_on, v_today) end;
    if v_on > v_today then raise exception 'The syllabus date cannot be after today'; end if;
    if v_on < make_date(left(s, 4)::int, 1, 1) then raise exception 'The syllabus date is too old'; end if;
    v_c := nullif(left(btrim(coalesce(x.comment, '')), 200), '');
    select * into o from public.syllabus_status where student_id = x.student_id and session = s;
    if o.id is not null and o.status = x.status and o.received_on is not distinct from v_on and o.comment is not distinct from v_c then continue; end if;
    insert into public.syllabus_status (school_id, student_id, session, status, received_on, comment, entered_by, updated_at)
    values (sch, x.student_id, s, x.status, v_on, v_c, v_t, v_at)
    on conflict (student_id, session) do update set status = excluded.status, received_on = excluded.received_on, comment = excluded.comment,
       entered_by = excluded.entered_by, updated_at = excluded.updated_at;
    insert into public.syllabus_log (school_id, student_id, session, status, received_on, comment, entered_by, at)
    values (sch, x.student_id, s, x.status, v_on, v_c, v_t, v_at);
    v_syl := v_syl + 1;
  end loop;
  if v_syl > 0 then perform public._audit('SYLLABUS_SAVED', 'class', v_cls::text, jsonb_build_object('by', v_t, 'children', v_syl)); end if;
  return jsonb_build_object('incomplete', coalesce(v_i, 0), 'no_copy', coalesce(v_n, 0), 'total', v_total, 'late', coalesce(v_late, false), 'syllabus', v_syl);
end $$;

-- ---------------------------------------------------------------------
--  admin / office: the whole school for a week (and the 3 weeks before)
-- ---------------------------------------------------------------------
create or replace function public.nb_overview(p_week date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare wk date := date_trunc('week', coalesce(p_week, public._nb_today()))::date; s text; sch uuid;
begin
  perform public._nb_user(true);
  sch := public.current_school_id(); s := public._nb_session(wk);
  return jsonb_build_object('week', wk, 'session', s,
    'first_week', (select min(week) from public.nb_checks where school_id = sch),
    'expected', coalesce((select jsonb_agg(to_jsonb(e)) from public._nb_expected(s) e), '[]'::jsonb),
    'checks', coalesce((select jsonb_agg(to_jsonb(k) - 'school_id' - 'session' - 'updated_by') from public.nb_checks k where k.school_id = sch and k.week between wk - 21 and wk), '[]'::jsonb),
    'chapters', coalesce((select jsonb_agg(jsonb_build_object('class_id', q.class_id, 'subject', q.subject, 'n', q.chapters)) from (
                  select distinct on (class_id, subject) class_id, subject, chapters from public.nb_checks
                   where school_id = sch and session = s and week <= wk and chapters is not null order by class_id, subject, week desc) q), '[]'::jsonb),
    'closed', coalesce((select jsonb_agg(w.w) from (select (wk - 7 * g)::date as w from generate_series(0, 3) g) w
                 where not exists (select 1 from generate_series(0, 5) d where not exists (
                   select 1 from public.attendance_holidays h where h.school_id = sch and h.date = w.w + d))), '[]'::jsonb),
    'excused', coalesce((select jsonb_agg(jsonb_build_object('week', x.week, 'teacher', x.teacher_name, 'reason', x.reason)) from public.nb_excused x where x.school_id = sch and x.week between wk - 21 and wk), '[]'::jsonb),
    'children', (select count(distinct m.student_id) from public.nb_marks m join public.nb_checks k on k.id = m.check_id where k.school_id = sch and k.week = wk),
    'syllabus', coalesce((select jsonb_agg(jsonb_build_object('class_id', q.class_id, 'total', q.total, 'yes', q.y, 'some', q.sm, 'no', q.n)) from (
                  select st.class_id, count(*) as total, count(*) filter (where y.status = 'yes') as y, count(*) filter (where y.status = 'some') as sm, count(*) filter (where y.status = 'no') as n
                    from public.students st left join public.syllabus_status y on y.student_id = st.id and y.session = s
                   where st.school_id = sch and st.is_active and st.class_id is not null group by 1) q), '[]'::jsonb));
end $$;

create or replace function public.nb_plan_save(p_rows jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare v public.profiles; x record; k int := 0; s text := public._nb_session(public._nb_today());
begin
  v := public._tw_admin();
  for x in select * from jsonb_to_recordset(p_rows) as r(class_id int, subject text, chapters int, weekly boolean) loop
    if not exists (select 1 from public.classes where id = x.class_id and school_id = public.current_school_id()) then raise exception 'Class not found'; end if;
    if x.chapters is not null and x.chapters not between 1 and 200 then raise exception 'Chapters must be 1 to 200'; end if;
    insert into public.nb_plan (session, class_id, subject, chapters, weekly, updated_by) values (s, x.class_id, btrim(x.subject), x.chapters, x.weekly, v.full_name)
    on conflict (school_id, session, class_id, subject) do update set chapters = excluded.chapters, weekly = excluded.weekly, updated_by = excluded.updated_by, updated_at = now();
    k := k + 1;
  end loop;
  if k > 0 then perform public._audit('NOTEBOOK_PLAN', 'settings', s, jsonb_build_object('rows', k)); end if;
  return k;
end $$;

-- reason null = not on leave after all
create or replace function public.nb_excuse(p_week date, p_teacher text, p_reason text)
returns void language plpgsql security definer set search_path = public as $$
declare v public.profiles; wk date := date_trunc('week', p_week)::date;
begin
  v := public._tw_admin();
  if not exists (select 1 from public.teacher_directory where school_id = public.current_school_id() and name = p_teacher) then raise exception 'Teacher not found'; end if;
  if nullif(btrim(coalesce(p_reason, '')), '') is null then
    delete from public.nb_excused where school_id = public.current_school_id() and week = wk and teacher_name = p_teacher;
  else
    insert into public.nb_excused (week, teacher_name, reason, by_name) values (wk, p_teacher, left(btrim(p_reason), 120), v.full_name)
    on conflict (school_id, week, teacher_name) do update set reason = excluded.reason, by_name = excluded.by_name, at = now();
  end if;
  perform public._audit('NOTEBOOK_EXCUSED', 'teacher', p_teacher, jsonb_build_object('week', wk, 'reason', p_reason));
end $$;

-- one class: every child's syllabus with its history
create or replace function public.nb_syllabus(p_class integer)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare s text := public._nb_session(public._nb_today()); sch uuid;
begin
  perform public._nb_user(true);
  sch := public.current_school_id();
  return jsonb_build_object('session', s, 'rows', coalesce((
    select jsonb_agg(jsonb_build_object('student_id', st.id, 'name', st.full_name, 'adm', st.admission_no, 'father', st.father_name, 'phone', st.parent_phone,
             'status', y.status, 'received_on', y.received_on, 'comment', y.comment, 'entered_by', y.entered_by, 'at', y.updated_at,
             'log', (select count(*) from public.syllabus_log l where l.student_id = st.id and l.session = s)) order by st.full_name)
      from public.students st left join public.syllabus_status y on y.student_id = st.id and y.session = s
     where st.school_id = sch and st.class_id = p_class and st.is_active), '[]'::jsonb));
end $$;

-- one child: for the student record and Parent Visit Mode
create or replace function public.nb_student(p_student uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare s text := public._nb_session(public._nb_today()); sch uuid; c int;
begin
  perform public._nb_user(true);
  sch := public.current_school_id();
  select class_id into c from public.students where id = p_student and school_id = sch;
  if not found then raise exception 'Student not found'; end if;
  return jsonb_build_object('session', s,
    'syllabus', (select jsonb_build_object('status', y.status, 'received_on', y.received_on, 'comment', y.comment, 'entered_by', y.entered_by, 'at', y.updated_at) from public.syllabus_status y where y.student_id = p_student and y.session = s and y.school_id = sch),
    'log', coalesce((select jsonb_agg(jsonb_build_object('status', l.status, 'received_on', l.received_on, 'comment', l.comment, 'entered_by', l.entered_by, 'at', l.at) order by l.at desc) from public.syllabus_log l where l.student_id = p_student and l.session = s and l.school_id = sch), '[]'::jsonb),
    'checks', (select count(*) from public.nb_checks k where k.school_id = sch and k.class_id = c and k.session = s),
    'marks', coalesce((select jsonb_agg(jsonb_build_object('week', k.week, 'subject', k.subject, 'status', m.status, 'comment', m.comment, 'teacher', k.teacher_name) order by k.week desc, k.subject)
                from public.nb_marks m join public.nb_checks k on k.id = m.check_id where m.student_id = p_student and k.session = s and k.school_id = sch), '[]'::jsonb));
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.nb_sheet(integer, text, date)', 'public.nb_my_week(text, date)', 'public.nb_save(jsonb)', 'public.nb_overview(date)',
                           'public.nb_plan_save(jsonb)', 'public.nb_excuse(date, text, text)', 'public.nb_syllabus(integer)', 'public.nb_student(uuid)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['public._nb_session(date)', 'public._nb_today()', 'public._nb_user(boolean)', 'public._nb_expected(text)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to tenant_fn', f);
  end loop;
end $$;
