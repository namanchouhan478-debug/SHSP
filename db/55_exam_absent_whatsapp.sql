-- 55  ABSENT IN AN EXAM: WhatsApp to the parents (written reason + give the test). Remembers when it was sent.
alter table public.exam_absences add column if not exists wa_at timestamptz, add column if not exists wa_by text, add column if not exists wa_times integer not null default 0;
alter table public.wa_messages drop constraint if exists wa_messages_kind_check;
alter table public.wa_messages add constraint wa_messages_kind_check
  check (kind in ('complaint', 'monthly', 'summary', 'documents', 'absence', 'fees', 'fee_receipt', 'result', 'exam_tt', 'certificate', 'half_day', 'exam_absent'));

/** p_id = exam:student. Every paper of this exam the child has still not given is marked */
create or replace function public._exam_absent_wa_mark(p_id text, p_by text)
returns jsonb language plpgsql set search_path = public as $$
declare v_exam integer; v_stu uuid; v_n integer;
begin
  if p_id !~ '^[0-9]+:[0-9a-fA-F-]{36}$' then raise exception 'Record not found'; end if;
  v_exam := split_part(p_id, ':', 1)::integer; v_stu := split_part(p_id, ':', 2)::uuid;
  update public.exam_absences a set wa_at = now(), wa_by = p_by, wa_times = a.wa_times + 1
    from public.result_subjects r where r.id = a.subject_id and r.exam_id = v_exam and a.student_id = v_stu and a.late_on is null;
  get diagnostics v_n = row_count;
  if v_n = 0 then raise exception 'This child has no paper left in this exam'; end if;
  perform public._audit('WHATSAPP_SENT_TO_PARENT', 'exam_absent', (select admission_no from public.students where id = v_stu), jsonb_build_object('exam', v_exam, 'papers', v_n));
  return jsonb_build_object('sent_at', now(), 'sent_by', p_by);
end $$;
alter function public._exam_absent_wa_mark(text, text) owner to tenant_fn;
revoke all on function public._exam_absent_wa_mark(text, text) from public, anon, authenticated;

-- one new kind in mark_parent_notified, three new values in the list (the rest of both functions stays as it is)
do $patch$
declare p record; d text;
begin
  for p in select * from (values
    ('mark_parent_notified(text,text)', E'  if p_kind = ''half_day'' then\n', E'  if p_kind = ''exam_absent'' then return public._exam_absent_wa_mark(p_id, v_me.full_name); end if;\n  if p_kind = ''half_day'' then\n'),
    ('exam_absences_list(text,integer)', '''late_by'', a.late_by,', '''late_by'', a.late_by, ''wa_at'', a.wa_at, ''wa_by'', a.wa_by, ''wa_times'', a.wa_times,')
  ) x(f, a, b) loop
    d := pg_get_functiondef(('public.' || p.f)::regprocedure);
    if position(p.b in d) > 0 then continue; end if;
    if length(d) - length(replace(d, p.a, '')) <> length(p.a) then raise exception 'patch % does not fit', p.f; end if;
    execute replace(d, p.a, p.b);
  end loop;
end $patch$;
