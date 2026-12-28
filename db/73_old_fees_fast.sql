-- 73  Old fees page: the fees of each child are worked out once (it took longer than the 8 second limit)
create or replace function public.fees_opening_list(p_session text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session); me uuid := public.current_school_id(); v_today date := (now() at time zone 'Asia/Kolkata')::date;
begin
  perform public._fee_office();
  perform public._fee_defaults(v_s);
  return jsonb_build_object('session', v_s,
    'lock', (select jsonb_build_object('locked', l.locked, 'by', l.by_name, 'at', l.at) from public.fee_opening_lock l where l.school_id = me and l.session = v_s),
    'students', coalesce((select jsonb_agg(jsonb_build_object('id', q.id, 'full_name', q.full_name, 'admission_no', q.admission_no, 'father_name', q.father_name,
        'class_id', q.class_id, 'class_name', q.class_name, 'section', q.section, 'is_new', q.f->'is_new',
        'fee', (q.f->>'year_total')::numeric - (q.f->>'old_due')::numeric, 'concession', q.f->'concession',
        'receipts', (q.f->>'paid')::numeric - (q.f->>'old_paid')::numeric, 'paid', q.f->'old_paid', 'prev_due', q.f->'old_due',
        'note', o.note, 'by', o.updated_by, 'at', o.updated_at) order by q.sort_order, q.section nulls first, q.full_name)
      from (select s.id, s.full_name, s.admission_no, s.father_name, s.section, c.id as class_id, c.name as class_name, c.sort_order, public._fee_calc(s.id, v_s, v_today) as f
              from public.students s join public.classes c on c.id = s.class_id where s.school_id = me and s.is_active
             offset 0) q   -- offset 0: the fees of each child are worked out once, not once for every column
      left join public.fee_opening o on o.student_id = q.id and o.session = v_s), '[]'::jsonb));
end $$;
