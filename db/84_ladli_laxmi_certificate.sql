-- =====================================================================
-- 84: Ladli Laxmi certificate (praman patra for the scholarship), as the school's own form
-- a new kind next to TC, character, bonafide and study; number SHS/LL/session/001; only for girls
-- =====================================================================
alter table public.school_certs drop constraint if exists school_certs_kind_check;
alter table public.school_certs add constraint school_certs_kind_check check (kind in ('tc', 'character', 'bonafide', 'study', 'ladli'));
do $do$
declare d text; n text;
begin
  d := pg_get_functiondef('public._scert_number(text,date)'::regprocedure);
  if position('''ladli''' in d) = 0 then
    n := replace(d, $q$when 'study' then 'SC' else$q$, $q$when 'study' then 'SC' when 'ladli' then 'LL' else$q$);
    if n = d then raise exception '_scert_number is not as expected'; end if;
    execute n;
  end if;
  d := pg_get_functiondef('public.scert_save(jsonb)'::regprocedure);
  if position('''ladli''' in d) = 0 then
    n := replace(d, $q$'bonafide', 'study') then raise exception 'Choose the certificate'; end if;$q$, $q$'bonafide', 'study', 'ladli') then raise exception 'Choose the certificate'; end if;
  if v_kind = 'ladli' and exists (select 1 from public.students where id = v_sid and gender = 'Male') then raise exception 'The Ladli Laxmi certificate is only for girls'; end if;$q$);
    if n = d then raise exception 'scert_save is not as expected'; end if;
    execute n;
  end if;
end $do$;
