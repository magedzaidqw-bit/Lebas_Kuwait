-- الموارد البشرية، بقية المرحلة 3: جداول الدوام، والاستئذان، والعمل الإضافي، والعمل من المنزل، وعذر الغياب، وشهادة الراتب، وتعديل البيانات، والشكاوى، والتعاميم.
-- إضافة فقط: أعمدة وجداول جديدة. لا يحذف ولا يغيّر بيانات قائمة. لا يرتبط شيء هنا بالراتب، ولا يُحفظ موقع جغرافي.
begin;
set local lock_timeout = '5s';

-- ===== الجداول =====
create table public.hr_shifts (
  id uuid primary key default gen_random_uuid(), name text not null unique check (btrim(name) <> '' and length(name) <= 60),
  kind text not null check (kind in ('fixed','flexible')), start_time time, end_time time check (end_time > start_time),
  minutes integer check (minutes between 60 and 960), off_days integer[] not null default '{5}' check (off_days <@ array[0,1,2,3,4,5,6] and cardinality(off_days) <= 4),
  home_days integer[] not null default '{}' check (home_days <@ array[0,1,2,3,4,5,6] and not home_days && off_days),
  active boolean not null default true, created_at timestamptz not null default now(),
  check (case kind when 'fixed' then start_time is not null and end_time is not null and minutes is null else minutes is not null and start_time is null and end_time is null end)
);
-- جدول الموظف من تاريخ معلوم. shift_id الفارغ يعيده إلى دوام الشركة
create table public.hr_employee_shifts (
  employee_id uuid not null references public.employees(id), from_day date not null, shift_id uuid references public.hr_shifts(id),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(), primary key (employee_id, from_day)
);
create index on public.hr_employee_shifts (shift_id);

alter table public.hr_attendance add column early_minutes integer not null default 0 check (early_minutes >= 0), add column place text check (place in ('office','home','field')),
  add column excused boolean not null default false check (not excused or status = 'absent'), add column excuse_note text check (length(excuse_note) <= 300);
alter table public.hr_leaves add column lead_ok boolean, add column lead_by uuid references public.app_users(id), add column lead_at timestamptz, add column lead_note text check (length(lead_note) <= 300), add column seen_at timestamptz;
alter table public.hr_attendance_fixes add column seen_at timestamptz;
alter table public.hr_departments add column min_staff integer check (min_staff between 1 and 500);

create table public.hr_requests (
  id uuid primary key default gen_random_uuid(), no integer generated always as identity unique,
  employee_id uuid not null references public.employees(id),
  kind text not null check (kind in ('permission','overtime','home','excuse','certificate','data')),
  day date, end_day date check (end_day >= day), from_time time, to_time time check (to_time > from_time),
  minutes integer check (minutes > 0), payload jsonb not null default '{}', result jsonb,
  reason text check (length(reason) <= 300), file_path text,
  status text not null default 'pending' check (status in ('pending','approved','rejected','cancelled')),
  requested_by uuid references public.app_users(id), decided_by uuid references public.app_users(id), decided_at timestamptz, decision_note text check (length(decision_note) <= 300),
  lead_ok boolean, lead_by uuid references public.app_users(id), lead_at timestamptz, lead_note text check (length(lead_note) <= 300),
  seen_at timestamptz, created_at timestamptz not null default now(),
  check (kind in ('certificate','data') or day is not null), check (kind not in ('permission','overtime') or (from_time is not null and to_time is not null))
);
create index on public.hr_requests (employee_id, day);
-- مسار كل طلب: من فعل ماذا ومتى. يراه صاحب الطلب ومسؤول الموارد
create table public.hr_request_events (
  id bigint generated always as identity primary key, ref uuid not null, employee_id uuid not null references public.employees(id),
  at timestamptz not null default now(), step text not null, actor_name text, note text
);
create index on public.hr_request_events (ref); create index on public.hr_request_events (employee_id);
-- الشكاوى خارج سجل التدقيق العام عمداً: السجل يراه مسؤول الموارد، والشكوى للمدير وحده
create table public.hr_complaints (
  id uuid primary key default gen_random_uuid(), no integer generated always as identity unique,
  employee_id uuid not null references public.employees(id), kind text not null check (kind in ('complaint','note')),
  subject text not null check (btrim(subject) <> '' and length(subject) <= 120), body text not null check (btrim(body) <> '' and length(body) <= 3000),
  status text not null default 'new' check (status in ('new','reviewing','closed')), reply text check (length(reply) <= 2000), replied_at timestamptz,
  seen_at timestamptz, created_at timestamptz not null default now()
);
create index on public.hr_complaints (employee_id);
create table public.hr_circulars (
  id uuid primary key default gen_random_uuid(), no integer generated always as identity unique,
  title text not null check (btrim(title) <> '' and length(title) <= 120), body text not null check (btrim(body) <> '' and length(body) <= 5000),
  department_id uuid references public.hr_departments(id), active boolean not null default true,
  created_by uuid references public.app_users(id), created_at timestamptz not null default now()
);
create table public.hr_circular_reads (
  circular_id uuid not null references public.hr_circulars(id), employee_id uuid not null references public.employees(id),
  read_at timestamptz not null default now(), primary key (circular_id, employee_id)
);
create index on public.hr_circular_reads (employee_id);

insert into public.hr_settings (key, label, value, unit, source, verified_on) values
 ('early_grace', 'سماح الانصراف المبكر قبل احتسابه', '15', 'دقيقة', 'اقتراح، يعدّله المدير', null),
 ('lead_review', 'رأي المدير المباشر قبل القرار', '0', 'نعم 1، لا 0', 'قرار المدير. الرأي لا يمنع القرار النهائي', null),
 ('ot_day_hours', 'أقصى عمل إضافي في اليوم', '2', 'ساعة', 'قانون العمل 6/2010، المادة 66، نسخة 2010 في موقع القوى العاملة. تُراجع التعديلات', null),
 ('ot_week_days', 'أقصى أيام العمل الإضافي في الأسبوع', '3', 'يوم', 'المادة 66، النسخة نفسها', null),
 ('ot_year_hours', 'أقصى عمل إضافي في السنة', '180', 'ساعة', 'المادة 66، النسخة نفسها', null),
 ('ot_year_days', 'أقصى أيام العمل الإضافي في السنة', '90', 'يوم', 'المادة 66، النسخة نفسها', null);
insert into public.hr_leave_types (name, pay, counts, source, sort) values ('إجازة طارئة', 'يحدد المدير أجرها وحدّها', 'work', 'سياسة داخلية. نسخة 2010 من قانون العمل لا تذكرها', 8);

-- ===== الدوام =====
create or replace function public.hr_setting_guard() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.key in ('work_start','work_end') and new.value !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'اكتب الوقت هكذا: 10:00'; end if;
  if new.key = 'weekly_off' and new.value !~ '^[0-6](,[0-6]){0,2}$' then raise exception 'اختر يوماً من 0 إلى 6'; end if;
  if new.key in ('late_grace','annual_leave_days','annual_leave_after_months','early_grace','ot_day_hours','ot_week_days','ot_year_hours','ot_year_days') and new.value !~ '^[0-9]{1,3}$' then raise exception 'اكتب رقماً صحيحاً'; end if;
  if new.key = 'lead_review' and new.value !~ '^[01]$' then raise exception 'اختر نعم أو لا'; end if;
  if new.key = 'work_start' and new.value >= public.hr_setting('work_end') or new.key = 'work_end' and new.value <= public.hr_setting('work_start') then raise exception 'نهاية الدوام بعد بدايته'; end if;
  return new;
end $$;
-- دوام الموظف في يوم معلوم: جدوله إن وُجد، وإلا دوام الشركة. free تعني بلا احتساب تأخير
create function public.hr_shift_on(emp uuid, d date) returns table (kind text, s time, e time, minutes integer, off integer[], home integer[]) language sql stable security definer set search_path = '' as $$
 select coalesce(h.kind, case when x.work_mode = 'fixed' then 'fixed' else 'free' end), case when h.id is null then public.hr_setting('work_start')::time else h.start_time end, case when h.id is null then public.hr_setting('work_end')::time else h.end_time end,
   h.minutes, coalesce(h.off_days, string_to_array(public.hr_setting('weekly_off'), ',')::int[]), coalesce(h.home_days, '{}')
 from public.employees x left join lateral (select shift_id from public.hr_employee_shifts where employee_id = x.id and from_day <= d order by from_day desc limit 1) a on true left join public.hr_shifts h on h.id = a.shift_id where x.id = emp $$;
create function public.hr_off(emp uuid, d date) returns boolean language sql stable security definer set search_path = '' as
$$ select extract(dow from d)::int = any ((select off from public.hr_shift_on(emp, d))::int[]) or exists (select 1 from public.hr_holidays where day = d and active) $$;
create function public.hr_leave_days(emp uuid, a date, b date, how text) returns integer language sql stable security definer set search_path = '' as
$$ select case when b < a then 0 when how = 'calendar' then b - a + 1 else (select count(*)::int from generate_series(a, b, '1 day') g where not public.hr_off(emp, g::date)) end $$;
-- دقائق الاستئذان المعتمد الواقعة بين ساعتين
create function public.hr_permitted(emp uuid, d date, a time, b time) returns integer language sql stable security definer set search_path = '' as
$$ select coalesce(sum(floor(extract(epoch from least(to_time, b) - greatest(from_time, a)) / 60)), 0)::int from public.hr_requests where employee_id = emp and kind = 'permission' and status = 'approved' and day = d and from_time < b and to_time > a $$;
create or replace function public.hr_late(emp uuid, t timestamptz) returns integer language sql stable security definer set search_path = '' as $$
 select case when w.kind <> 'fixed' or public.hr_off(emp, k.t::date) or k.t::time <= w.s then 0 when m.n <= public.hr_setting('late_grace')::int then 0 else m.n end
 from (select t at time zone 'Asia/Kuwait' as t) k, lateral public.hr_shift_on(emp, k.t::date) w, lateral (select floor(extract(epoch from (k.t::time - w.s)) / 60)::int - public.hr_permitted(emp, k.t::date, w.s, k.t::time) as n) m $$;
-- الانصراف المبكر في الدوام الثابت، والنقص عن الساعات المطلوبة في المرن
create function public.hr_early(emp uuid, i timestamptz, o timestamptz) returns integer language sql stable security definer set search_path = '' as $$
 select case when w.kind = 'free' or public.hr_off(emp, k.d) or m.n is null or m.n <= public.hr_setting('early_grace')::int then 0 else m.n end
 from (select (i at time zone 'Asia/Kuwait')::date as d, (o at time zone 'Asia/Kuwait') as o) k, lateral public.hr_shift_on(emp, k.d) w, lateral (select case
   when k.o::date > k.d then 0
   when w.kind = 'fixed' then case when k.o::time < w.e then floor(extract(epoch from (w.e - k.o::time)) / 60)::int - public.hr_permitted(emp, k.d, k.o::time, w.e) end
   when w.kind = 'flexible' then w.minutes - floor(extract(epoch from (o - i)) / 60)::int - public.hr_permitted(emp, k.d, '00:00', '23:59') end as n) m $$;
create function public.hr_place(emp uuid, d date) returns text language sql stable security definer set search_path = '' as $$
 select case when exists (select 1 from public.hr_requests where employee_id = emp and kind = 'home' and status = 'approved' and d between day and end_day) or extract(dow from d)::int = any (w.home) or x.work_mode = 'remote' then 'home' when x.work_mode = 'field' then 'field' else 'office' end
 from public.employees x, lateral public.hr_shift_on(emp, d) w where x.id = emp $$;
create function public.hr_attendance_fill() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.early_minutes := case when new.check_out is null then 0 else public.hr_early(new.employee_id, new.check_in, new.check_out) end;
  new.place := case when new.status in ('present','late') then public.hr_place(new.employee_id, new.day) end;
  if new.status <> 'absent' then new.excused := false; new.excuse_note := null; end if;
  return new;
end $$;
create trigger hr_attendance_fill before insert or update on public.hr_attendance for each row execute function public.hr_attendance_fill();
-- إعادة حساب أيام معلومة بعد استئذان أو تغيير جدول. لا تمس ساعات الحضور نفسها
create function public.hr_recalc(emp uuid, a date, b date) returns void language sql security definer set search_path = '' as $$
 update public.hr_attendance x set late_minutes = n.l, status = case when x.check_in is null then x.status when n.l > 0 then 'late' else 'present' end, updated_at = now()
 from (select id, case when check_in is null then 0 else public.hr_late(emp, check_in) end as l from public.hr_attendance where employee_id = emp and day between a and b and status in ('present','late')) n where x.id = n.id $$;
create function public.hr_save_shift(p_id uuid, s jsonb) returns uuid language plpgsql security definer set search_path = '' as $$
declare x public.hr_shifts := jsonb_populate_record(null::public.hr_shifts, s); o public.hr_shifts; v uuid;
begin
  if not public.hr_is_admin() then raise exception 'لا تملك صلاحية جداول الدوام' using errcode = '42501'; end if;
  if coalesce(btrim(x.name), '') = '' then raise exception 'اكتب اسم الجدول'; end if;
  if exists (select 1 from public.hr_shifts where name = btrim(x.name) and id is distinct from p_id) then raise exception 'يوجد جدول بهذا الاسم'; end if;
  if x.kind = 'fixed' and (x.start_time is null or x.end_time is null) then raise exception 'اكتب بداية الدوام ونهايته'; end if;
  if x.end_time <= x.start_time then raise exception 'نهاية الدوام بعد بدايته'; end if;
  if x.kind = 'flexible' and x.minutes is null then raise exception 'اكتب الساعات المطلوبة في اليوم'; end if;
  if x.off_days && x.home_days then raise exception 'يوم الراحة لا يكون يوم عمل من المنزل'; end if;
  if p_id is null then
    insert into public.hr_shifts (name, kind, start_time, end_time, minutes, off_days, home_days) values (btrim(x.name), x.kind, case when x.kind = 'fixed' then x.start_time end, case when x.kind = 'fixed' then x.end_time end, case when x.kind = 'flexible' then x.minutes end, coalesce(x.off_days, '{}'), coalesce(x.home_days, '{}')) returning id into v;
    return v;
  end if;
  select * into o from public.hr_shifts where id = p_id for update; if o.id is null then raise exception 'الجدول غير موجود'; end if;
  -- جدول عمل به أحد لا تتغير ساعاته، وإلا تغيّر معنى الأيام الماضية
  if exists (select 1 from public.hr_employee_shifts where shift_id = p_id) and (o.kind, o.start_time, o.end_time, o.minutes, o.off_days, o.home_days) is distinct from (x.kind, x.start_time, x.end_time, x.minutes, x.off_days, x.home_days) then raise exception 'هذا الجدول مستعمل. أنشئ جدولاً جديداً وانقل إليه الموظفين من تاريخ بدايته'; end if;
  update public.hr_shifts set (name, kind, start_time, end_time, minutes, off_days, home_days, active) = (btrim(x.name), x.kind, x.start_time, x.end_time, x.minutes, x.off_days, x.home_days, coalesce(x.active, o.active)) where id = p_id;
  return p_id;
end $$;
create function public.hr_assign_shift(p_employees uuid[], p_shift uuid, p_from date) returns integer language plpgsql security definer set search_path = '' as $$
declare v uuid; n int := 0;
begin
  if not public.hr_is_admin() then raise exception 'لا تملك صلاحية جداول الدوام' using errcode = '42501'; end if;
  if p_from is null or p_from < public.hr_today() - 31 then raise exception 'تاريخ البداية خلال الشهر الماضي أو بعده'; end if;
  if p_shift is not null and not exists (select 1 from public.hr_shifts where id = p_shift and active) then raise exception 'الجدول غير موجود أو موقوف'; end if;
  if coalesce(cardinality(p_employees), 0) = 0 then raise exception 'اختر موظفاً واحداً على الأقل'; end if;
  foreach v in array p_employees loop
    if v = public.hr_my_employee() and not public.hr_is_manager() then raise exception 'جدولك يحدده المدير'; end if;
    if not exists (select 1 from public.employees where id = v and status <> 'ended') then raise exception 'الموظف غير موجود أو انتهت خدمته'; end if;
    insert into public.hr_employee_shifts (employee_id, from_day, shift_id) values (v, p_from, p_shift) on conflict (employee_id, from_day) do update set shift_id = excluded.shift_id, updated_at = now();
    perform public.hr_recalc(v, p_from, public.hr_today()); n := n + 1;
  end loop;
  return n;
end $$;
create function public.hr_set_excuse(p_employee uuid, p_day date, p_on boolean, p_note text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.hr_is_admin() then raise exception 'لا تملك صلاحية تصحيح الحضور' using errcode = '42501'; end if;
  if p_employee = public.hr_my_employee() and not public.hr_is_manager() then raise exception 'لا يصحح أحد حضوره بنفسه'; end if;
  if coalesce(btrim(p_note), '') = '' then raise exception 'اكتب السبب'; end if;
  update public.hr_attendance set excused = p_on, excuse_note = btrim(p_note), updated_at = now() where employee_id = p_employee and day = p_day and status = 'absent';
  if not found then raise exception 'لا غياب مسجل في هذا اليوم'; end if;
end $$;

-- ===== الطلبات =====
create function public.hr_request_track() returns trigger language plpgsql security definer set search_path = '' as $$
declare n jsonb := to_jsonb(new); o jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) else '{}' end; v_step text; v_note text;
begin
  if tg_op = 'INSERT' then
    v_step := case when n->>'status' = 'approved' then 'recorded' else 'sent' end;
  elsif n->>'status' is distinct from o->>'status' then v_step := n->>'status'; v_note := n->>'decision_note';
  elsif n->'lead_ok' is distinct from o->'lead_ok' then v_step := case when (n->>'lead_ok')::boolean then 'lead_yes' else 'lead_no' end; v_note := n->>'lead_note';
  else return null; end if;
  insert into public.hr_request_events (ref, employee_id, step, actor_name, note) values (new.id, new.employee_id, v_step, (select full_name from public.app_users where id = public.hr_me()), v_note);
  return null;
end $$;
-- الإشعار يعود غير مقروء كلما تغيّرت الحالة بيد غير صاحب الطلب
create function public.hr_request_unseen() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status is distinct from old.status then new.seen_at := case when new.employee_id = public.hr_my_employee() then now() end; end if;
  return new;
end $$;
do $$ declare t text; begin foreach t in array array['hr_leaves','hr_attendance_fixes','hr_requests'] loop
  execute format('create trigger hr_track after insert or update on public.%I for each row execute function public.hr_request_track()', t);
  execute format('create trigger hr_unseen before update on public.%I for each row execute function public.hr_request_unseen()', t);
end loop; end $$;

-- الأثر بعد الاعتماد. داخلية: تُستدعى بعد التحقق من الصلاحية
create function public.hr_apply_request(p_id uuid) returns void language plpgsql security definer set search_path = '' as $$
declare r public.hr_requests; v jsonb;
begin
  select * into r from public.hr_requests where id = p_id;
  if r.kind = 'permission' then perform public.hr_recalc(r.employee_id, r.day, r.day);
  elsif r.kind = 'home' then perform public.hr_recalc(r.employee_id, r.day, r.end_day);
  elsif r.kind = 'excuse' then
    if exists (select 1 from public.hr_attendance where employee_id = r.employee_id and day = r.day and status in ('present','late')) then raise exception 'سُجّل حضوره في هذا اليوم، فلا غياب يُعذر'; end if;
    -- ما كان مسجلاً قبل العذر، ليعود إن أُلغي
    update public.hr_requests set result = jsonb_build_object('was', coalesce((select status from public.hr_attendance where employee_id = r.employee_id and day = r.day), 'none')) where id = p_id;
    insert into public.hr_attendance (employee_id, day, status, source, recorded_by, excused, excuse_note) values (r.employee_id, r.day, 'absent', 'fix', public.hr_me(), true, r.reason)
    on conflict (employee_id, day) do update set status = 'absent', excused = true, excuse_note = excluded.excuse_note, updated_at = now();
  elsif r.kind = 'certificate' then
    -- نسخة ثابتة من الراتب المعتمد يوم الإصدار، فلا تتغير الشهادة إن تغيّر الراتب بعدها
    select jsonb_build_object('on', public.hr_today(), 'lines', jsonb_agg(jsonb_build_object('label', label, 'amount', amount) order by (kind = 'basic') desc, label), 'total', sum(amount)) into v
      from (select distinct on (kind, label) kind, label, amount from public.salary_components where employee_id = r.employee_id and status = 'approved' and effective_from <= public.hr_today() order by kind, label, effective_from desc) s where amount > 0 or kind = 'basic';
    if v->'total' is null or v->>'total' is null then raise exception 'لا راتب معتمد في ملف الموظف. اعتمد راتبه أولاً'; end if;
    update public.hr_requests set result = v || (select jsonb_build_object('name', e.full_name_ar, 'title', t.name, 'hired', coalesce(e.start_date, e.hire_date), 'no', e.employee_no) from public.employees e left join public.hr_job_titles t on t.id = e.job_title_id where e.id = r.employee_id) where id = p_id;
  elsif r.kind = 'data' then
    update public.employees set phone = coalesce(r.payload->>'phone', phone), full_name_en = coalesce(r.payload->>'full_name_en', full_name_en) where id = r.employee_id and r.payload ?| array['phone','full_name_en'];
    if r.payload ?| array['email','address','emergency_name','emergency_phone'] then
      insert into public.employee_private (employee_id, email, address, emergency_name, emergency_phone) values (r.employee_id, r.payload->>'email', r.payload->>'address', r.payload->>'emergency_name', r.payload->>'emergency_phone')
      on conflict (employee_id) do update set email = coalesce(excluded.email, employee_private.email), address = coalesce(excluded.address, employee_private.address), emergency_name = coalesce(excluded.emergency_name, employee_private.emergency_name), emergency_phone = coalesce(excluded.emergency_phone, employee_private.emergency_phone), updated_at = now();
    end if;
  end if;
end $$;
create function public.hr_request(p_employee uuid, p_kind text, p jsonb) returns uuid language plpgsql security definer set search_path = '' as $$
declare x public.hr_requests := jsonb_populate_record(null::public.hr_requests, p - 'payload'); own boolean := coalesce(p_employee = public.hr_my_employee(), false); t date := public.hr_today(); w record; v uuid; k text; y jsonb := '{}'; n int;
begin
  if not own and not public.hr_is_admin() then raise exception 'لا تملك صلاحية تقديم طلب عن غيرك' using errcode = '42501'; end if;
  if not exists (select 1 from public.employees where id = p_employee and status not in ('ended','suspended')) then raise exception 'الموظف غير موجود أو ملفه غير نشط'; end if;
  if p_kind is null or p_kind not in ('permission','overtime','home','excuse','certificate','data') then raise exception 'نوع الطلب غير معروف'; end if;
  if x.file_path is not null and split_part(x.file_path, '/', 1) <> p_employee::text then raise exception 'مسار الملف لا يخص هذا الموظف'; end if;
  if p_kind not in ('certificate','data') then
    if x.day is null then raise exception 'اختر اليوم'; end if;
    if coalesce(btrim(x.reason), '') = '' then raise exception 'اكتب السبب'; end if;
    if x.day < t - 31 then raise exception 'هذا اليوم أقدم من شهر'; end if;
    if x.day > t + 90 then raise exception 'هذا اليوم أبعد من ثلاثة أشهر'; end if;
  end if;
  perform pg_advisory_xact_lock(hashtext('hr_req' || p_employee));
  select * into w from public.hr_shift_on(p_employee, x.day);
  if p_kind in ('permission','overtime') then
    if x.from_time is null or x.to_time is null then raise exception 'اكتب الوقت من وإلى'; end if;
    if x.to_time <= x.from_time then raise exception 'نهاية الوقت تسبق بدايته'; end if;
    if public.hr_on_leave(p_employee, x.day) then raise exception 'هذا اليوم إجازة معتمدة'; end if;
    if exists (select 1 from public.hr_requests where employee_id = p_employee and kind = p_kind and day = x.day and status in ('pending','approved') and from_time < x.to_time and to_time > x.from_time) then raise exception 'يوجد طلب في هذا الوقت'; end if;
  end if;
  if p_kind = 'permission' then
    if public.hr_off(p_employee, x.day) then raise exception 'هذا اليوم راحة أو عطلة، فلا يحتاج استئذاناً'; end if;
    if w.kind = 'fixed' and (x.from_time < w.s or x.to_time > w.e) then raise exception 'الاستئذان داخل وقت الدوام، من % إلى %', to_char(w.s, 'HH24:MI'), to_char(w.e, 'HH24:MI'); end if;
  elsif p_kind = 'overtime' then
    if w.kind = 'fixed' and not public.hr_off(p_employee, x.day) and x.from_time < w.e and x.to_time > w.s then raise exception 'هذا الوقت داخل الدوام. الإضافي قبله أو بعده'; end if;
    x.minutes := floor(extract(epoch from x.to_time - x.from_time) / 60);
  elsif p_kind = 'home' then
    x.end_day := coalesce(x.end_day, x.day);
    if x.end_day < x.day or x.end_day - x.day > 30 then raise exception 'المدة من يوم إلى 31 يوماً'; end if;
    if (select attendance_by from public.employees where id = p_employee) <> 'self' then raise exception 'العمل من المنزل لمن يسجّل حضوره بنفسه'; end if;
    if public.hr_leave_days(p_employee, x.day, x.end_day, 'work') = 0 then raise exception 'هذه الأيام راحة أو عطلة'; end if;
    if exists (select 1 from public.hr_requests where employee_id = p_employee and kind = 'home' and status in ('pending','approved') and day <= x.end_day and end_day >= x.day) then raise exception 'يوجد طلب عمل من المنزل في هذه الأيام'; end if;
  elsif p_kind = 'excuse' then
    if x.day > t then raise exception 'العذر ليوم مضى أو لليوم. لما بعده اطلب إجازة'; end if;
    if public.hr_off(p_employee, x.day) or public.hr_on_leave(p_employee, x.day) then raise exception 'هذا اليوم راحة أو إجازة، فلا غياب فيه'; end if;
    if exists (select 1 from public.hr_attendance where employee_id = p_employee and day = x.day and (status in ('present','late') or excused)) then raise exception 'سُجّل حضورك أو قُبل عذرك في هذا اليوم'; end if;
    if exists (select 1 from public.hr_requests where employee_id = p_employee and kind = 'excuse' and day = x.day and status = 'pending') then raise exception 'يوجد طلب عذر لهذا اليوم ينتظر القرار'; end if;
  elsif p_kind = 'certificate' then
    x.day := null; y := jsonb_build_object('to', left(nullif(btrim(p->'payload'->>'to'), ''), 120));
    if y->>'to' is null then raise exception 'اكتب الجهة التي تُقدَّم إليها الشهادة'; end if;
    if exists (select 1 from public.hr_requests where employee_id = p_employee and kind = 'certificate' and status = 'pending') then raise exception 'لديك طلب شهادة ينتظر القرار'; end if;
  else
    if not own then raise exception 'عدّل ملف الموظف مباشرة'; end if;
    x.day := null;
    foreach k in array array['phone','full_name_en','email','address','emergency_name','emergency_phone'] loop
      if nullif(btrim(p->'payload'->>k), '') is not null then y := y || jsonb_build_object(k, left(btrim(p->'payload'->>k), 200)); end if;
    end loop;
    if y = '{}' then raise exception 'اكتب البيان الذي تريد تعديله'; end if;
    if y->>'email' !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then raise exception 'البريد غير صحيح'; end if;
    if y->>'phone' !~ '^\+?[0-9 ]{6,20}$' or y->>'emergency_phone' !~ '^\+?[0-9 ]{6,20}$' then raise exception 'رقم الهاتف غير صحيح'; end if;
    if exists (select 1 from public.hr_requests where employee_id = p_employee and kind = 'data' and status = 'pending') then raise exception 'لديك طلب تعديل ينتظر القرار'; end if;
  end if;
  insert into public.hr_requests (employee_id, kind, day, end_day, from_time, to_time, minutes, payload, reason, file_path, status, requested_by, decided_by, decided_at)
  values (p_employee, p_kind, x.day, case when p_kind = 'home' then x.end_day end, case when p_kind in ('permission','overtime') then x.from_time end, case when p_kind in ('permission','overtime') then x.to_time end, case when p_kind = 'overtime' then x.minutes end, y, nullif(btrim(x.reason), ''), x.file_path,
    case when own then 'pending' else 'approved' end, public.hr_me(), case when not own then public.hr_me() end, case when not own then now() end) returning id into v;
  if not own then perform public.hr_apply_request(v); end if;
  return v;
end $$;
create function public.hr_decide_request(p_id uuid, p_ok boolean, p_note text default null, p_minutes integer default null) returns void language plpgsql security definer set search_path = '' as $$
declare r public.hr_requests;
begin
  if not public.hr_is_admin() then raise exception 'لا تملك صلاحية القرار' using errcode = '42501'; end if;
  select * into r from public.hr_requests where id = p_id for update;
  if r.id is null or r.status <> 'pending' then raise exception 'هذا الطلب حُسم من قبل'; end if;
  if r.employee_id = public.hr_my_employee() then raise exception 'لا يعتمد أحد طلبه بنفسه'; end if;
  if p_ok is null then raise exception 'القرار: اعتماد أو رفض'; end if;
  if not p_ok and coalesce(btrim(p_note), '') = '' then raise exception 'اكتب سبب الرفض'; end if;
  if p_ok and r.kind = 'overtime' and p_minutes is not null and p_minutes not between 1 and floor(extract(epoch from r.to_time - r.from_time) / 60) then raise exception 'المدة المعتمدة لا تزيد على المطلوبة'; end if;
  update public.hr_requests set status = case when p_ok then 'approved' else 'rejected' end, minutes = case when r.kind = 'overtime' then coalesce(p_minutes, r.minutes) end, decided_by = public.hr_me(), decided_at = now(), decision_note = nullif(btrim(p_note), '') where id = p_id;
  if p_ok then perform public.hr_apply_request(p_id); end if;
end $$;
create function public.hr_cancel_request(p_id uuid, p_note text default null) returns void language plpgsql security definer set search_path = '' as $$
declare r public.hr_requests; own boolean;
begin
  select * into r from public.hr_requests where id = p_id for update; own := coalesce(r.employee_id = public.hr_my_employee(), false);
  if r.id is null or not (own or public.hr_is_admin()) then raise exception 'الطلب غير موجود' using errcode = '42501'; end if;
  if r.status not in ('pending','approved') then raise exception 'هذا الطلب مغلق من قبل'; end if;
  if r.status = 'approved' and r.kind in ('certificate','data') then raise exception 'نُفّذ هذا الطلب، فلا يُلغى'; end if;
  if own and r.status = 'approved' and not public.hr_is_manager() then raise exception 'الطلب معتمد. اطلب إلغاءه من مسؤول الموارد البشرية'; end if;
  if not own and coalesce(btrim(p_note), '') = '' then raise exception 'اكتب سبب الإلغاء'; end if;
  update public.hr_requests set status = 'cancelled', decided_by = public.hr_me(), decided_at = now(), decision_note = nullif(btrim(p_note), '') where id = p_id;
  if r.status = 'approved' then
    if r.kind in ('permission','home') then perform public.hr_recalc(r.employee_id, r.day, coalesce(r.end_day, r.day));
    elsif r.kind = 'excuse' then update public.hr_attendance set status = r.result->>'was', excused = false, excuse_note = null, updated_at = now() where employee_id = r.employee_id and day = r.day and status = 'absent' and excused; end if;
  end if;
end $$;
-- رأي المدير المباشر: يرى الأيام والأوقات، ولا يرى نوع الإجازة ولا سببها ولا الشهادات ولا البيانات
create function public.hr_team_requests() returns table (src text, id uuid, employee_id uuid, kind text, day date, end_day date, from_time time, to_time time, reason text, lead_ok boolean, lead_note text) language sql stable security definer set search_path = '' as $$
 select 'leave', l.id, l.employee_id, 'leave', l.start_day, l.end_day, null::time, null::time, null, l.lead_ok, l.lead_note from public.hr_leaves l where l.status = 'pending' and public.hr_setting('lead_review') = '1' and public.hr_leads(l.employee_id)
 union all select 'request', r.id, r.employee_id, r.kind, r.day, r.end_day, r.from_time, r.to_time, r.reason, r.lead_ok, r.lead_note from public.hr_requests r where r.status = 'pending' and r.kind in ('permission','overtime','home') and public.hr_setting('lead_review') = '1' and public.hr_leads(r.employee_id) order by 5 $$;
create function public.hr_lead_opinion(p_src text, p_id uuid, p_ok boolean, p_note text default null) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.hr_team_requests() t where t.src = p_src and t.id = p_id) then raise exception 'الطلب غير موجود أو حُسم' using errcode = '42501'; end if;
  if p_ok is null then raise exception 'الرأي: موافق أو غير موافق'; end if;
  if not p_ok and coalesce(btrim(p_note), '') = '' then raise exception 'اكتب السبب'; end if;
  if p_src = 'leave' then update public.hr_leaves set lead_ok = p_ok, lead_by = public.hr_me(), lead_at = now(), lead_note = nullif(btrim(p_note), '') where id = p_id and status = 'pending';
  else update public.hr_requests set lead_ok = p_ok, lead_by = public.hr_me(), lead_at = now(), lead_note = nullif(btrim(p_note), '') where id = p_id and status = 'pending'; end if;
end $$;
create function public.hr_seen() returns void language plpgsql security definer set search_path = '' as $$
declare v uuid := public.hr_my_employee();
begin
  update public.hr_leaves set seen_at = now() where employee_id = v and status <> 'pending' and seen_at is null;
  update public.hr_attendance_fixes set seen_at = now() where employee_id = v and status <> 'pending' and seen_at is null;
  update public.hr_requests set seen_at = now() where employee_id = v and status <> 'pending' and seen_at is null;
  update public.hr_complaints set seen_at = now() where employee_id = v and replied_at is not null and seen_at is null;
end $$;

-- ===== الشكاوى والتعاميم =====
create function public.hr_complain(p_kind text, p_subject text, p_body text) returns integer language plpgsql security definer set search_path = '' as $$
declare v int;
begin
  if public.hr_my_employee() is null then raise exception 'لا ملف وظيفي مرتبط بحسابك'; end if;
  if coalesce(btrim(p_subject), '') = '' or coalesce(btrim(p_body), '') = '' then raise exception 'اكتب العنوان والتفاصيل'; end if;
  insert into public.hr_complaints (employee_id, kind, subject, body) values (public.hr_my_employee(), p_kind, btrim(p_subject), btrim(p_body)) returning no into v; return v;
end $$;
create function public.hr_answer_complaint(p_id uuid, p_status text, p_reply text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.hr_is_manager() then raise exception 'الشكاوى للمدير وحده' using errcode = '42501'; end if;
  if p_status is null or p_status not in ('reviewing','closed') then raise exception 'اختر الحالة'; end if;
  if coalesce(btrim(p_reply), '') = '' then raise exception 'اكتب الرد'; end if;
  update public.hr_complaints set status = p_status, reply = btrim(p_reply), replied_at = now(), seen_at = null where id = p_id and status <> 'closed';
  if not found then raise exception 'أُغلقت من قبل'; end if;
end $$;
create function public.hr_publish_circular(p_title text, p_body text, p_department uuid default null) returns uuid language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  if not public.hr_is_admin() then raise exception 'لا تملك صلاحية التعاميم' using errcode = '42501'; end if;
  if coalesce(btrim(p_title), '') = '' or coalesce(btrim(p_body), '') = '' then raise exception 'اكتب العنوان والنص'; end if;
  insert into public.hr_circulars (title, body, department_id, created_by) values (btrim(p_title), btrim(p_body), p_department, public.hr_me()) returning id into v; return v;
end $$;
create function public.hr_withdraw_circular(p_id uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.hr_is_admin() then raise exception 'لا تملك صلاحية التعاميم' using errcode = '42501'; end if;
  update public.hr_circulars set active = false where id = p_id and active; if not found then raise exception 'سُحب من قبل'; end if;
end $$;
create function public.hr_for_me(p_department uuid) returns boolean language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.employees where id = public.hr_my_employee() and status <> 'ended' and (p_department is null or department_id = p_department)) $$;
create function public.hr_read_circular(p_id uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.hr_circulars where id = p_id and active and public.hr_for_me(department_id)) then raise exception 'التعميم غير موجود' using errcode = '42501'; end if;
  insert into public.hr_circular_reads (circular_id, employee_id) values (p_id, public.hr_my_employee()) on conflict do nothing;
end $$;

-- ===== الإجازات =====
create function public.hr_save_leave_type(p_id uuid, s jsonb) returns uuid language plpgsql security definer set search_path = '' as $$
declare x public.hr_leave_types := jsonb_populate_record(null::public.hr_leave_types, s); o public.hr_leave_types; v uuid;
begin
  if not public.hr_is_manager() then raise exception 'أنواع الإجازات يعدّلها المدير' using errcode = '42501'; end if;
  if coalesce(btrim(x.name), '') = '' or coalesce(btrim(x.pay), '') = '' then raise exception 'اكتب الاسم وحكم الأجر'; end if;
  if x.counts is null or x.counts not in ('work','calendar') then raise exception 'اختر طريقة عد الأيام'; end if;
  if x.max_days not between 1 and 366 then raise exception 'الحد من 1 إلى 366 يوماً'; end if;
  if exists (select 1 from public.hr_leave_types where name = btrim(x.name) and id is distinct from p_id) then raise exception 'يوجد نوع بهذا الاسم'; end if;
  if p_id is null then
    insert into public.hr_leave_types (name, pay, counts, max_days, needs_file, source) values (btrim(x.name), btrim(x.pay), x.counts, x.max_days, coalesce(x.needs_file, false), coalesce(nullif(btrim(x.source), ''), 'سياسة داخلية')) returning id into v; return v;
  end if;
  select * into o from public.hr_leave_types where id = p_id for update; if o.id is null then raise exception 'النوع غير موجود'; end if;
  if o.counts <> x.counts and exists (select 1 from public.hr_leaves where type_id = p_id) then raise exception 'سُجّلت إجازات بهذا النوع، فلا تتغير طريقة عد أيامه'; end if;
  if o.from_balance and (x.active is false or x.counts <> 'work') then raise exception 'الإجازة السنوية لا توقف، وتُعد بأيام العمل'; end if;
  update public.hr_leave_types set name = btrim(x.name), pay = btrim(x.pay), counts = x.counts, max_days = x.max_days, needs_file = coalesce(x.needs_file, false), source = nullif(btrim(x.source), ''), active = coalesce(x.active, o.active) where id = p_id;
  return p_id;
end $$;
-- أيام الراحة صارت بحسب الموظف، فتتبعها مدة الإجازة ورصيدها
create or replace function public.hr_work_rules() returns jsonb language sql stable security definer set search_path = '' as
$$ select case when public.hr_me() is null then null else jsonb_build_object('start', public.hr_setting('work_start'), 'end', public.hr_setting('work_end'), 'off', to_jsonb(string_to_array(public.hr_setting('weekly_off'), ',')::int[]),
   'grace', public.hr_setting('late_grace')::int, 'early', public.hr_setting('early_grace')::int, 'lead', public.hr_setting('lead_review') = '1', 'since', (select min(day) from public.hr_attendance), 'months', public.hr_setting('annual_leave_after_months')::int,
   'holidays', (select coalesce(jsonb_object_agg(day, name), '{}') from public.hr_holidays where active)) end $$;
create or replace function public.hr_request_leave(p_employee uuid, p_type uuid, p_start date, p_end date, p_reason text default null, p_file text default null) returns uuid language plpgsql security definer set search_path = '' as $$
declare own boolean := coalesce(p_employee = public.hr_my_employee(), false); t public.hr_leave_types; v uuid;
begin
  if not own and not public.hr_is_admin() then raise exception 'لا تملك صلاحية تسجيل إجازة لغيرك' using errcode = '42501'; end if;
  if not exists (select 1 from public.employees where id = p_employee and status <> 'ended') then raise exception 'الموظف غير موجود أو انتهت خدمته'; end if;
  select * into t from public.hr_leave_types where id = p_type and active;
  if t.id is null then raise exception 'اختر نوع الإجازة'; end if;
  if p_start is null or p_end is null or p_end < p_start then raise exception 'نهاية الإجازة تسبق بدايتها'; end if;
  if p_end - p_start > 366 then raise exception 'المدة أطول من سنة'; end if;
  if own and p_start < public.hr_today() - 31 then raise exception 'الإجازة أقدم من شهر. يسجّلها مسؤول الموارد البشرية'; end if;
  if public.hr_leave_days(p_employee, p_start, p_end, t.counts) = 0 then raise exception 'هذه الأيام إجازة رسمية أو أسبوعية أصلاً'; end if;
  if p_file is not null and split_part(p_file, '/', 1) <> p_employee::text then raise exception 'مسار الملف لا يخص هذا الموظف'; end if;
  perform pg_advisory_xact_lock(hashtext('hr_leave' || p_employee));
  if exists (select 1 from public.hr_leaves where employee_id = p_employee and status in ('pending','approved') and daterange(start_day, end_day, '[]') && daterange(p_start, p_end, '[]')) then raise exception 'توجد إجازة أو طلب في هذه الأيام'; end if;
  insert into public.hr_leaves (employee_id, type_id, start_day, end_day, reason, file_path, status, requested_by, decided_by, decided_at)
  values (p_employee, p_type, p_start, p_end, nullif(btrim(p_reason), ''), p_file, case when own then 'pending' else 'approved' end, public.hr_me(), case when not own then public.hr_me() end, case when not own then now() end) returning id into v;
  return v;
end $$;
-- يوم راحة المندوب يظهر للكول سنتر بجانب اسمه
create or replace function public.hr_agents_day(p_day date) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_today date := public.hr_today();
begin
  if not public.hr_can_mark() then raise exception 'لا تملك صلاحية حضور المناديب' using errcode = '42501'; end if;
  return jsonb_build_object('day', p_day, 'today', v_today, 'off', public.hr_is_off(p_day), 'holiday', (select name from public.hr_holidays where day = p_day and active),
    'editable', p_day <= v_today and (public.hr_is_admin() or p_day >= v_today - 3), 'link', public.hr_is_manager(),
    'agents', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'name', e.full_name_ar, 'bot', e.bot_agent_id, 'leave', public.hr_on_leave(e.id, p_day), 'rest', public.hr_off(e.id, p_day), 'excused', coalesce(a.excused, false),
        'status', coalesce(a.status, 'none'), 'note', a.note, 'by', u.full_name, 'at', case when a.status <> 'none' then a.updated_at end) order by e.employee_no), '[]')
      from public.employees e left join public.hr_attendance a on a.employee_id = e.id and a.day = p_day left join public.app_users u on u.id = a.recorded_by
      where e.attendance_by = 'call_center' and e.status <> 'suspended' and (e.ended_on is null or e.ended_on >= p_day) and (e.hire_date is null or e.hire_date <= p_day)));
end $$;
create or replace function public.hr_leave_balances() returns table (employee_id uuid, needs_opening boolean, as_of date, opening numeric, accrued numeric, used integer, pending integer, balance numeric, first_leave date)
language sql stable security definer set search_path = '' as $$
 select e.id, x.need, x.base, coalesce(o.days, 0), x.acc, coalesce(u.used, 0), coalesce(u.pend, 0), case when x.need or x.base is null then null else round(coalesce(o.days, 0) + x.acc - coalesce(u.used, 0), 1) end,
   (coalesce(e.start_date, e.hire_date) + make_interval(months => public.hr_setting('annual_leave_after_months')::int))::date
 from public.employees e left join public.hr_leave_opening o on o.employee_id = e.id
 cross join lateral (select coalesce(o.as_of, e.start_date, e.hire_date) as base) b
 cross join lateral (select b.base, o.employee_id is null and (b.base is null or b.base < (e.created_at at time zone 'Asia/Kuwait')::date - 31) as need,
   round(greatest(least(public.hr_today(), coalesce(e.ended_on, public.hr_today())) - b.base, 0) * public.hr_setting('annual_leave_days')::numeric / 365, 2) as acc) x
 left join lateral (select sum(public.hr_leave_days(e.id, greatest(l.start_day, x.base + case when o.employee_id is null then 0 else 1 end), l.end_day, 'work')) filter (where l.status = 'approved')::int as used,
     sum(public.hr_leave_days(e.id, greatest(l.start_day, x.base + case when o.employee_id is null then 0 else 1 end), l.end_day, 'work')) filter (where l.status = 'pending')::int as pend
   from public.hr_leaves l join public.hr_leave_types t on t.id = l.type_id and t.from_balance where l.employee_id = e.id and l.status in ('approved','pending')) u on true
 where public.hr_is_admin() or e.id = public.hr_my_employee() $$;
-- السجل لا يعيد كتابة الراتب ولا البيانات الشخصية، ولا يسجّل قراءة الإشعار
create or replace function public.hr_audit() returns trigger language plpgsql security definer set search_path = '' as $$
declare o jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) else '{}' end; n jsonb := to_jsonb(new); c jsonb;
  hidden text[] := array['civil_id','number','address','emergency_name','emergency_phone','email','phone','payload','result'];
begin
  select jsonb_object_agg(k, case when k = any(hidden) then to_jsonb('محجوب'::text) else jsonb_build_array(o->k, n->k) end) into c
  from jsonb_object_keys(n) k where n->k is distinct from o->k and k not in ('updated_at','created_at','seen_at') and not (tg_op = 'INSERT' and n->k = 'null');
  if c is null then return null; end if;
  insert into public.hr_audit_log(actor, table_name, row_id, employee_id, action, changes)
  values (public.hr_me(), tg_table_name, coalesce(n->>'id', n->>'employee_id', n->>'app_user_id', n->>'key'),
          case when tg_table_name = 'employees' then (n->>'id')::uuid else (n->>'employee_id')::uuid end, lower(tg_op), c);
  return null;
end $$;

-- ===== الصلاحيات =====
do $$ declare t text; begin
  foreach t in array array['hr_shifts','hr_employee_shifts','hr_requests','hr_request_events','hr_complaints','hr_circulars','hr_circular_reads'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    if t in ('hr_shifts','hr_employee_shifts','hr_requests','hr_circulars') then execute format('create trigger hr_audit after insert or update on public.%I for each row execute function public.hr_audit()', t); end if;
  end loop;
end $$;
create policy r on public.hr_shifts for select to authenticated using ((select public.hr_me()) is not null);
create policy r on public.hr_employee_shifts for select to authenticated using ((select public.hr_is_admin()) or employee_id = (select public.hr_my_employee()));
create policy r on public.hr_requests for select to authenticated using ((select public.hr_is_admin()) or employee_id = (select public.hr_my_employee()));
create policy r on public.hr_request_events for select to authenticated using ((select public.hr_is_admin()) or employee_id = (select public.hr_my_employee()));
create policy r on public.hr_complaints for select to authenticated using ((select public.hr_is_manager()) or employee_id = (select public.hr_my_employee()));
create policy r on public.hr_circulars for select to authenticated using ((select public.hr_is_admin()) or (active and public.hr_for_me(department_id)));
create policy r on public.hr_circular_reads for select to authenticated using ((select public.hr_is_admin()) or employee_id = (select public.hr_my_employee()));
-- كل دالة جديدة مغلقة، ثم يُفتح للصفحة ما تحتاجه بالاسم
do $$ declare f text; begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('hr_shift_on','hr_off','hr_leave_days','hr_permitted','hr_early','hr_place','hr_attendance_fill','hr_recalc','hr_request_track','hr_request_unseen','hr_apply_request',
    'hr_save_shift','hr_assign_shift','hr_set_excuse','hr_request','hr_decide_request','hr_cancel_request','hr_team_requests','hr_lead_opinion','hr_seen','hr_complain','hr_answer_complaint','hr_publish_circular','hr_withdraw_circular','hr_for_me','hr_read_circular','hr_save_leave_type') loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
  end loop;
end $$;
grant execute on function public.hr_save_shift(uuid,jsonb), public.hr_assign_shift(uuid[],uuid,date), public.hr_set_excuse(uuid,date,boolean,text), public.hr_request(uuid,text,jsonb), public.hr_decide_request(uuid,boolean,text,integer), public.hr_cancel_request(uuid,text),
  public.hr_team_requests(), public.hr_lead_opinion(text,uuid,boolean,text), public.hr_seen(), public.hr_complain(text,text,text), public.hr_answer_complaint(uuid,text,text), public.hr_publish_circular(text,text,uuid), public.hr_withdraw_circular(uuid), public.hr_for_me(uuid), public.hr_read_circular(uuid), public.hr_save_leave_type(uuid,jsonb) to authenticated;
commit;
