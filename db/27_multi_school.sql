-- =====================================================================
--  27  MULTI-SCHOOL (CodeNest) + DEVELOPER PANEL
--  * every school's data carries school_id; the database itself keeps
--    each school to its own rows (row level security)
--  * Saraswati High School becomes school "SHS"; its logins, numbers and
--    old apps keep working unchanged
--  * developer accounts (profiles.is_developer) can see all schools,
--    add schools, suspend them and open any school as its admin
-- =====================================================================

-- ---------------------------------------------------------------------
--  1. SCHOOLS
-- ---------------------------------------------------------------------
create table if not exists public.schools (
  id                uuid primary key default gen_random_uuid(),
  code              text not null unique check (code ~ '^[A-Z0-9]{2,12}$'),
  name              text not null,
  prefix            text not null unique check (prefix ~ '^[A-Z0-9]{2,8}$'),
  login_domain      text not null unique,
  status            text not null default 'active' check (status in ('active', 'suspended')),
  paid_until        date,
  yearly_fee        integer,
  features          jsonb not null default '{"whatsapp": true, "ai": true, "bus": true}'::jsonb,
  contact_name      text,
  contact_phone     text,
  notes             text,
  wa_session        text,
  next_complaint_no bigint not null default 1,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);
alter table public.schools enable row level security;   -- no policies: read only through functions
revoke all on public.schools from anon, authenticated;

insert into public.schools (id, code, name, prefix, login_domain, next_complaint_no, wa_session, notes)
select '5c0001a0-0000-4000-8000-000000000001', 'SHS',
       coalesce((select school_name from public.school_settings where id = 1), 'SARASWATI HIGH SCHOOL PIRJHALAR'),
       coalesce(nullif(upper((select complaint_prefix from public.school_settings where id = 1)), ''), 'SHS'),
       public.login_domain(),
       (select case when is_called then last_value + 1 else last_value end from public.complaint_no_seq),
       (select nullif(value, '') from public.app_secrets where name = 'OPENWA_SESSION'),
       'First school'
where not exists (select 1 from public.schools where code = 'SHS');

-- global switches (maintenance mode) and app error reports
create table if not exists public.app_config (
  key        text primary key,
  value      jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  updated_by text
);
alter table public.app_config enable row level security;
revoke all on public.app_config from anon, authenticated;
insert into public.app_config (key, value) values ('maintenance', '{"on": false, "message": ""}')
on conflict (key) do nothing;

create table if not exists public.client_errors (
  id         bigint generated always as identity primary key,
  school_id  uuid references public.schools(id) on delete cascade,
  user_id    uuid,
  user_name  text,
  page       text,
  message    text not null,
  stack      text,
  device     text,
  build      text,
  created_at timestamptz not null default now()
);
create index if not exists client_errors_created_idx on public.client_errors (created_at desc);
alter table public.client_errors enable row level security;
revoke all on public.client_errors from anon, authenticated;

-- ---------------------------------------------------------------------
--  2. school_id ON EVERY SCHOOL TABLE (existing rows → SHS)
-- ---------------------------------------------------------------------
alter table public.profiles add column if not exists is_developer boolean not null default false;

do $$
declare t text;
begin
  foreach t in array array['profiles','teachers','students','classes','complaints','complaint_status_history',
    'admin_remarks','audit_logs','monthly_progress','monthly_summary','teacher_directory','teaching_assignments',
    'school_settings','wa_messages','ai_summaries','document_types','student_documents','attendance_days',
    'attendance_marks','attendance_alerts','attendance_holidays','bus_routes','bus_students',
    'bus_attendance_days','bus_attendance_marks']
  loop
    if not exists (select 1 from information_schema.columns
                    where table_schema = 'public' and table_name = t and column_name = 'school_id') then
      -- a constant default fills old rows without firing any row trigger
      execute format('alter table public.%I add column school_id uuid not null
                        default %L references public.schools(id) on delete restrict',
                     t, '5c0001a0-0000-4000-8000-000000000001');
      execute format('create index if not exists %I on public.%I (school_id)', t || '_school_idx', t);
    end if;
  end loop;
end $$;
alter table public.audit_logs alter column school_id drop not null;   -- system events may have no school

-- the school of whoever is logged in (null when the school is suspended,
-- except for developers)
create or replace function public.current_school_id()
returns uuid language sql stable security definer set search_path = public as $$
  select p.school_id
    from public.profiles p join public.schools s on s.id = p.school_id
   where p.id = auth.uid() and p.is_active and (s.status = 'active' or p.is_developer)
$$;
revoke all on function public.current_school_id() from public, anon;
grant execute on function public.current_school_id() to authenticated, service_role;

create or replace function public.is_developer()
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select is_developer from public.profiles where id = auth.uid() and is_active), false)
$$;
grant execute on function public.is_developer() to authenticated;

do $$
declare t text;
begin
  foreach t in array array['profiles','teachers','students','classes','complaints','complaint_status_history',
    'admin_remarks','audit_logs','monthly_progress','monthly_summary','teacher_directory','teaching_assignments',
    'school_settings','wa_messages','ai_summaries','document_types','student_documents','attendance_days',
    'attendance_marks','attendance_alerts','attendance_holidays','bus_routes','bus_students',
    'bus_attendance_days','bus_attendance_marks']
  loop
    execute format('alter table public.%I alter column school_id set default public.current_school_id()', t);
  end loop;
end $$;

-- every new row takes the school of its parent record (student, complaint,
-- class, route...) — never the caller's guess.  A row pointing at another
-- school's record is refused.
create or replace function public._tenant_fill()
returns trigger language plpgsql security definer set search_path = public as $$
declare v uuid;
begin
  case tg_table_name
    when 'complaints', 'monthly_progress', 'monthly_summary', 'attendance_marks', 'attendance_alerts',
         'student_documents', 'ai_summaries', 'bus_students', 'bus_attendance_marks' then
      select school_id into v from public.students where id = new.student_id;
    when 'wa_messages' then
      if new.student_id is not null then select school_id into v from public.students where id = new.student_id; end if;
    when 'complaint_status_history', 'admin_remarks' then
      select school_id into v from public.complaints where id = new.complaint_id;
    when 'attendance_days', 'teaching_assignments' then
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

do $$
declare t text;
begin
  foreach t in array array['profiles','teachers','students','classes','complaints','complaint_status_history',
    'admin_remarks','audit_logs','monthly_progress','monthly_summary','teacher_directory','teaching_assignments',
    'school_settings','wa_messages','ai_summaries','document_types','student_documents','attendance_days',
    'attendance_marks','attendance_alerts','attendance_holidays','bus_routes','bus_students',
    'bus_attendance_days','bus_attendance_marks']
  loop
    -- "a0_" sorts before every other trigger, so school_id is set first
    execute format('drop trigger if exists a0_tenant_fill on public.%I', t);
    execute format('create trigger a0_tenant_fill before insert on public.%I
                      for each row execute function public._tenant_fill()', t);
  end loop;
end $$;

-- a row can never move to another school
create or replace function public._tenant_lock()
returns trigger language plpgsql set search_path = public as $$
begin
  if new.school_id is distinct from old.school_id then
    -- only a developer account moves between schools (dev_switch_school)
    if tg_table_name = 'profiles' and coalesce(current_setting('shs.dev_switch', true), '') = '1' then
      return new;
    end if;
    raise exception 'The school of a record cannot be changed' using errcode = '42501';
  end if;
  return new;
end $$;
do $$
declare t text;
begin
  foreach t in array array['profiles','teachers','students','classes','complaints','complaint_status_history',
    'admin_remarks','audit_logs','monthly_progress','monthly_summary','teacher_directory','teaching_assignments',
    'school_settings','wa_messages','ai_summaries','document_types','student_documents','attendance_days',
    'attendance_marks','attendance_alerts','attendance_holidays','bus_routes','bus_students',
    'bus_attendance_days','bus_attendance_marks']
  loop
    execute format('drop trigger if exists a0_tenant_lock on public.%I', t);
    execute format('create trigger a0_tenant_lock before update of school_id on public.%I
                      for each row execute function public._tenant_lock()', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
--  3. UNIQUE KEYS ARE NOW PER SCHOOL (same names, so messages still match)
-- ---------------------------------------------------------------------
alter table public.students drop constraint if exists students_admission_no_key;
alter table public.students add constraint students_admission_no_key unique (school_id, admission_no);

alter table public.profiles drop constraint if exists profiles_username_key;
alter table public.profiles add constraint profiles_username_key unique (school_id, username);

alter table public.teachers drop constraint if exists teachers_employee_code_key;
alter table public.teachers add constraint teachers_employee_code_key unique (school_id, employee_code);

alter table public.teaching_assignments drop constraint if exists teaching_assignments_teacher_name_fkey;
alter table public.teacher_directory drop constraint if exists teacher_directory_name_key;
alter table public.teacher_directory add constraint teacher_directory_name_key unique (school_id, name);
alter table public.teaching_assignments add constraint teaching_assignments_teacher_name_fkey
  foreign key (school_id, teacher_name) references public.teacher_directory (school_id, name)
  on update cascade on delete cascade;

alter table public.document_types drop constraint if exists document_types_name_key;
alter table public.document_types add constraint document_types_name_key unique (school_id, name);

alter table public.bus_routes drop constraint if exists bus_routes_name_key;
alter table public.bus_routes add constraint bus_routes_name_key unique (school_id, name);

alter table public.classes drop constraint if exists classes_name_key;
alter table public.classes add constraint classes_name_key unique (school_id, name);
create sequence if not exists public.classes_id_seq as smallint start 100;
alter table public.classes alter column id set default nextval('public.classes_id_seq');

alter table public.attendance_holidays drop constraint if exists attendance_holidays_pkey;
alter table public.attendance_holidays add constraint attendance_holidays_pkey primary key (school_id, date);

alter table public.school_settings drop constraint if exists school_settings_id_check;
alter table public.school_settings drop constraint if exists school_settings_complaint_prefix_check;
alter table public.school_settings add constraint school_settings_complaint_prefix_check
  check (complaint_prefix ~ '^[A-Z0-9]{2,8}$');
create sequence if not exists public.school_settings_id_seq as smallint start 2;
alter table public.school_settings alter column id set default nextval('public.school_settings_id_seq');
alter table public.school_settings drop constraint if exists school_settings_school_key;
alter table public.school_settings add constraint school_settings_school_key unique (school_id);

-- ---------------------------------------------------------------------
--  4. WHO IS LOGGED IN (a suspended school is locked out)
-- ---------------------------------------------------------------------
create or replace function public.my_role()
returns text language sql stable security definer set search_path = public as $$
  select p.role from public.profiles p join public.schools s on s.id = p.school_id
   where p.id = auth.uid() and p.is_active and (s.status = 'active' or p.is_developer)
$$;

create or replace function public._bus_me()
returns public.profiles language sql stable security definer set search_path = public as $$
  select p.* from public.profiles p join public.schools s on s.id = p.school_id
   where p.id = auth.uid() and p.is_active and p.role in ('bus_staff', 'admin')
     and (s.status = 'active' or p.is_developer)
$$;

-- ---------------------------------------------------------------------
--  5. ROW LEVEL SECURITY: every read/write is limited to the user's school
-- ---------------------------------------------------------------------
do $$
declare r record;
begin
  for r in select tablename, policyname from pg_policies where schemaname = 'public'
    and tablename in ('profiles','teachers','students','classes','complaints','complaint_status_history',
      'admin_remarks','audit_logs','monthly_progress','monthly_summary','teacher_directory','teaching_assignments',
      'school_settings','wa_messages','ai_summaries','document_types','student_documents','attendance_days',
      'attendance_marks','attendance_alerts','attendance_holidays','bus_routes','bus_students',
      'bus_attendance_days','bus_attendance_marks')
  loop
    execute format('drop policy %I on public.%I', r.policyname, r.tablename);
  end loop;
end $$;

create policy profiles_select on public.profiles for select to authenticated
  using (id = auth.uid() or (public.is_office() and school_id = (select public.current_school_id()) and not is_developer));
create policy teachers_select on public.teachers for select to authenticated
  using (id = auth.uid() or (public.is_office() and school_id = (select public.current_school_id())));

create policy students_select on public.students for select to authenticated
  using (public.is_active_user() and school_id = (select public.current_school_id()));
create policy students_insert on public.students for insert to authenticated
  with check (public.my_role() in ('admin', 'teacher') and school_id = (select public.current_school_id()));
create policy students_update on public.students for update to authenticated
  using (public.is_admin() and school_id = (select public.current_school_id()))
  with check (public.is_admin() and school_id = (select public.current_school_id()));

create policy classes_select on public.classes for select to authenticated
  using (public.is_active_user() and school_id = (select public.current_school_id()));
create policy classes_admin on public.classes for all to authenticated
  using (public.is_admin() and school_id = (select public.current_school_id()))
  with check (public.is_admin() and school_id = (select public.current_school_id()));

create policy complaints_select on public.complaints for select to authenticated
  using (school_id = (select public.current_school_id())
         and (public.is_admin() or (public.is_office() and not is_archived)
              or (teacher_id = auth.uid() and not is_archived and public.is_active_user())));
create policy complaints_insert on public.complaints for insert to authenticated
  with check (public.my_role() in ('teacher', 'admin') and school_id = (select public.current_school_id()));

create policy csh_select on public.complaint_status_history for select to authenticated
  using (school_id = (select public.current_school_id())
         and (public.is_office() or exists (select 1 from public.complaints c
                                             where c.id = complaint_status_history.complaint_id and c.teacher_id = auth.uid())));
create policy remarks_select on public.admin_remarks for select to authenticated
  using (school_id = (select public.current_school_id())
         and (public.is_office() or (not is_confidential and exists (select 1 from public.complaints c
                                             where c.id = admin_remarks.complaint_id and c.teacher_id = auth.uid()))));
create policy audit_select on public.audit_logs for select to authenticated
  using (public.is_admin() and school_id = (select public.current_school_id()));

create policy mp_select on public.monthly_progress for select to authenticated
  using (public.is_active_user() and school_id = (select public.current_school_id()));
create policy ms_select on public.monthly_summary for select to authenticated
  using (public.is_active_user() and school_id = (select public.current_school_id()));

create policy tdir_select on public.teacher_directory for select to authenticated
  using (public.is_active_user() and school_id = (select public.current_school_id()));
create policy tdir_admin_insert on public.teacher_directory for insert to authenticated
  with check (public.is_admin() and school_id = (select public.current_school_id()));
create policy tdir_admin_update on public.teacher_directory for update to authenticated
  using (public.is_admin() and school_id = (select public.current_school_id()))
  with check (public.is_admin() and school_id = (select public.current_school_id()));

create policy ta_select on public.teaching_assignments for select to authenticated
  using (public.is_active_user() and school_id = (select public.current_school_id()));
create policy ta_admin_insert on public.teaching_assignments for insert to authenticated
  with check (public.is_admin() and school_id = (select public.current_school_id()));
create policy ta_admin_delete on public.teaching_assignments for delete to authenticated
  using (public.is_admin() and school_id = (select public.current_school_id()));

-- the old apps read the SHS settings (id 1) on the login screen
create policy settings_select_anon on public.school_settings for select to anon using (id = 1);
create policy settings_select on public.school_settings for select to authenticated
  using (school_id = (select public.current_school_id()));
create policy settings_update on public.school_settings for update to authenticated
  using (public.is_admin() and school_id = (select public.current_school_id()))
  with check (public.is_admin() and school_id = (select public.current_school_id()));

create policy wa_select on public.wa_messages for select to authenticated
  using (public.is_office() and school_id = (select public.current_school_id()));
create policy ais_select on public.ai_summaries for select to authenticated
  using (public.is_office() and school_id = (select public.current_school_id()));

create policy dt_select on public.document_types for select to authenticated
  using (public.is_office() and school_id = (select public.current_school_id()));
create policy dt_insert on public.document_types for insert to authenticated
  with check (public.is_admin() and school_id = (select public.current_school_id()));
create policy dt_update on public.document_types for update to authenticated
  using (public.is_admin() and school_id = (select public.current_school_id()))
  with check (public.is_admin() and school_id = (select public.current_school_id()));
create policy sd_select on public.student_documents for select to authenticated
  using (public.is_office() and school_id = (select public.current_school_id()));

create policy ad_select on public.attendance_days for select to authenticated
  using (public.is_active_user() and school_id = (select public.current_school_id()));
create policy am_select on public.attendance_marks for select to authenticated
  using (public.is_active_user() and school_id = (select public.current_school_id()));
create policy aa_select on public.attendance_alerts for select to authenticated
  using (public.is_office() and school_id = (select public.current_school_id()));
create policy holidays_select on public.attendance_holidays for select to authenticated
  using (public.is_active_user() and school_id = (select public.current_school_id()));

create policy bus_routes_admin on public.bus_routes for select to authenticated
  using (public.is_admin() and school_id = (select public.current_school_id()));
create policy bus_students_admin on public.bus_students for select to authenticated
  using (public.is_admin() and school_id = (select public.current_school_id()));
create policy bus_days_admin on public.bus_attendance_days for select to authenticated
  using (public.is_admin() and school_id = (select public.current_school_id()));
create policy bus_marks_admin on public.bus_attendance_marks for select to authenticated
  using (public.is_admin() and school_id = (select public.current_school_id()));

-- ---------------------------------------------------------------------
--  6. THE SAVE/UPDATE FUNCTIONS RUN AS role "tenant_fn", which has NO
--     bypass: inside them too, every table shows only the caller's school.
-- ---------------------------------------------------------------------
do $$ begin create role tenant_fn nologin inherit nobypassrls;
exception when duplicate_object then null; end $$;
alter role tenant_fn inherit nobypassrls;
grant tenant_fn to postgres;
-- auth.uid() and the "authenticated" grants come from this membership
-- (the authenticated policies are limited to the school as well)
grant authenticated to tenant_fn with inherit true;
grant usage, create on schema public to tenant_fn;
grant usage on schema extensions to tenant_fn;
grant select, insert, update, delete on all tables in schema public to tenant_fn;
grant usage, select on all sequences in schema public to tenant_fn;
grant execute on all functions in schema public to tenant_fn;
revoke all on public.schools, public.app_config, public.client_errors, public.app_secrets from tenant_fn;

do $$
declare t text;
begin
  foreach t in array array['profiles','teachers','students','classes','complaints','complaint_status_history',
    'admin_remarks','audit_logs','monthly_progress','monthly_summary','teacher_directory','teaching_assignments',
    'school_settings','wa_messages','ai_summaries','document_types','student_documents','attendance_days',
    'attendance_marks','attendance_alerts','attendance_holidays','bus_routes','bus_students',
    'bus_attendance_days','bus_attendance_marks']
  loop
    execute format('create policy tenant_fn_all on public.%I for all to tenant_fn
                      using (school_id = (select public.current_school_id()))
                      with check (school_id = (select public.current_school_id()))', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
--  7. FUNCTIONS THAT NAMED SCHOOL 1 / GLOBAL KEYS
-- ---------------------------------------------------------------------
create or replace function public._complaints_before_insert()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  v_teacher public.profiles;
  v_student record;
  v_prefix  text;
  v_no      bigint;
  v_name    text;
begin
  new.record_type := coalesce(new.record_type, 'complaint');
  if auth.uid() is not null then
    new.teacher_id         := auth.uid();
    new.created_at         := now();
    new.action_taken       := null;
    new.resolution_date    := null;
    new.follow_up_required := false;
    new.follow_up_date     := null;
    new.is_archived        := false;
    new.archived_at        := null;
    new.archived_by        := null;
    new.archive_reason     := null;
  end if;
  if auth.uid() is not null or new.status is null then
    new.status := case when new.record_type = 'appreciation' then 'Noted' else 'Pending' end;
  end if;
  if new.created_at is null then new.created_at := now(); end if;

  select * into v_teacher from public.profiles where id = new.teacher_id;
  if not found then raise exception 'Teacher account not found'; end if;
  if v_teacher.school_id <> new.school_id and not v_teacher.is_developer then
    raise exception 'This student is not in your school' using errcode = '42501';
  end if;

  if v_teacher.is_shared then
    v_name := nullif(regexp_replace(btrim(coalesce(new.reporter_name, '')), '\s+', ' ', 'g'), '');
    if v_name is null then raise exception 'Please select your name (Teacher Name)'; end if;
    if exists (select 1 from public.teacher_directory where is_active and school_id = new.school_id) then
      select name into v_name from public.teacher_directory
       where is_active and school_id = new.school_id and lower(name) = lower(v_name);
      if v_name is null then raise exception 'Please choose your name from the teacher list'; end if;
    end if;
    new.reporter_name := v_name;
    new.teacher_name  := v_name;
  else
    new.reporter_name := null;
    new.teacher_name  := v_teacher.full_name;
  end if;

  select s.admission_no, s.full_name, s.section, c.name as class_name
    into v_student
    from public.students s join public.classes c on c.id = s.class_id
   where s.id = new.student_id;
  if not found then raise exception 'Student not found'; end if;
  new.admission_no := v_student.admission_no;
  new.student_name := v_student.full_name;
  new.class_name   := v_student.class_name;
  new.section      := v_student.section;

  new.description      := btrim(new.description);
  new.supporting_notes := nullif(btrim(coalesce(new.supporting_notes, '')), '');
  new.complaint_date   := (new.created_at at time zone 'Asia/Kolkata')::date;
  new.academic_session := public.academic_session_for(new.created_at);
  new.updated_at       := new.created_at;
  new.last_updated_by  := new.teacher_id;

  -- each school counts its own numbers: SHS-2026-00048, ABC-2026-00001 ...
  update public.schools set next_complaint_no = next_complaint_no + 1
   where id = new.school_id returning prefix, next_complaint_no - 1 into v_prefix, v_no;
  if v_no is null then raise exception 'School not found'; end if;
  new.complaint_no := v_prefix ||
                      case when new.record_type = 'appreciation' then '-G-' else '-' end ||
                      to_char(new.complaint_date, 'YYYY') || '-' || lpad(v_no::text, 5, '0');
  return new;
end $$;

create or replace function public._audit(p_action text, p_entity_type text, p_entity_id text, p_details jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare p public.profiles;
begin
  select * into p from public.profiles where id = auth.uid();
  insert into public.audit_logs (school_id, user_id, user_name, user_role, action, entity_type, entity_id, details)
  values (coalesce(public.current_school_id(), p.school_id), auth.uid(), coalesce(p.full_name, 'system'),
          case when p.is_developer then 'developer' else coalesce(p.role, 'system') end,
          left(p_action, 60), left(p_entity_type, 40), left(p_entity_id, 80), coalesce(p_details, '{}'::jsonb));
end $$;

create or replace function public._handle_new_auth_user()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_username text; v_school uuid;
begin
  v_school := coalesce(nullif(new.raw_user_meta_data->>'school_id', '')::uuid,
                       (select id from public.schools where login_domain = split_part(new.email, '@', 2)));
  if v_school is null then return new; end if;    -- not a school login
  v_username := lower(coalesce(new.raw_user_meta_data->>'username', split_part(new.email, '@', 1)));
  v_username := regexp_replace(v_username, '[^a-z0-9._-]', '', 'g');
  if char_length(v_username) < 3 then v_username := 'user' || substr(new.id::text, 1, 6); end if;
  if exists (select 1 from public.profiles where school_id = v_school and username = v_username) then
    v_username := left(v_username, 30) || '-' || substr(new.id::text, 1, 4);
  end if;
  insert into public.profiles (id, school_id, username, full_name, role, is_active)
  values (new.id, v_school, v_username,
          coalesce(nullif(btrim(new.raw_user_meta_data->>'full_name'), ''), v_username),
          'teacher', false)
  on conflict (id) do nothing;
  return new;
end $$;

drop function if exists public._create_user_core(text, text, text, text, text, text, text, text, text);
create or replace function public._create_user_core(
  p_username text, p_password text, p_full_name text, p_role text,
  p_phone text default null, p_employee_code text default null, p_subject text default null,
  p_designation text default null, p_class_teacher_of text default null, p_school_id uuid default null)
returns uuid language plpgsql security definer set search_path = public, extensions, auth as $$
declare v_id uuid := gen_random_uuid(); v_email text; v_school uuid; v_domain text;
begin
  v_school := coalesce(p_school_id, public.current_school_id());
  select login_domain into v_domain from public.schools where id = v_school;
  if v_domain is null then raise exception 'School not found' using errcode = '42501'; end if;
  p_username := lower(btrim(coalesce(p_username, '')));
  if p_username !~ '^[a-z0-9._-]{3,30}$' then
    raise exception 'Username must be 3-30 characters: small letters, numbers, dot, dash or underscore';
  end if;
  if char_length(coalesce(p_password, '')) < 8 then
    raise exception 'Password must be at least 8 characters';
  end if;
  if p_role not in ('admin','office_staff','teacher','bus_staff') then raise exception 'Invalid role'; end if;
  if char_length(btrim(coalesce(p_full_name, ''))) < 2 then raise exception 'Full name is required'; end if;
  if exists (select 1 from public.profiles where school_id = v_school and username = p_username) then
    raise exception 'Username "%" is already taken', p_username;
  end if;
  v_email := p_username || '@' || v_domain;
  if exists (select 1 from auth.users where email = v_email) then
    raise exception 'An account with this username already exists';
  end if;

  insert into auth.users (instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
                          raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
                          confirmation_token, recovery_token, email_change_token_new, email_change)
  values ('00000000-0000-0000-0000-000000000000', v_id, 'authenticated', 'authenticated', v_email,
          crypt(p_password, gen_salt('bf')), now(),
          '{"provider":"email","providers":["email"]}'::jsonb,
          jsonb_build_object('username', p_username, 'full_name', btrim(p_full_name), 'school_id', v_school),
          now(), now(), '', '', '', '');

  insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (gen_random_uuid(), v_id, v_id::text,
          jsonb_build_object('sub', v_id::text, 'email', v_email, 'email_verified', true),
          'email', now(), now(), now());

  insert into public.profiles (id, school_id, username, full_name, role, phone, is_active)
  values (v_id, v_school, p_username, btrim(p_full_name), p_role, nullif(btrim(coalesce(p_phone, '')), ''), true)
  on conflict (id) do update set username = excluded.username, full_name = excluded.full_name,
     role = excluded.role, phone = excluded.phone, is_active = true;

  if p_role = 'teacher' then
    insert into public.teachers (id, school_id, employee_code, subject, designation, class_teacher_of, joined_on)
    values (v_id, v_school, nullif(btrim(coalesce(p_employee_code, '')), ''), nullif(btrim(coalesce(p_subject, '')), ''),
            coalesce(nullif(btrim(coalesce(p_designation, '')), ''), 'Teacher'),
            nullif(btrim(coalesce(p_class_teacher_of, '')), ''), (now() at time zone 'Asia/Kolkata')::date);
  end if;
  return v_id;
end $$;
revoke all on function public._create_user_core(text, text, text, text, text, text, text, text, text, uuid) from public, anon, authenticated;

create or replace function public.reset_staff_password(p_user_id uuid, p_new_password text)
returns void language plpgsql security definer set search_path = public, extensions, auth as $$
declare v_username text;
begin
  if not public.is_admin() then raise exception 'Only the admin can reset passwords' using errcode = '42501'; end if;
  if char_length(coalesce(p_new_password, '')) < 8 then raise exception 'Password must be at least 8 characters'; end if;
  select username into v_username from public.profiles
   where id = p_user_id and school_id = public.current_school_id() and (not is_developer or id = auth.uid());
  if v_username is null then raise exception 'Account not found'; end if;
  update auth.users set encrypted_password = crypt(p_new_password, gen_salt('bf')), updated_at = now()
   where id = p_user_id;
  perform public._audit('PASSWORD_RESET', 'user', v_username, '{}'::jsonb);
end $$;

create or replace function public.set_staff_active(p_user_id uuid, p_active boolean)
returns void language plpgsql security definer set search_path = public, auth as $$
declare v_username text;
begin
  if not public.is_admin() then raise exception 'Only the admin can change account status' using errcode = '42501'; end if;
  if p_user_id = auth.uid() and not p_active then raise exception 'You cannot deactivate your own account'; end if;
  update public.profiles set is_active = p_active
   where id = p_user_id and school_id = public.current_school_id() and not is_developer
  returning username into v_username;
  if v_username is null then raise exception 'Account not found'; end if;
  update auth.users set banned_until = case when p_active then null else now() + interval '100 years' end
   where id = p_user_id;
  perform public._audit(case when p_active then 'USER_ACTIVATED' else 'USER_DEACTIVATED' end,
                        'user', v_username, '{}'::jsonb);
end $$;

create or replace function public.update_staff_user(p_user_id uuid, p_full_name text, p_role text, p_phone text default null,
  p_employee_code text default null, p_subject text default null, p_designation text default null,
  p_class_teacher_of text default null)
returns void language plpgsql security definer set search_path = public as $$
declare v_old public.profiles;
begin
  if not public.is_admin() then raise exception 'Only the admin can edit accounts' using errcode = '42501'; end if;
  select * into v_old from public.profiles where id = p_user_id and school_id = public.current_school_id();
  if not found or (v_old.is_developer and v_old.id <> auth.uid()) then raise exception 'Account not found'; end if;
  if p_role not in ('admin','office_staff','teacher') then raise exception 'Invalid role'; end if;
  if p_user_id = auth.uid() and p_role <> 'admin' then
    raise exception 'You cannot remove your own admin role';
  end if;
  update public.profiles set full_name = btrim(p_full_name), role = p_role,
         phone = nullif(btrim(coalesce(p_phone, '')), '')
   where id = p_user_id;
  if p_role = 'teacher' then
    insert into public.teachers (id, employee_code, subject, designation, class_teacher_of)
    values (p_user_id, nullif(btrim(coalesce(p_employee_code, '')), ''), nullif(btrim(coalesce(p_subject, '')), ''),
            coalesce(nullif(btrim(coalesce(p_designation, '')), ''), 'Teacher'),
            nullif(btrim(coalesce(p_class_teacher_of, '')), ''))
    on conflict (id) do update set employee_code = excluded.employee_code, subject = excluded.subject,
       designation = excluded.designation, class_teacher_of = excluded.class_teacher_of;
  end if;
  perform public._audit('USER_UPDATED', 'user', v_old.username,
    jsonb_build_object('role_from', v_old.role, 'role_to', p_role));
end $$;

create or replace function public.set_app_min_build(p_android bigint, p_windows bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles;
begin
  select * into v_me from public.profiles where id = auth.uid() and is_active;
  if v_me.id is null or public.my_role() is distinct from 'admin' then
    raise exception 'Only the admin can lock old apps' using errcode = '42501';
  end if;
  update public.school_settings set
    app_min_android = greatest(coalesce(p_android, 0), 0), app_min_windows = greatest(coalesce(p_windows, 0), 0),
    app_lock_by = v_me.full_name, app_lock_at = now()
   where school_id = public.current_school_id();
  return (select jsonb_build_object('android', app_min_android, 'windows', app_min_windows)
            from public.school_settings where school_id = public.current_school_id());
end $$;

create or replace function public.set_attendance_window(p_start time, p_end time, p_open_until timestamptz)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles;
begin
  select * into v_me from public.profiles where id = auth.uid() and is_active;
  if v_me.id is null or public.my_role() is distinct from 'admin' then
    raise exception 'Only the admin can change the attendance time' using errcode = '42501';
  end if;
  if p_start is null or p_end is null or p_end <= p_start then raise exception 'The end time must be after the start time'; end if;
  if p_open_until is not null and p_open_until > now() + interval '7 days' then raise exception 'Attendance can be opened for at most 7 days'; end if;
  update public.school_settings set att_start = p_start, att_end = p_end,
    att_open_until = case when p_open_until > now() then p_open_until end,
    att_open_by = case when p_open_until > now() then v_me.full_name end
   where school_id = public.current_school_id();
  return (select jsonb_build_object('start', att_start, 'end', att_end, 'open_until', att_open_until)
            from public.school_settings where school_id = public.current_school_id());
end $$;

create or replace function public.save_attendance(p_class_id integer, p_date date, p_marks jsonb, p_teacher text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_today date := (now() at time zone 'Asia/Kolkata')::date;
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
    declare v_s time; v_e time; v_open timestamptz; v_t time := (now() at time zone 'Asia/Kolkata')::time;
    begin
      select att_start, att_end, att_open_until into v_s, v_e, v_open from public.school_settings where school_id = v_sch;
      if not coalesce(v_open > now(), false) then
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
    jsonb_build_object('absent', v_a, 'leave', v_l, 'half', v_h, 'by', v_name));
  return jsonb_build_object('total', v_total, 'absent', v_a, 'leave', v_l, 'half', v_h, 'present', v_total - v_a - v_l);
end $$;

create or replace function public.set_holiday(p_date date, p_name text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; r record; v_removed int := 0; v_sch uuid := public.current_school_id();
begin
  select * into v_me from public.profiles where id = auth.uid() and is_active;
  if v_me.id is null or v_sch is null or v_me.role not in ('admin', 'office_staff') then
    raise exception 'Only admin / office can set holidays' using errcode = '42501';
  end if;
  if p_date is null then raise exception 'Choose a date'; end if;
  if nullif(btrim(coalesce(p_name, '')), '') is null then
    delete from public.attendance_holidays where date = p_date and school_id = v_sch;
    return jsonb_build_object('removed', true);
  end if;
  insert into public.attendance_holidays (school_id, date, name, created_by)
  values (v_sch, p_date, left(btrim(p_name), 80), v_me.full_name)
  on conflict (school_id, date) do update set name = excluded.name, created_by = excluded.created_by, created_at = now();
  for r in select d.class_id from public.attendance_days d where d.date = p_date and d.school_id = v_sch loop
    delete from public.attendance_marks where class_id = r.class_id and date = p_date;
    delete from public.attendance_days where class_id = r.class_id and date = p_date;
    perform public._sync_month_attendance(r.class_id, p_date);
    v_removed := v_removed + 1;
  end loop;
  return jsonb_build_object('date', p_date, 'name', btrim(p_name), 'classes_cleared', v_removed);
end $$;

create or replace function public.import_students(p_rows jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r jsonb; v_class smallint; v_ins int := 0; v_upd int := 0; v_err jsonb := '[]'::jsonb; i int := 0;
        v_cls text; v_existing boolean; v_sch uuid := public.current_school_id();
begin
  if not public.is_admin() or v_sch is null then raise exception 'Only the admin can import students' using errcode = '42501'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 3000 then
    raise exception 'Send an array of at most 3000 rows';
  end if;
  for r in select * from jsonb_array_elements(p_rows) loop
    i := i + 1;
    begin
      v_cls := lower(regexp_replace(btrim(coalesce(r->>'class', '')), '\s+', ' ', 'g'));
      v_cls := regexp_replace(v_cls, '^class\s*', '');
      if v_cls ~ '^[0-9]{1,2}(st|nd|rd|th)?$' then
        v_cls := 'class ' || (substring(v_cls from '^[0-9]+'))::int;
      elsif v_cls in ('pri nursery','pre nursery','pre-nursery','prenursery','pri-nursery','playgroup') then
        v_cls := 'pre-nursery';
      elsif v_cls in ('kg1','kg 1','kg-1') then v_cls := 'lkg';
      elsif v_cls in ('kg2','kg 2','kg-2') then v_cls := 'ukg';
      end if;
      v_class := null;
      select id into v_class from public.classes where school_id = v_sch and lower(name) = lower(v_cls);
      if v_class is null then raise exception 'Unknown class "%"', r->>'class'; end if;
      v_existing := exists (select 1 from public.students
                            where school_id = v_sch
                              and admission_no = upper(regexp_replace(btrim(r->>'admission_no'), '\s+', '', 'g')));
      insert into public.students (school_id, admission_no, full_name, class_id, section, father_name, mother_name,
                                   parent_phone, address, medium, gender)
      values (v_sch, r->>'admission_no', r->>'full_name', v_class, r->>'section', r->>'father_name',
              r->>'mother_name', nullif(regexp_replace(coalesce(r->>'parent_phone', ''), '[^0-9+ -]', '', 'g'), ''),
              r->>'address',
              case when lower(coalesce(r->>'medium', '')) like 'h%' then 'Hindi' else 'English' end,
              case upper(left(coalesce(r->>'gender', ''), 1)) when 'M' then 'Male' when 'F' then 'Female' else null end)
      on conflict (school_id, admission_no) do update set
        full_name = excluded.full_name, class_id = excluded.class_id, section = excluded.section,
        father_name = coalesce(excluded.father_name, students.father_name),
        mother_name = coalesce(excluded.mother_name, students.mother_name),
        parent_phone = coalesce(excluded.parent_phone, students.parent_phone),
        address = coalesce(excluded.address, students.address),
        medium = excluded.medium,
        gender = coalesce(excluded.gender, students.gender),
        is_active = true;
      if v_existing then v_upd := v_upd + 1; else v_ins := v_ins + 1; end if;
    exception when others then
      v_err := v_err || jsonb_build_object('row', i, 'admission_no', r->>'admission_no', 'error', sqlerrm);
    end;
  end loop;
  perform public._audit('STUDENTS_IMPORTED', 'student', null,
    jsonb_build_object('inserted', v_ins, 'updated', v_upd, 'errors', jsonb_array_length(v_err)));
  return jsonb_build_object('inserted', v_ins, 'updated', v_upd, 'errors', v_err);
end $$;

create or replace function public.bus_save_route(p_id integer, p_name text, p_bus_no text, p_active boolean default true)
returns integer language plpgsql security definer set search_path = public as $$
declare v_id int; v_sch uuid := public.current_school_id();
begin
  if not public.is_admin() or v_sch is null then raise exception 'Only the admin can change bus routes' using errcode = '42501'; end if;
  if length(btrim(coalesce(p_name, ''))) < 2 then raise exception 'Write the route name'; end if;
  if p_id is null then
    insert into public.bus_routes (school_id, name, bus_no, sort)
    values (v_sch, btrim(p_name), nullif(btrim(coalesce(p_bus_no, '')), ''),
            (select coalesce(max(sort), 0) + 1 from public.bus_routes where school_id = v_sch))
    returning id into v_id;
  else
    update public.bus_routes set name = btrim(p_name), bus_no = nullif(btrim(coalesce(p_bus_no, '')), ''),
           is_active = coalesce(p_active, true)
     where id = p_id and school_id = v_sch returning id into v_id;
    if v_id is null then raise exception 'Route not found'; end if;
  end if;
  return v_id;
end $$;

-- functions whose reads/writes must be limited to the caller's school:
-- run them as tenant_fn (row level security applies inside them)
do $$
declare f text;
begin
  foreach f in array array[
    'public.add_admin_remark(uuid, text, boolean)',
    'public.archive_complaint(uuid, text)',
    'public.bus_assign(uuid, integer, text)',
    'public.bus_route_sheet(integer, date, text)',
    'public.bus_routes_list()',
    'public.bus_save_route(integer, text, text, boolean)',
    'public.create_staff_user(text, text, text, text, text, text, text, text, text)',
    'public.import_students(jsonb)',
    'public.mark_parent_notified(text, text)',
    'public.restore_complaint(uuid)',
    'public.save_attendance(integer, date, jsonb, text)',
    'public.save_bus_attendance(integer, date, text, uuid[])',
    'public.save_monthly_progress(date, integer, jsonb, text, text, boolean)',
    'public.save_principal_remark(uuid, date, text)',
    'public.save_principal_remarks(jsonb)',
    'public.save_student_documents(uuid, text[], text)',
    'public.set_app_min_build(bigint, bigint)',
    'public.set_attendance_window(time, time, timestamptz)',
    'public.set_holiday(date, text)',
    'public.update_complaint(uuid, text, text, date, boolean, date, text, boolean)',
    'public.update_staff_user(uuid, text, text, text, text, text, text, text)']
  loop
    execute format('alter function %s owner to tenant_fn', f);
  end loop;
end $$;
-- create_staff_user (tenant_fn) calls the postgres-owned _create_user_core
grant execute on function public._create_user_core(text, text, text, text, text, text, text, text, text, uuid) to tenant_fn;

-- ---------------------------------------------------------------------
--  8. STORAGE: photos only of your school; logos in your school's folder
-- ---------------------------------------------------------------------
drop policy if exists "student photos staff read" on storage.objects;
drop policy if exists "student photos admin insert" on storage.objects;
drop policy if exists "student photos admin update" on storage.objects;
drop policy if exists "student photos admin delete" on storage.objects;
create policy "student photos staff read" on storage.objects for select to authenticated
  using (bucket_id = 'student-photos' and public.is_active_user()
         and exists (select 1 from public.students s where s.id::text = split_part(storage.objects.name, '.', 1)));
create policy "student photos admin insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'student-photos' and public.is_admin()
         and exists (select 1 from public.students s where s.id::text = split_part(storage.objects.name, '.', 1)));
create policy "student photos admin update" on storage.objects for update to authenticated
  using (bucket_id = 'student-photos' and public.is_admin()
         and exists (select 1 from public.students s where s.id::text = split_part(storage.objects.name, '.', 1)))
  with check (bucket_id = 'student-photos' and public.is_admin()
         and exists (select 1 from public.students s where s.id::text = split_part(storage.objects.name, '.', 1)));
create policy "student photos admin delete" on storage.objects for delete to authenticated
  using (bucket_id = 'student-photos' and public.is_admin()
         and exists (select 1 from public.students s where s.id::text = split_part(storage.objects.name, '.', 1)));

drop policy if exists "school assets admin insert" on storage.objects;
drop policy if exists "school assets admin update" on storage.objects;
drop policy if exists "school assets admin delete" on storage.objects;
create policy "school assets admin insert" on storage.objects for insert to authenticated
  with check (bucket_id = 'school-assets' and public.is_admin()
    and (split_part(name, '/', 1) = public.current_school_id()::text
         or (position('/' in name) = 0 and public.current_school_id() = '5c0001a0-0000-4000-8000-000000000001')));
create policy "school assets admin update" on storage.objects for update to authenticated
  using (bucket_id = 'school-assets' and public.is_admin()
    and (split_part(name, '/', 1) = public.current_school_id()::text
         or (position('/' in name) = 0 and public.current_school_id() = '5c0001a0-0000-4000-8000-000000000001')));
create policy "school assets admin delete" on storage.objects for delete to authenticated
  using (bucket_id = 'school-assets' and public.is_admin()
    and (split_part(name, '/', 1) = public.current_school_id()::text
         or (position('/' in name) = 0 and public.current_school_id() = '5c0001a0-0000-4000-8000-000000000001')));

-- ---------------------------------------------------------------------
--  9. LOGIN HELPERS (school code → login domain) & "my school"
-- ---------------------------------------------------------------------
create or replace function public.school_lookup(p_code text)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('code', s.code, 'name', coalesce(st.school_name, s.name), 'domain', s.login_domain,
                            'logo_url', st.logo_url, 'status', s.status)
    from public.schools s left join public.school_settings st on st.school_id = s.id
   where s.code = upper(btrim(coalesce(p_code, '')))
$$;
revoke all on function public.school_lookup(text) from public;
grant execute on function public.school_lookup(text) to anon, authenticated;

create or replace function public.app_status()
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce((select value from public.app_config where key = 'maintenance'), '{"on": false}'::jsonb)
$$;
grant execute on function public.app_status() to anon, authenticated;

create or replace function public.my_school()
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object('id', s.id, 'code', s.code, 'name', s.name, 'prefix', s.prefix, 'status', s.status,
                            'paid_until', s.paid_until, 'features', s.features, 'is_developer', p.is_developer,
                            'maintenance', (select value from public.app_config where key = 'maintenance'))
    from public.profiles p join public.schools s on s.id = p.school_id
   where p.id = auth.uid() and p.is_active
$$;
revoke all on function public.my_school() from public, anon;
grant execute on function public.my_school() to authenticated;

-- app error reports (any logged-in user; kept short)
create or replace function public.log_client_error(p_message text, p_page text default null, p_stack text default null,
                                                   p_device text default null, p_build text default null)
returns void language plpgsql security definer set search_path = public as $$
declare p public.profiles;
begin
  if nullif(btrim(coalesce(p_message, '')), '') is null then return; end if;
  select * into p from public.profiles where id = auth.uid();
  -- at most 30 reports a minute per user
  if (select count(*) from public.client_errors where user_id = auth.uid() and created_at > now() - interval '1 minute') >= 30 then
    return;
  end if;
  insert into public.client_errors (school_id, user_id, user_name, page, message, stack, device, build)
  values (p.school_id, auth.uid(), p.full_name, left(p_page, 120), left(p_message, 1000), left(p_stack, 4000),
          left(p_device, 200), left(p_build, 40));
end $$;
revoke all on function public.log_client_error(text, text, text, text, text) from public, anon;
grant execute on function public.log_client_error(text, text, text, text, text) to authenticated;

-- ---------------------------------------------------------------------
-- 10. DEVELOPER PANEL
-- ---------------------------------------------------------------------
create or replace function public._dev_check()
returns public.profiles language plpgsql stable security definer set search_path = public as $$
declare p public.profiles;
begin
  select * into p from public.profiles where id = auth.uid() and is_active and is_developer;
  if p.id is null then raise exception 'Only the developer can do this' using errcode = '42501'; end if;
  return p;
end $$;
revoke all on function public._dev_check() from public, anon, authenticated;

create or replace function public.dev_overview()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_month date := date_trunc('month', now() at time zone 'Asia/Kolkata')::date;
begin
  perform public._dev_check();
  return jsonb_build_object(
    'db_bytes', pg_database_size(current_database()),
    'my_school', (select school_id from public.profiles where id = auth.uid()),
    'maintenance', (select value from public.app_config where key = 'maintenance'),
    'errors_24h', (select count(*) from public.client_errors where created_at > now() - interval '24 hours'),
    'schools', coalesce((select jsonb_agg(jsonb_build_object(
        'id', s.id, 'code', s.code, 'name', s.name, 'prefix', s.prefix, 'status', s.status,
        'paid_until', s.paid_until, 'yearly_fee', s.yearly_fee, 'features', s.features,
        'contact_name', s.contact_name, 'contact_phone', s.contact_phone, 'notes', s.notes,
        'domain', s.login_domain, 'whatsapp_linked', s.wa_session is not null, 'created_at', s.created_at,
        'logo_url', (select logo_url from public.school_settings where school_id = s.id),
        'students', (select count(*) from public.students where school_id = s.id and is_active),
        'staff', (select count(*) from public.profiles where school_id = s.id and is_active and not is_developer),
        'complaints', (select count(*) from public.complaints where school_id = s.id),
        'complaints_month', (select count(*) from public.complaints where school_id = s.id and complaint_date >= v_month),
        'attendance_days', (select count(*) from public.attendance_days where school_id = s.id),
        'photos', (select count(*) from public.students where school_id = s.id and photo_path is not null),
        'last_activity', (select max(created_at) from public.audit_logs where school_id = s.id),
        'errors_7d', (select count(*) from public.client_errors where school_id = s.id and created_at > now() - interval '7 days'),
        'rows', (select (select count(*) from public.complaints where school_id = s.id)
                      + (select count(*) from public.attendance_marks where school_id = s.id)
                      + (select count(*) from public.monthly_progress where school_id = s.id)
                      + (select count(*) from public.audit_logs where school_id = s.id)
                      + (select count(*) from public.students where school_id = s.id))
      ) order by s.created_at) from public.schools s), '[]'::jsonb));
end $$;
revoke all on function public.dev_overview() from public, anon;
grant execute on function public.dev_overview() to authenticated;

create or replace function public.dev_create_school(
  p_code text, p_name text, p_prefix text, p_admin_username text, p_admin_password text, p_admin_name text,
  p_address text default null, p_phone text default null, p_paid_until date default null, p_yearly_fee integer default null,
  p_contact_name text default null, p_contact_phone text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_dev public.profiles; v_id uuid; v_code text := upper(btrim(coalesce(p_code, '')));
        v_prefix text := upper(btrim(coalesce(p_prefix, ''))); v_domain text; v_from uuid := '5c0001a0-0000-4000-8000-000000000001';
begin
  v_dev := public._dev_check();
  if v_code !~ '^[A-Z0-9]{2,12}$' then raise exception 'School code: 2-12 capital letters or numbers'; end if;
  if v_prefix = '' then v_prefix := left(v_code, 8); end if;
  if v_prefix !~ '^[A-Z0-9]{2,8}$' then raise exception 'Complaint prefix: 2-8 capital letters or numbers'; end if;
  if char_length(btrim(coalesce(p_name, ''))) < 3 then raise exception 'Write the school name'; end if;
  if exists (select 1 from public.schools where code = v_code) then raise exception 'School code % is already used', v_code; end if;
  if exists (select 1 from public.schools where prefix = v_prefix) then raise exception 'Prefix % is already used', v_prefix; end if;
  v_domain := lower(v_code) || '.codenest.in';

  insert into public.schools (code, name, prefix, login_domain, paid_until, yearly_fee, contact_name, contact_phone)
  values (v_code, upper(btrim(p_name)), v_prefix, v_domain, p_paid_until, p_yearly_fee,
          nullif(btrim(coalesce(p_contact_name, '')), ''), nullif(btrim(coalesce(p_contact_phone, '')), ''))
  returning id into v_id;

  insert into public.school_settings (school_id, school_name, school_type, address, phone, email, udise_code,
                                      logo_url, complaint_prefix)
  values (v_id, upper(btrim(p_name)), 'School', btrim(coalesce(p_address, '')),
          btrim(coalesce(p_phone, '')), '', '', null, v_prefix);

  insert into public.classes (school_id, name, sort_order, sections, is_active)
  select v_id, name, sort_order, array['A'], is_active from public.classes where school_id = v_from;

  insert into public.document_types (school_id, name, name_hi, sort_order, is_active)
  select v_id, name, name_hi, sort_order, is_active from public.document_types where school_id = v_from;

  perform public._create_user_core(p_admin_username, p_admin_password, coalesce(nullif(btrim(p_admin_name), ''), 'Principal'),
                                   'admin', null, null, null, null, null, v_id);
  perform public._audit('SCHOOL_CREATED', 'school', v_code, jsonb_build_object('name', p_name));
  return jsonb_build_object('id', v_id, 'code', v_code, 'domain', v_domain, 'prefix', v_prefix);
end $$;
revoke all on function public.dev_create_school(text, text, text, text, text, text, text, text, date, integer, text, text) from public, anon;
grant execute on function public.dev_create_school(text, text, text, text, text, text, text, text, date, integer, text, text) to authenticated;

create or replace function public.dev_update_school(p_id uuid, p_patch jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.schools;
begin
  perform public._dev_check();
  select * into v from public.schools where id = p_id for update;
  if v.id is null then raise exception 'School not found'; end if;
  if p_patch ? 'status' and p_patch->>'status' not in ('active', 'suspended') then raise exception 'Bad status'; end if;
  if p_patch ? 'features' and jsonb_typeof(p_patch->'features') <> 'object' then raise exception 'Bad features'; end if;
  update public.schools set
    name          = coalesce(nullif(upper(btrim(p_patch->>'name')), ''), name),
    status        = coalesce(p_patch->>'status', status),
    paid_until    = case when p_patch ? 'paid_until' then nullif(p_patch->>'paid_until', '')::date else paid_until end,
    yearly_fee    = case when p_patch ? 'yearly_fee' then nullif(p_patch->>'yearly_fee', '')::int else yearly_fee end,
    features      = case when p_patch ? 'features' then features || (p_patch->'features') else features end,
    contact_name  = case when p_patch ? 'contact_name' then nullif(btrim(p_patch->>'contact_name'), '') else contact_name end,
    contact_phone = case when p_patch ? 'contact_phone' then nullif(btrim(p_patch->>'contact_phone'), '') else contact_phone end,
    notes         = case when p_patch ? 'notes' then nullif(btrim(p_patch->>'notes'), '') else notes end,
    updated_at    = now()
   where id = p_id returning * into v;
  perform public._audit('SCHOOL_UPDATED', 'school', v.code, p_patch - 'notes');
  return jsonb_build_object('id', v.id, 'status', v.status, 'paid_until', v.paid_until, 'features', v.features);
end $$;
revoke all on function public.dev_update_school(uuid, jsonb) from public, anon;
grant execute on function public.dev_update_school(uuid, jsonb) to authenticated;

-- open a school as its admin (the developer account moves into that school)
create or replace function public.dev_switch_school(p_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.schools;
begin
  perform public._dev_check();
  select * into v from public.schools where id = p_id;
  if v.id is null then raise exception 'School not found'; end if;
  perform set_config('shs.dev_switch', '1', true);
  update public.profiles set school_id = p_id, role = 'admin' where id = auth.uid();
  perform set_config('shs.dev_switch', '', true);
  perform public._audit('DEVELOPER_OPENED_SCHOOL', 'school', v.code, '{}'::jsonb);
  return jsonb_build_object('id', v.id, 'code', v.code, 'name', v.name);
end $$;
revoke all on function public.dev_switch_school(uuid) from public, anon;
grant execute on function public.dev_switch_school(uuid) to authenticated;

create or replace function public.dev_errors(p_school uuid default null, p_limit integer default 200)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public._dev_check();
  return coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'school', s.code, 'user', e.user_name, 'page', e.page,
                      'message', e.message, 'stack', e.stack, 'device', e.device, 'build', e.build, 'at', e.created_at)
                      order by e.created_at desc)
    from (select * from public.client_errors where p_school is null or school_id = p_school
           order by created_at desc limit least(greatest(coalesce(p_limit, 200), 1), 1000)) e
    left join public.schools s on s.id = e.school_id), '[]'::jsonb);
end $$;
revoke all on function public.dev_errors(uuid, integer) from public, anon;
grant execute on function public.dev_errors(uuid, integer) to authenticated;

create or replace function public.dev_clear_errors(p_before timestamptz default now())
returns integer language plpgsql security definer set search_path = public as $$
declare n int;
begin
  perform public._dev_check();
  delete from public.client_errors where created_at <= p_before;
  get diagnostics n = row_count;
  return n;
end $$;
revoke all on function public.dev_clear_errors(timestamptz) from public, anon;
grant execute on function public.dev_clear_errors(timestamptz) to authenticated;

create or replace function public.dev_set_maintenance(p_on boolean, p_message text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_dev public.profiles; v jsonb;
begin
  v_dev := public._dev_check();
  v := jsonb_build_object('on', coalesce(p_on, false), 'message', left(btrim(coalesce(p_message, '')), 300));
  insert into public.app_config (key, value, updated_at, updated_by) values ('maintenance', v, now(), v_dev.full_name)
  on conflict (key) do update set value = excluded.value, updated_at = now(), updated_by = excluded.updated_by;
  perform public._audit('MAINTENANCE_' || case when p_on then 'ON' else 'OFF' end, 'app', null, v);
  return v;
end $$;
revoke all on function public.dev_set_maintenance(boolean, text) from public, anon;
grant execute on function public.dev_set_maintenance(boolean, text) to authenticated;

-- old error reports are removed after 90 days
create or replace function public._cleanup_client_errors()
returns void language sql security definer set search_path = public as $$
  delete from public.client_errors where created_at < now() - interval '90 days'
$$;
revoke all on function public._cleanup_client_errors() from public, anon, authenticated;
