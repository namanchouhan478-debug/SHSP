-- 66  NOTEBOOK CHECK: WhatsApp to the parents of a child whose copy is incomplete (one message a week for all subjects).
--     p_id of the message = "week:student". nb_sent remembers when it was sent.
create table if not exists public.nb_sent (
  id          bigint generated always as identity primary key,
  school_id   uuid not null default public.current_school_id() references public.schools(id) on delete cascade,
  week        date not null check (extract(isodow from week) = 1),
  student_id  uuid not null references public.students(id) on delete cascade,
  wa_at       timestamptz not null default now(),
  wa_by       text,
  wa_times    integer not null default 1,
  constraint nb_sent_key unique (student_id, week)
);
create index if not exists nb_sent_school_idx on public.nb_sent (school_id, week);
alter table public.nb_sent enable row level security;
revoke all on public.nb_sent from anon, public, authenticated;
grant select, insert, update, delete on public.nb_sent to tenant_fn;
drop trigger if exists a0_tenant_fill on public.nb_sent;
create trigger a0_tenant_fill before insert on public.nb_sent for each row execute function public._tenant_fill();
drop trigger if exists a0_tenant_lock on public.nb_sent;
create trigger a0_tenant_lock before update of school_id on public.nb_sent for each row execute function public._tenant_lock();
drop policy if exists tenant_fn_all on public.nb_sent;
create policy tenant_fn_all on public.nb_sent for all to tenant_fn
  using (school_id = (select public.current_school_id())) with check (school_id = (select public.current_school_id()));

alter table public.wa_messages drop constraint if exists wa_messages_kind_check;
alter table public.wa_messages add constraint wa_messages_kind_check
  check (kind in ('complaint', 'monthly', 'summary', 'documents', 'absence', 'fees', 'fee_receipt', 'result', 'exam_tt', 'certificate', 'half_day', 'exam_absent', 'notebook'));

-- every child with an incomplete copy (or no copy) in this week, with the chapters done in class
create or replace function public.nb_messages(p_week date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare wk date := date_trunc('week', coalesce(p_week, public._nb_today()))::date; sch uuid;
begin
  perform public._nb_user(true);
  sch := public.current_school_id();
  return coalesce((select jsonb_agg(jsonb_build_object('student_id', st.id, 'full_name', st.full_name, 'class_id', st.class_id, 'class_name', c.name, 'section', st.section,
             'parent_phone', st.parent_phone, 'week', wk, 'items', q.items, 'wa_at', n.wa_at, 'wa_by', n.wa_by) order by c.sort_order, st.full_name)
    from (select m.student_id, jsonb_agg(jsonb_build_object('subject', k.subject, 'status', m.status, 'chapters', k.chapters) order by k.subject) as items
            from public.nb_marks m join public.nb_checks k on k.id = m.check_id where k.school_id = sch and k.week = wk group by 1) q
    join public.students st on st.id = q.student_id and st.is_active join public.classes c on c.id = st.class_id
    left join public.nb_sent n on n.student_id = st.id and n.week = wk and n.school_id = sch), '[]'::jsonb);
end $$;
alter function public.nb_messages(date) owner to tenant_fn;
revoke all on function public.nb_messages(date) from public, anon;
grant execute on function public.nb_messages(date) to authenticated;

create or replace function public._notebook_wa_mark(p_id text, p_by text)
returns jsonb language plpgsql set search_path = public as $$
declare wk date; v_stu uuid; sch uuid := public.current_school_id();
begin
  if p_id !~ '^\d{4}-\d{2}-\d{2}:[0-9a-fA-F-]{36}$' then raise exception 'Record not found'; end if;
  wk := split_part(p_id, ':', 1)::date; v_stu := split_part(p_id, ':', 2)::uuid;
  if not exists (select 1 from public.nb_marks m join public.nb_checks k on k.id = m.check_id where m.student_id = v_stu and k.week = wk and k.school_id = sch) then
    raise exception 'The copy of this child is complete now';
  end if;
  insert into public.nb_sent (school_id, week, student_id, wa_by) values (sch, wk, v_stu, p_by)
  on conflict (student_id, week) do update set wa_at = now(), wa_by = excluded.wa_by, wa_times = nb_sent.wa_times + 1;
  perform public._audit('WHATSAPP_SENT_TO_PARENT', 'notebook', (select admission_no from public.students where id = v_stu), jsonb_build_object('week', wk));
  return jsonb_build_object('sent_at', now(), 'sent_by', p_by);
end $$;
alter function public._notebook_wa_mark(text, text) owner to tenant_fn;
revoke all on function public._notebook_wa_mark(text, text) from public, anon, authenticated;

do $patch$
declare d text; a text := E'  if p_kind = ''half_day'' then\n'; b text := E'  if p_kind = ''notebook'' then return public._notebook_wa_mark(p_id, v_me.full_name); end if;\n  if p_kind = ''half_day'' then\n';
begin
  d := pg_get_functiondef('public.mark_parent_notified(text,text)'::regprocedure);
  if position(b in d) > 0 then return; end if;
  if length(d) - length(replace(d, a, '')) <> length(a) then raise exception 'patch mark_parent_notified does not fit'; end if;
  execute replace(d, a, b);
end $patch$;
