-- 52  EXAM TIMETABLE: remembers whose admit card / timetable slip has been printed, so nobody gets it twice by mistake.
create table if not exists public.exam_card_prints (
  exam_id    integer not null references public.result_exams(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  kind       text not null check (kind in ('admit', 'slips')),
  school_id  uuid not null default public.current_school_id() references public.schools(id),
  times      integer not null default 1,
  first_at   timestamptz not null default now(),
  last_at    timestamptz not null default now(),
  last_by    text,
  primary key (exam_id, student_id, kind)
);
create index if not exists exam_card_prints_student on public.exam_card_prints (student_id);
alter table public.exam_card_prints enable row level security;
revoke all on public.exam_card_prints from anon, public, authenticated;
grant select, insert, update, delete on public.exam_card_prints to tenant_fn;
drop trigger if exists a0_tenant_fill on public.exam_card_prints;
create trigger a0_tenant_fill before insert on public.exam_card_prints for each row execute function public._tenant_fill();
drop trigger if exists a0_tenant_lock on public.exam_card_prints;
create trigger a0_tenant_lock before update of school_id on public.exam_card_prints for each row execute function public._tenant_lock();
drop policy if exists tenant_fn_all on public.exam_card_prints;
create policy tenant_fn_all on public.exam_card_prints for all to tenant_fn
  using (school_id = (select public.current_school_id())) with check (school_id = (select public.current_school_id()));

create or replace function public.exam_prints(p_exam integer)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public._res_office();
  return coalesce((select jsonb_agg(jsonb_build_object('s', student_id, 'k', kind, 'n', times, 'at', last_at, 'by', last_by))
                     from public.exam_card_prints where exam_id = p_exam and school_id = public.current_school_id()), '[]'::jsonb);
end $$;

-- p_undo: the print did not come out → the mark is taken off
create or replace function public.exam_prints_mark(p_exam integer, p_students uuid[], p_kind text, p_undo boolean default false)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v public.profiles; me uuid := public.current_school_id();
begin
  v := public._res_office();
  if not exists (select 1 from public.result_exams where id = p_exam and school_id = me) then raise exception 'Exam not found'; end if;
  if coalesce(array_length(p_students, 1), 0) = 0 or array_length(p_students, 1) > 1500 then raise exception 'Choose the students'; end if;
  if coalesce(p_undo, false) then
    delete from public.exam_card_prints where exam_id = p_exam and school_id = me and student_id = any (p_students);
  else
    if p_kind not in ('admit', 'slips') then raise exception 'Bad kind'; end if;
    insert into public.exam_card_prints (exam_id, student_id, kind, last_by)
    select p_exam, s.id, p_kind, v.full_name from public.students s where s.id = any (p_students) and s.school_id = me
    on conflict (exam_id, student_id, kind) do update set times = exam_card_prints.times + 1, last_at = now(), last_by = excluded.last_by;
  end if;
  return public.exam_prints(p_exam);
end $$;
do $$
declare f text;
begin
  foreach f in array array['public.exam_prints(integer)', 'public.exam_prints_mark(integer, uuid[], text, boolean)'] loop
    execute format('alter function %s owner to tenant_fn', f);
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
