-- Fee reminder on WhatsApp: one message for the whole family (brothers and sisters together),
-- with last session's balance, every instalment that is still due, and the total.
create or replace function public.fees_family_due(p_students uuid[], p_session text default null, p_asof date default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_s text := public._fee_session(p_session); v_asof date := coalesce(p_asof, (now() at time zone 'Asia/Kolkata')::date);
        done uuid[] := '{}'; fam uuid[]; sid uuid; r record; v jsonb; kids jsonb; out jsonb := '[]'; tot numeric;
begin
  perform public._fee_office();
  if coalesce(array_length(p_students, 1), 0) > 1500 then raise exception 'Too many students at once'; end if;
  foreach sid in array coalesce(p_students, '{}') loop
    if sid = any (done) then continue; end if;
    fam := public._parent_family(sid); if not sid = any (fam) then fam := fam || sid; end if;
    kids := '[]'; tot := 0;
    for r in select s.id, s.full_name, s.father_name, s.parent_phone, c.name as class_name, case when h.student_id is not null then h.section else s.section end as section
               from public.students s left join public.student_sessions h on h.student_id = s.id and h.session = v_s
               join public.classes c on c.id = coalesce(h.class_id, s.class_id)
              where s.id = any (fam) order by c.sort_order desc, s.full_name loop
      done := done || r.id;
      v := public._fee_calc(r.id, v_s, v_asof);
      if (v->>'balance_now')::numeric <= 0 then continue; end if;
      tot := tot + (v->>'balance_now')::numeric;
      kids := kids || jsonb_build_object('id', r.id, 'full_name', r.full_name, 'father_name', r.father_name, 'parent_phone', r.parent_phone, 'class_name', r.class_name, 'section', r.section,
        'due', v->'balance_now', 'inst', (select coalesce(jsonb_agg(jsonb_build_object('name', e->>'name', 'old', coalesce((e->>'old')::boolean, false), 'amount', e->'amount', 'balance', e->'balance', 'due_date', e->>'due_date') order by n), '[]')
                                            from jsonb_array_elements(v->'installments') with ordinality z(e, n) where (e->>'is_due')::boolean and (e->>'balance')::numeric > 0));
    end loop;
    if tot > 0 then out := out || jsonb_build_object('kids', kids, 'total', tot); end if;
  end loop;
  return jsonb_build_object('as_of', v_asof, 'families', out);
end $$;
grant execute on function public._parent_family(uuid) to tenant_fn;
alter function public.fees_family_due(uuid[], text, date) owner to tenant_fn;
revoke all on function public.fees_family_due(uuid[], text, date) from public, anon;
grant execute on function public.fees_family_due(uuid[], text, date) to authenticated;

-- the calling link: a WhatsApp reminder is not a call, so the family stays in "today"
create or replace function public._fee_call_next(p_students uuid[], p_session text)
returns date language sql stable security definer set search_path = public as $$
  with f as (select next_date, created_at, kind, (created_at at time zone 'Asia/Kolkata')::date as d from public.fee_followups where student_id = any (p_students) and session = p_session),
  n as (select next_date, created_at from f where next_date is not null order by created_at desc limit 1)
  select n.next_date from n where not exists (select 1 from f where f.created_at > n.created_at and f.d >= n.next_date and f.kind <> 'whatsapp')
$$;
