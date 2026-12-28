-- =====================================================================
--  68  ADMISSION FEE ONLY FOR NEW CHILDREN  (one time)
--  A fee head of the type "admission" is charged only to a child who is new
--  in that session (table student_new, else the admission date; see 67).
--  Next session the same child is old, so it is never charged again.
--  Payments, receipts and the fee structure are not changed.
-- =====================================================================
do $$
declare d text; n text;
begin
  d := pg_get_functiondef('public._fee_calc(uuid,text,date)'::regprocedure);
  if position('_stu_is_new' in d) = 0 then
    n := replace(d, $q$(h.kind <> 'bus' or v_bus)$q$, $q$(h.kind <> 'bus' or v_bus) and (h.kind <> 'admission' or v_new)$q$);
    n := replace(n, 'v_bus boolean;', 'v_bus boolean; v_new boolean;');
    n := replace(n, 'v_left := v_paid;', $q$v_left := v_paid;
  v_new := public._stu_is_new(p_student, p_session);$q$);
    n := replace(n, $q$'on_bus', v_bus,$q$, $q$'on_bus', v_bus, 'is_new', v_new,$q$);
    if position('or v_new)' in n) = 0 or position('v_new boolean' in n) = 0 or position('v_new := ' in n) = 0 or position($q$'is_new'$q$ in n) = 0 then
      raise exception '_fee_calc is not as expected; nothing changed'; end if;
    execute n;
  end if;
  -- a school that starts now gets the head "Admission Fees"
  d := pg_get_functiondef('public._fee_defaults(text)'::regprocedure);
  if position('Admission / Annual Fees' in d) > 0 then execute replace(d, 'Admission / Annual Fees', 'Admission Fees'); end if;
end $$;

-- every active child of the session: new or old, and how that is known
create or replace function public.fees_new_list(p_session text default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session); me uuid := public.current_school_id();
begin
  perform public._fee_office();
  return jsonb_build_object('session', v_s,
    'fees', coalesce((select jsonb_object_agg(class_id, a) from (select fs.class_id, sum(fs.amount) as a from public.fee_structure fs
        join public.fee_heads h on h.id = fs.head_id and h.is_active and h.kind = 'admission' where fs.session = v_s and h.school_id = me group by 1) q), '{}'::jsonb),
    'students', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'full_name', s.full_name, 'admission_no', s.admission_no, 'father_name', s.father_name,
        'class_id', s.class_id, 'section', s.section, 'admission_date', i.admission_date, 'is_new', public._stu_is_new(s.id, v_s),
        'by', case when n.student_id is not null then 'tick' when i.admission_date is not null then 'date' end) order by c.sort_order, s.section nulls first, s.full_name)
      from public.students s join public.classes c on c.id = s.class_id left join public.student_ids i on i.student_id = s.id
      left join public.student_new n on n.student_id = s.id and n.session = v_s where s.school_id = me and s.is_active), '[]'::jsonb));
end $$;

-- p_rows [{id, is_new}] (admin)
create or replace function public.fees_new_save(p_session text, p_rows jsonb)
returns integer language plpgsql security definer set search_path = public as $$
declare v public.profiles; v_s text := public._fee_session(p_session); me uuid := public.current_school_id(); n int;
begin
  v := public._fee_admin();
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 3000 then raise exception 'Bad list'; end if;
  insert into public.student_new (student_id, session, school_id, is_new, updated_by)
  select s.id, v_s, me, (x->>'is_new')::boolean, v.full_name from jsonb_array_elements(p_rows) x join public.students s on s.id = (x->>'id')::uuid and s.school_id = me
   where x->>'is_new' is not null
  on conflict (student_id, session) do update set is_new = excluded.is_new, updated_by = excluded.updated_by, updated_at = now();
  get diagnostics n = row_count;
  perform public._audit('FEE_NEW_STUDENTS_SAVED', 'fees', v_s, jsonb_build_object('children', n));
  return n;
end $$;
do $$
declare f text;
begin
  foreach f in array array['public.fees_new_list(text)', 'public.fees_new_save(text, jsonb)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
