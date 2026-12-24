-- 48  SIBLINGS (children of one family) + eligibility document of RTE students. No existing data is changed.
alter table public.rte_students add column if not exists doc_type text;
alter table public.rte_students add column if not exists doc_no text;

create table if not exists public.student_siblings (
  student_id uuid primary key references public.students(id) on delete cascade,
  school_id  uuid not null default public.current_school_id() references public.schools(id),
  family_no  integer not null,
  added_by   text,
  added_at   timestamptz not null default now()
);
create index if not exists student_siblings_family on public.student_siblings (school_id, family_no);
alter table public.student_siblings enable row level security;
revoke all on public.student_siblings from anon, public;
revoke insert, update, delete on public.student_siblings from authenticated;
grant select on public.student_siblings to authenticated;
grant select, insert, update, delete on public.student_siblings to tenant_fn;
drop trigger if exists a0_tenant_fill on public.student_siblings;
create trigger a0_tenant_fill before insert on public.student_siblings for each row execute function public._tenant_fill();
drop trigger if exists a0_tenant_lock on public.student_siblings;
create trigger a0_tenant_lock before update of school_id on public.student_siblings for each row execute function public._tenant_lock();
drop policy if exists tenant_fn_all on public.student_siblings;
create policy tenant_fn_all on public.student_siblings for all to tenant_fn
  using (school_id = (select public.current_school_id())) with check (school_id = (select public.current_school_id()));
drop policy if exists office_select on public.student_siblings;
create policy office_select on public.student_siblings for select to authenticated
  using (public.is_office() and school_id = (select public.current_school_id()));

-- every active child who has a brother or sister in the school
create or replace function public.siblings_all()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public._res_office();
  return coalesce((select jsonb_agg(to_jsonb(x) - 'cnt' order by x.family_no, x.so desc, x.full_name) from (
    select g.family_no, s.id, s.full_name, s.admission_no, s.class_id, c.name as class_name, c.sort_order as so, s.section, s.father_name, s.mother_name,
           s.gender, s.parent_phone, s.photo_path, s.photo_at, count(*) over (partition by g.family_no) as cnt
      from public.student_siblings g join public.students s on s.id = g.student_id join public.classes c on c.id = s.class_id
     where g.school_id = public.current_school_id() and s.is_active) x where x.cnt > 1), '[]'::jsonb);
end $$;

-- put two children in one family (their families are joined)
create or replace function public.siblings_link(p_a uuid, p_b uuid)
returns void language plpgsql security definer set search_path = public as $$
declare v public.profiles; me uuid := public.current_school_id(); fa integer; fb integer; na text; nb text;
begin
  v := public._res_office();
  if p_a = p_b then raise exception 'Choose another child'; end if;
  select full_name into na from public.students where id = p_a and school_id = me;
  select full_name into nb from public.students where id = p_b and school_id = me;
  if na is null or nb is null then raise exception 'Student not found'; end if;
  perform pg_advisory_xact_lock(hashtext('siblings' || me::text));
  select family_no into fa from public.student_siblings where student_id = p_a;
  select family_no into fb from public.student_siblings where student_id = p_b;
  if fa is not null and fa = fb then return; end if;
  fa := coalesce(fa, fb, (select coalesce(max(family_no), 0) + 1 from public.student_siblings where school_id = me));
  insert into public.student_siblings (school_id, student_id, family_no, added_by) values (me, p_a, fa, v.full_name) on conflict (student_id) do nothing;
  insert into public.student_siblings (school_id, student_id, family_no, added_by) values (me, p_b, fa, v.full_name) on conflict (student_id) do nothing;
  if fb is not null and fb <> fa then update public.student_siblings set family_no = fa where school_id = me and family_no = fb; end if;
  perform public._audit('SIBLINGS_LINKED', 'student', na, jsonb_build_object('with', nb));
end $$;

-- take one child out of the family
create or replace function public.siblings_unlink(p_student uuid)
returns void language plpgsql security definer set search_path = public as $$
declare me uuid := public.current_school_id(); f integer; n text;
begin
  perform public._res_office();
  select g.family_no, s.full_name into f, n from public.student_siblings g join public.students s on s.id = g.student_id where g.student_id = p_student and g.school_id = me;
  if f is null then return; end if;
  delete from public.student_siblings where student_id = p_student and school_id = me;
  delete from public.student_siblings where school_id = me and family_no = f and (select count(*) from public.student_siblings where school_id = me and family_no = f) < 2;
  perform public._audit('SIBLINGS_UNLINKED', 'student', n, '{}'::jsonb);
end $$;

create or replace function public.rte_list()
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public._res_office();
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', r.id, 'student_id', r.student_id, 'full_name', coalesce(s.full_name, r.full_name),
      'father_name', coalesce(s.father_name, r.father_name), 'gender', coalesce(s.gender, r.gender),
      'category', coalesce(nullif(trim(i.category), ''), r.category), 'sssm_id', i.sssm_id, 'admission_no', s.admission_no, 'date_of_birth', s.date_of_birth, 'parent_phone', s.parent_phone, 'doc_type', r.doc_type, 'doc_no', r.doc_no,
      'class_id', s.class_id, 'is_active', s.is_active, 'start_session', r.start_session, 'start_class_id', r.start_class_id,
      'app_no', r.app_no, 'end_session', r.end_session, 'end_reason', r.end_reason)
      order by r.start_session desc, coalesce(s.full_name, r.full_name))
    from public.rte_students r left join public.students s on s.id = r.student_id
    left join public.student_ids i on i.student_id = r.student_id
   where r.school_id = public.current_school_id()), '[]'::jsonb);
end $$;

create or replace function public.rte_save(p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v public.profiles; v_id bigint := nullif(p->>'id', '')::bigint; v_st uuid := nullif(p->>'student_id', '')::uuid;
        v_cls smallint := nullif(p->>'start_class_id', '')::smallint; n text; me uuid := public.current_school_id();
begin
  v := public._tw_admin();
  if v_st is not null then
    select full_name into n from public.students where id = v_st and school_id = me;
    if n is null then raise exception 'Student not found'; end if;
    if exists (select 1 from public.rte_students where student_id = v_st and school_id = me and id is distinct from v_id) then
      raise exception '% is already in the RTE list', n; end if;
  else
    n := nullif(trim(p->>'full_name'), '');
    if n is null then raise exception 'Write the name of the student'; end if;
  end if;
  if not exists (select 1 from public.classes where id = v_cls and school_id = me) then raise exception 'Choose the class of RTE admission'; end if;
  if coalesce(p->>'start_session', '') !~ '^20[0-9]{2}-[0-9]{2}$' then raise exception 'Choose the year of RTE admission'; end if;
  if nullif(p->>'end_session', '') < p->>'start_session' then raise exception 'The last RTE year is before the first one'; end if;
  if v_id is null then
    insert into public.rte_students (student_id, full_name, father_name, gender, category, start_session, start_class_id, app_no, doc_type, doc_no, end_session, end_reason, created_by, updated_by)
    values (v_st, case when v_st is null then n end, case when v_st is null then nullif(trim(p->>'father_name'), '') end,
            case when v_st is null then nullif(p->>'gender', '') end, case when v_st is null then nullif(p->>'category', '') end,
            p->>'start_session', v_cls, nullif(trim(p->>'app_no'), ''), nullif(trim(p->>'doc_type'), ''), nullif(trim(p->>'doc_no'), ''), nullif(p->>'end_session', ''), nullif(trim(p->>'end_reason'), ''), v.full_name, v.full_name)
    returning id into v_id;
  else
    update public.rte_students set student_id = v_st, full_name = case when v_st is null then n end,
           father_name = case when v_st is null then nullif(trim(p->>'father_name'), '') end,
           gender = case when v_st is null then nullif(p->>'gender', '') end, category = case when v_st is null then nullif(p->>'category', '') end,
           start_session = p->>'start_session', start_class_id = v_cls, app_no = nullif(trim(p->>'app_no'), ''),
           doc_type = nullif(trim(p->>'doc_type'), ''), doc_no = nullif(trim(p->>'doc_no'), ''),
           end_session = nullif(p->>'end_session', ''), end_reason = nullif(trim(p->>'end_reason'), ''),
           updated_by = v.full_name, updated_at = now()
     where id = v_id and school_id = me;
    if not found then raise exception 'RTE record not found'; end if;
  end if;
  perform public._audit('RTE_SAVED', 'rte', n, jsonb_build_object('from', p->>'start_session', 'to', p->>'end_session'));
  return v_id;
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.siblings_all()', 'public.siblings_link(uuid, uuid)', 'public.siblings_unlink(uuid)', 'public.rte_list()', 'public.rte_save(jsonb)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
