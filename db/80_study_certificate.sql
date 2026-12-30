-- =====================================================================
-- 80: "Study & Character Certificate" (adhyayan va charitra praman patra)
-- a new kind next to TC, character and bonafide; number SHS/SC/session/001
-- =====================================================================
alter table public.school_certs drop constraint if exists school_certs_kind_check;
alter table public.school_certs add constraint school_certs_kind_check check (kind in ('tc', 'character', 'bonafide', 'study'));

create or replace function public._scert_number(p_kind text, p_date date)
returns text language plpgsql security definer set search_path = public as $$
declare v_no int; v_pre text; v_s text := public.academic_session_for(p_date::timestamptz + interval '12 hours');
begin
  insert into public.school_cert_seq (school_id, kind, session) values (public.current_school_id(), p_kind, v_s)
  on conflict (school_id, kind, session) do nothing;
  update public.school_cert_seq set next_no = next_no + 1
   where school_id = public.current_school_id() and kind = p_kind and session = v_s returning next_no - 1 into v_no;
  select coalesce(nullif(complaint_prefix, ''), 'SHS') into v_pre from public.school_settings order by id limit 1;
  return format('%s/%s/%s/%s', v_pre, case p_kind when 'tc' then 'TC' when 'character' then 'CC' when 'study' then 'SC' else 'BC' end, v_s, lpad(v_no::text, 3, '0'));
end $$;

create or replace function public.scert_save(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v_id bigint := nullif(p->>'id', '')::bigint; v_kind text := p->>'kind'; v_sid uuid := (p->>'student_id')::uuid;
        v_date date := coalesce(nullif(p->>'issue_date', '')::date, (now() at time zone 'Asia/Kolkata')::date);
        v_lang text := coalesce(nullif(p->>'lang', ''), 'en'); v_data jsonb := coalesce(p->'data', '{}'::jsonb);
        v_left boolean := coalesce((p->>'mark_left')::boolean, false); v_marked boolean := false;
begin
  v_me := public._scert_office();
  if v_kind not in ('tc', 'character', 'bonafide', 'study') then raise exception 'Choose the certificate'; end if;
  if v_lang not in ('en', 'hi') then raise exception 'Choose Hindi or English'; end if;
  if jsonb_typeof(v_data) <> 'object' or length(v_data::text) > 20000 then raise exception 'The certificate is too long'; end if;
  if v_id is null then
    if not exists (select 1 from public.students where id = v_sid) then raise exception 'Student not found'; end if;
    if v_kind = 'tc' and exists (select 1 from public.school_certs where student_id = v_sid and kind = 'tc' and not cancelled) then
      raise exception 'A TC is already issued to this student. Print it again from the register, or ask the admin to cancel it.';
    end if;
    if v_kind = 'tc' and v_left and exists (select 1 from public.students where id = v_sid and is_active) then
      update public.students set is_active = false, updated_at = now() where id = v_sid;
      v_marked := true;
    end if;
    insert into public.school_certs (student_id, kind, cert_no, issue_date, lang, data, marked_left, created_by)
    values (v_sid, v_kind, public._scert_number(v_kind, v_date), v_date, v_lang, v_data, v_marked, v_me.full_name)
    returning id into v_id;
    perform public._audit('CERT_ISSUED', 'student', (select admission_no from public.students where id = v_sid), jsonb_build_object('kind', v_kind));
  else
    update public.school_certs set issue_date = v_date, lang = v_lang, data = v_data, updated_at = now()
     where id = v_id and not cancelled;
    if not found then raise exception 'Certificate not found or cancelled'; end if;
  end if;
  return public._scert_rows(array[v_id], null)->0;
end $$;
