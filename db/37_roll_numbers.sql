-- =====================================================================
--  37  ROLL NUMBERS  (admin / office)
--  Roll numbers class-wise for a session, in this order:
--    ST girls, ST boys, SC girls, SC boys, OBC girls, OBC boys,
--    General girls, General boys, then students whose category is not
--    filled; A→Z by name inside each group.
--  Number = class prefix + 2 digits: Nursery N01, LKG L01, UKG U01,
--  Pre-Nursery P01, Class 1 → 101, Class 5 → 501, Class 10 → 1001.
--  (When a class has more than one section the section letter is added:
--  5A01, 5B01.)
--  Once given, a number stays: a new student gets the next free number;
--  only admin can renumber a class or change a given number.
--  The category is kept in student_ids (34), which teachers never read.
--  Teachers' app does not change.
-- =====================================================================

create table if not exists public.student_rolls (
  student_id  uuid not null references public.students(id) on delete cascade,
  session     text not null check (session ~ '^[0-9]{4}-[0-9]{2}$'),
  school_id   uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  class_id    smallint not null,
  section     text,
  seq         integer not null check (seq between 1 and 999),
  roll_no     text not null check (char_length(roll_no) <= 12),
  updated_by  text,
  updated_at  timestamptz not null default now(),
  primary key (student_id, session)
);
create unique index if not exists student_rolls_seq_key on public.student_rolls (school_id, session, class_id, coalesce(section, ''), seq);
create index if not exists student_rolls_class_idx on public.student_rolls (school_id, session, class_id);

alter table public.student_rolls enable row level security;
revoke all on public.student_rolls from anon;
revoke insert, update, delete on public.student_rolls from authenticated;
grant select on public.student_rolls to authenticated;
grant select, insert, update, delete on public.student_rolls to tenant_fn;
drop trigger if exists a0_tenant_fill on public.student_rolls;
create trigger a0_tenant_fill before insert on public.student_rolls for each row execute function public._tenant_fill();
drop trigger if exists a0_tenant_lock on public.student_rolls;
create trigger a0_tenant_lock before update of school_id on public.student_rolls for each row execute function public._tenant_lock();
drop trigger if exists a1_student_rolls_check on public.student_rolls;
create trigger a1_student_rolls_check before insert or update of student_id, school_id on public.student_rolls
  for each row execute function public._student_ids_check();
drop policy if exists student_rolls_office_select on public.student_rolls;
create policy student_rolls_office_select on public.student_rolls for select to authenticated
  using (public.is_office() and school_id = (select public.current_school_id()));
drop policy if exists tenant_fn_all on public.student_rolls;
create policy tenant_fn_all on public.student_rolls for all to tenant_fn
  using (school_id = (select public.current_school_id()))
  with check (school_id = (select public.current_school_id()));

-- ---------------------------------------------------------------------
create or replace function public._roll_office()
returns public.profiles language plpgsql stable security definer set search_path = public as $$
declare v public.profiles;
begin
  select * into v from public.profiles where id = auth.uid() and is_active;
  if v.id is null or public.current_school_id() is null or public.my_role() not in ('admin', 'office_staff') then
    raise exception 'Roll numbers are only for admin / office' using errcode = '42501';
  end if;
  return v;
end $$;
revoke all on function public._roll_office() from public, anon, authenticated;
grant execute on function public._roll_office() to tenant_fn;

-- Nursery → N, LKG → L, UKG → U, Pre-Nursery → P, Class 5 / 5th → 5
create or replace function public._roll_prefix(p_name text)
returns text language sql immutable as $$
  select case
    when p_name ~* '^\s*class\s*([0-9]{1,2})' then (regexp_match(p_name, '([0-9]{1,2})'))[1]
    when p_name ~ '^\s*[0-9]{1,2}' then (regexp_match(p_name, '([0-9]{1,2})'))[1]
    when p_name ~* 'pre' then 'P'
    when p_name ~* 'nur' then 'N'
    when p_name ~* 'lkg' then 'L'
    when p_name ~* 'ukg' then 'U'
    else upper(left(regexp_replace(coalesce(p_name, 'X'), '[^A-Za-z0-9]', '', 'g'), 1))
  end
$$;
grant execute on function public._roll_prefix(text) to tenant_fn, authenticated;

create or replace function public._roll_cat_rank(p text)
returns int language sql immutable as $$
  select case p when 'ST' then 1 when 'SC' then 2 when 'OBC' then 3 when 'General' then 4 else 5 end
$$;
create or replace function public._roll_gender_rank(p text)
returns int language sql immutable as $$
  select case when p ~* '^\s*(f|girl)' then 1 when p ~* '^\s*(m|boy)' then 2 else 3 end
$$;
grant execute on function public._roll_cat_rank(text), public._roll_gender_rank(text) to tenant_fn, authenticated;

-- the students of a class in the session with their present roll and the group order
create or replace function public._roll_rows(p_session text, p_class integer)
returns table (student_id uuid, admission_no text, full_name text, father_name text, gender text, date_of_birth date,
               category text, section text, seq integer, roll_no text, grp integer)
language sql stable set search_path = public as $$
  select s.id, s.admission_no, s.full_name, s.father_name, s.gender, s.date_of_birth, x.category,
         public._stu_section(s.id, p_session), r.seq, r.roll_no,
         public._roll_cat_rank(x.category) * 10 + public._roll_gender_rank(s.gender)
    from public.students s
    left join public.student_ids x on x.student_id = s.id
    left join public.student_rolls r on r.student_id = s.id and r.session = p_session
   where s.id in (select public._class_students(p_class, p_session))
$$;
revoke all on function public._roll_rows(text, integer) from public, anon, authenticated;
grant execute on function public._roll_rows(text, integer) to tenant_fn;

create or replace function public._roll_text(p_prefix text, p_section text, p_multi boolean, p_seq integer)
returns text language sql immutable as $$
  select p_prefix || case when p_multi and coalesce(p_section, '') <> '' then upper(p_section) else '' end || lpad(p_seq::text, 2, '0')
$$;
grant execute on function public._roll_text(text, text, boolean, integer) to tenant_fn, authenticated;

-- ---------------------------------------------------------------------
-- classes of the session: students, how many have a roll / a category
create or replace function public.rolls_setup(p_session text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session);
begin
  perform public._roll_office();
  return jsonb_build_object('session', v_s, 'is_admin', public.my_role() = 'admin',
    'sessions', (select jsonb_agg(distinct x) from (select v_s x union select session from public.student_rolls) t),
    'classes', coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'name', k.name, 'prefix', public._roll_prefix(k.name),
        'students', c.n, 'with_roll', c.wr, 'no_category', c.nc) order by k.sort_order)
      from public.classes k
      cross join lateral (select count(*) n, count(*) filter (where r.seq is not null) wr, count(*) filter (where r.category is null) nc
                            from public._roll_rows(v_s, k.id) r) c
     where k.is_active and c.n > 0), '[]'));
end $$;

-- one class: students in roll order; p_regen = what a fresh numbering would give (preview, nothing saved)
create or replace function public.rolls_class(p_session text, p_class integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session); v_name text; v_multi boolean;
begin
  perform public._roll_office();
  select name into v_name from public.classes where id = p_class;
  if v_name is null then raise exception 'Class not found'; end if;
  select count(distinct coalesce(section, '')) > 1 into v_multi from public._roll_rows(v_s, p_class);
  return jsonb_build_object('session', v_s, 'class_id', p_class, 'class_name', v_name, 'prefix', public._roll_prefix(v_name),
    'multi_section', v_multi, 'is_admin', public.my_role() = 'admin',
    'students', coalesce((select jsonb_agg(to_jsonb(q) - 'n' || jsonb_build_object('new_roll',
        public._roll_text(public._roll_prefix(v_name), q.section, v_multi, q.n))
        order by q.section nulls first, q.seq nulls last, q.grp, lower(q.full_name), q.admission_no)
      from (select r.*, row_number() over (partition by coalesce(r.section, '') order by r.grp, lower(r.full_name), r.admission_no)::int n
              from public._roll_rows(v_s, p_class) r) q), '[]'));
end $$;

-- fill categories: p_rows [{student_id, category}] (category '' = not known)
create or replace function public.rolls_save_category(p_rows jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; r jsonb; v_cat text; n int := 0;
begin
  v_me := public._roll_office();
  for r in select * from jsonb_array_elements(coalesce(p_rows, '[]')) loop
    v_cat := nullif(btrim(coalesce(r->>'category', '')), '');
    if v_cat is not null and v_cat not in ('ST', 'SC', 'OBC', 'General') then raise exception 'Category should be ST, SC, OBC or General'; end if;
    if not exists (select 1 from public.students where id = (r->>'student_id')::uuid) then raise exception 'Student not found'; end if;
    insert into public.student_ids as x (student_id, category, created_by, updated_by)
    values ((r->>'student_id')::uuid, v_cat, v_me.full_name, v_me.full_name)
    on conflict (student_id) do update set category = excluded.category, updated_at = now(), updated_by = excluded.updated_by
    where x.category is distinct from excluded.category;
    n := n + 1;
  end loop;
  return n;
end $$;

-- give numbers to a class. p_mode 'new' = only students without a number (after the last number);
-- 'all' = number the whole class again in the group order (admin only once numbers exist)
create or replace function public.rolls_generate(p_session text, p_class integer, p_mode text default 'new')
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_s text := public._fee_session(p_session); v_name text; v_prefix text; v_multi boolean; n int := 0;
begin
  v_me := public._roll_office();
  if p_mode not in ('new', 'all') then raise exception 'Unknown mode'; end if;
  select name into v_name from public.classes where id = p_class;
  if v_name is null then raise exception 'Class not found'; end if;
  v_prefix := public._roll_prefix(v_name);
  select count(distinct coalesce(section, '')) > 1 into v_multi from public._roll_rows(v_s, p_class);
  if p_mode = 'all' then
    if exists (select 1 from public.student_rolls where session = v_s and class_id = p_class) and public.my_role() <> 'admin' then
      raise exception 'Only admin can change roll numbers already given' using errcode = '42501';
    end if;
    delete from public.student_rolls where session = v_s and class_id = p_class;
  end if;
  with base as (select * from public._roll_rows(v_s, p_class)),
  mx as (select coalesce(section, '') sec, max(seq) m from base where seq is not null group by 1),
  todo as (
    select b.student_id, b.section,
           coalesce(m.m, 0) + row_number() over (partition by coalesce(b.section, '') order by b.grp, lower(b.full_name), b.admission_no) as seq
      from base b left join mx m on m.sec = coalesce(b.section, '')
     where b.seq is null)
  insert into public.student_rolls (student_id, session, class_id, section, seq, roll_no, updated_by)
  select t.student_id, v_s, p_class, t.section, t.seq, public._roll_text(v_prefix, t.section, v_multi, t.seq::int), v_me.full_name
    from todo t;
  get diagnostics n = row_count;
  return public.rolls_class(v_s, p_class) || jsonb_build_object('given', n);
end $$;

-- change one number by hand (p_seq = the number part, e.g. 7 for 507); null = take the number away
create or replace function public.rolls_set(p_session text, p_student uuid, p_seq integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_s text := public._fee_session(p_session); v_cls smallint; v_sec text; v_name text;
        v_multi boolean; v_old public.student_rolls; v_who text;
begin
  v_me := public._roll_office();
  if not exists (select 1 from public.students where id = p_student) then raise exception 'Student not found'; end if;
  v_cls := public._stu_class(p_student, v_s); v_sec := public._stu_section(p_student, v_s);
  select name into v_name from public.classes where id = v_cls;
  select * into v_old from public.student_rolls where student_id = p_student and session = v_s;
  if v_old.student_id is not null and public.my_role() <> 'admin' then
    raise exception 'Only admin can change a roll number already given' using errcode = '42501';
  end if;
  if p_seq is null then
    delete from public.student_rolls where student_id = p_student and session = v_s;
    return public.rolls_class(v_s, v_cls);
  end if;
  if p_seq < 1 or p_seq > 999 then raise exception 'Roll number should be 1 to 999'; end if;
  select s.full_name into v_who from public.student_rolls r join public.students s on s.id = r.student_id
   where r.session = v_s and r.class_id = v_cls and coalesce(r.section, '') = coalesce(v_sec, '') and r.seq = p_seq and r.student_id <> p_student;
  if v_who is not null then raise exception 'This roll number is already given to %', v_who; end if;
  select count(distinct coalesce(section, '')) > 1 into v_multi from public._roll_rows(v_s, v_cls);
  insert into public.student_rolls (student_id, session, class_id, section, seq, roll_no, updated_by)
  values (p_student, v_s, v_cls, v_sec, p_seq, public._roll_text(public._roll_prefix(v_name), v_sec, v_multi, p_seq), v_me.full_name)
  on conflict (student_id, session) do update set class_id = excluded.class_id, section = excluded.section, seq = excluded.seq,
    roll_no = excluded.roll_no, updated_by = excluded.updated_by, updated_at = now();
  return public.rolls_class(v_s, v_cls);
end $$;

-- roll numbers of some students for prints: {student_id: roll_no}. Any active user of the school
-- (a roll number is not private); only students of the user's own school are answered.
create or replace function public.rolls_get(p_student_ids uuid[], p_session text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session);
begin
  if public.current_school_id() is null or not exists (select 1 from public.profiles where id = auth.uid() and is_active) then
    raise exception 'Please log in again' using errcode = '42501';
  end if;
  return coalesce((select jsonb_object_agg(r.student_id, r.roll_no) from public.student_rolls r
                    where r.session = v_s and r.student_id = any (coalesce(p_student_ids, '{}'))), '{}');
end $$;

-- class roll lists to print
create or replace function public.rolls_list(p_session text, p_classes int[])
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session);
begin
  perform public._roll_office();
  return jsonb_build_object('session', v_s, 'classes', coalesce((select jsonb_agg(jsonb_build_object('id', k.id, 'name', k.name,
      'students', (select coalesce(jsonb_agg(to_jsonb(r) - 'grp' order by r.section nulls first, r.seq nulls last, r.grp, lower(r.full_name)), '[]')
                     from public._roll_rows(v_s, k.id) r)) order by k.sort_order)
    from public.classes k where k.id = any (coalesce(p_classes, '{}'))), '[]'));
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.rolls_setup(text)', 'public.rolls_class(text, integer)', 'public.rolls_save_category(jsonb)',
                           'public.rolls_generate(text, integer, text)', 'public.rolls_set(text, uuid, integer)',
                           'public.rolls_get(uuid[], text)', 'public.rolls_list(text, int[])']
  loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
alter function public._roll_rows(text, integer) owner to tenant_fn;
