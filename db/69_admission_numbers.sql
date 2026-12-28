-- =====================================================================
--  69  ADMISSION NUMBERS BY THEMSELVES, ONE AFTER ANOTHER
--  The number of a new admission is given by the database when it is saved,
--  so two people never get the same one, and a number is never given twice,
--  also when the child has left or the record was removed.
--  Styles: plain (676, or a prefix: SV676) or by session (2026/001).
--  Old numbers of children are not changed.
-- =====================================================================
create table if not exists public.admission_no_settings (
  school_id  uuid primary key default public.current_school_id() references public.schools(id) on delete cascade,
  style      text not null default 'plain' check (style in ('plain', 'session')),
  prefix     text not null default '' check (prefix ~ '^[A-Z0-9/_-]{0,12}$' and prefix !~ '[0-9]$'),
  width      smallint not null default 0 check (width between 0 and 6),
  updated_by text,
  updated_at timestamptz not null default now()
);
-- the last number given in a series ('' = plain, '2026/' = that session)
create table if not exists public.admission_no_counters (
  school_id uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  series    text not null,
  last_no   bigint not null check (last_no >= 0),
  primary key (school_id, series)
);
do $$
declare t text;
begin
  foreach t in array array['admission_no_settings', 'admission_no_counters'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, public', t);
    execute format('revoke all on public.%I from authenticated', t);
    execute format('grant select, insert, update, delete on public.%I to tenant_fn', t);
    execute format('drop policy if exists tenant_fn_all on public.%I', t);
    execute format('create policy tenant_fn_all on public.%I for all to tenant_fn using (school_id = (select public.current_school_id())) with check (school_id = (select public.current_school_id()))', t);
  end loop;
end $$;

-- the text before the running number, today
create or replace function public._adm_no_series(p_style text, p_prefix text)
returns text language sql stable set search_path = public as $$
  select coalesce(p_prefix, '') || case when p_style = 'session' then left(public.academic_session_for(now()), 4) || '/' else '' end
$$;
-- the running number inside an admission number, null when it is of another series (466H counts as 466)
create or replace function public._adm_no_num(p_no text, p_series text)
returns bigint language sql immutable as $$
  select case when left(p_no, length(p_series)) = p_series then (regexp_match(substr(p_no, length(p_series) + 1), '^([0-9]{1,9})[A-Z]{0,3}$'))[1]::bigint end
$$;
create or replace function public._adm_no_last(p_school uuid, p_series text)
returns bigint language sql stable security definer set search_path = public as $$
  select greatest(coalesce((select last_no from public.admission_no_counters where school_id = p_school and series = p_series), 0),
                  coalesce((select max(public._adm_no_num(admission_no, p_series)) from public.students where school_id = p_school), 0))
$$;
revoke all on function public._adm_no_series(text, text), public._adm_no_num(text, text), public._adm_no_last(uuid, text) from public, anon, authenticated;
grant execute on function public._adm_no_series(text, text), public._adm_no_num(text, text), public._adm_no_last(uuid, text) to tenant_fn;

-- every way of adding or renumbering a child moves the last number on (form, Excel, older apps)
create or replace function public._adm_no_seen()
returns trigger language plpgsql security definer set search_path = public as $$
declare v_ser text; n bigint;
begin
  select public._adm_no_series(style, prefix) into v_ser from public.admission_no_settings where school_id = new.school_id;
  v_ser := coalesce(v_ser, ''); n := public._adm_no_num(new.admission_no, v_ser);
  if n is not null then
    insert into public.admission_no_counters as c (school_id, series, last_no) values (new.school_id, v_ser, n)
    on conflict (school_id, series) do update set last_no = greatest(c.last_no, excluded.last_no);
  end if;
  return null;
end $$;
revoke all on function public._adm_no_seen() from public, anon, authenticated;
drop trigger if exists z9_adm_no_seen on public.students;
create trigger z9_adm_no_seen after insert or update of admission_no on public.students for each row execute function public._adm_no_seen();
-- the numbers given up to now
insert into public.admission_no_counters (school_id, series, last_no)
  select school_id, '', max(public._adm_no_num(admission_no, '')) from public.students where public._adm_no_num(admission_no, '') is not null group by school_id
  on conflict (school_id, series) do update set last_no = greatest(admission_no_counters.last_no, excluded.last_no);

create or replace function public._adm_no_make()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.current_school_id(); s public.admission_no_settings; v_ser text; v_last bigint; n text;
begin
  select * into s from public.admission_no_settings where school_id = me;
  v_ser := public._adm_no_series(coalesce(s.style, 'plain'), coalesce(s.prefix, '')); v_last := public._adm_no_last(me, v_ser);
  n := (v_last + 1)::text;
  return jsonb_build_object('style', coalesce(s.style, 'plain'), 'prefix', coalesce(s.prefix, ''), 'width', coalesce(s.width, 0), 'series', v_ser, 'last_no', v_last,
    'next', v_ser || lpad(n, greatest(length(n), coalesce(s.width, 0)), '0'));
end $$;
revoke all on function public._adm_no_make() from public, anon, authenticated;
grant execute on function public._adm_no_make() to tenant_fn;

-- next number, and whose the last one is
create or replace function public.admission_no_info()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.current_school_id(); i jsonb;
begin
  perform public._adm_office();
  i := public._adm_no_make();
  return i || jsonb_build_object('last', (select jsonb_build_object('admission_no', s.admission_no, 'full_name', s.full_name, 'class_name', c.name, 'is_active', s.is_active, 'admission_date', x.admission_date, 'no', public._adm_no_num(s.admission_no, i->>'series'))
      from public.students s join public.classes c on c.id = s.class_id left join public.student_ids x on x.student_id = s.id
     where s.school_id = me and public._adm_no_num(s.admission_no, i->>'series') is not null order by public._adm_no_num(s.admission_no, i->>'series') desc, s.created_at desc limit 1));
end $$;

-- the list of all numbers (children who have left too)
create or replace function public.admission_no_list()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare me uuid := public.current_school_id(); i jsonb;
begin
  i := public.admission_no_info();
  return i || jsonb_build_object('list', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'admission_no', s.admission_no, 'no', public._adm_no_num(s.admission_no, i->>'series'), 'full_name', s.full_name,
      'father_name', s.father_name, 'class_name', c.name, 'section', s.section, 'is_active', s.is_active, 'admission_date', x.admission_date) order by public._adm_no_num(s.admission_no, i->>'series') desc nulls last, s.admission_no)
    from public.students s join public.classes c on c.id = s.class_id left join public.student_ids x on x.student_id = s.id where s.school_id = me), '[]'::jsonb));
end $$;

-- how numbers are made, and the next number (admin). The next one can never be a number that a child already has.
create or replace function public.admission_no_save(p_style text, p_prefix text, p_width integer, p_next bigint)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.profiles; me uuid := public.current_school_id(); v_pre text := upper(btrim(coalesce(p_prefix, ''))); v_ser text; v_max bigint;
begin
  v := public._adm_office();
  if v.role <> 'admin' then raise exception 'Only the admin can change the admission numbers' using errcode = '42501'; end if;
  if p_style not in ('plain', 'session') then raise exception 'Choose the style'; end if;
  if v_pre !~ '^[A-Z0-9/_-]{0,12}$' or v_pre ~ '[0-9]$' then raise exception 'Letters before the number: only A–Z, 0–9, / and -, and not a digit at the end'; end if;
  if p_next is null or p_next < 1 or p_next > 99999999 then raise exception 'Write the next number'; end if;
  perform pg_advisory_xact_lock(hashtext('admno' || me::text));
  v_ser := public._adm_no_series(p_style, v_pre);
  select max(public._adm_no_num(admission_no, v_ser)) into v_max from public.students where school_id = me;
  if v_max is not null and p_next <= v_max then raise exception 'The number % is already used. The next one must be % or more', v_max, v_max + 1; end if;
  insert into public.admission_no_settings (school_id, style, prefix, width, updated_by) values (me, p_style, v_pre, coalesce(p_width, 0), v.full_name)
  on conflict (school_id) do update set style = excluded.style, prefix = excluded.prefix, width = excluded.width, updated_by = excluded.updated_by, updated_at = now();
  insert into public.admission_no_counters (school_id, series, last_no) values (me, v_ser, p_next - 1)
  on conflict (school_id, series) do update set last_no = excluded.last_no;
  perform public._audit('ADMISSION_NO_SETTINGS', 'settings', v_ser, jsonb_build_object('next', p_next));
  return public.admission_no_info();
end $$;

-- the number for admission_save: given here (one at a time), or the typed one
create or replace function public._adm_no_take(p jsonb, p_role text)
returns text language plpgsql security definer set search_path = public as $$
declare me uuid := public.current_school_id(); v_no text := upper(btrim(coalesce(p->>'admission_no', ''))); r record;
begin
  perform pg_advisory_xact_lock(hashtext('admno' || me::text));
  if not coalesce((p->>'old')::boolean, false) then
    if coalesce((p->>'auto_no')::boolean, false) or v_no = '' then return public._adm_no_make()->>'next'; end if;
    if p_role <> 'admin' then raise exception 'The admission number is given by the app. Only the admin can choose another one' using errcode = '42501'; end if;
  end if;
  if v_no = '' then raise exception 'Write the admission number'; end if;
  select s.full_name, c.name as cls, s.is_active into r from public.students s join public.classes c on c.id = s.class_id where s.school_id = me and s.admission_no = v_no;
  if found then raise exception 'Admission number % is already given to % (%)', v_no, r.full_name, case when r.is_active then r.cls else 'left the school' end; end if;
  return v_no;
end $$;
revoke all on function public._adm_no_take(jsonb, text) from public, anon, authenticated;
grant execute on function public._adm_no_take(jsonb, text) to tenant_fn;

do $$
declare f text; d text; n text;
begin
  -- the full form takes its number from here
  d := pg_get_functiondef('public.admission_save(uuid,jsonb)'::regprocedure);
  if position('_adm_no_take' in d) = 0 then
    n := replace(d, 'v_id := (public.admission_create(p)', $q$p := p || jsonb_build_object('admission_no', public._adm_no_take(p, v.role::text));
    v_id := (public.admission_create(p)$q$);
    if n = d then raise exception 'admission_save is not as expected; nothing changed'; end if;
    execute n;
  end if;
  d := pg_get_functiondef('public.admission_form_setup()'::regprocedure);
  if position('admission_no_info' in d) = 0 then
    n := replace(d, $q$'full', true,$q$, $q$'full', true, 'numbers', public.admission_no_info(),$q$);
    if n = d then raise exception 'admission_form_setup is not as expected; nothing changed'; end if;
    execute n;
  end if;
  foreach f in array array['public.admission_no_info()', 'public.admission_no_list()', 'public.admission_no_save(text, text, integer, bigint)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
alter function public._adm_no_make() owner to tenant_fn;
alter function public._adm_no_take(jsonb, text) owner to tenant_fn;
alter function public._adm_no_last(uuid, text) owner to tenant_fn;
