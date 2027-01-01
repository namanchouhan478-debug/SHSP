-- Saathi does two things by voice, each only after the teacher in front has heard it read out and has said yes:
--   msg  = a WhatsApp message to the home of one child (only teachers ticked by the admin: settings "msgs")
--   comp / good = a complaint or praise, written in SHSP exactly like one written by that teacher in the app
-- Everything done this way is kept here for the admin. A draft lives 3 minutes.
create table if not exists public.saathi_acts (
  id bigint generated always as identity primary key,
  school_id uuid not null references public.schools(id) on delete restrict,
  machine_id bigint references public.saathi_machines(id) on delete set null,
  kind text not null check (kind in ('msg', 'comp', 'good')),
  student_id uuid not null references public.students(id) on delete cascade,
  student_name text not null, class_name text,
  text text not null check (char_length(text) between 2 and 700),
  cat text, subj text,
  teacher_id integer not null references public.teacher_directory(id) on delete cascade,
  by_name text not null,
  state text not null default 'draft' check (state in ('draft', 'go', 'sent', 'maybe', 'saved', 'failed', 'no')),
  err text, ref text,
  created_at timestamptz not null default now(), done_at timestamptz);
create index if not exists saathi_acts_school on public.saathi_acts (school_id, id desc);
create index if not exists saathi_acts_student on public.saathi_acts (student_id);
create index if not exists saathi_acts_teacher on public.saathi_acts (teacher_id);
create index if not exists saathi_acts_machine on public.saathi_acts (machine_id);
alter table public.saathi_acts enable row level security;
revoke all on public.saathi_acts from public, anon, authenticated;
grant select on public.saathi_acts to tenant_fn;
drop policy if exists tenant_fn_all on public.saathi_acts;
create policy tenant_fn_all on public.saathi_acts for select to tenant_fn using (school_id = (select public.current_school_id()));

alter table public.wa_messages drop constraint if exists wa_messages_kind_check;
alter table public.wa_messages add constraint wa_messages_kind_check check (kind in ('complaint', 'monthly', 'summary', 'documents', 'absence', 'fees', 'fee_receipt', 'result', 'exam_tt', 'certificate', 'half_day', 'exam_absent', 'notebook', 'voice'));

-- the children a spoken name can mean (the same rule as saathi_look)
create or replace function public._saathi_kids(p_school uuid, p_names jsonb, p_class integer)
returns jsonb language sql stable security definer set search_path = public, extensions as $$
  with q as (select o, array_remove(string_to_array(public._saathi_nm(z), ' '), '') w from jsonb_array_elements_text(case when jsonb_typeof(p_names) = 'array' then p_names else '[]'::jsonb end) with ordinality k(z, o) where o <= 5),
  st as (select a.id, a.full_name, k.name cname, k.sort_order so, a.section, a.father_name, array_remove(string_to_array(public._saathi_nm(a.full_name), ' '), '') w
           from public.students a join public.classes k on k.id = a.class_id where a.school_id = p_school and a.is_active and (p_class is null or a.class_id = p_class)),
  sc as (select st.*, (select max(z.sx) from (select (select avg((select max(case when t = qt then 1 else similarity(t, qt) end - case when qo = 1 and tn > 1 then .12 else 0 end) from unnest(st.w) with ordinality u(t, tn))) from unnest(q.w) with ordinality g(qt, qo)) sx from q where cardinality(q.w) > 0) z) sx from st),
  best as (select max(sx) b from sc)
  select coalesce(jsonb_agg(jsonb_build_object('id', sc.id, 'n', sc.full_name, 'so', sc.so, 'sec', sc.section, 'cn', sc.cname, 'fa', split_part(coalesce(sc.father_name, ''), ' ', 1), 'k', left(md5(sc.id::text), 10)) order by sc.sx desc, sc.so), '[]'::jsonb)
    from sc, best where sc.sx >= .5 and sc.sx >= best.b - .06 $$;
revoke all on function public._saathi_kids(uuid, jsonb, integer) from public, anon, authenticated;

create or replace function public.saathi_act(p_key text, p_who integer, p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m public.saathi_machines; a text := p->>'a'; v_kind text := p->>'kind'; v_t public.teacher_directory; v_text text; v jsonb; x public.saathi_acts; cid int; v_cat text; v_subj text; v_prof uuid; v_no text; lim int;
        cc jsonb := '{"homework":"Homework Not Completed","uniform":"Uniform / Personal Hygiene","late":"Late Coming","discipline":"Discipline","misbehave":"Misbehaviour","fight":"Fighting with Other Students","noise":"Classroom Disturbance","study":"Poor Academic Performance","irregular":"Irregular Attendance","damage":"Damage to School Property"}';
        cg jsonb := '{"behave":"Good Behaviour","homework":"Excellent Homework","copy":"Copy / Notebook Complete","study":"Good Academic Performance","regular":"Regular & Punctual","help":"Helping Others","sports":"Sports / Cultural Achievement","leader":"Leadership","clean":"Neat & Clean"}';
        cs jsonb := '{"hindi":"Hindi","english":"English","maths":"Maths","evs":"EVS","science":"Science","socialscience":"Social Science","computer":"Computer","gk":"GK","sanskrit":"Sanskrit"}';
begin
  if p_key is null or char_length(p_key) > 60 or p is null or pg_column_size(p) > 6000 then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  select * into m from public.saathi_machines where key_hash = public._fp_key_hash(p_key) and is_active;
  if m.id is null or not exists (select 1 from public.schools z where z.id = m.school_id and z.status = 'active') then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  -- always a teacher whose face the machine knows; the switch "Everybody" does not open this
  select * into v_t from public.teacher_directory t where t.id = p_who and t.school_id = m.school_id and t.is_active;
  if v_t.id is null or not coalesce(m.info->'faces', '[]'::jsonb) @> to_jsonb(p_who) then return jsonb_build_object('ok', false, 'e', 'face'); end if;

  if a = 'no' then
    update public.saathi_acts set state = 'no', done_at = now() where machine_id = m.id and state = 'draft';
    return jsonb_build_object('ok', true);
  end if;

  if a = 'prep' then
    if coalesce(v_kind, '') not in ('msg', 'comp', 'good') then return jsonb_build_object('ok', false, 'e', 'what'); end if;
    if v_kind = 'msg' and not coalesce(m.settings->'msgs', '[]'::jsonb) @> to_jsonb(p_who) then return jsonb_build_object('ok', false, 'e', 'msgs'); end if;
    if v_kind <> 'msg' and m.settings->'likh' = 'false'::jsonb then return jsonb_build_object('ok', false, 'e', 'likh'); end if;
    if coalesce(p->>'c', '') ~ '^\d{1,2}$' then select id into cid from public.classes where school_id = m.school_id and sort_order = (p->>'c')::int and is_active limit 1;
      if cid is null then return jsonb_build_object('ok', false, 'e', 'class'); end if; end if;
    v := public._saathi_kids(m.school_id, p->'names', cid);
    if coalesce(p->>'k', '') <> '' then select coalesce(jsonb_agg(z), '[]'::jsonb) into v from jsonb_array_elements(v) z where z->>'k' = p->>'k'; end if;
    if jsonb_array_length(v) = 0 then return jsonb_build_object('ok', false, 'e', 'nobody'); end if;
    if jsonb_array_length(v) > 1 then return jsonb_build_object('ok', true, 'count', jsonb_array_length(v), 'many', (select jsonb_agg(z - 'id') from (select z from jsonb_array_elements(v) z limit 8) q)); end if;
    v := v->0;
    if v_kind = 'msg' and regexp_replace(coalesce((select parent_phone from public.students where id = (v->>'id')::uuid), ''), '\D', '', 'g') !~ '^(0|91)?[6-9]\d{9}$' then return jsonb_build_object('ok', false, 'e', 'nophone', 'n', v->'n'); end if;
    v_text := btrim(regexp_replace(coalesce(p->>'text', ''), '\s+', ' ', 'g'));
    if char_length(v_text) < 2 then return jsonb_build_object('ok', false, 'e', 'text'); end if;
    v_text := left(v_text, 600);
    if v_kind <> 'msg' and char_length(v_text) < 10 then v_text := (v->>'n') || ': ' || v_text; end if;
    if v_kind <> 'msg' and char_length(v_text) < 10 then return jsonb_build_object('ok', false, 'e', 'text'); end if;
    if exists (select 1 from public.saathi_acts z where z.school_id = m.school_id and z.student_id = (v->>'id')::uuid and z.kind = v_kind and z.text = v_text and z.state in ('go', 'sent', 'maybe', 'saved') and z.created_at > now() - interval '30 minutes') then return jsonb_build_object('ok', false, 'e', 'twice', 'n', v->'n'); end if;
    lim := case when v_kind = 'msg' then 40 else 80 end;
    if (select count(*) from public.saathi_acts z where z.school_id = m.school_id and (z.kind = 'msg') = (v_kind = 'msg') and z.state in ('go', 'sent', 'maybe', 'saved') and z.created_at > now() - interval '1 day') >= lim then return jsonb_build_object('ok', false, 'e', 'limit'); end if;
    v_cat := case v_kind when 'comp' then coalesce(cc->>(p->>'cat'), 'Other') when 'good' then coalesce(cg->>(p->>'cat'), 'Other Good Work') end;
    v_subj := case when v_kind <> 'msg' then cs->>(p->>'s') end;
    update public.saathi_acts set state = 'no', done_at = now() where machine_id = m.id and state = 'draft';
    insert into public.saathi_acts (school_id, machine_id, kind, student_id, student_name, class_name, text, cat, subj, teacher_id, by_name)
      values (m.school_id, m.id, v_kind, (v->>'id')::uuid, v->>'n', v->>'cn', v_text, v_cat, v_subj, v_t.id, v_t.name) returning * into x;
    return jsonb_build_object('ok', true, 'id', x.id, 'n', x.student_name, 'so', v->'so', 'fa', v->'fa', 'k', v->'k', 'text', x.text, 'cat', v_cat, 's', v_subj);
  end if;

  if a = 'save' then -- a complaint or praise: the same row the app would write for this teacher
    if coalesce(p->>'id', '') !~ '^\d{1,18}$' then return jsonb_build_object('ok', false, 'e', 'gone'); end if;
    update public.saathi_acts set state = 'go' where id = (p->>'id')::bigint and machine_id = m.id and teacher_id = p_who and kind in ('comp', 'good') and state = 'draft' and created_at > now() - interval '3 minutes' returning * into x;
    if x.id is null then return jsonb_build_object('ok', false, 'e', 'gone'); end if;
    select id into v_prof from public.profiles where school_id = m.school_id and is_active and role in ('teacher', 'admin') and not coalesce(is_developer, false) order by (role = 'teacher' and is_shared) desc, (role = 'admin') desc, created_at limit 1;
    if v_prof is null then return jsonb_build_object('ok', false, 'e', 'code'); end if;
    perform set_config('request.jwt.claim.sub', v_prof::text, true), set_config('request.jwt.claims', jsonb_build_object('sub', v_prof, 'role', 'authenticated')::text, true);
    insert into public.complaints (student_id, category, categories, description, record_type, subjects, reporter_name, teacher_id, school_id, admission_no, student_name, class_name, teacher_name, academic_session)
      select x.student_id, x.cat, array[x.cat], x.text, case when x.kind = 'good' then 'appreciation' else 'complaint' end, case when x.subj is null then '{}'::text[] else array[x.subj] end, x.by_name, v_prof, x.school_id, '-', x.student_name, coalesce(x.class_name, '-'), x.by_name, public.academic_session_for(now())
      returning complaint_no into v_no;
    update public.saathi_acts set state = 'saved', ref = v_no, done_at = now() where id = x.id;
    return jsonb_build_object('ok', true, 'no', v_no);
  end if;
  return jsonb_build_object('ok', false, 'e', 'what');
end $$;
revoke all on function public.saathi_act(text, integer, jsonb) from public;
grant execute on function public.saathi_act(text, integer, jsonb) to anon, authenticated;

-- only for the server function saathi-send: takes one agreed message (once) and gives the number and the full text
create or replace function public.saathi_msg_take(p_key text, p_who integer, p_id bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare m public.saathi_machines; x public.saathi_acts; ph text; sc record;
begin
  select * into m from public.saathi_machines where key_hash = public._fp_key_hash(p_key) and is_active;
  if m.id is null or not coalesce(m.info->'faces', '[]'::jsonb) @> to_jsonb(p_who) or not coalesce(m.settings->'msgs', '[]'::jsonb) @> to_jsonb(p_who) then return jsonb_build_object('ok', false, 'e', 'code'); end if;
  update public.saathi_acts set state = 'go' where id = p_id and machine_id = m.id and teacher_id = p_who and kind = 'msg' and state = 'draft' and created_at > now() - interval '3 minutes' returning * into x;
  if x.id is null then return jsonb_build_object('ok', false, 'e', 'gone'); end if;
  select right(regexp_replace(coalesce(s.parent_phone, ''), '\D', '', 'g'), 10) into ph from public.students s where s.id = x.student_id and s.school_id = m.school_id and s.is_active;
  select coalesce(ss.school_name, z.name) nm, ss.phone, z.code, z.wa_session, z.status, z.features into sc from public.schools z left join public.school_settings ss on ss.school_id = z.id where z.id = m.school_id;
  if ph is null or sc.status <> 'active' or sc.features->'whatsapp' = 'false'::jsonb then update public.saathi_acts set state = 'failed', err = 'WhatsApp is not on for this school', done_at = now() where id = x.id; return jsonb_build_object('ok', false, 'e', 'wa'); end if;
  return jsonb_build_object('ok', true, 'phone', ph, 'session', sc.wa_session, 'code', sc.code, 'body',
    format(E'*%s*\n\nआदरणीय अभिभावक,\nआपके बच्चे *%s* (%s) के लिए सूचना:\n\n📝 %s\n\nकिसी भी जानकारी के लिए स्कूल से संपर्क करें।\n\nधन्यवाद\n%s\n%s%s', upper(sc.nm), x.student_name, x.class_name, x.text, x.by_name, sc.nm, case when btrim(coalesce(sc.phone, '')) <> '' then E'\n📞 ' || btrim(sc.phone) else '' end));
end $$;
create or replace function public.saathi_msg_done(p_id bigint, p_state text, p_err text, p_wamid text)
returns void language plpgsql security definer set search_path = public as $$
declare x public.saathi_acts;
begin
  if p_state not in ('sent', 'maybe', 'failed') then raise exception 'Bad state'; end if;
  update public.saathi_acts set state = p_state, err = left(nullif(p_err, ''), 250), done_at = now() where id = p_id and kind = 'msg' and state = 'go' returning * into x;
  if x.id is null or p_state = 'failed' then return; end if;
  insert into public.wa_messages (wamid, kind, record_id, student_id, student_name, phone_last4, template, sent_by, status, school_id)
    select coalesce(nullif(p_wamid, ''), 'saathi-' || x.id), 'voice', x.id::text, x.student_id, x.student_name, right(regexp_replace(s.parent_phone, '\D', '', 'g'), 4), 'openwa_text', x.by_name || ' (Saathi)', case when p_state = 'sent' then 'sent' else 'accepted' end, x.school_id from public.students s where s.id = x.student_id
    on conflict (wamid) do nothing;
end $$;
revoke all on function public.saathi_msg_take(text, integer, bigint), public.saathi_msg_done(bigint, text, text, text) from public, anon, authenticated;
grant execute on function public.saathi_msg_take(text, integer, bigint), public.saathi_msg_done(bigint, text, text, text) to service_role;

do $patch$
declare d text := pg_get_functiondef('public.saathi_save(bigint,jsonb)'::regprocedure); a text; b text;
begin
  if position('''msgs''' in d) = 0 then
    a := $a$'mot', 'open', 'late']$a$; b := $b$'mot', 'open', 'late', 'likh', 'hat', 'puch']$b$;
    if position(a in d) = 0 then raise exception 'does not fit: save 1'; end if; d := replace(d, a, b);
    a := $a$  if p ? 'vol' then$a$;
    b := $b$  foreach k in array array['msgs', 'boss'] loop -- who may send messages by voice; who hears the morning report
    if p ? k then s := s || jsonb_build_object(k, coalesce((select jsonb_agg(t.id order by t.id) from public.teacher_directory t where t.school_id = public.current_school_id() and t.is_active and to_jsonb(t.id) <@ (p->k)), '[]'::jsonb)); end if;
  end loop;
  if p ? 'vol' then$b$;
    if length(d) - length(replace(d, a, '')) <> length(a) then raise exception 'does not fit: save 2'; end if; d := replace(d, a, b);
    execute d;
  end if;
  d := pg_get_functiondef('public.saathi_home()'::regprocedure);
  if position('saathi_acts' in d) = 0 then
    a := $a$    'qa', coalesce((select jsonb_agg(to_jsonb(q)$a$;
    b := $b$    'acts', coalesce((select jsonb_agg(jsonb_build_object('id', z.id, 'kind', z.kind, 'n', z.student_name, 'c', z.class_name, 'text', z.text, 'by', z.by_name, 'state', z.state, 'err', z.err, 'ref', z.ref, 'at', z.created_at) order by z.id desc) from (select * from public.saathi_acts q where q.school_id = me and q.state not in ('draft', 'no') order by q.id desc limit 40) z), '[]'::jsonb),
    'qa', coalesce((select jsonb_agg(to_jsonb(q)$b$;
    if length(d) - length(replace(d, a, '')) <> length(a) then raise exception 'does not fit: home'; end if;
    execute replace(d, a, b);
  end if;
end $patch$;
notify pgrst, 'reload schema';
