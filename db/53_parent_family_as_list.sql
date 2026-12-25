-- 53  PARENTS' PAGE: the children of one sibling group (the school's own list) open together, also when their
--     mobile numbers or fathers' names differ. Only a group that is clearly many homes (more than 4 different
--     mobile numbers, e.g. a whole village written as one group) is still split by mobile number / father.
create or replace function public._parent_family(p_student uuid)
returns uuid[] language sql stable security definer set search_path = public as $$
  with recursive g as (
    select s.id, nullif(right(regexp_replace(coalesce(s.parent_phone, ''), '\D', '', 'g'), 10), '') ph, nullif(lower(split_part(btrim(coalesce(s.father_name, '')), ' ', 1)), '') fa
      from public.student_siblings me join public.student_siblings o on o.school_id = me.school_id and o.family_no = me.family_no
      join public.students s on s.id = o.student_id and s.is_active
     where me.student_id = p_student),
  many as (select count(distinct ph) > 4 as yes from g),
  f as (select id, ph, fa from g where id = p_student
        union select g.id, g.ph, g.fa from f join g on g.ph = f.ph or g.fa = f.fa or not (select yes from many))
  select coalesce((select array_agg(id order by id) from f), array[p_student]) $$;
