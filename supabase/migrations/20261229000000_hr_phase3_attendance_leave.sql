-- الموارد البشرية، المرحلة 3: الحضور والإجازات والخدمة الذاتية.
-- إضافة فقط: عمودان في employees وجداول جديدة. لا يحذف ولا يغيّر بيانات قائمة.
-- لا يُسجَّل غياب تلقائياً، ولا يرتبط شيء هنا بالراتب، ولا يُحفظ موقع جغرافي.
begin;
set local lock_timeout = '5s';

-- من يسجّل حضور الموظف: هو من جواله، أو الكول سنتر (المناديب). ورقمه في البوت لعرض طلباته بجانب اسمه
alter table public.employees add column attendance_by text not null default 'self' check (attendance_by in ('self','call_center','none'));
alter table public.employees add column bot_agent_id bigint unique;
update public.employees set attendance_by = 'call_center'
  where agent_id is not null or job_title_id in (select id from public.hr_job_titles where name = 'مندوب');

create table public.hr_holidays (
  id uuid primary key default gen_random_uuid(), day date not null unique, name text not null check (btrim(name) <> ''),
  active boolean not null default true, created_at timestamptz not null default now()
);
create table public.hr_attendance (
  id uuid primary key default gen_random_uuid(),
  employee_id uuid not null references public.employees(id),
  day date not null,
  status text not null check (status in ('present','late','absent','none')),
  check_in timestamptz, check_out timestamptz check (check_out > check_in),
  late_minutes integer not null default 0 check (late_minutes >= 0),
  source text not null check (source in ('self','call_center','hr','fix')),
  recorded_by uuid references public.app_users(id), note text check (length(note) <= 300),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (employee_id, day), check (check_out is null or check_in is not null), check (check_in is null or status in ('present','late'))
);
create index on public.hr_attendance (day);
create table public.hr_attendance_fixes (
  id uuid primary key default gen_random_uuid(),
  employee_id uuid not null references public.employees(id),
  day date not null, want_in time, want_out time check (want_out > want_in),
  old_status text, old_in timestamptz, old_out timestamptz,
  reason text not null check (btrim(reason) <> '' and length(reason) <= 300),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  decided_by uuid references public.app_users(id), decided_at timestamptz, decision_note text,
  created_at timestamptz not null default now()
);
create unique index on public.hr_attendance_fixes (employee_id, day) where status = 'pending';
create table public.hr_leave_types (
  id uuid primary key default gen_random_uuid(), name text not null unique, pay text not null,
  counts text not null check (counts in ('work','calendar')), max_days integer, from_balance boolean not null default false,
  needs_file boolean not null default false, source text, active boolean not null default true, sort integer not null default 100
);
create unique index hr_leave_one_annual on public.hr_leave_types (from_balance) where from_balance;
create table public.hr_leaves (
  id uuid primary key default gen_random_uuid(),
  employee_id uuid not null references public.employees(id),
  type_id uuid not null references public.hr_leave_types(id),
  start_day date not null, end_day date not null check (end_day >= start_day and end_day - start_day <= 366),
  reason text check (length(reason) <= 300), file_path text,
  status text not null default 'pending' check (status in ('pending','approved','rejected','cancelled')),
  requested_by uuid references public.app_users(id),
  decided_by uuid references public.app_users(id), decided_at timestamptz, decision_note text,
  created_at timestamptz not null default now()
);
create index on public.hr_leaves (employee_id, start_day); create index on public.hr_leaves (type_id);
-- رصيد الإجازة السنوية في تاريخ معلوم. ما بعده يُحسب من النظام
create table public.hr_leave_opening (
  employee_id uuid primary key references public.employees(id),
  as_of date not null, days numeric(6,2) not null check (days between -60 and 400),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);

insert into public.hr_settings (key, label, value, unit, source, verified_on) values
 ('work_start', 'بداية الدوام', '10:00', 'الساعة', 'قرار المدير. للحضور فقط، أما يوم عمل الطلبات فيُضبط من بوابة المدير', null),
 ('work_end', 'نهاية الدوام', '19:00', 'الساعة', 'قرار المدير', null),
 ('weekly_off', 'الإجازة الأسبوعية', '5', 'رقم اليوم، الأحد 0 والجمعة 5', 'قرار المدير', null),
 ('late_grace', 'سماح التأخير قبل احتسابه', '15', 'دقيقة', 'اقتراح، يعدّله المدير', null),
 ('annual_leave_days', 'الإجازة السنوية', '30', 'يوم عمل في السنة', 'قانون العمل 6/2010، المادة 70 بتعديل 85/2017', null),
 ('annual_leave_after_months', 'أول إجازة سنوية بعد', '6', 'شهراً من المباشرة', 'المادة 70 بتعديل 85/2017. النص الأصلي تسعة أشهر، يُراجع النص المنشور', null);
insert into public.hr_leave_types (name, pay, counts, max_days, from_balance, needs_file, source, sort) values
 ('إجازة سنوية', 'بأجر كامل', 'work', null, true, false, 'المادة 70', 1),
 ('إجازة مرضية', '15 يوماً بأجر كامل، ثم 10 بثلاثة أرباعه، ثم 10 بنصفه، ثم 10 بربعه، ثم 30 بلا أجر في السنة', 'calendar', 75, false, true, 'المادة 69', 2),
 ('إجازة وفاة قريب', 'بأجر كامل، للأقارب من الدرجة الأولى أو الثانية', 'calendar', 3, false, false, 'المادة 77', 3),
 ('إجازة الحج', 'بأجر كامل، بعد سنتين متصلتين ولمن لم يحج', 'calendar', 21, false, false, 'المادة 76', 4),
 ('إجازة وضع', 'بأجر كامل', 'calendar', 70, false, true, 'المادة 24', 5),
 ('إجازة عدة', 'بأجر كامل، أربعة أشهر وعشرة أيام', 'calendar', 133, false, true, 'المادة 77', 6),
 ('إجازة بلا أجر', 'بلا أجر، بموافقة الإدارة', 'calendar', null, false, false, 'سياسة داخلية', 7);
insert into public.hr_holidays (day, name) values ('2027-01-01', 'رأس السنة الميلادية'), ('2027-02-25', 'اليوم الوطني'), ('2027-02-26', 'يوم التحرير');

-- ===== قراءة القواعد =====
create function public.hr_setting(k text) returns text language sql stable security definer set search_path = '' as $$ select value from public.hr_settings where key = k $$;
create function public.hr_setting_guard() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.key in ('work_start','work_end') and new.value !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'اكتب الوقت هكذا: 10:00'; end if;
  if new.key = 'weekly_off' and new.value !~ '^[0-6](,[0-6]){0,2}$' then raise exception 'اختر يوماً من 0 إلى 6'; end if;
  if new.key in ('late_grace','annual_leave_days','annual_leave_after_months') and new.value !~ '^[0-9]{1,3}$' then raise exception 'اكتب رقماً صحيحاً'; end if;
  if new.key = 'work_start' and new.value >= public.hr_setting('work_end') or new.key = 'work_end' and new.value <= public.hr_setting('work_start') then raise exception 'نهاية الدوام بعد بدايته'; end if;
  return new;
end $$;
create trigger hr_setting_guard before update on public.hr_settings for each row execute function public.hr_setting_guard();
create function public.hr_is_off(d date) returns boolean language sql stable security definer set search_path = '' as
$$ select extract(dow from d)::int = any (string_to_array(public.hr_setting('weekly_off'), ',')::int[]) or exists (select 1 from public.hr_holidays where day = d and active) $$;
create function public.hr_count_days(a date, b date, how text) returns integer language sql stable security definer set search_path = '' as
$$ select case when b < a then 0 when how = 'calendar' then b - a + 1 else (select count(*)::int from generate_series(a, b, '1 day') g where not public.hr_is_off(g::date)) end $$;
create function public.hr_work_rules() returns jsonb language sql stable security definer set search_path = '' as
$$ select case when public.hr_me() is null then null else jsonb_build_object('start', public.hr_setting('work_start'), 'end', public.hr_setting('work_end'), 'off', to_jsonb(string_to_array(public.hr_setting('weekly_off'), ',')::int[]),
   'grace', public.hr_setting('late_grace')::int, 'since', (select min(day) from public.hr_attendance), 'months', public.hr_setting('annual_leave_after_months')::int,
   'holidays', (select coalesce(jsonb_object_agg(day, name), '{}') from public.hr_holidays where active)) end $$;
create function public.hr_late(emp uuid, t timestamptz) returns integer language sql stable security definer set search_path = '' as $$
 select case when e.work_mode <> 'fixed' or public.hr_is_off(k.t::date) or k.late <= public.hr_setting('late_grace')::int then 0 else k.late end
 from public.employees e, lateral (select t at time zone 'Asia/Kuwait' as t, floor(extract(epoch from ((t at time zone 'Asia/Kuwait')::time - public.hr_setting('work_start')::time)) / 60)::int as late) k where e.id = emp $$;
create function public.hr_on_leave(emp uuid, d date) returns boolean language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.hr_leaves where employee_id = emp and status = 'approved' and d between start_day and end_day) $$;

-- ===== الحضور =====
create function public.hr_clock(p_kind text) returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_emp uuid := public.hr_my_employee(); v_day date := public.hr_today(); a public.hr_attendance; e public.employees; v_late int;
begin
  select * into e from public.employees where id = v_emp;
  if e.id is null then raise exception 'لا ملف وظيفي مرتبط بحسابك'; end if;
  if e.status in ('ended','suspended') then raise exception 'ملفك الوظيفي غير نشط. راجع مسؤول الموارد البشرية'; end if;
  if e.attendance_by = 'none' then raise exception 'لا يُسجَّل حضورك في النظام'; end if;
  if e.attendance_by <> 'self' then raise exception 'حضورك تسجّله الكول سنتر'; end if;
  perform pg_advisory_xact_lock(hashtext('hr_att' || v_emp));
  select * into a from public.hr_attendance where employee_id = v_emp and day = v_day;
  if p_kind = 'in' then
    if a.check_in is not null then raise exception 'سُجّل حضورك اليوم من قبل'; end if;
    if a.status = 'absent' then raise exception 'سُجّلت غائباً اليوم. اطلب تصحيحاً من مسؤول الموارد البشرية'; end if;
    v_late := public.hr_late(v_emp, now());
    insert into public.hr_attendance as x (employee_id, day, status, check_in, late_minutes, source, recorded_by)
    values (v_emp, v_day, case when v_late > 0 then 'late' else 'present' end, now(), v_late, 'self', public.hr_me())
    on conflict (employee_id, day) do update set status = excluded.status, check_in = excluded.check_in, late_minutes = excluded.late_minutes, source = 'self', recorded_by = excluded.recorded_by, updated_at = now() returning * into a;
  elsif p_kind = 'out' then
    if a.check_in is null then raise exception 'سجّل حضورك أولاً، أو اطلب تصحيحاً إن نسيته'; end if;
    if a.check_out is not null then raise exception 'سُجّل انصرافك اليوم من قبل'; end if;
    update public.hr_attendance set check_out = greatest(now(), check_in + interval '1 second'), updated_at = now() where id = a.id returning * into a;
  else raise exception 'عملية غير معروفة'; end if;
  return to_jsonb(a);
end $$;

create function public.hr_can_mark() returns boolean language sql stable security definer set search_path = '' as
$$ select public.hr_is_admin() or coalesce((select role = 'call_center' from public.app_users where id = public.hr_me()), false) $$;
-- الكول سنتر ترى أسماء المناديب وحضور اليوم فقط: لا نوع الإجازة ولا سببها ولا بقية الملف
create function public.hr_agents_day(p_day date) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_today date := public.hr_today();
begin
  if not public.hr_can_mark() then raise exception 'لا تملك صلاحية حضور المناديب' using errcode = '42501'; end if;
  return jsonb_build_object('day', p_day, 'today', v_today, 'off', public.hr_is_off(p_day), 'holiday', (select name from public.hr_holidays where day = p_day and active),
    'editable', p_day <= v_today and (public.hr_is_admin() or p_day >= v_today - 3), 'link', public.hr_is_manager(),
    'agents', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'name', e.full_name_ar, 'bot', e.bot_agent_id, 'leave', public.hr_on_leave(e.id, p_day),
        'status', coalesce(a.status, 'none'), 'note', a.note, 'by', u.full_name, 'at', case when a.status <> 'none' then a.updated_at end) order by e.employee_no), '[]')
      from public.employees e left join public.hr_attendance a on a.employee_id = e.id and a.day = p_day left join public.app_users u on u.id = a.recorded_by
      where e.attendance_by = 'call_center' and e.status <> 'suspended' and (e.ended_on is null or e.ended_on >= p_day) and (e.hire_date is null or e.hire_date <= p_day)));
end $$;
create function public.hr_mark_agent(p_employee uuid, p_day date, p_status text, p_note text default null) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.hr_can_mark() then raise exception 'لا تملك صلاحية حضور المناديب' using errcode = '42501'; end if;
  if p_status is null or p_status not in ('present','late','absent','none') then raise exception 'حالة غير معروفة'; end if;
  if p_day is null or p_day > public.hr_today() then raise exception 'لا يُسجَّل حضور يوم لم يأتِ'; end if;
  if not public.hr_is_admin() and p_day < public.hr_today() - 3 then raise exception 'مضى على هذا اليوم أكثر من ثلاثة أيام. يصححه مسؤول الموارد البشرية'; end if;
  if not exists (select 1 from public.employees where id = p_employee and attendance_by = 'call_center' and status not in ('ended','suspended') and (hire_date is null or hire_date <= p_day)) then raise exception 'هذا الموظف لا تسجّل الكول سنتر حضوره'; end if;
  if p_employee = public.hr_my_employee() then raise exception 'لا يسجّل أحد حضوره من هنا'; end if;
  if public.hr_on_leave(p_employee, p_day) then raise exception 'المندوب في إجازة معتمدة في هذا اليوم'; end if;
  insert into public.hr_attendance (employee_id, day, status, source, recorded_by, note)
  values (p_employee, p_day, p_status, case when public.hr_is_admin() then 'hr' else 'call_center' end, public.hr_me(), nullif(btrim(p_note), ''))
  on conflict (employee_id, day) do update set status = excluded.status, source = excluded.source, recorded_by = excluded.recorded_by, note = excluded.note, check_in = null, check_out = null, late_minutes = 0, updated_at = now();
end $$;
create function public.hr_link_bot_agent(p_employee uuid, p_bot bigint) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.hr_is_manager() then raise exception 'الربط للمدير' using errcode = '42501'; end if;
  if p_bot is not null and exists (select 1 from public.employees where bot_agent_id = p_bot and id <> p_employee) then raise exception 'هذا الاسم في البوت مرتبط بمندوب آخر'; end if;
  update public.employees set bot_agent_id = p_bot where id = p_employee and attendance_by = 'call_center';
  if not found then raise exception 'المندوب غير موجود'; end if;
end $$;

-- كتابة اليوم بالساعات، من تصحيح المسؤول أو من طلب معتمد
create function public.hr_write_day(p_employee uuid, p_day date, p_status text, p_in time, p_out time, p_source text, p_note text) returns void language plpgsql security definer set search_path = '' as $$
declare i timestamptz := (p_day + p_in) at time zone 'Asia/Kuwait'; o timestamptz := (p_day + p_out) at time zone 'Asia/Kuwait'; v_late int := 0; s text := p_status;
begin
  if p_day > public.hr_today() then raise exception 'لا يُسجَّل حضور يوم لم يأتِ'; end if;
  if s in ('absent','none') then i := null; o := null; end if;
  if o is not null and (i is null or o <= i) then raise exception 'الانصراف بعد الحضور'; end if;
  if i is not null then v_late := public.hr_late(p_employee, i); s := case when v_late > 0 then 'late' else 'present' end; end if;
  insert into public.hr_attendance (employee_id, day, status, check_in, check_out, late_minutes, source, recorded_by, note)
  values (p_employee, p_day, s, i, o, v_late, p_source, public.hr_me(), nullif(btrim(p_note), ''))
  on conflict (employee_id, day) do update set status = excluded.status, check_in = excluded.check_in, check_out = excluded.check_out, late_minutes = excluded.late_minutes, source = excluded.source, recorded_by = excluded.recorded_by, note = excluded.note, updated_at = now();
end $$;
create function public.hr_set_attendance(p_employee uuid, p_day date, p_status text, p_in time, p_out time, p_note text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.hr_is_admin() then raise exception 'لا تملك صلاحية تصحيح الحضور' using errcode = '42501'; end if;
  if p_employee = public.hr_my_employee() and not public.hr_is_manager() then raise exception 'لا يصحح أحد حضوره بنفسه'; end if;
  if coalesce(btrim(p_note), '') = '' then raise exception 'اكتب سبب التصحيح'; end if;
  if p_status is null or p_status not in ('present','late','absent','none') then raise exception 'حالة غير معروفة'; end if;
  perform public.hr_write_day(p_employee, p_day, p_status, p_in, p_out, 'hr', p_note);
end $$;
create function public.hr_request_fix(p_day date, p_in time, p_out time, p_reason text) returns uuid language plpgsql security definer set search_path = '' as $$
declare v_emp uuid := public.hr_my_employee(); a public.hr_attendance; v uuid;
begin
  if v_emp is null then raise exception 'لا ملف وظيفي مرتبط بحسابك'; end if;
  if p_day is null or p_day > public.hr_today() or p_day < public.hr_today() - 31 then raise exception 'التصحيح لليوم أو لأيام الشهر الماضي'; end if;
  if coalesce(btrim(p_reason), '') = '' then raise exception 'اكتب السبب'; end if;
  if p_in is null and (select attendance_by from public.employees where id = v_emp) = 'self' then raise exception 'اكتب ساعة الحضور'; end if;
  if p_out <= p_in then raise exception 'الانصراف بعد الحضور'; end if;
  if exists (select 1 from public.hr_attendance_fixes where employee_id = v_emp and day = p_day and status = 'pending') then raise exception 'لديك طلب تصحيح لهذا اليوم ينتظر الرد'; end if;
  select * into a from public.hr_attendance where employee_id = v_emp and day = p_day;
  insert into public.hr_attendance_fixes (employee_id, day, want_in, want_out, old_status, old_in, old_out, reason) values (v_emp, p_day, p_in, p_out, a.status, a.check_in, a.check_out, btrim(p_reason)) returning id into v;
  return v;
end $$;
create function public.hr_decide_fix(p_id uuid, p_ok boolean, p_note text default null) returns void language plpgsql security definer set search_path = '' as $$
declare f public.hr_attendance_fixes;
begin
  if not public.hr_is_admin() then raise exception 'لا تملك صلاحية القرار' using errcode = '42501'; end if;
  select * into f from public.hr_attendance_fixes where id = p_id for update;
  if f.id is null or f.status <> 'pending' then raise exception 'هذا الطلب حُسم من قبل'; end if;
  if f.employee_id = public.hr_my_employee() then raise exception 'لا يعتمد أحد طلبه بنفسه'; end if;
  if p_ok is null then raise exception 'القرار: اعتماد أو رفض'; end if;
  if not p_ok and coalesce(btrim(p_note), '') = '' then raise exception 'اكتب سبب الرفض'; end if;
  update public.hr_attendance_fixes set status = case when p_ok then 'approved' else 'rejected' end, decided_by = public.hr_me(), decided_at = now(), decision_note = nullif(btrim(p_note), '') where id = p_id;
  if p_ok then perform public.hr_write_day(f.employee_id, f.day, 'present', f.want_in, f.want_out, 'fix', f.reason); end if;
end $$;

-- ===== الإجازات =====
create function public.hr_request_leave(p_employee uuid, p_type uuid, p_start date, p_end date, p_reason text default null, p_file text default null) returns uuid language plpgsql security definer set search_path = '' as $$
declare own boolean := coalesce(p_employee = public.hr_my_employee(), false); t public.hr_leave_types; v uuid;
begin
  if not own and not public.hr_is_admin() then raise exception 'لا تملك صلاحية تسجيل إجازة لغيرك' using errcode = '42501'; end if;
  if not exists (select 1 from public.employees where id = p_employee and status <> 'ended') then raise exception 'الموظف غير موجود أو انتهت خدمته'; end if;
  select * into t from public.hr_leave_types where id = p_type and active;
  if t.id is null then raise exception 'اختر نوع الإجازة'; end if;
  if p_start is null or p_end is null or p_end < p_start then raise exception 'نهاية الإجازة تسبق بدايتها'; end if;
  if p_end - p_start > 366 then raise exception 'المدة أطول من سنة'; end if;
  if own and p_start < public.hr_today() - 31 then raise exception 'الإجازة أقدم من شهر. يسجّلها مسؤول الموارد البشرية'; end if;
  if public.hr_count_days(p_start, p_end, t.counts) = 0 then raise exception 'هذه الأيام إجازة رسمية أو أسبوعية أصلاً'; end if;
  if p_file is not null and split_part(p_file, '/', 1) <> p_employee::text then raise exception 'مسار الملف لا يخص هذا الموظف'; end if;
  perform pg_advisory_xact_lock(hashtext('hr_leave' || p_employee));
  if exists (select 1 from public.hr_leaves where employee_id = p_employee and status in ('pending','approved') and daterange(start_day, end_day, '[]') && daterange(p_start, p_end, '[]')) then raise exception 'توجد إجازة أو طلب في هذه الأيام'; end if;
  insert into public.hr_leaves (employee_id, type_id, start_day, end_day, reason, file_path, status, requested_by, decided_by, decided_at)
  values (p_employee, p_type, p_start, p_end, nullif(btrim(p_reason), ''), p_file, case when own then 'pending' else 'approved' end, public.hr_me(), case when not own then public.hr_me() end, case when not own then now() end) returning id into v;
  return v;
end $$;
create function public.hr_decide_leave(p_id uuid, p_ok boolean, p_note text default null) returns void language plpgsql security definer set search_path = '' as $$
declare l public.hr_leaves;
begin
  if not public.hr_is_admin() then raise exception 'لا تملك صلاحية القرار' using errcode = '42501'; end if;
  select * into l from public.hr_leaves where id = p_id for update;
  if l.id is null or l.status <> 'pending' then raise exception 'هذا الطلب حُسم من قبل'; end if;
  if l.employee_id = public.hr_my_employee() then raise exception 'لا يعتمد أحد إجازته بنفسه'; end if;
  if p_ok is null then raise exception 'القرار: اعتماد أو رفض'; end if;
  if not p_ok and coalesce(btrim(p_note), '') = '' then raise exception 'اكتب سبب الرفض'; end if;
  update public.hr_leaves set status = case when p_ok then 'approved' else 'rejected' end, decided_by = public.hr_me(), decided_at = now(), decision_note = nullif(btrim(p_note), '') where id = p_id;
end $$;
create function public.hr_cancel_leave(p_id uuid, p_note text default null) returns void language plpgsql security definer set search_path = '' as $$
declare l public.hr_leaves; own boolean;
begin
  select * into l from public.hr_leaves where id = p_id for update; own := coalesce(l.employee_id = public.hr_my_employee(), false);
  if l.id is null or not (own or public.hr_is_admin()) then raise exception 'الإجازة غير موجودة' using errcode = '42501'; end if;
  if l.status not in ('pending','approved') then raise exception 'هذا الطلب مغلق من قبل'; end if;
  if own and l.status = 'approved' and not public.hr_is_manager() then raise exception 'الإجازة معتمدة. اطلب إلغاءها من مسؤول الموارد البشرية'; end if;
  if not own and coalesce(btrim(p_note), '') = '' then raise exception 'اكتب سبب الإلغاء'; end if;
  update public.hr_leaves set status = 'cancelled', decided_by = public.hr_me(), decided_at = now(), decision_note = nullif(btrim(p_note), '') where id = p_id;
end $$;
create function public.hr_set_opening(p_employee uuid, p_as_of date, p_days numeric) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.hr_is_admin() then raise exception 'لا تملك صلاحية الرصيد' using errcode = '42501'; end if;
  if p_employee = public.hr_my_employee() and not public.hr_is_manager() then raise exception 'رصيدك يدخله المدير'; end if;
  if p_as_of is null or p_as_of > public.hr_today() then raise exception 'تاريخ الرصيد اليوم أو قبله'; end if;
  if p_days is null or p_days not between -60 and 400 then raise exception 'عدد الأيام غير صحيح'; end if;
  insert into public.hr_leave_opening (employee_id, as_of, days) values (p_employee, p_as_of, p_days) on conflict (employee_id) do update set as_of = excluded.as_of, days = excluded.days, updated_at = now();
end $$;
-- الرصيد = الافتتاحي + المستحق منذ تاريخه - المعتمد بعده. من عُيّن قبل إدخاله في النظام بأكثر من شهر يحتاج رصيداً افتتاحياً، وإلا بقي رصيده فارغاً
create function public.hr_leave_balances() returns table (employee_id uuid, needs_opening boolean, as_of date, opening numeric, accrued numeric, used integer, pending integer, balance numeric, first_leave date)
language sql stable security definer set search_path = '' as $$
 select e.id, x.need, x.base, coalesce(o.days, 0), x.acc, coalesce(u.used, 0), coalesce(u.pend, 0), case when x.need or x.base is null then null else round(coalesce(o.days, 0) + x.acc - coalesce(u.used, 0), 1) end,
   (coalesce(e.start_date, e.hire_date) + make_interval(months => public.hr_setting('annual_leave_after_months')::int))::date
 from public.employees e left join public.hr_leave_opening o on o.employee_id = e.id
 cross join lateral (select coalesce(o.as_of, e.start_date, e.hire_date) as base) b
 cross join lateral (select b.base, o.employee_id is null and (b.base is null or b.base < (e.created_at at time zone 'Asia/Kuwait')::date - 31) as need,
   round(greatest(least(public.hr_today(), coalesce(e.ended_on, public.hr_today())) - b.base, 0) * public.hr_setting('annual_leave_days')::numeric / 365, 2) as acc) x
 left join lateral (select sum(public.hr_count_days(greatest(l.start_day, x.base + case when o.employee_id is null then 0 else 1 end), l.end_day, 'work')) filter (where l.status = 'approved')::int as used,
     sum(public.hr_count_days(greatest(l.start_day, x.base + case when o.employee_id is null then 0 else 1 end), l.end_day, 'work')) filter (where l.status = 'pending')::int as pend
   from public.hr_leaves l join public.hr_leave_types t on t.id = l.type_id and t.from_balance where l.employee_id = e.id and l.status in ('approved','pending')) u on true
 where public.hr_is_admin() or e.id = public.hr_my_employee() $$;

-- حفظ ملف الموظف كما كان، ومعه طريقة تسجيل الحضور. النسخة القديمة من الصفحة لا ترسلها، فتبقى على حالها
create or replace function public.hr_save_employee(p_id uuid, e jsonb, p jsonb, t jsonb default null) returns uuid language plpgsql security invoker set search_path = '' as $$
declare x public.employees := jsonb_populate_record(null::public.employees, e); y public.employee_private := jsonb_populate_record(null::public.employee_private, p);
  z public.employment_terms; v uuid := coalesce(p_id, gen_random_uuid());
begin
  if p_id is null then
    insert into public.employees (id, full_name_ar, full_name_en, phone, photo_path, app_user_id, agent_id, department_id, job_title_id, branch, manager_id, hire_date, start_date, work_mode, status, ended_on, attendance_by)
    values (v, x.full_name_ar, x.full_name_en, x.phone, x.photo_path, x.app_user_id, x.agent_id, x.department_id, x.job_title_id, x.branch, x.manager_id, x.hire_date, x.start_date, coalesce(x.work_mode, 'fixed'), coalesce(x.status, 'active'), x.ended_on,
      coalesce(x.attendance_by, case when x.agent_id is not null or exists (select 1 from public.hr_job_titles where id = x.job_title_id and name = 'مندوب') then 'call_center' else 'self' end));
  else
    update public.employees set (full_name_ar, full_name_en, phone, photo_path, app_user_id, agent_id, department_id, job_title_id, branch, manager_id, hire_date, start_date, work_mode, status, ended_on, attendance_by)
      = (x.full_name_ar, x.full_name_en, x.phone, x.photo_path, x.app_user_id, x.agent_id, x.department_id, x.job_title_id, x.branch, x.manager_id, x.hire_date, x.start_date, x.work_mode, x.status, x.ended_on, coalesce(x.attendance_by, employees.attendance_by)) where id = v;
    if not found then raise exception 'لا تملك صلاحية التعديل' using errcode = '42501'; end if;
  end if;
  insert into public.employee_private (employee_id, civil_id, nationality, email, address, emergency_name, emergency_phone)
  values (v, y.civil_id, y.nationality, y.email, y.address, y.emergency_name, y.emergency_phone)
  on conflict (employee_id) do update set (civil_id, nationality, email, address, emergency_name, emergency_phone, updated_at)
    = (excluded.civil_id, excluded.nationality, excluded.email, excluded.address, excluded.emergency_name, excluded.emergency_phone, now());
  if t is not null then
    z := jsonb_populate_record(null::public.employment_terms, t);
    insert into public.employment_terms (employee_id, contract_type, start_date, end_date, probation_end, notes) values (v, z.contract_type, z.start_date, z.end_date, z.probation_end, z.notes);
  end if;
  return v;
end $$;

-- ===== الصلاحيات =====
do $$ declare t text; begin
  foreach t in array array['hr_holidays','hr_attendance','hr_attendance_fixes','hr_leave_types','hr_leaves','hr_leave_opening'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    execute format('create trigger hr_audit after insert or update on public.%I for each row execute function public.hr_audit()', t);
  end loop;
end $$;
grant insert, update on public.hr_holidays to authenticated; -- وما عداه يُكتب بالدوال وحدها
create policy r on public.hr_holidays for select to authenticated using ((select public.hr_me()) is not null);
create policy i on public.hr_holidays for insert to authenticated with check ((select public.hr_is_admin()));
create policy u on public.hr_holidays for update to authenticated using ((select public.hr_is_admin())) with check ((select public.hr_is_admin()));
create policy r on public.hr_leave_types for select to authenticated using ((select public.hr_me()) is not null);
create policy r on public.hr_attendance for select to authenticated using ((select public.hr_is_admin()) or employee_id = (select public.hr_my_employee()));
create policy r on public.hr_attendance_fixes for select to authenticated using ((select public.hr_is_admin()) or employee_id = (select public.hr_my_employee()));
create policy r on public.hr_leaves for select to authenticated using ((select public.hr_is_admin()) or employee_id = (select public.hr_my_employee()));
create policy r on public.hr_leave_opening for select to authenticated using ((select public.hr_is_admin()) or employee_id = (select public.hr_my_employee()));
do $$ declare f text; begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'hr\_%' loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
-- دوال داخلية: لا تُستدعى من الصفحة
revoke execute on function public.hr_write_day(uuid,date,text,time,time,text,text), public.hr_setting(text), public.hr_late(uuid,timestamptz), public.hr_on_leave(uuid,date) from authenticated;
commit;
