-- Saathi Max: any question about the children (conditions put together), messages to exactly those homes, things noticed by herself,
-- a parent who proves himself with a code on the home's WhatsApp number, and the book of visitors. The last two are off until the admin ticks them.

-- ---------------------------------------------------------------- 1. any question: w = [{k, op, v, x, e}], all conditions together
create or replace function public._saathi_find(p_school uuid, w jsonb, p_fee boolean, p_ids boolean default false)
returns jsonb language plpgsql security definer set search_path to 'public', 'extensions' as $$
declare d date := (now() at time zone 'Asia/Kolkata')::date; v_ses text := public.academic_session_for(now()); v_from date := make_date(left(public.academic_session_for(now()), 4)::int, 4, 1);
        c jsonb; kk text; maps jsonb := '{}'; mp jsonb; cls int[]; er record; kr record; ex text; cnt int; q1 date; q2 date; srt text; dir text; lim int; conds jsonb := '[]'; rx text; r jsonb; ids uuid[]; v_l jsonb[] := '{}'; names jsonb := '{}';
begin
  if jsonb_typeof(w) is distinct from 'array' or jsonb_array_length(w) = 0 or jsonb_array_length(w) > 10 then return jsonb_build_object('ok', false, 'e', 'what'); end if;
  select coalesce(array_agg((z->>'v')::numeric::int), '{}') into cls from jsonb_array_elements(w) z where z->>'k' = 'class' and z->>'v' ~ '^\d{1,2}(\.0)?$';
  lim := 12;
  for c in select * from jsonb_array_elements(w) loop
    kk := c->>'k';
    if kk in ('class', 'show') then continue; end if;
    if kk = 'top' then lim := least(greatest(coalesce((c->>'v')::numeric::int, 5), 1), 60); continue; end if;
    if kk in ('att', 'abs', 'mark', 'sub', 'up', 'fee', 'comp', 'good', 'run', 'sort') then
      if kk = 'sort' then ex := coalesce(c->>'x', ''); if ex not in ('att', 'abs', 'mark', 'up', 'fee', 'comp', 'good', 'run') then continue; end if; c := c || jsonb_build_object('k', ex, 'x', '', 'sort', true, 'dir', case when c->>'op' in ('<', '<=') then 'asc' else 'desc' end); kk := ex; end if;
      if kk = 'fee' and not p_fee then return jsonb_build_object('ok', false, 'e', 'fees'); end if;
      c := c || jsonb_build_object('key', kk || ':' || coalesce(c->>'x', '') || ':' || coalesce(c->>'e', ''));
      if not maps ? (c->>'key') then
        mp := null; q1 := v_from; q2 := d;
        if coalesce(c->>'x', '') ~ '^20\d\d-(0[1-9]|1[0-2])$' then q1 := (c->>'x' || '-01')::date; q2 := least(d, (q1 + interval '1 month')::date - 1); elsif kk = 'abs' then q1 := date_trunc('month', d)::date; end if;
        if kk = 'att' then
          select jsonb_object_agg(z.student_id, round(100.0 * z.p / z.w)) into mp from (select q.student_id, sum(q.present_days) p, sum(q.working_days) w from public.monthly_summary q where q.school_id = p_school and q.working_days > 0 and q.month between q1 and q2 and (c->>'x' <> 'last' or q.month = (select max(y.month) from public.monthly_summary y where y.school_id = p_school and y.working_days > 0)) group by 1) z;
        elsif kk = 'abs' then
          select jsonb_object_agg(s.id, (select count(*) from public.attendance_marks am where am.student_id = s.id and am.date between q1 and q2 and am.status = 'absent')) into mp from public.students s where s.school_id = p_school and s.is_active;
        elsif kk in ('mark', 'up') then
          ex := coalesce(nullif(c->>'e', ''), nullif(c->>'x', ''), ''); v_l := '{}';
          for er in select * from public.result_exams x where x.school_id = p_school and x.session = v_ses and case ex when 'test1' then x.name ~* 'test ?1' when 'test2' then x.name ~* 'test ?2' when 'test3' then x.name ~* 'test ?3' when 'test4' then x.name ~* 'test ?4' when 'half' then x.kind = 'half_yearly' when 'annual' then x.kind = 'annual' else true end order by x.sort desc, x.id desc loop
            if kk = 'up' and cardinality(v_l) = 1 and (er.name ~* 'test') is distinct from (names->>'up' ~* 'test') then continue; end if;   -- a test is compared with a test
            mp := '{}'::jsonb;
            for kr in select id from public.classes where school_id = p_school and is_active and (cardinality(cls) = 0 or sort_order = any (cls)) loop
              mp := mp || coalesce((select jsonb_object_agg(z->>'student_id', round((z->>'percent')::numeric)) from jsonb_array_elements(public._result_calc(er.id, kr.id::smallint, null)) z where z->>'result' in ('pass', 'fail', 'supp') and z->>'percent' is not null), '{}'::jsonb);
            end loop;
            if mp = '{}'::jsonb then continue; end if;
            v_l := v_l || mp; if not names ? kk then names := names || jsonb_build_object(kk, er.name); else names := names || jsonb_build_object(kk || '2', er.name); end if;
            exit when kk = 'mark' or cardinality(v_l) = 2;
          end loop;
          if kk = 'up' then if cardinality(v_l) < 2 then mp := '{}'; else select jsonb_object_agg(z.key, z.value::numeric - (v_l[2]->>z.key)::numeric) into mp from jsonb_each_text(v_l[1]) z where v_l[2] ? z.key; end if; end if;
        elsif kk = 'sub' then
          rx := regexp_replace(lower(coalesce(c->>'x', '')), '[^a-z]', '', 'g'); ex := coalesce(c->>'e', '');
          for er in select * from public.result_exams x where x.school_id = p_school and x.session = v_ses and case ex when 'test1' then x.name ~* 'test ?1' when 'test2' then x.name ~* 'test ?2' when 'test3' then x.name ~* 'test ?3' when 'test4' then x.name ~* 'test ?4' when 'half' then x.kind = 'half_yearly' when 'annual' then x.kind = 'annual' else true end order by x.sort desc, x.id desc loop
            select jsonb_object_agg(z.student_id, z.v) into mp from (select q.student_id, max(round(100.0 * (coalesce(q.theory, 0) + coalesce(q.practical, 0)) / nullif(u.max_theory + coalesce(u.max_practical, 0), 0))) v from public.result_subjects u join public.result_marks q on q.subject_id = u.id where u.school_id = p_school and u.exam_id = er.id and not u.grade_only and not q.absent and (q.theory is not null or q.practical is not null) and regexp_replace(lower(u.subject), '[^a-z]', '', 'g') = rx group by 1) z where z.v is not null;
            if mp is not null then names := names || jsonb_build_object('sub', er.name); exit; end if;
          end loop;
        elsif kk = 'fee' then
          select jsonb_object_agg(z.id, z.b) into mp from (select s.id, (public._fee_calc(s.id, v_ses, d)->>'balance_now')::numeric b from public.students s join public.classes k on k.id = s.class_id where s.school_id = p_school and s.is_active and (cardinality(cls) = 0 or k.sort_order = any (cls))) z;
        elsif kk in ('comp', 'good') then
          select jsonb_object_agg(s.id, (select count(*) from public.complaints z where z.student_id = s.id and z.academic_session = v_ses and not coalesce(z.is_archived, false) and (coalesce(z.record_type, '') = 'appreciation') = (kk = 'good') and (c->>'x' is null or c->>'x' !~ '^20\d\d-(0[1-9]|1[0-2])$' or coalesce(z.complaint_date, z.created_at::date) between q1 and q2))) into mp from public.students s where s.school_id = p_school and s.is_active;
        elsif kk = 'run' then
          select jsonb_object_agg(s.id, (select count(*) from (select bool_and(coalesce(am.status in ('absent', 'leave'), false)) over (order by z.date desc) x from (select ad.date from public.attendance_days ad where ad.class_id = s.class_id and ad.total > 0 and ad.date <= d order by ad.date desc limit 25) z left join public.attendance_marks am on am.student_id = s.id and am.date = z.date) v1 where v1.x)) into mp from public.students s where s.school_id = p_school and s.is_active;
        end if;
        maps := maps || jsonb_build_object(c->>'key', coalesce(mp, '{}'::jsonb));
      end if;
      if srt is null or (c->>'sort')::boolean then srt := c->>'key'; dir := coalesce(c->>'dir', case when c->>'op' in ('<', '<=') then 'asc' else 'desc' end); end if;
    elsif kk not in ('sex', 'med', 'sec', 'bus', 'rte', 'new', 'bday', 'today', 'paper') then return jsonb_build_object('ok', false, 'e', 'what');
    end if;
    conds := conds || jsonb_build_array(c);
  end loop;
  with a as (
    select s.id, s.full_name n, k.sort_order so, s.section sec from public.students s join public.classes k on k.id = s.class_id
     where s.school_id = p_school and s.is_active and (cardinality(cls) = 0 or k.sort_order = any (cls))
       and not exists (select 1 from jsonb_array_elements(conds) z where not coalesce(case
         when z->>'sort' = 'true' then maps->(z->>'key') ? s.id::text
         when z ? 'key' then (select case z->>'op' when '<' then q.v < g.v when '<=' then q.v <= g.v when '>' then q.v > g.v when '>=' then q.v >= g.v when '=' then q.v = g.v else q.v > 0 end from (select (maps->(z->>'key')->>s.id::text)::numeric v) q, (select coalesce((z->>'v')::numeric, 0) v) g where q.v is not null)
         when z->>'k' = 'sex' then lower(left(coalesce(s.gender, ''), 1)) = left(lower(coalesce(z->>'x', '')), 1)
         when z->>'k' = 'med' then lower(coalesce(s.medium, '')) like left(lower(coalesce(z->>'x', '-')), 3) || '%'
         when z->>'k' = 'sec' then lower(coalesce(s.section, '')) = lower(coalesce(z->>'x', '-'))
         when z->>'k' = 'bus' then exists (select 1 from public.bus_students b where b.student_id = s.id) = (coalesce(z->>'op', '=') <> '<')
         when z->>'k' = 'rte' then exists (select 1 from public.rte_students b where b.student_id = s.id) = (coalesce(z->>'op', '=') <> '<')
         when z->>'k' = 'new' then exists (select 1 from public.student_new b where b.student_id = s.id and b.session = v_ses) = (coalesce(z->>'op', '=') <> '<')
         when z->>'k' = 'bday' then extract(month from s.date_of_birth) = coalesce(nullif((z->>'v')::numeric, 0), extract(month from d))
         when z->>'k' = 'paper' then exists (select 1 from public.student_documents b where b.student_id = s.id and b.status = 'pending' and (coalesce(z->>'x', '') = '' or b.doc_name ~* case z->>'x' when 'tc' then 'transfer|\mtc\M' when 'aad' then 'aadha' when 'sam' then 'samagra' when 'bir' then 'birth' when 'cas' then 'caste' when 'inc' then 'income' when 'ban' then 'bank|passbook' when 'pho' then 'photo' when 'mar' then 'mark' else '$^' end))
         when z->>'k' = 'today' then exists (select 1 from public.attendance_days ad left join public.attendance_marks am on am.student_id = s.id and am.date = ad.date where ad.class_id = s.class_id and ad.date = d and ad.total > 0 and case z->>'x' when 'a' then am.status in ('absent', 'leave') else coalesce(am.status, 'present') not in ('absent', 'leave') end)
         end, false))),
  o as (select a.*, (maps->srt->>a.id::text)::numeric sv from a)
  select jsonb_build_object('ok', true, 'n', (select count(*) from o), 'by', (select coalesce(jsonb_agg(jsonb_build_object('so', z.so, 'v', z.v) order by z.so), '[]'::jsonb) from (select so, count(*) v from o group by so) z),
           'avg', case when srt is not null then (select round(avg(sv)) from o) end, 'sum', case when srt like 'fee:%' then (select sum(sv) from o) end, 'srt', srt, 'names', names,
           'list', coalesce((select jsonb_agg(jsonb_build_object('n', z.n, 'so', z.so, 'v', (select jsonb_object_agg(m.key, m.value->z.id::text) from jsonb_each(maps) m where m.value ? z.id::text)) order by z.o) from (select o.*, row_number() over (order by case when dir = 'asc' then sv end nulls last, case when dir = 'desc' then sv end desc nulls last, so, n) o from o) z where z.o <= lim), '[]'::jsonb)),
         (select array_agg(id) from o) into r, ids;
  if p_ids then r := r || jsonb_build_object('ids', to_jsonb(coalesce(ids, '{}'))); end if;
  return r;
end $$;
revoke all on function public._saathi_find(uuid, jsonb, boolean, boolean) from public, anon, authenticated;

-- ---------------------------------------------------------------- 2. things she notices by herself today
create or replace function public._saathi_alerts(p_school uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  with d as (select (now() at time zone 'Asia/Kolkata')::date d, extract(hour from now() at time zone 'Asia/Kolkata') h),
  k as (select c.id, c.sort_order so from public.classes c where c.school_id = p_school and c.is_active),
  t as (select k.*, a.total, a.absent + a.on_leave ab, (select round(avg(100.0 * (q.absent + q.on_leave) / q.total)) from (select * from public.attendance_days z where z.class_id = k.id and z.total > 0 and z.date < d.d order by z.date desc limit 12) q) u from k cross join d join public.attendance_days a on a.class_id = k.id and a.date = d.d and a.total > 0),
  dr as (select so, ab, total, u from t where total >= 6 and ab >= 4 and 100.0 * ab / total >= coalesce(u, 15) + 25),
  cm as (select k.so, count(*) n from k join public.students s on s.class_id = k.id join public.complaints z on z.student_id = s.id cross join d where coalesce(z.complaint_date, (z.created_at at time zone 'Asia/Kolkata')::date) = d.d and coalesce(z.record_type, '') <> 'appreciation' group by 1 having count(*) >= 5),
  bk as (select s.full_name n, k.so, r.run from t join k on k.id = t.id join public.students s on s.class_id = k.id and s.is_active cross join d
          cross join lateral (select count(*) run from (select bool_and(coalesce(am.status in ('absent', 'leave'), false)) over (order by z.date desc) x from (select ad.date from public.attendance_days ad where ad.class_id = k.id and ad.total > 0 and ad.date < d.d order by ad.date desc limit 30) z left join public.attendance_marks am on am.student_id = s.id and am.date = z.date) v1 where v1.x) r
         where r.run >= 5 and not exists (select 1 from public.attendance_marks am where am.student_id = s.id and am.date = d.d and am.status in ('absent', 'leave')))
  select jsonb_build_object('ok', true, 'drop', coalesce((select jsonb_agg(jsonb_build_object('so', so, 'a', ab, 't', total, 'u', u) order by 1.0 * ab / total desc) from dr), '[]'::jsonb),
    'comp', coalesce((select jsonb_agg(jsonb_build_object('so', so, 'v', n) order by n desc) from cm), '[]'::jsonb),
    'back', coalesce((select jsonb_agg(to_jsonb(bk) order by run desc, n) from (select * from bk order by run desc, n limit 6) bk), '[]'::jsonb)) $$;
revoke all on function public._saathi_alerts(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------- 3. the book of visitors
create table if not exists public.saathi_visits (
  id bigint generated always as identity primary key, school_id uuid not null references public.schools(id) on delete cascade, machine_id bigint references public.saathi_machines(id) on delete set null,
  name text check (char_length(name) <= 80), purpose text not null check (purpose in ('admission', 'fees', 'meet', 'paper', 'complaint', 'other')), whom integer references public.teacher_directory(id) on delete set null, note text check (char_length(note) <= 300), at timestamptz not null default now());
create index if not exists saathi_visits_school on public.saathi_visits (school_id, at desc);
create index if not exists saathi_visits_whom on public.saathi_visits (whom);
create index if not exists saathi_visits_machine on public.saathi_visits (machine_id);
alter table public.saathi_visits enable row level security; revoke all on public.saathi_visits from public, anon, authenticated;

-- ---------------------------------------------------------------- 4. one door for these questions
create or replace function public.saathi_ext(p_key text, p_who integer, p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m public.saathi_machines; a text := p->>'a'; v_known boolean; v_open boolean; v_admin uuid; v_name text; n int; r jsonb;
begin
  if p_key is null or char_length(p_key) > 60 or p is null or pg_column_size(p) > 5000 then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  select * into m from public.saathi_machines where key_hash = public._fp_key_hash(p_key) and is_active;
  if m.id is null or not exists (select 1 from public.schools z where z.id = m.school_id and z.status = 'active') then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  v_open := coalesce(m.settings->'open' = 'true'::jsonb, false);
  v_known := p_who is not null and coalesce(m.info->'faces', '[]'::jsonb) @> to_jsonb(p_who) and exists (select 1 from public.teacher_directory t where t.id = p_who and t.school_id = m.school_id and t.is_active);
  -- a visitor says himself who he is: no known face needed, but the switch, and not more than 80 in a day
  if a = 'visit' then
    if not coalesce(m.settings->'recep' = 'true'::jsonb, false) then return jsonb_build_object('ok', false, 'e', 'off'); end if;
    if (select count(*) from public.saathi_visits z where z.school_id = m.school_id and z.at > now() - interval '20 hours') >= 80 then return jsonb_build_object('ok', false, 'e', 'limit'); end if;
    v_name := nullif(left(btrim(regexp_replace(coalesce(p->>'name', ''), '[0-9<>@#*/|{}()_=+%&;:"\\]', '', 'g')), 80), '');
    insert into public.saathi_visits (school_id, machine_id, name, purpose, whom, note) values (m.school_id, m.id, v_name, case when p->>'purpose' in ('admission', 'fees', 'meet', 'paper', 'complaint') then p->>'purpose' else 'other' end,
      (select id from public.teacher_directory t where t.id = case when p->>'whom' ~ '^\d{1,9}$' then (p->>'whom')::int end and t.school_id = m.school_id), nullif(left(btrim(coalesce(p->>'note', '')), 300), '')) returning id into n;
    delete from public.saathi_visits where school_id = m.school_id and at < now() - interval '90 days';
    return jsonb_build_object('ok', true, 'id', n);
  end if;
  -- with "Everybody" on, an unknown person may hear a number, never a list of names
  if not v_known and not (v_open and a = 'find' and jsonb_typeof(p->'w') = 'array' and exists (select 1 from jsonb_array_elements(p->'w') z where z->>'k' = 'show' and z->>'x' in ('count', 'avg'))) then return jsonb_build_object('ok', false, 'e', 'face'); end if;
  select id into v_admin from public.profiles where school_id = m.school_id and role = 'admin' and is_active order by created_at limit 1;
  perform set_config('request.jwt.claim.sub', v_admin::text, true), set_config('request.jwt.claims', jsonb_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  if a = 'find' then r := public._saathi_find(m.school_id, p->'w', v_known and coalesce(m.settings->'fees', '[]'::jsonb) @> to_jsonb(p_who)); return case when v_known then r else r - 'list' end; end if;
  if a = 'alerts' then return public._saathi_alerts(m.school_id); end if;
  if a = 'visits' then return jsonb_build_object('ok', true, 'list', coalesce((select jsonb_agg(jsonb_build_object('n', z.name, 'p', z.purpose, 'w', (select name from public.teacher_directory where id = z.whom), 'note', z.note, 'at', to_char(z.at at time zone 'Asia/Kolkata', 'HH24:MI')) order by z.at desc) from public.saathi_visits z where z.school_id = m.school_id and (z.at at time zone 'Asia/Kolkata')::date = (now() at time zone 'Asia/Kolkata')::date), '[]'::jsonb)); end if;
  return jsonb_build_object('ok', false, 'e', 'what');
end $$;
revoke all on function public.saathi_ext(text, integer, jsonb) from public;
grant execute on function public.saathi_ext(text, integer, jsonb) to anon, authenticated;

-- ---------------------------------------------------------------- 5. a parent proves himself: a code goes to the WhatsApp number that the school has for this child
create table if not exists public.saathi_otps (
  id bigint generated always as identity primary key, school_id uuid not null references public.schools(id) on delete cascade, machine_id bigint references public.saathi_machines(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade, code_hash text not null, tries int not null default 0,
  state text not null default 'draft' check (state in ('draft', 'sent', 'ok', 'bad', 'failed')), token_hash text, created_at timestamptz not null default now(), ok_at timestamptz);
create index if not exists saathi_otps_student on public.saathi_otps (student_id, created_at desc);
create index if not exists saathi_otps_school on public.saathi_otps (school_id, created_at desc);
create index if not exists saathi_otps_machine on public.saathi_otps (machine_id);
alter table public.saathi_otps enable row level security; revoke all on public.saathi_otps from public, anon, authenticated;

-- only for the server function saathi-send: it alone sees the code and the number
create or replace function public.saathi_otp_take(p_key text, p_names jsonb, p_c integer)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare m public.saathi_machines; v jsonb; cid int; ph text; s public.students; sc record; v_id bigint; v_code text; hh int := extract(hour from now() at time zone 'Asia/Kolkata'); b bytea;
begin
  select * into m from public.saathi_machines where key_hash = public._fp_key_hash(p_key) and is_active;
  if m.id is null then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  if not coalesce(m.settings->'parent' = 'true'::jsonb, false) then return jsonb_build_object('ok', false, 'e', 'off'); end if;
  if hh < 7 or hh >= 21 then return jsonb_build_object('ok', false, 'e', 'hour'); end if;
  if jsonb_typeof(p_names) is distinct from 'array' or jsonb_array_length(p_names) = 0 or pg_column_size(p_names) > 1000 then return jsonb_build_object('ok', false, 'e', 'name'); end if;
  if p_c is not null then select id into cid from public.classes where school_id = m.school_id and sort_order = p_c and is_active limit 1; if cid is null then return jsonb_build_object('ok', false, 'e', 'class'); end if; end if;
  v := public._saathi_kids(m.school_id, p_names, cid);
  if jsonb_array_length(v) = 0 then return jsonb_build_object('ok', false, 'e', 'nobody'); end if;
  if jsonb_array_length(v) > 1 then return jsonb_build_object('ok', false, 'e', case when cid is null then 'needclass' else 'fullname' end); end if;
  select * into s from public.students where id = (v->0->>'id')::uuid;
  ph := right(regexp_replace(coalesce(s.parent_phone, ''), '\D', '', 'g'), 10);
  if ph !~ '^[6-9]\d{9}$' then return jsonb_build_object('ok', false, 'e', 'nophone'); end if;
  perform pg_advisory_xact_lock(hashtextextended('sotp' || m.school_id::text, 0));
  if (select count(*) from public.saathi_otps z where z.student_id = s.id and z.created_at > now() - interval '12 hours') >= 3 or exists (select 1 from public.saathi_otps z where z.student_id = s.id and z.created_at > now() - interval '60 seconds')
     or (select count(*) from public.saathi_otps z where z.school_id = m.school_id and z.created_at > now() - interval '20 hours') >= 30 then return jsonb_build_object('ok', false, 'e', 'limit'); end if;
  select coalesce(ss.school_name, z.name) nm, z.code, z.wa_session, z.status, z.features into sc from public.schools z left join public.school_settings ss on ss.school_id = z.id where z.id = m.school_id;
  if sc.status <> 'active' or sc.features->'whatsapp' = 'false'::jsonb then return jsonb_build_object('ok', false, 'e', 'wa'); end if;
  b := gen_random_bytes(4); v_code := lpad(((get_byte(b, 0)::bigint * 16777216 + get_byte(b, 1) * 65536 + get_byte(b, 2) * 256 + get_byte(b, 3)) % 10000)::text, 4, '0');
  insert into public.saathi_otps (school_id, machine_id, student_id, code_hash) values (m.school_id, m.id, s.id, '-') returning id into v_id;
  update public.saathi_otps set code_hash = encode(digest(v_id::text || ':' || v_code, 'sha256'), 'hex') where id = v_id;
  delete from public.saathi_otps where school_id = m.school_id and created_at < now() - interval '30 days';
  return jsonb_build_object('ok', true, 'id', v_id, 'phone', ph, 'session', sc.wa_session, 'code', sc.code, 'body', format(E'*%s*\n\nविद्यालय की मशीन साथी से *%s* की जानकारी सुनने का कोड: *%s*\n\nयह कोड 5 मिनट तक चलेगा। यदि आप अभी विद्यालय में नहीं हैं, तो यह कोड किसी को मत बताइए।', upper(sc.nm), s.full_name, v_code));
end $$;
create or replace function public.saathi_otp_done(p_id bigint, p_state text)
returns void language sql security definer set search_path = public as $$ update public.saathi_otps set state = case when p_state in ('sent', 'maybe') then 'sent' else 'failed' end where id = p_id and state = 'draft' $$;
revoke all on function public.saathi_otp_take(text, jsonb, integer), public.saathi_otp_done(bigint, text) from public, anon, authenticated;
grant execute on function public.saathi_otp_take(text, jsonb, integer), public.saathi_otp_done(bigint, text) to service_role;
-- five tries, five minutes; then a token for ten minutes and for this one child only
create or replace function public.saathi_otp_check(p_key text, p_id bigint, p_code text)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare m public.saathi_machines; x public.saathi_otps; v_tok text;
begin
  select * into m from public.saathi_machines where key_hash = public._fp_key_hash(left(p_key, 60)) and is_active;
  if m.id is null then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  update public.saathi_otps set tries = tries + 1 where id = p_id and machine_id = m.id and state = 'sent' and tries < 5 and created_at > now() - interval '5 minutes 30 seconds' returning * into x;
  if x.id is null then return jsonb_build_object('ok', false, 'e', 'gone'); end if;
  if x.code_hash <> encode(digest(x.id::text || ':' || coalesce(p_code, ''), 'sha256'), 'hex') then
    if x.tries >= 5 then update public.saathi_otps set state = 'bad' where id = x.id; end if;
    return jsonb_build_object('ok', false, 'e', 'wrong', 'left', 5 - x.tries);
  end if;
  v_tok := encode(gen_random_bytes(18), 'hex');
  update public.saathi_otps set state = 'ok', ok_at = now(), token_hash = encode(digest(v_tok, 'sha256'), 'hex') where id = x.id;
  return jsonb_build_object('ok', true, 'tok', v_tok, 'n', (select full_name from public.students where id = x.student_id));
end $$;
revoke all on function public.saathi_otp_check(text, bigint, text) from public;
grant execute on function public.saathi_otp_check(text, bigint, text) to anon, authenticated;

-- the look-up of one child can be tied to one child by the database itself (never from outside)
do $patch$
declare d text := pg_get_functiondef('public.saathi_look(text,integer,jsonb)'::regprocedure); r record;
begin
  if position('saathi.sid' in d) = 0 then
    for r in select * from (values
      ($a$v_open boolean; v_known boolean;
begin$a$, $b$v_open boolean; v_known boolean; v_sid uuid := nullif(current_setting('saathi.sid', true), '')::uuid;
begin$b$),
      ($a$'think', 'cmp') and not v_open and not v_known then$a$, $b$'think', 'cmp') and not v_open and not v_known and (v_sid is null or f <> 'student') then$b$),
      ($a$    if v is null then return jsonb_build_object('ok', false, 'e', 'nobody'); end if;
    if jsonb_array_length(v) > 1 then$a$, $b$    if v_sid is not null then select jsonb_agg(jsonb_build_object('id', a.id, 'n', a.full_name, 'so', k.sort_order, 'sec', a.section)) into v from public.students a join public.classes k on k.id = a.class_id where a.id = v_sid and a.school_id = m.school_id and a.is_active; end if;
    if v is null then return jsonb_build_object('ok', false, 'e', 'nobody'); end if;
    if jsonb_array_length(v) > 1 then$b$)) v(a, b) loop
      if length(d) - length(replace(d, r.a, '')) <> length(r.a) then raise exception 'does not fit: %', left(r.a, 80); end if;
      d := replace(d, r.a, r.b);
    end loop;
    execute d;
  end if;
end $patch$;
create or replace function public.saathi_parent(p_key text, p_tok text, p jsonb)
returns jsonb language plpgsql security definer set search_path = public, extensions as $$
declare m public.saathi_machines; x public.saathi_otps; r jsonb; v jsonb; d date := (now() at time zone 'Asia/Kolkata')::date; v_ses text := public.academic_session_for(now());
begin
  select * into m from public.saathi_machines where key_hash = public._fp_key_hash(left(p_key, 60)) and is_active;
  if m.id is null or char_length(coalesce(p_tok, '')) <> 36 or p is null or pg_column_size(p) > 1000 then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  select * into x from public.saathi_otps where machine_id = m.id and state = 'ok' and token_hash = encode(digest(p_tok, 'sha256'), 'hex') and ok_at > now() - interval '10 minutes';
  if x.id is null or not coalesce(m.settings->'parent' = 'true'::jsonb, false) then return jsonb_build_object('ok', false, 'e', 'gone'); end if;
  perform set_config('saathi.sid', x.student_id::text, true);
  r := public.saathi_look(p_key, null, jsonb_build_object('f', 'student', 'names', jsonb_build_array('x'), 'part', case when p->>'part' in ('marks', 'attendance', 'complaints', 'general') then p->>'part' else 'study' end, 'd', coalesce(p->>'d', ''), 'd2', coalesce(p->>'d2', '')));
  perform set_config('saathi.sid', '', true);
  if not coalesce((r->>'ok')::boolean, false) then return r; end if;
  v := public._fee_calc(x.student_id, v_ses, d);
  return jsonb_set(r, '{st}', (r->'st') - 'nofee' || jsonb_build_object('fee', jsonb_build_object('total', v->'year_total', 'paid', v->'paid', 'due', v->'balance_now', 'year', v->'balance_year')));
end $$;
revoke all on function public.saathi_parent(text, text, jsonb) from public;
grant execute on function public.saathi_parent(text, text, jsonb) to anon, authenticated;

-- ---------------------------------------------------------------- 6. a message to exactly the children who were found, the two new switches, the page in SHSP
do $patch$
declare d text; r record;
begin
  d := pg_get_functiondef('public.saathi_do(text,integer,jsonb)'::regprocedure);
  if position('_saathi_find' in d) = 0 then
    for r in select * from (values
      ($a$    else return jsonb_build_object('ok', false, 'e', 'what'); end if;
    update public.saathi_batches set state = 'no'$a$, $b$    elsif p->>'kind' = 'find' then
      if char_length(v_text) < 2 then return jsonb_build_object('ok', false, 'e', 'text'); end if;
      r := public._saathi_find(m.school_id, p->'w', v_fee, true); if not coalesce((r->>'ok')::boolean, false) then return r; end if;
      v := r->'ids'; if jsonb_array_length(v) = 0 then return jsonb_build_object('ok', false, 'e', 'nobody2'); end if; cid := null;
    else return jsonb_build_object('ok', false, 'e', 'what'); end if;
    update public.saathi_batches set state = 'no'$b$),
      ($a$                  and (b.kind = 'class' or exists (select 1 from public.attendance_marks q where q.student_id = s.id and q.date = d and q.status = 'absent')$a$,
       $b$                  and (b.kind <> 'find' or v @> to_jsonb(s.id::text))
                  and (b.kind in ('class', 'find') or exists (select 1 from public.attendance_marks q where q.student_id = s.id and q.date = d and q.status = 'absent')$b$),
      ($a$!~ '^[6-9]\d{9}$' and (b.kind = 'class' or exists$a$, $b$!~ '^[6-9]\d{9}$' and (b.kind <> 'find' or v @> to_jsonb(s.id::text)) and (b.kind in ('class', 'find') or exists$b$)) v(a, b) loop
      if length(d) - length(replace(d, r.a, '')) <> length(r.a) then raise exception 'does not fit: %', left(r.a, 90); end if;
      d := replace(d, r.a, r.b);
    end loop;
    execute d;
  end if;
  d := pg_get_functiondef('public.saathi_many_take(text,integer,bigint)'::regprocedure);
  if position('''find''' in d) = 0 then
    if position($a$'body', case when b.kind = 'class' then$a$ in d) = 0 then raise exception 'does not fit: take'; end if;
    execute replace(d, $a$'body', case when b.kind = 'class' then$a$, $b$'body', case when b.kind = 'find' then
      format(E'*%s*\n\nआदरणीय अभिभावक,\n\n📢 %s\n\nबच्चे: %s', upper(sc.nm), b.text, h.names)
    when b.kind = 'class' then$b$);
  end if;
  d := pg_get_functiondef('public.saathi_save(bigint,jsonb)'::regprocedure);
  if position('''recep''' in d) = 0 then
    if position($a$'soch', 'seekh']$a$ in d) = 0 then raise exception 'does not fit: save'; end if;
    execute replace(d, $a$'soch', 'seekh']$a$, $b$'soch', 'seekh', 'recep', 'parent']$b$);
  end if;
  d := pg_get_functiondef('public.saathi_home()'::regprocedure);
  if position('saathi_visits' in d) = 0 then
    if position($a$    'batches', coalesce($a$ in d) = 0 then raise exception 'does not fit: home'; end if;
    execute replace(d, $a$    'batches', coalesce($a$, $b$    'visits', coalesce((select jsonb_agg(jsonb_build_object('n', z.name, 'p', z.purpose, 'w', (select name from public.teacher_directory where id = z.whom), 'note', z.note, 'at', z.at) order by z.at desc) from (select * from public.saathi_visits q where q.school_id = me order by q.at desc limit 25) z), '[]'::jsonb),
    'otps', (select jsonb_build_object('sent', count(*), 'ok', count(*) filter (where q.state = 'ok')) from public.saathi_otps q where q.school_id = me and q.created_at > now() - interval '7 days'),
    'batches', coalesce($b$);
  end if;
end $patch$;
alter table public.saathi_batches drop constraint if exists saathi_batches_kind_check;
alter table public.saathi_batches add constraint saathi_batches_kind_check check (kind in ('class', 'absent', 'find'));
notify pgrst, 'reload schema';
