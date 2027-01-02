-- 103: Saathi tells whose notebooks are complete: from the weekly notebook check in SHSP. Only to a teacher whose face the machine knows.
-- p: a = class (c, s) | kid (names, c) | left (who has not checked yet; mine = true: only the asker)
create or replace function public.saathi_nb(p_key text, p_who integer, p jsonb)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare m public.saathi_machines; a text := p->>'a'; v_t public.teacher_directory; cid int; cso int; d date := public._nb_today(); ss text; v_s text := nullif(btrim(coalesce(p->>'s', '')), ''); v jsonb; sid uuid; v_from date; wk date; i int;
begin
  if p_key is null or char_length(p_key) > 60 or p is null or pg_column_size(p) > 3000 then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  select * into m from public.saathi_machines where key_hash = public._fp_key_hash(p_key) and is_active;
  if m.id is null or not exists (select 1 from public.schools z where z.id = m.school_id and z.status = 'active') then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  select * into v_t from public.teacher_directory t where t.id = p_who and t.school_id = m.school_id and t.is_active;
  if v_t.id is null or not coalesce(m.info->'faces', '[]'::jsonb) @> to_jsonb(p_who) then return jsonb_build_object('ok', false, 'e', 'face'); end if;
  ss := public._nb_session(d);
  if coalesce(p->>'c', '') ~ '^\d{1,2}$' then
    select id, sort_order into cid, cso from public.classes where school_id = m.school_id and sort_order = (p->>'c')::int and is_active limit 1;
    if cid is null then return jsonb_build_object('ok', false, 'e', 'class'); end if; end if;
  if v_s is not null then
    select min(x.subject) into v_s from (select subject from public.teaching_assignments where school_id = m.school_id union select subject from public.nb_checks where school_id = m.school_id) x
     where lower(regexp_replace(x.subject, '[^[:alnum:]]', '', 'g')) = lower(regexp_replace(v_s, '[^[:alnum:]]', '', 'g')); end if;

  if a = 'class' then
    if cid is null then   -- no class named: the class she is class teacher of
      select id, sort_order into cid, cso from public.classes c where c.school_id = m.school_id and c.is_active and lower(regexp_replace(btrim(c.class_teacher), '\s+', ' ', 'g')) = lower(regexp_replace(btrim(v_t.name), '\s+', ' ', 'g')) order by c.sort_order desc limit 1;
      if cid is null then return jsonb_build_object('ok', false, 'e', 'class'); end if; end if;
    return (with k as (select distinct on (q.subject) q.id, q.subject, q.week, q.teacher_name from public.nb_checks q where q.school_id = m.school_id and q.class_id = cid and q.session = ss and (v_s is null or q.subject = v_s) order by q.subject, q.week desc),
      b as (select s.full_name n, jsonb_agg(jsonb_build_object('s', k.subject, 'st', x.status) order by k.subject) l, count(*) z from k join public.nb_marks x on x.check_id = k.id join public.students s on s.id = x.student_id and s.is_active and s.class_id = cid group by s.id, s.full_name)
      select jsonb_build_object('ok', true, 'so', cso, 's', v_s, 'total', (select count(*) from public.students s where s.class_id = cid and s.is_active),
        'subs', coalesce((select jsonb_agg(jsonb_build_object('s', k.subject, 'w', k.week, 'by', k.teacher_name) order by k.week desc, k.subject) from k), '[]'::jsonb),
        'bad', coalesce((select jsonb_agg(jsonb_build_object('n', b.n, 'l', b.l) order by b.z desc, b.n) from b), '[]'::jsonb),
        'good', coalesce((select jsonb_agg(s.full_name order by s.full_name) from public.students s where s.class_id = cid and s.is_active and not exists (select 1 from k join public.nb_marks x on x.check_id = k.id where x.student_id = s.id)), '[]'::jsonb)));
  elsif a = 'kid' then
    v := public._saathi_kids(m.school_id, p->'names', cid);
    if jsonb_array_length(v) = 0 then return jsonb_build_object('ok', false, 'e', 'nobody'); end if;
    if jsonb_array_length(v) > 1 then return jsonb_build_object('ok', true, 'count', jsonb_array_length(v), 'many', (select jsonb_agg(z - 'id') from (select z from jsonb_array_elements(v) z limit 6) q)); end if;
    sid := (v->0->>'id')::uuid;
    select i2.admission_date into v_from from public.student_ids i2 where i2.student_id = sid;   -- checks before the child came do not count
    return (select jsonb_build_object('ok', true, 'n', s.full_name, 'so', c.sort_order, 'subs', coalesce((select jsonb_agg(jsonb_build_object('s', q.subject, 'w', q.week, 'st', coalesce(x.status, 'done'), 'c', x.comment) order by q.subject)
        from (select distinct on (q.subject) q.id, q.subject, q.week from public.nb_checks q where q.school_id = m.school_id and q.class_id = s.class_id and q.session = ss and (v_s is null or q.subject = v_s) and (v_from is null or q.week + 6 >= v_from) order by q.subject, q.week desc) q
        left join public.nb_marks x on x.check_id = q.id and x.student_id = s.id), '[]'::jsonb)) from public.students s join public.classes c on c.id = s.class_id where s.id = sid);
  elsif a = 'left' then
    wk := date_trunc('week', d)::date; i := 0;   -- a week in which the school has not been open yet is not counted
    while i < 5 and not exists (select 1 from generate_series(wk, least(d, wk + 5), interval '1 day') g where not exists (select 1 from public.attendance_holidays h where h.school_id = m.school_id and h.date = g::date)) loop wk := wk - 7; i := i + 1; end loop;
    return (with e as (select ta.class_id, ta.subject, min(ta.teacher_name) t from public.teaching_assignments ta where ta.school_id = m.school_id group by 1, 2),
      x as (select e.t, c.sort_order so, e.subject s, exists (select 1 from public.nb_checks q where q.school_id = m.school_id and q.class_id = e.class_id and q.subject = e.subject and q.week = wk) done
              from e join public.classes c on c.id = e.class_id and c.is_active left join public.nb_plan p2 on p2.school_id = m.school_id and p2.session = ss and p2.class_id = e.class_id and p2.subject = e.subject
             where coalesce(p2.weekly, e.subject not in ('Computer', 'GK')) and (cid is null or e.class_id = cid)
               and (coalesce(p->>'mine', '') <> 'true' or lower(btrim(e.t)) = lower(btrim(v_t.name)))
               and not exists (select 1 from public.nb_excused z where z.school_id = m.school_id and z.week = wk and z.teacher_name = e.t))
      select jsonb_build_object('ok', true, 'week', wk, 'this', wk = date_trunc('week', d)::date, 'all', count(*), 'done', count(*) filter (where done),
        'list', coalesce((select jsonb_agg(jsonb_build_object('t', y.t, 'k', y.k, 'l', y.l) order by y.k desc, y.t) from (select t, count(*) k, jsonb_agg(jsonb_build_object('so', so, 's', s) order by so, s) l from x where not done group by t) y), '[]'::jsonb)) from x);
  end if;
  return jsonb_build_object('ok', false, 'e', 'what');
end $$;
revoke all on function public.saathi_nb(text, integer, jsonb) from public;
grant execute on function public.saathi_nb(text, integer, jsonb) to anon, authenticated;
