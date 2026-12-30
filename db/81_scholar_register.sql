-- 81: Scholar Register: one line for each year of a child. Old years by hand (scholar_years), this year and later from the app.
create table if not exists public.scholar_years (
  id          bigserial primary key,
  school_id   uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  student_id  uuid not null references public.students(id) on delete cascade,
  session     text not null check (session ~ '^\d{4}-\d{2}$'),
  class_name  text not null check (char_length(class_name) between 1 and 40),
  from_date   date,
  to_date     date,
  days        integer check (days between 0 and 366),
  present     integer check (present between 0 and 366),
  strength    integer check (strength between 0 and 500),
  rank        integer check (rank between 0 and 500),
  result      text check (char_length(result) <= 60),
  tc          text check (char_length(tc) <= 60),
  updated_by  text,
  updated_at  timestamptz not null default now(),
  constraint scholar_years_one unique (student_id, session)
);
create index if not exists scholar_years_school on public.scholar_years (school_id);
alter table public.scholar_years enable row level security;
revoke all on public.scholar_years from public, anon, authenticated;
grant select, insert, update, delete on public.scholar_years to tenant_fn;
grant usage, select on sequence public.scholar_years_id_seq to tenant_fn;
drop trigger if exists a0_tenant_fill on public.scholar_years;
create trigger a0_tenant_fill before insert on public.scholar_years for each row execute function public._tenant_fill();
drop trigger if exists a0_tenant_lock on public.scholar_years;
create trigger a0_tenant_lock before update of school_id on public.scholar_years for each row execute function public._tenant_lock();
drop trigger if exists a1_student_check on public.scholar_years;
create trigger a1_student_check before insert or update of student_id, school_id on public.scholar_years for each row execute function public._school_cert_check();
drop policy if exists scholar_years_t on public.scholar_years;
create policy scholar_years_t on public.scholar_years for all to tenant_fn
  using (school_id = (select public.current_school_id())) with check (school_id = (select public.current_school_id()));

create or replace function public.scholar_get(p_student uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare st public.students; i public.student_ids; m jsonb; v_tc public.school_certs; v_now text := public.academic_session_for(now()); v_rows jsonb := '[]'; r record;
        v_cls smallint; v_from date; v_end date; v_wd int; v_pd int; v_n int; v_exam int; x jsonb; v_res text; v_rank int; v_leave date; v_reason text;
begin
  perform public._scert_office();
  select * into st from public.students where id = p_student;
  if st.id is null then raise exception 'Student not found'; end if;
  select * into i from public.student_ids where student_id = p_student;
  select coalesce(d, '{}') into m from public.student_more where student_id = p_student;
  m := coalesce(m, '{}');
  select * into v_tc from public.school_certs where student_id = p_student and kind = 'tc' and not cancelled limit 1;
  v_leave := nullif(v_tc.data->>'leaving_date', '')::date;
  v_reason := case v_tc.data->>'reason' when 'request' then 'On parent''s request' when 'passed' then 'Passed the last class' when 'shift' then 'Family shifted' else v_tc.data->>'reason_text' end;
  for r in
    select q.session, min(q.src) as src from (
      select y.session, 0 as src from public.scholar_years y where y.student_id = p_student
      union all select h.session, 1 from public.student_sessions h where h.student_id = p_student
      union all select v_now, 1 where st.is_active or (v_leave is not null and public.academic_session_for(v_leave::timestamptz + interval '12 hours') = v_now)
    ) q group by q.session order by q.session
  loop
    if r.src = 0 then -- written by hand
      select v_rows || jsonb_build_object('id', y.id, 'session', y.session, 'class_name', y.class_name, 'from', y.from_date, 'to', y.to_date, 'days', y.days, 'present', y.present,
               'strength', y.strength, 'rank', y.rank, 'result', y.result, 'tc', y.tc) into v_rows
        from public.scholar_years y where y.student_id = p_student and y.session = r.session;
      continue;
    end if;
    v_cls := public._stu_class(p_student, r.session);
    v_from := make_date(left(r.session, 4)::int, 4, 1);
    v_end := (v_from + interval '1 year')::date - 1;
    select sum(working_days), sum(present_days) into v_wd, v_pd from public.monthly_summary
     where student_id = p_student and month between v_from and v_end and working_days is not null and present_days is not null;
    select count(*) into v_n from public._class_students(v_cls::int, r.session);
    v_res := null; v_rank := null; x := null;
    select e.id into v_exam from public.result_exams e where e.session = r.session and e.is_final limit 1;
    if v_exam is not null and exists (select 1 from public.result_marks k join public.result_subjects s on s.id = k.subject_id where s.exam_id = v_exam and k.student_id = p_student) then
      select e into x from jsonb_array_elements(coalesce(public._result_calc(v_exam, v_cls, null), '[]'::jsonb)) e where (e->>'student_id')::uuid = p_student limit 1;
      v_rank := (x->>'rank')::int;
      v_res := case x->>'result' when 'pass' then 'Passed' when 'grades' then 'Passed' when 'fail' then 'Failed' when 'supp' then 'Supplementary' end;
    end if;
    v_rows := v_rows || jsonb_build_object('auto', true, 'session', r.session, 'class_name', (select name from public.classes where id = v_cls),
      'from', case when i.admission_date between v_from and v_end then i.admission_date else v_from end,
      'to', case when v_leave between v_from and v_end then v_leave when r.session < v_now then v_end end,
      'days', v_wd, 'present', v_pd, 'strength', v_n, 'rank', v_rank,
      'result', coalesce(v_res, case when r.session = v_now and st.is_active then 'Studying' end),
      'tc', case when v_leave between v_from and v_end then v_tc.cert_no end);
  end loop;
  return jsonb_build_object('student', jsonb_build_object('id', st.id, 'full_name', st.full_name, 'admission_no', st.admission_no, 'class_name', (select name from public.classes where id = st.class_id),
      'medium', st.medium, 'is_active', st.is_active, 'dob', st.date_of_birth, 'father', st.father_name, 'mother', st.mother_name, 'address', st.address,
      'photo_path', st.photo_path, 'photo_at', st.photo_at, 'religion', m->>'religion', 'caste', m->>'caste', 'father_job', m->>'father_job', 'mother_job', m->>'mother_job',
      'category', i.category, 'prev_school', i.prev_school, 'admission_date', i.admission_date, 'left_date', v_leave, 'left_reason', v_reason), 'rows', v_rows);
end $$;

create or replace function public.scholar_save(p_student uuid, p jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_id bigint := nullif(p->>'id', '')::bigint; v_s text := p->>'session'; v_c text := btrim(coalesce(p->>'class_name', ''));
        n_days int := nullif(p->>'days', '')::int; n_pre int := nullif(p->>'present', '')::int; d1 date := nullif(p->>'from', '')::date; d2 date := nullif(p->>'to', '')::date;
begin
  v_me := public._scert_office();
  if not exists (select 1 from public.students where id = p_student) then raise exception 'Student not found'; end if;
  if v_c = '' then raise exception 'Choose the class'; end if;
  if coalesce(v_s, '') !~ '^\d{4}-\d{2}$' then raise exception 'Choose the year'; end if;
  if v_s >= public.academic_session_for(now()) then raise exception 'This year is written by the app itself'; end if;
  if n_pre > n_days then raise exception 'Days present cannot be more than the total days'; end if;
  if d2 < d1 then raise exception 'The withdrawal date is before the admission date'; end if;
  if exists (select 1 from public.scholar_years where student_id = p_student and session = v_s and id is distinct from v_id) then raise exception 'The year % is already written for this student', v_s; end if;
  if v_id is null then
    insert into public.scholar_years (student_id, session, class_name, from_date, to_date, days, present, strength, rank, result, tc, updated_by)
    values (p_student, v_s, v_c, d1, d2, n_days, n_pre, nullif(p->>'strength', '')::int, nullif(p->>'rank', '')::int, nullif(btrim(p->>'result'), ''), nullif(btrim(p->>'tc'), ''), v_me.full_name)
    returning id into v_id;
  else
    update public.scholar_years set session = v_s, class_name = v_c, from_date = d1, to_date = d2, days = n_days, present = n_pre, strength = nullif(p->>'strength', '')::int,
           rank = nullif(p->>'rank', '')::int, result = nullif(btrim(p->>'result'), ''), tc = nullif(btrim(p->>'tc'), ''), updated_by = v_me.full_name, updated_at = now()
     where id = v_id and student_id = p_student;
    if not found then raise exception 'This line was not found'; end if;
  end if;
  perform public._audit('SCHOLAR_YEAR_SAVED', 'student', (select admission_no from public.students where id = p_student), jsonb_build_object('session', v_s));
  return v_id;
end $$;

create or replace function public.scholar_delete(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
declare v_st uuid; v_s text;
begin
  perform public._scert_office();
  delete from public.scholar_years where id = p_id returning student_id, session into v_st, v_s;
  if v_st is null then raise exception 'This line was not found'; end if;
  perform public._audit('SCHOLAR_YEAR_DELETED', 'student', (select admission_no from public.students where id = v_st), jsonb_build_object('session', v_s));
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.scholar_get(uuid)', 'public.scholar_save(uuid, jsonb)', 'public.scholar_delete(bigint)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
