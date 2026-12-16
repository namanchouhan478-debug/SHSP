-- =====================================================================
--  42  MARKS ENTRY INSTRUCTIONS
--  The admin writes instructions in Results → Setup ("how to enter
--  marks"). Teachers see them on top of Marks Entry every time.
--  One text per school; empty = nothing is shown.
-- =====================================================================

alter table public.result_settings add column if not exists marks_note text;
alter table public.result_settings drop constraint if exists result_settings_marks_note_len;
alter table public.result_settings add constraint result_settings_marks_note_len
  check (marks_note is null or char_length(marks_note) <= 3000);

-- admin saves the instructions
create or replace function public.results_save_marks_note(p_note text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_me public.profiles; v text;
begin
  v_me := public._res_admin();
  v := nullif(btrim(coalesce(p_note, '')), '');
  if char_length(v) > 3000 then raise exception 'Instructions are too long (3000 letters at most)'; end if;
  insert into public.result_settings (school_id) values (public.current_school_id()) on conflict (school_id) do nothing;
  update public.result_settings set marks_note = v, updated_at = now(), updated_by = v_me.full_name
   where school_id = public.current_school_id();
  perform public._audit('MARKS_NOTE_SAVED', 'result', null, '{}'::jsonb);
  return jsonb_build_object('ok', true);
end $$;

-- teachers (and office) read the instructions in Marks Entry
create or replace function public.tmarks_note()
returns text language plpgsql stable security definer set search_path = public as $$
declare v public.profiles;
begin
  v := public._tm_user();
  return (select s.marks_note from public.result_settings s where s.school_id = public.current_school_id());
end $$;

do $$
declare f text;
begin
  foreach f in array array['public.results_save_marks_note(text)', 'public.tmarks_note()']
  loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
