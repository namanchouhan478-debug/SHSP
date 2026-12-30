-- =====================================================================
--  82  FEE CALLS OF THE DAY
--  Who was called for fees on a day, by whom, and what the parents said: from the calling link and from Dues & follow-up.
--    fee_calls_day(date)       for Fees -> Calling link (admin only)
--    _daily_report_text        the evening report to the principal gets the same list
--  No new table. Nothing old is changed.
-- =====================================================================
create or replace function public._fee_calls_day(p_school uuid, p_date date)
returns table (at timestamptz, by_name text, kids text, father text, phone text, res text, note text, promise date, next_on date, due numeric, old_app boolean)
language sql stable security definer set search_path = public as $$
  with f as (
    select x.*, s.full_name, s.father_name, right(regexp_replace(coalesce(s.parent_phone, ''), '\D', '', 'g'), 10) as ph, c.name as cls, c.sort_order as so,
           x.created_by like '% (link)' as lk
      from public.fee_followups x join public.students s on s.id = x.student_id join public.classes c on c.id = s.class_id
     where x.school_id = p_school and x.kind in ('call', 'promise', 'visit')
       and x.created_at >= (p_date::timestamp at time zone 'Asia/Kolkata') and x.created_at < ((p_date + 1)::timestamp at time zone 'Asia/Kolkata')),
  -- one call = one line: brothers and sisters together (the link writes them at the same moment; otherwise the same number and the same words)
  g as (
    select f.created_at, regexp_replace(f.created_by, ' \(link\)$', '') as who, f.note, bool_or(f.lk) as lk,
           string_agg(f.full_name || ' (' || f.cls || ')', ', ' order by f.so desc, f.full_name) as kids, max(f.father_name) as father, max(nullif(f.ph, '')) as ph,
           max(f.promise_date) as pd, max(f.next_date) as nd, bool_or(f.kind = 'visit') as visit,
           sum((public._fee_calc(f.student_id, f.session, p_date)->>'balance_now')::numeric) as due
      from f group by f.created_at, f.created_by, f.note, case when f.lk then '' when f.ph = '' then f.student_id::text else f.ph end)
  select g.created_at, g.who, g.kids, g.father, g.ph,
         case when g.visit then 'visit' when g.note ~* '^(no answer\.|\s*c\.?\s*n\.?\s*r\.?\s*$)' or g.note ~* '^\s*(phone n(a)?hi lga|busy|(off|band) hai|kat diya)\s*$' then 'no_answer'
              when g.note like 'Says the fees are already paid.%' then 'says_paid' when g.note like 'Wrong number.%' then 'wrong_number' else 'talk' end,
         nullif(btrim(regexp_replace(coalesce(g.note, ''), '^(No answer\.|Says the fees are already paid\.|Wrong number\.)', '')), ''),
         g.pd, g.nd, g.due, g.who = 'ADMIN (old software)'
    from g order by g.created_at desc, g.kids
$$;
revoke all on function public._fee_calls_day(uuid, date) from public, anon, authenticated;
grant execute on function public._fee_calls_day(uuid, date) to tenant_fn, service_role;

create or replace function public.fee_calls_day(p_date date default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare d date := coalesce(p_date, (now() at time zone 'Asia/Kolkata')::date);
begin
  perform public._tw_admin();
  return jsonb_build_object('date', d, 'rows', coalesce((select jsonb_agg(to_jsonb(x)) from public._fee_calls_day(public.current_school_id(), d) x), '[]'::jsonb));
end $$;
alter function public.fee_calls_day(date) owner to tenant_fn;
revoke all on function public.fee_calls_day(date) from public, anon;
grant execute on function public.fee_calls_day(date) to authenticated;

-- the evening report to the principal
do $do$
declare d text; n text;
begin
  d := pg_get_functiondef('public._daily_report_text(uuid,date)'::regprocedure);
  if position('_fee_calls_day' in d) = 0 then
    n := replace(d, $q$  return t || E'\n_SHSP$q$, $q$
  -- 6. calls for fees: who was called and what was said
  select count(*), count(*) filter (where res = 'talk'), count(*) filter (where res = 'no_answer'), count(*) filter (where promise is not null) into n_all, n_tot, n_abs, n_leave from public._fee_calls_day(p_school, p_date);
  if n_all > 0 then
    t := t || format(E'\n📞 *आज फीस के लिए कॉल: %s परिवार*\nबात हुई: %s · फ़ोन नहीं उठा: %s%s\n', n_all, n_tot, n_abs, case when n_leave > 0 then format(' · तारीख दी: %s', n_leave) else '' end);
    with x as (select y.*, row_number() over (order by (y.res = 'no_answer'), y.at desc, y.kids) i from public._fee_calls_day(p_school, p_date) y)
    select string_agg(format('%s. %s – %s%s', i, kids, concat_ws(' ', case res when 'says_paid' then 'कहते हैं फीस दे दी।' when 'wrong_number' then 'गलत नंबर।' when 'visit' then 'स्कूल आए।' end,
                        coalesce(note, case when res = 'talk' then 'बात हुई' end)), case when promise is not null then format(' 📅 %s %s', extract(day from promise), mon[extract(month from promise)::int]) else '' end), E'\n' order by i) filter (where res <> 'no_answer' and i <= 30),
           string_agg(split_part(kids, ' (', 1) || case when position(', ' in kids) > 0 then ' +' || (length(kids) - length(replace(kids, ', ', ''))) / 2 else '' end, ', ' order by i) filter (where res = 'no_answer' and i <= 80), count(*) filter (where res <> 'no_answer' and i > 30)
      into s, s2, a from x;
    if s is not null then t := t || s || E'\n'; end if;
    if a > 0 then t := t || format(E'… और %s परिवार (ऐप में देखें)\n', a); end if;
    if s2 is not null then t := t || format(E'❌ *फ़ोन नहीं उठा:* %s\n', s2); end if;
    select string_agg(format('%s (%s)', by_name, c), ', ' order by c desc) into s from (select by_name, count(*) c from public._fee_calls_day(p_school, p_date) where not old_app group by 1) z;
    if s is not null then t := t || format(E'किसने कॉल किया: %s\n', s); end if;
  elsif exists (select 1 from public.fee_call_links l where l.school_id = p_school and l.stopped_at is null and l.expires_at > now()) then
    t := t || E'\n📞 *फीस की कॉल:* आज कोई कॉल नहीं हुई\n';
  end if;
  return t || E'\n_SHSP$q$);
    if n = d then raise exception '_daily_report_text is not as expected; nothing changed'; end if;
    execute n;
  end if;
end $do$;

-- the link: when this family has to be called again (from the link, from Dues & follow-up or from the old software).
-- Only the date goes out: old remarks can hold an amount, so they are never sent.
create or replace function public._fee_call_next(p_students uuid[], p_session text)
returns date language sql stable security definer set search_path = public as $$
  with f as (select next_date, created_at, (created_at at time zone 'Asia/Kolkata')::date as d from public.fee_followups where student_id = any (p_students) and session = p_session),
  n as (select next_date, created_at from f where next_date is not null order by created_at desc limit 1)
  select n.next_date from n where not exists (select 1 from f where f.created_at > n.created_at and f.d >= n.next_date)
$$;
revoke all on function public._fee_call_next(uuid[], text) from public, anon, authenticated;

do $do$
declare d text; n text;
begin
  d := pg_get_functiondef('public.fee_call_open(text,text)'::regprocedure);
  if position('_fee_call_next' in d) = 0 then
    n := replace(d, $q$'at', f.result_at, 'father'$q$, $q$'at', f.result_at, 'next', public._fee_call_next(f.students, k.session), 'father'$q$);
    if n = d then raise exception 'fee_call_open is not as expected; nothing changed'; end if;
    execute n;
  end if;
end $do$;
