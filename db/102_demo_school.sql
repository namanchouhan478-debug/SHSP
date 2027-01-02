-- 102: a demo school full of made-up data, to show SHSP and Saathi to other schools.
-- It only ever touches a school whose code starts with DEMO. Nobody in it is real, and no child has a phone number, so no message can go out.

create or replace function public._demo_r(p text) returns double precision
language sql immutable set search_path = public as $$ select (('x' || substr(md5(p), 1, 8))::bit(32)::bigint)::double precision / 4294967296 $$;

-- how regular and how strong a made-up child is, 0 to 1; five of them need help in everything
create or replace function public._demo_kid(p_adm text, p_what text) returns double precision
language sql immutable set search_path = public as $$
  select case when p_adm in ('D0033', 'D0076', 'D0104', 'D0118', 'D0132') then case p_what when 'come' then 0.56 + 0.1 * public._demo_r(p_adm) else 0.0 end
              when p_what = 'come' then 0.80 + 0.19 * public._demo_r(p_adm || 'a') else 0.1 + 0.9 * public._demo_r(p_adm || 'm') end $$;

create or replace function public._demo_id(p_code text) returns uuid
language plpgsql stable security definer set search_path = public as $$
declare v public.schools;
begin
  if upper(coalesce(p_code, '')) !~ '^DEMO' then raise exception 'Only a school whose code starts with DEMO'; end if;
  select * into v from public.schools where code = upper(p_code);
  if v.id is null then raise exception 'School % not found', p_code; end if;
  if v.wa_session is not null then raise exception 'This school has WhatsApp connected: not a demo'; end if;
  return v.id;
end $$;

-- one working day: attendance of every class, the teachers' fingers
create or replace function public._demo_day(s uuid, d date) returns void
language plpgsql security definer set search_path = public as $$
declare v_m bigint;
begin
  if extract(dow from d) = 0 or exists (select 1 from public.attendance_holidays where school_id = s and date = d)
     or exists (select 1 from public.attendance_days where school_id = s and date = d) then return; end if;
  insert into public.attendance_marks (student_id, date, class_id, status, marked_by_name, school_id)
  select x.id, d, x.class_id, case when public._demo_r(x.id::text || d || 'l') < 0.2 then 'leave' else 'absent' end, 'Demo', s
    from (select st.*, public._demo_kid(st.admission_no, 'come') as rate from public.students st where st.school_id = s and st.is_active) x
   where public._demo_r(x.admission_no || d) > x.rate
      or (public._demo_r(x.admission_no || 'run') < 0.02 and d > (now() at time zone 'Asia/Kolkata')::date - 6)
  on conflict do nothing;
  insert into public.attendance_days (class_id, date, total, absent, on_leave, half_day, marked_by_name, school_id)
  select c.id, d, count(st.id), count(m.student_id) filter (where m.status = 'absent'), count(m.student_id) filter (where m.status = 'leave'), 0, 'Demo', s
    from public.classes c join public.students st on st.class_id = c.id and st.is_active
    left join public.attendance_marks m on m.student_id = st.id and m.date = d
   where c.school_id = s group by c.id;
  select id into v_m from public.fp_machines where school_id = s limit 1;
  if v_m is not null then
    insert into public.staff_punches (school_id, teacher_id, machine_id, fp_id, punched_at)
    select s, f.teacher_id, v_m, f.fp_id,
           (d::text || ' 09:' || lpad((case when public._demo_r(f.teacher_id || d::text) > 0.9 then 42 else 5 + floor(20 * public._demo_r(f.teacher_id || d::text))::int end)::text, 2, '0'))::timestamp at time zone 'Asia/Kolkata'
      from public.fp_fingers f where f.school_id = s and public._demo_r(f.teacher_id || d::text || 'x') < 0.95;
    if d < (now() at time zone 'Asia/Kolkata')::date then
      insert into public.staff_punches (school_id, teacher_id, machine_id, fp_id, punched_at)
      select s, p.teacher_id, v_m, p.fp_id, (d::text || ' 15:' || lpad((15 + floor(20 * public._demo_r(p.teacher_id || d::text || 'o'))::int)::text, 2, '0'))::timestamp at time zone 'Asia/Kolkata'
        from public.staff_punches p where p.school_id = s and (p.punched_at at time zone 'Asia/Kolkata')::date = d;
    end if;
  end if;
end $$;

-- homework, an entry of each kind and some fees for today
create or replace function public._demo_today(s uuid) returns void
language plpgsql security definer set search_path = public as $$
declare t date := (now() at time zone 'Asia/Kolkata')::date; v_u uuid; v_ss text; v_next date; n int; v_new int;
begin
  if extract(dow from t) = 0 or exists (select 1 from public.attendance_holidays where school_id = s and date = t) then return; end if;
  v_ss := case when extract(month from t) >= 4 then extract(year from t)::text || '-' || right((extract(year from t) + 1)::text, 2)
               else (extract(year from t) - 1)::text || '-' || right(extract(year from t)::text, 2) end;
  select id into v_u from public.profiles where school_id = s and role = 'admin' order by created_at limit 1;
  v_next := t + 1; while extract(dow from v_next) = 0 or exists (select 1 from public.attendance_holidays where school_id = s and date = v_next) loop v_next := v_next + 1; end loop;
  insert into public.homework (school_id, session, class_id, subject, day, due, body, teacher_name, via)
  select s, v_ss, c.id, a.subject, t, v_next,
         (case a.subject when 'Maths' then array['पाठ 4, प्रश्न 1 से 5', 'पाठ 6 के उदाहरण 2 और 3', 'अभ्यास 5.2, पहले चार सवाल'] when 'Hindi' then array['पाठ 7 के प्रश्न उत्तर', 'एक पेज सुलेख', 'पाठ 8 पढ़कर आना है']
               when 'English' then array['Lesson 5, questions 1 to 4', 'Learn 10 new words', 'Write a letter to your friend'] when 'Science' then array['पाठ 9 का चित्र बनाना है', 'पाठ 10 के छोटे प्रश्न'] else array['पाठ 6 याद करना है', 'मानचित्र भरना है'] end)
         [1 + floor(2 * public._demo_r(c.id || a.subject || t))::int], a.teacher_name, 'app'
    from public.classes c join public.teaching_assignments a on a.class_id = c.id and a.school_id = s
   where c.school_id = s and c.sort_order >= 4 and public._demo_r(c.id || a.subject || t || 'h') < 0.35 on conflict do nothing;
  if v_u is null or exists (select 1 from public.complaints where school_id = s and complaint_date = t) then return; end if;
  perform public._demo_entries(s, v_u, v_ss, t, 3);
  select count(*) into n from public.fee_payments where school_id = s;
  insert into public.fee_payments (school_id, receipt_no, student_id, session, paid_on, amount, mode, received_by)
  select s, 'DEMO-' || (1000 + n + row_number() over ()), q.id, v_ss, t, q.amt, case when public._demo_r(q.id::text || 'm') < 0.4 then 'upi' else 'cash' end, 'Demo Office'
    from (select st.id, min(f.amount) amt from public.students st join public.fee_structure f on f.class_id = st.class_id and f.session = v_ss
           where st.school_id = s and st.is_active group by st.id
          having coalesce((select sum(p.amount) from public.fee_payments p where p.student_id = st.id and p.session = v_ss), 0) < sum(f.amount)
           order by public._demo_r(st.id::text || t) limit 4) q;
end $$;

-- p_n complaints and p_n good works on one day
create or replace function public._demo_entries(s uuid, v_u uuid, v_ss text, d date, p_n int) returns void
language sql security definer set search_path = public as $$
  with kinds(rt, no, cat, txt) as (values
    ('complaint', 0, 'Homework Not Completed', 'गृहकार्य पूरा नहीं था, समझाया गया।'), ('complaint', 1, 'Late Coming', 'आज देर से स्कूल आए, कारण पूछा गया।'),
    ('complaint', 2, 'Uniform / Personal Hygiene', 'यूनिफ़ॉर्म पूरी नहीं थी, घर पर बताना है।'), ('complaint', 3, 'Classroom Disturbance', 'कक्षा में बातें कर रहे थे, समझाया गया।'),
    ('appreciation', 0, 'Excellent Homework', 'गृहकार्य बहुत साफ़ और पूरा किया।'), ('appreciation', 1, 'Good Behaviour', 'कक्षा में सबकी मदद की, व्यवहार अच्छा।'),
    ('appreciation', 2, 'Good Academic Performance', 'टेस्ट में बहुत अच्छा सुधार किया।'), ('appreciation', 3, 'Regular & Punctual', 'पूरे महीने रोज़ समय पर आए।')),
  -- a weak child gets complaints more often, a strong one good works
  picked as (select st.id, st.admission_no, st.full_name, c.name as cn, coalesce(c.class_teacher, 'Anita Sharma') as ct, g.rt, floor(4 * public._demo_r(st.id::text || d || g.rt))::int as no,
                    row_number() over (partition by g.rt order by public._demo_r(st.id::text || d || g.rt || 'o') * (case when g.rt = 'complaint' then 0.1 + public._demo_kid(st.admission_no, 'mark') else 1.3 - public._demo_kid(st.admission_no, 'mark') end)) as rn
               from public.students st join public.classes c on c.id = st.class_id cross join (values ('complaint'), ('appreciation')) g(rt)
              where st.school_id = s and st.is_active)
  insert into public.complaints (complaint_no, student_id, admission_no, student_name, class_name, category, categories, record_type, description, teacher_id, teacher_name, reporter_name, status, complaint_date, academic_session, created_at, school_id)
  select 'DEMO-' || to_char(d, 'YYMMDD') || '-' || left(p.rt, 1) || p.rn, p.id, p.admission_no, p.full_name, p.cn, k.cat, array[k.cat], p.rt, k.txt, v_u, p.ct, p.ct,
         case when p.rt = 'appreciation' then 'Noted' when d < current_date - 15 then 'Resolved' else 'Pending' end, d, v_ss, (d::text || ' 11:30')::timestamp at time zone 'Asia/Kolkata', s
    from picked p join kinds k on k.rt = p.rt and k.no = p.no where p.rn <= p_n
  on conflict do nothing;
$$;

create or replace function public.demo_fill(p_code text default 'DEMO') returns jsonb
language plpgsql security definer set search_path = public as $$
declare s uuid := public._demo_id(p_code); t date := (now() at time zone 'Asia/Kolkata')::date; v_u uuid; v_ss text; v_y int; d date; v_from date; v_h int; i1 int; i2 int; i3 int; e int; v_m bigint; r record; k int;
  tn text[] := array['Kavita Joshi','Pooja Nair','Meena Gupta','Seema Pawar','Rekha Tiwari','Suman Yadav','Nikhil Desai','Alka Mishra','Vivek Soni','Rohit Malviya','Deepak Saxena','Neha Kulkarni','Arvind Pandey','Sanjay Mehta'];
  ts text[] := array['Hindi','English','Maths','Hindi','Maths','EVS','English','Hindi','Maths','Sanskrit','Science','Hindi','Social Science','Maths'];
  bn text[] := array['Aarav','Vihaan','Ishaan','Kabir','Arnav','Reyansh','Dhruv','Atharv','Krish','Yash','Rudra','Shaurya','Ayush','Harsh','Manav','Parth','Tanish','Varun','Nakul','Siddharth','Aditya','Rohan','Kunal','Mayank','Lakshya','Chirag','Bhavesh','Gaurav','Hemant','Jatin','Karan','Lokesh','Mohit','Naveen','Piyush','Rishabh','Sahil','Tarun','Uday','Vikrant','Akash','Bharat','Chetan','Dinesh','Gopal','Himanshu','Inder','Jayesh','Kartik','Lalit','Mahesh','Nitin','Pankaj','Rajat','Sachin','Tushar','Utkarsh','Vishal','Abhay','Ankit','Devansh','Girish','Hitesh','Jai','Keshav','Madhav','Nilesh','Pranav','Ritesh','Sumit'];
  gn text[] := array['Ananya','Diya','Saanvi','Aadhya','Kiara','Myra','Pari','Anika','Navya','Ira','Avni','Riddhi','Siddhi','Khushi','Mahi','Nandini','Palak','Radhika','Sakshi','Tanvi','Urvi','Vaishnavi','Aditi','Bhumika','Chhavi','Disha','Esha','Gauri','Hina','Ishita','Janvi','Kavya','Lavanya','Mansi','Nidhi','Ojasvi','Prachi','Ritika','Shreya','Trisha','Anjali','Bharti','Charu','Divya','Garima','Harshita','Jyoti','Kajal','Lata','Megha','Neelam','Payal','Rashmi','Simran','Tara','Usha','Vidhi','Yamini','Aparna','Babita','Deepika','Ekta','Heena','Juhi','Kritika','Muskan','Namrata','Purvi','Roshni','Sneha'];
  sn text[] := array['Sharma','Verma','Patidar','Rathore','Solanki','Parmar','Joshi','Malviya','Chauhan','Gupta','Tiwari','Yadav','Jain','Mehta','Dubey','Saxena','Trivedi','Pawar','Kulkarni','Soni'];
  fn text[] := array['Ramesh','Suresh','Mahendra','Rajendra','Dilip','Kailash','Prakash','Manoj','Anil','Sunil','Vinod','Mukesh','Rakesh','Ashok','Santosh','Jagdish','Gopal','Bharat','Narendra','Sanjay'];
begin
  if exists (select 1 from public.students where school_id = s) then raise exception 'This demo school is already filled'; end if;
  select id into v_u from public.profiles where school_id = s and role = 'admin' order by created_at limit 1;
  if v_u is null then raise exception 'The demo school has no admin login yet'; end if;
  v_y := extract(year from t)::int - case when extract(month from t) >= 4 then 0 else 1 end; v_ss := v_y || '-' || right((v_y + 1)::text, 2);
  update public.school_settings set school_name = 'DEMO PUBLIC SCHOOL', school_type = 'English Medium School', address = 'Demo Nagar, Madhya Pradesh', phone = '', udise_code = '', att_start = '09:00', att_end = '15:00' where school_id = s;
  update public.schools set name = 'DEMO PUBLIC SCHOOL' where id = s;
  insert into public.enquiry_settings (school_id, is_open, name_hi) values (s, false, 'डेमो पब्लिक स्कूल') on conflict (school_id) do update set name_hi = excluded.name_hi;
  insert into public.attendance_holidays (date, name, school_id) values (make_date(v_y, 8, 15), 'Independence Day', s), (make_date(v_y, 10, 2), 'Gandhi Jayanti', s), (make_date(v_y, 12, 25), 'Christmas', s), (make_date(v_y + 1, 1, 26), 'Republic Day', s) on conflict do nothing;

  insert into public.teacher_directory (name, subject, school_id) values ('Anita Sharma', null, s);
  insert into public.teacher_directory (name, subject, school_id, home_class_id) select tn[c.sort_order + 1], ts[c.sort_order + 1], s, c.id from public.classes c where c.school_id = s and c.sort_order between 0 and 13 order by c.sort_order;
  update public.classes c set class_teacher = tn[c.sort_order + 1] where c.school_id = s and c.sort_order between 0 and 13;
  insert into public.teaching_assignments (teacher_name, class_id, subject, school_id)
  select tn[c.sort_order + 1], c.id, x, s from public.classes c cross join unnest(array['Hindi','English','Maths','EVS']) x where c.school_id = s and c.sort_order between 0 and 8 and (x <> 'EVS' or c.sort_order >= 4)
  union all
  select m.n, c.id, m.x, s from public.classes c cross join (values ('Neha Kulkarni','Hindi'),('Nikhil Desai','English'),('Sanjay Mehta','Maths'),('Deepak Saxena','Science'),('Arvind Pandey','Social Science'),('Rohit Malviya','Sanskrit')) m(n, x) where c.school_id = s and c.sort_order between 9 and 13
  on conflict do nothing;

  insert into public.students (admission_no, full_name, class_id, section, father_name, mother_name, address, medium, date_of_birth, gender, school_id)
  select 'D' || lpad((c.sort_order * 10 + g)::text, 4, '0'),
         (case when g % 2 = 1 then bn[c.sort_order * 5 + (g + 1) / 2] else gn[c.sort_order * 5 + g / 2] end) || ' ' || sn[1 + (c.sort_order * 7 + g * 3) % 20], c.id, 'A',
         fn[1 + (c.sort_order * 3 + g * 7) % 20] || ' ' || sn[1 + (c.sort_order * 7 + g * 3) % 20], (array['Sunita','Rekha','Kiran','Mamta','Seema','Anita','Geeta','Laxmi'])[1 + (c.sort_order + g) % 8] || ' ' || sn[1 + (c.sort_order * 7 + g * 3) % 20],
         'Demo Nagar', case when g = 10 then 'Hindi' else 'English' end, make_date(v_y - 3 - c.sort_order, 1 + (g * 5 + c.sort_order) % 12, 1 + (g * 9 + c.sort_order * 2) % 28), case when g % 2 = 1 then 'Male' else 'Female' end, s
    from public.classes c cross join generate_series(1, 10) g where c.school_id = s and c.sort_order between 0 and 13;
  -- two birthdays today, so that there is something to wish
  update public.students set date_of_birth = make_date(extract(year from date_of_birth)::int, extract(month from t)::int, least(28, extract(day from t)::int)) where school_id = s and admission_no in ('D0054', 'D0093');

  insert into public.fp_machines (school_id, name, key_hash) values (s, 'Demo finger machine', encode(extensions.gen_random_bytes(32), 'hex')) returning id into v_m;
  insert into public.fp_fingers (school_id, machine_id, fp_id, teacher_id, enrolled_at) select s, v_m, row_number() over (order by id), id, now() - interval '90 days' from public.teacher_directory where school_id = s and name <> 'Anita Sharma';
  insert into public.staff_att_rules (school_id, rules) values (s, jsonb_build_object('start', '09:00', 'late_after', '09:30', 'end', '15:15', 'weekly_off', jsonb_build_array(0), 'cl_per_month', 1, 'count_from', (t - 75)::text, 'half_in_after', '12:00', 'half_out_before', '14:00')) on conflict (school_id) do update set rules = excluded.rules;

  v_from := greatest(date_trunc('month', t - 75)::date, make_date(v_y, 4, 1));
  for d in select generate_series(v_from, t, interval '1 day')::date loop perform public._demo_day(s, d); end loop;
  for d in select generate_series(greatest(make_date(v_y, 6, 1), make_date(v_y, 4, 1)), v_from - 1, interval '1 month')::date loop
    insert into public.monthly_summary (student_id, month, working_days, present_days, school_id)
    select id, date_trunc('month', d)::date, 24, round(24 * public._demo_kid(admission_no, 'come'))::int, s from public.students where school_id = s on conflict do nothing;
  end loop;

  -- exams: every child has a strength of its own, a little better or worse with time
  k := 0;
  for r in select * from (values ('Test 1', 'unit', 20), ('Test 2', 'unit', 20), ('अर्धवार्षिक परीक्षा (Half Yearly)', 'half_yearly', 75), ('Test 3', 'unit', 20)) v(n, kd, mx) loop
    k := k + 1;
    insert into public.result_exams (school_id, session, name, kind, sort) values (s, v_ss, r.n, r.kd, k) returning id into e;
    insert into public.result_subjects (school_id, exam_id, class_id, subject, max_theory, pass_marks, sort) select s, e, a.class_id, a.subject, r.mx, round(r.mx * 0.33, 1), row_number() over (partition by a.class_id order by a.id) from public.teaching_assignments a where a.school_id = s;
    insert into public.result_marks (school_id, subject_id, student_id, theory, absent)
    select s, z.id, st.id, case when ab then null else greatest(1, least(r.mx, round(r.mx * (0.25 + 0.66 * public._demo_kid(st.admission_no, 'mark') + 0.05 * (k - 2) * (2 * public._demo_r(st.admission_no || 't') - 1) + 0.16 * (public._demo_r(st.admission_no || z.subject) - 0.5) + 0.08 * (public._demo_r(st.admission_no || z.id) - 0.5))::numeric))) end, ab
      from public.result_subjects z join public.students st on st.class_id = z.class_id cross join lateral (select public._demo_r(st.admission_no || z.id || 'ab') < 0.015 as ab) q where z.exam_id = e;
  end loop;
  insert into public.result_exams (school_id, session, name, kind, sort) values (s, v_ss, 'Test 4', 'unit', 5) returning id into e;
  insert into public.exam_timetable (school_id, exam_id, class_id, exam_date, subject, start_time, end_time)
  select s, e, a.class_id, x.dd, a.subject, '10:30', '12:00' from (select a.*, row_number() over (partition by a.class_id order by a.id) rn from public.teaching_assignments a join public.classes c on c.id = a.class_id where a.school_id = s and c.sort_order >= 9) a
    join (select dd::date, row_number() over (order by dd) rn from generate_series(t + 9, t + 25, interval '1 day') dd where extract(dow from dd) <> 0 and dd::date <> make_date(v_y + 1, 1, 26)) x on x.rn = a.rn;
  insert into public.result_settings (school_id) values (s) on conflict do nothing;

  for d in select generate_series(t - 80, t - 1, interval '2 days')::date loop
    if exists (select 1 from public.attendance_days where school_id = s and date = d) then perform public._demo_entries(s, v_u, v_ss, d, 2); end if;
  end loop;
  insert into public.monthly_progress (student_id, month, academic_session, class_name, subject, behaviour, studies, teacher_id, teacher_name, school_id)
  select st.id, m::date, v_ss, c.name, 'Class Teacher', (array['Needs Improvement','Average','Good','Good','Excellent'])[1 + floor(5 * public._demo_r(st.admission_no || 'b'))::int], (array['Needs Improvement','Average','Good','Good','Excellent'])[1 + floor(4.99 * public._demo_kid(st.admission_no, 'mark'))::int], v_u, c.class_teacher, s
    from public.students st join public.classes c on c.id = st.class_id cross join generate_series(date_trunc('month', t) - interval '3 months', date_trunc('month', t) - interval '1 month', interval '1 month') m where st.school_id = s on conflict do nothing;

  insert into public.fee_heads (school_id, name, kind, sort) values (s, 'Tuition Fees', 'tuition', 1) returning id into v_h;
  insert into public.fee_installments (school_id, session, name, due_date, sort) values (s, v_ss, 'Installment 1', make_date(v_y, 7, 31), 1) returning id into i1;
  insert into public.fee_installments (school_id, session, name, due_date, sort) values (s, v_ss, 'Installment 2', make_date(v_y, 10, 31), 2) returning id into i2;
  insert into public.fee_installments (school_id, session, name, due_date, sort) values (s, v_ss, 'Installment 3', make_date(v_y + 1, 2, 28), 3) returning id into i3;
  insert into public.fee_structure (school_id, session, class_id, head_id, installment_id, amount) select s, v_ss, c.id, v_h, i, 2000 + 250 * c.sort_order from public.classes c cross join unnest(array[i1, i2, i3]) i where c.school_id = s;
  insert into public.fee_settings (school_id) values (s) on conflict do nothing;
  insert into public.fee_payments (school_id, receipt_no, student_id, session, paid_on, amount, mode, received_by)
  select s, 'DEMO-' || (1000 + row_number() over (order by q.dd, q.id)), q.id, v_ss, least(q.dd, t - 1), q.amt, case when public._demo_r(q.id::text || q.n) < 0.4 then 'upi' else 'cash' end, 'Demo Office'
    from (select st.id, n, 2000 + 250 * c.sort_order amt, (case n when 1 then make_date(v_y, 7, 5) else make_date(v_y, 10, 8) end + floor(25 * public._demo_r(st.id::text || n))::int) dd
            from public.students st join public.classes c on c.id = st.class_id cross join generate_series(1, 2) n where st.school_id = s and public._demo_r(st.admission_no || 'f') > case n when 1 then 0.15 else 0.45 end) q where q.dd <= t;

  insert into public.student_documents (student_id, doc_name, school_id) select st.id, dt.name, s from public.students st cross join public.document_types dt where st.school_id = s and dt.school_id = s and public._demo_r(st.admission_no || dt.name) < 0.8 on conflict do nothing;
  insert into public.saathi_qa (school_id, asks, answer, updated_by) values
   (s, array['स्कूल का समय क्या है','स्कूल कितने बजे खुलता है','स्कूल की छुट्टी कितने बजे होती है'], 'बच्चों का स्कूल सुबह 9 बजे से दोपहर 3 बजे तक है।', 'Demo'),
   (s, array['स्कूल में क्या क्या सुविधा है','स्कूल में क्या सुविधाएं हैं'], 'स्कूल में कंप्यूटर लैब, लाइब्रेरी, खेल का मैदान और स्मार्ट बोर्ड हैं।', 'Demo'),
   (s, array['एडमिशन कब से शुरू होंगे','प्रवेश कब से शुरू है'], 'नए प्रवेश अप्रैल से शुरू होते हैं। फ़ॉर्म ऑफिस में मिलेगा।', 'Demo'),
   (s, array['यूनिफॉर्म कहां मिलेगी','ड्रेस कहां मिलेगी'], 'यूनिफॉर्म स्कूल के पास की दुकान पर मिलती है।', 'Demo');
  perform public._demo_today(s);
  perform public._demo_machines(s);
  return jsonb_build_object('students', (select count(*) from public.students where school_id = s), 'days', (select count(distinct date) from public.attendance_days where school_id = s), 'marks', (select count(*) from public.result_marks where school_id = s), 'entries', (select count(*) from public.complaints where school_id = s), 'payments', (select count(*) from public.fee_payments where school_id = s));
end $$;

-- a Saathi of a demo school may be asked everything by the made-up teachers
create or replace function public._demo_machines(s uuid) returns void
language sql security definer set search_path = public as $$
  update public.saathi_machines m set settings = coalesce(m.settings, '{}'::jsonb) || jsonb_build_object('soch', true, 'boss', (select jsonb_agg(id) from public.teacher_directory where school_id = s and name = 'Anita Sharma'),
         'msgs', (select jsonb_agg(id) from public.teacher_directory where school_id = s), 'fees', (select jsonb_agg(id) from public.teacher_directory where school_id = s)), set_ver = m.set_ver + 1, updated_at = now()
   where m.school_id = s and not (coalesce(m.settings, '{}'::jsonb) ? 'boss');
$$;

-- every morning: a new day for every demo school
create or replace function public.demo_tick() returns int
language plpgsql security definer set search_path = public as $$
declare r record; n int := 0;
begin
  for r in select id from public.schools where code ~ '^DEMO' and wa_session is null and exists (select 1 from public.students x where x.school_id = schools.id) loop
    perform public._demo_day(r.id, (now() at time zone 'Asia/Kolkata')::date); perform public._demo_today(r.id); perform public._demo_machines(r.id); n := n + 1;
  end loop; return n;
end $$;

revoke all on function public._demo_r(text), public._demo_kid(text, text), public._demo_id(text), public._demo_day(uuid, date), public._demo_today(uuid), public._demo_entries(uuid, uuid, text, date, int), public._demo_machines(uuid), public.demo_fill(text), public.demo_tick() from public, anon, authenticated;

-- 9:30 every morning (4:00 UTC)
do $$ begin if exists (select 1 from pg_namespace where nspname = 'cron') then perform cron.schedule('demo-tick', '0 4 * * *', 'select public.demo_tick()'); end if; end $$;
