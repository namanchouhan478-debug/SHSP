-- =====================================================================
--  100  HOMEWORK of the day: one line for a class, a subject and a day
--   Written in the app (menu: Homework) or said to Saathi. No child's name is ever in it, so
--   everybody in the school may read it. Parents see it on their page (51) for their child's class.
--   homework : class + subject + day -> what to do, until when, who gave it
--  Safe to run again.
-- =====================================================================
create table if not exists public.homework (
  id           bigint generated always as identity primary key,
  school_id    uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  session      text not null,
  class_id     integer not null references public.classes(id) on delete cascade,
  subject      text not null check (char_length(btrim(subject)) between 1 and 60),
  day          date not null,
  due          date not null,
  body         text not null check (char_length(body) between 2 and 600),
  teacher_name text not null check (char_length(teacher_name) between 1 and 120),
  via          text not null default 'app' check (via in ('app', 'saathi')),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now(),
  constraint homework_key unique (school_id, class_id, subject, day),
  constraint homework_due check (due >= day and due <= day + 60)
);
create index if not exists homework_day_idx on public.homework (school_id, day);
create index if not exists homework_class_idx on public.homework (class_id, day);
do $$
begin
  alter table public.homework enable row level security;
  revoke all on public.homework from anon, public, authenticated;
  grant select, insert, update, delete on public.homework to tenant_fn;
  drop trigger if exists a0_tenant_fill on public.homework;
  create trigger a0_tenant_fill before insert on public.homework for each row execute function public._tenant_fill();
  drop trigger if exists a0_tenant_lock on public.homework;
  create trigger a0_tenant_lock before update of school_id on public.homework for each row execute function public._tenant_lock();
  drop policy if exists tenant_fn_all on public.homework;
  create policy tenant_fn_all on public.homework for all to tenant_fn using (school_id = (select public.current_school_id())) with check (school_id = (select public.current_school_id()));
end $$;

-- the next day the school is open for this class (Sunday and the holidays are left out)
create or replace function public._hw_next(p_school uuid, p_day date)
returns date language sql stable security definer set search_path = public as $$
  select coalesce((select g::date from generate_series(p_day + 1, p_day + 30, interval '1 day') g where extract(isodow from g) < 7
    and not exists (select 1 from public.attendance_holidays h where h.school_id = p_school and h.date = g::date) order by g limit 1), p_day + 1) $$;
revoke all on function public._hw_next(uuid, date) from public, anon, authenticated;
grant execute on function public._hw_next(uuid, date) to tenant_fn;

-- writes one line (the same class, subject and day is replaced). Used by the app and by Saathi
create or replace function public._hw_put(p_school uuid, p_class integer, p_subject text, p_day date, p_due date, p_body text, p_teacher text, p_via text)
returns public.homework language plpgsql security definer set search_path = public as $$
declare v_b text := btrim(regexp_replace(coalesce(p_body, ''), '[ \t]+', ' ', 'g')); v_s text := btrim(coalesce(p_subject, '')); r public.homework; v_due date;
begin
  if not exists (select 1 from public.classes where id = p_class and school_id = p_school and is_active) then raise exception 'Class not found'; end if;
  if char_length(v_s) not between 1 and 60 then raise exception 'Choose the subject'; end if;
  if char_length(v_b) < 2 then raise exception 'Write the homework'; end if;
  if char_length(v_b) > 600 then raise exception 'The homework is too long (600 letters at most)'; end if;
  v_due := coalesce(p_due, public._hw_next(p_school, p_day));
  if v_due < p_day or v_due > p_day + 60 then raise exception 'The last date is not right'; end if;
  insert into public.homework (school_id, session, class_id, subject, day, due, body, teacher_name, via)
    values (p_school, public._nb_session(p_day), p_class, v_s, p_day, v_due, v_b, p_teacher, p_via)
    on conflict on constraint homework_key do update set body = excluded.body, due = excluded.due, teacher_name = excluded.teacher_name, via = excluded.via, updated_at = now()
    returning * into r;
  return r;
end $$;
revoke all on function public._hw_put(uuid, integer, text, date, date, text, text, text) from public, anon, authenticated;
grant execute on function public._hw_put(uuid, integer, text, date, date, text, text, text) to tenant_fn;

-- ---- the app --------------------------------------------------------
create or replace function public.hw_day(p_day date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid; d date := least(coalesce(p_day, public._nb_today()), public._nb_today());
begin
  perform public._nb_user(); me := public.current_school_id();
  return jsonb_build_object('day', d, 'next', public._hw_next(me, d),
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', h.id, 'class_id', h.class_id, 'subject', h.subject, 'body', h.body, 'due', h.due, 'teacher', h.teacher_name, 'via', h.via, 'at', h.updated_at) order by c.sort_order, h.subject)
      from public.homework h join public.classes c on c.id = h.class_id where h.school_id = me and h.day = d), '[]'::jsonb),
    'days', coalesce((select jsonb_agg(jsonb_build_object('d', z.day, 'n', z.n) order by z.day desc) from (select day, count(*) n from public.homework where school_id = me and day > d - 14 group by 1) z), '[]'::jsonb));
end $$;

-- p = { class_id, subject, day, due, body, teacher }
create or replace function public.hw_save(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare me public.profiles; sch uuid; v_role text; v_t text := btrim(coalesce(p->>'teacher', '')); v_d date; v_due date; r public.homework; t0 date := public._nb_today();
begin
  me := public._nb_user(); sch := public.current_school_id(); v_role := public.my_role();
  begin v_d := coalesce(nullif(p->>'day', '')::date, t0); v_due := nullif(p->>'due', '')::date; exception when others then raise exception 'The date is not valid'; end;
  if v_role = 'teacher' then
    if not exists (select 1 from public.teacher_directory where school_id = sch and name = v_t and is_active) then raise exception 'Please select your name first'; end if;
    if v_d < t0 - 2 then raise exception 'Only the last two days can be changed'; end if;
  elsif v_t = '' then v_t := me.full_name; end if;
  if v_d > t0 or v_d < t0 - 60 then raise exception 'The date is not right'; end if;
  r := public._hw_put(sch, (p->>'class_id')::int, p->>'subject', v_d, v_due, p->>'body', v_t, 'app');
  return jsonb_build_object('id', r.id, 'due', r.due);
end $$;

create or replace function public.hw_delete(p_id bigint)
returns void language plpgsql security definer set search_path = public as $$
declare r public.homework;
begin
  perform public._nb_user();
  delete from public.homework where id = p_id and school_id = public.current_school_id() and (public.my_role() = 'admin' or day >= public._nb_today() - 2) returning * into r;
  if r.id is null then raise exception 'This homework was not found, or it is too old to delete'; end if;
  perform public._audit('HOMEWORK_DELETED', 'homework', r.id::text, jsonb_build_object('class_id', r.class_id, 'subject', r.subject, 'day', r.day, 'body', r.body, 'teacher', r.teacher_name));
end $$;
do $$
declare f text;
begin
  foreach f in array array['public.hw_day(date)', 'public.hw_save(jsonb)', 'public.hw_delete(bigint)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- ---- Saathi ----------------------------------------------------------
-- get {c, s?, d?}   the homework of a class: everybody may ask, there is no child in it
-- left              the classes without any homework today
-- mine              what this teacher gave today
-- what {c, s?}      who teaches what: fills in the class or the subject the teacher did not say; and what is already written
-- save {c, s, text, due?}  only a teacher whose face is known, after the read-out and the yes
-- del {c, s}        only the teacher's own line of today
create or replace function public.saathi_hw(p_key text, p_who integer, p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m public.saathi_machines; a text := p->>'a'; v_t public.teacher_directory; cid int; cso int; d date := public._nb_today(); dd date; v_s text := nullif(btrim(coalesce(p->>'s', '')), ''); r public.homework; v_due date; n int;
begin
  if p_key is null or char_length(p_key) > 60 or p is null or pg_column_size(p) > 6000 then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  select * into m from public.saathi_machines where key_hash = public._fp_key_hash(p_key) and is_active;
  if m.id is null or not exists (select 1 from public.schools z where z.id = m.school_id and z.status = 'active') then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  if coalesce(p->>'c', '') ~ '^\d{1,2}$' then
    select id, sort_order into cid, cso from public.classes where school_id = m.school_id and sort_order = (p->>'c')::int and is_active limit 1;
    if cid is null then return jsonb_build_object('ok', false, 'e', 'class'); end if; end if;
  if v_s is not null then
    v_s := coalesce((select min(x.subject) from (select subject from public.teaching_assignments where school_id = m.school_id union select subject from public.homework where school_id = m.school_id) x
      where lower(regexp_replace(x.subject, '[^[:alnum:]]', '', 'g')) = lower(regexp_replace(v_s, '[^[:alnum:]]', '', 'g'))), v_s); end if;
  if a = 'get' then
    if cid is null then return jsonb_build_object('ok', false, 'e', 'class'); end if;
    if coalesce(p->>'d', '') ~ '^20\d\d-\d\d-\d\d$' then begin dd := least((p->>'d')::date, d); exception when others then dd := null; end;
    else select max(h.day) into dd from public.homework h where h.school_id = m.school_id and h.class_id = cid and h.day > d - 8; end if;
    return jsonb_build_object('ok', true, 'so', cso, 'd', dd, 'today', d, 'next', public._hw_next(m.school_id, d), 'list', coalesce((select jsonb_agg(jsonb_build_object('s', h.subject, 'a', h.body, 'due', h.due, 'by', h.teacher_name) order by h.created_at) from public.homework h
      where h.school_id = m.school_id and h.class_id = cid and h.day = dd and (v_s is null or h.subject = v_s)), '[]'::jsonb));
  end if;
  if a = 'left' then
    return jsonb_build_object('ok', true, 'd', d, 'n', (select count(*) from public.homework h where h.school_id = m.school_id and h.day = d),
      'list', coalesce((select jsonb_agg(k.sort_order order by k.sort_order) from public.classes k where k.school_id = m.school_id and k.is_active and exists (select 1 from public.students s where s.class_id = k.id and s.is_active)
        and not exists (select 1 from public.homework h where h.class_id = k.id and h.day = d)), '[]'::jsonb));
  end if;
  -- from here on a teacher whose face the machine knows
  select * into v_t from public.teacher_directory t where t.id = p_who and t.school_id = m.school_id and t.is_active;
  if v_t.id is null or not coalesce(m.info->'faces', '[]'::jsonb) @> to_jsonb(p_who) then return jsonb_build_object('ok', false, 'e', 'face'); end if;
  if a = 'mine' then
    return jsonb_build_object('ok', true, 'd', d, 'list', coalesce((select jsonb_agg(jsonb_build_object('so', k.sort_order, 's', h.subject, 'a', h.body, 'due', h.due) order by h.created_at) from public.homework h join public.classes k on k.id = h.class_id
      where h.school_id = m.school_id and h.day = d and h.teacher_name = v_t.name), '[]'::jsonb));
  elsif a = 'what' then
    return jsonb_build_object('ok', true, 'next', public._hw_next(m.school_id, d),
      'list', coalesce((select jsonb_agg(distinct jsonb_build_object('so', k.sort_order, 's', x.subject)) from public.teaching_assignments x join public.classes k on k.id = x.class_id and k.is_active
        where x.school_id = m.school_id and x.teacher_name = v_t.name and (cid is null or x.class_id = cid) and (v_s is null or x.subject = v_s)), '[]'::jsonb),
      'old', (select jsonb_build_object('a', h.body, 'by', h.teacher_name) from public.homework h where h.school_id = m.school_id and h.class_id = cid and h.subject = v_s and h.day = d));
  elsif a = 'save' then
    if m.settings->'likh' = 'false'::jsonb then return jsonb_build_object('ok', false, 'e', 'likh'); end if;
    if cid is null then return jsonb_build_object('ok', false, 'e', 'class'); end if;
    if v_s is null or char_length(btrim(coalesce(p->>'text', ''))) not between 2 and 600 then return jsonb_build_object('ok', false, 'e', 'text'); end if;
    select count(*) into n from public.homework h where h.school_id = m.school_id and h.day = d and h.via = 'saathi'; if n >= 200 then return jsonb_build_object('ok', false, 'e', 'limit'); end if;
    begin v_due := nullif(p->>'due', '')::date; exception when others then v_due := null; end;
    if v_due < d or v_due > d + 60 then v_due := null; end if;
    r := public._hw_put(m.school_id, cid, v_s, d, v_due, p->>'text', v_t.name, 'saathi');
    return jsonb_build_object('ok', true, 'id', r.id, 'due', r.due);
  elsif a = 'del' then
    delete from public.homework h where h.school_id = m.school_id and h.day = d and h.teacher_name = v_t.name and h.class_id = cid and h.subject = v_s returning * into r;
    return jsonb_build_object('ok', r.id is not null, 'e', case when r.id is null then 'gone' end);
  end if;
  return jsonb_build_object('ok', false, 'e', 'what');
end $$;
revoke all on function public.saathi_hw(text, integer, jsonb) from public;
grant execute on function public.saathi_hw(text, integer, jsonb) to anon, authenticated;

-- ---- the parents' page: the homework of the child's class, the last 7 days ----
do $patch$
declare d text := pg_get_functiondef('public.parent_view(text,text,uuid)'::regprocedure); a text := $a$    'fees', fee, 'exams', v_exams,$a$;
begin
  if position('public.homework' in d) > 0 then return; end if;
  if length(d) - length(replace(d, a, '')) <> length(a) then raise exception 'does not fit: parent_view'; end if;
  execute replace(d, a, $b$    'hw', (select coalesce(jsonb_agg(jsonb_build_object('d', h.day, 's', h.subject, 'b', h.body, 'due', h.due) order by h.day desc, h.subject), '[]')
             from public.homework h where h.school_id = me and h.class_id = st.class_id and h.day > v_today - 7),
$b$ || a);
end $patch$;
notify pgrst, 'reload schema';
