-- الموارد البشرية، المرحلة 4: السلف، ومسير الرواتب، وقسيمة الراتب، والقيد في الخزينة.
-- إضافة فقط: جداول جديدة وعمود في أنواع الإجازات. لا يحوّل مالاً، ولا يخصم غياباً أو تأخيراً من تلقاء نفسه.
-- المصدر: قانون العمل 6/2010 بتعديلاته، النسخة المنشورة في موقع الهيئة العامة للقوى العاملة (يناير 2025)، قُرئت في 29 ديسمبر 2026.
--   55 تعريف الأجر، 56 موعد الدفع، 59 حد الاستقطاع للسلف 10% بلا فائدة، 66 و67 و68 العمل الإضافي، 69 المرضية، 67 حساب اليوم على أيام العمل الفعلية.
begin;
set local lock_timeout = '5s';

-- حكم أجر الإجازة رقماً يُحسب به. الفارغ يوقف المسير حتى يحدده المدير
alter table public.hr_leave_types add column pay_rule text check (pay_rule in ('full','none','sick'));
update public.hr_leave_types set pay_rule = case name when 'إجازة مرضية' then 'sick' when 'إجازة بلا أجر' then 'none' else 'full' end
  where name in ('إجازة سنوية','إجازة مرضية','إجازة وفاة قريب','إجازة الحج','إجازة وضع','إجازة عدة','إجازة بلا أجر');

create table public.hr_bank_accounts (
  employee_id uuid primary key references public.employees(id), bank_name text check (length(bank_name) <= 60),
  iban text not null unique check (iban ~ '^KW[0-9]{2}[A-Z]{4}[A-Z0-9]{22}$'), updated_at timestamptz not null default now()
);
create table public.hr_advances (
  id uuid primary key default gen_random_uuid(), no integer generated always as identity unique,
  employee_id uuid not null references public.employees(id),
  amount numeric(12,3) not null check (amount > 0), installment numeric(12,3) not null check (installment > 0 and installment <= amount),
  start_month date not null check (extract(day from start_month) = 1), reason text not null check (btrim(reason) <> '' and length(reason) <= 300),
  status text not null default 'pending' check (status in ('pending','approved','rejected','cancelled')),
  requested_by uuid references public.app_users(id), decided_by uuid references public.app_users(id), decided_at timestamptz, decision_note text check (length(decision_note) <= 300),
  paid_on date, method text check (method in ('bank','cash')), treasury_entry_id uuid references public.treasury_entries(id) on delete set null,
  created_at timestamptz not null default now(), check (paid_on is null or status = 'approved')
);
create unique index on public.hr_advances (employee_id) where status = 'pending'; create index on public.hr_advances (employee_id); create index on public.hr_advances (treasury_entry_id);
create table public.hr_advance_repayments (
  id uuid primary key default gen_random_uuid(), advance_id uuid not null references public.hr_advances(id), employee_id uuid not null references public.employees(id),
  amount numeric(12,3) not null check (amount > 0), paid_on date not null, note text check (length(note) <= 300),
  treasury_entry_id uuid references public.treasury_entries(id) on delete set null, recorded_by uuid references public.app_users(id), created_at timestamptz not null default now()
);
create index on public.hr_advance_repayments (advance_id); create index on public.hr_advance_repayments (treasury_entry_id);

create table public.payroll_runs (
  id uuid primary key default gen_random_uuid(), month date not null unique check (extract(day from month) = 1),
  status text not null default 'draft' check (status in ('draft','submitted','approved','paid')),
  created_by uuid references public.app_users(id), built_at timestamptz not null default now(), submitted_by uuid references public.app_users(id), submitted_at timestamptz,
  decided_by uuid references public.app_users(id), decided_at timestamptz, note text check (length(note) <= 300),
  treasury_entry_id uuid references public.treasury_entries(id) on delete set null, created_at timestamptz not null default now()
);
create index on public.payroll_runs (treasury_entry_id);
create table public.payroll_slips (
  id uuid primary key default gen_random_uuid(), run_id uuid not null references public.payroll_runs(id), employee_id uuid not null references public.employees(id),
  month_days integer not null default 0, paid_days integer not null default 0,
  gross numeric(12,3) not null default 0, deductions numeric(12,3) not null default 0, net numeric(12,3) not null default 0,
  blockers text[] not null default '{}', warnings text[] not null default '{}',
  excluded boolean not null default false, exclude_note text check (length(exclude_note) <= 300), check (not excluded or btrim(exclude_note) <> ''),
  paid_on date, method text check (method in ('bank','cash')), pay_ref text check (length(pay_ref) <= 60), paid_by uuid references public.app_users(id),
  unique (run_id, employee_id)
);
create index on public.payroll_slips (employee_id);
create table public.payroll_lines (
  id uuid primary key default gen_random_uuid(), slip_id uuid not null references public.payroll_slips(id) on delete cascade, employee_id uuid not null references public.employees(id),
  kind text not null check (kind in ('basic','allowance','overtime','bonus','unpaid','sick','absence','advance','insurance','debt')),
  label text not null check (btrim(label) <> '' and length(label) <= 120), qty numeric(10,2), amount numeric(12,3) not null check (amount >= 0),
  sources uuid[] not null default '{}', auto boolean not null default true, applied boolean not null default true, undecided boolean not null default false, note text check (length(note) <= 300),
  created_by uuid references public.app_users(id), created_at timestamptz not null default now()
);
create index on public.payroll_lines (slip_id); create index on public.payroll_lines (employee_id); create index on public.payroll_lines using gin (sources);

insert into public.hr_settings (key, label, value, unit, source, verified_on) values
 ('ot_rate', 'أجر الساعة الإضافية في يوم العمل', '1.25', 'من أجر الساعة', 'قانون العمل 6/2010، المادة 66: زيادة 25 في المئة', '2026-12-29'),
 ('ot_rest_rate', 'أجر الساعة الإضافية في الراحة الأسبوعية', '1.5', 'من أجر الساعة', 'المادة 67: زيادة 50 في المئة على الأقل، مع يوم راحة بديل', '2026-12-29'),
 ('ot_holiday_rate', 'أجر الساعة الإضافية في العطلة الرسمية', '2', 'من أجر الساعة', 'المادة 68: أجر مضاعف، مع يوم بديل', '2026-12-29'),
 ('advance_cap', 'أقصى استقطاع شهري للسلف', '10', 'في المئة من أجر الشهر', 'المادة 59، البند أ: لا يزيد على 10 في المئة، وبلا فائدة', '2026-12-29'),
 ('break_minutes', 'راحة لا تُحسب من ساعات العمل', '60', 'دقيقة في اليوم', 'المادة 65: راحة لا تقل عن ساعة بعد خمس ساعات متصلة، ولا تُحسب. تدخل في أجر الساعة', '2026-12-29'),
 ('pay_day', 'يوم صرف الرواتب', '30', 'من الشهر', 'مسودة اللائحة الداخلية 0.2، المادة 21. والقانون لا يجيز التأخر فوق سبعة أيام (المادة 56)', '2026-12-29'),
 ('spend_cap', 'حد اعتماد المدير منفرداً', '100', 'د.ك', 'مسودة اللائحة الداخلية 0.2، المادة 29: ما زاد يحتاج موافقة الشريك كتابة', '2026-12-29');
create function public.hr_pay_setting_guard() returns trigger language plpgsql security definer set search_path = '' as $$
declare least_rate numeric := case new.key when 'ot_rate' then 1.25 when 'ot_rest_rate' then 1.5 when 'ot_holiday_rate' then 2 end;
begin
  if least_rate is not null and (new.value !~ '^[1-9](\.[0-9]{1,2})?$' or new.value::numeric < least_rate) then raise exception 'لا يقل عن %، وهو حد القانون', least_rate; end if;
  if new.key = 'advance_cap' and (new.value !~ '^[0-9]{1,2}(\.[0-9])?$' or new.value::numeric not between 1 and 10) then raise exception 'من 1 إلى 10، وهو حد القانون'; end if;
  if new.key = 'break_minutes' and new.value !~ '^([0-9]|[1-9][0-9]|1[01][0-9]|120)$' then raise exception 'من صفر إلى 120 دقيقة'; end if;
  if new.key = 'pay_day' and new.value !~ '^([1-9]|[12][0-9]|30)$' then raise exception 'يوم من 1 إلى 30'; end if;
  if new.key = 'spend_cap' and new.value !~ '^[1-9][0-9]{0,5}$' then raise exception 'اكتب مبلغاً صحيحاً بالدينار'; end if;
  return new;
end $$;
create trigger hr_pay_setting_guard before update on public.hr_settings for each row when (new.key in ('ot_rate','ot_rest_rate','ot_holiday_rate','advance_cap','pay_day','spend_cap','break_minutes')) execute function public.hr_pay_setting_guard();

-- ===== الحساب =====
create function public.hr_wage_on(emp uuid, d date) returns numeric language sql stable security definer set search_path = '' as $$
 select coalesce(sum(amount), 0) from (select distinct on (kind, label) amount from public.salary_components where employee_id = emp and status = 'approved' and effective_from <= d order by kind, label, effective_from desc, created_at desc) x $$;
-- أيام العمل الفعلية في الشهر: كل أيامه عدا الراحة الأسبوعية. العطلة الرسمية مدفوعة فتُعد
create function public.hr_pay_days(emp uuid, m date) returns setof date language sql stable security definer set search_path = '' as $$
 select g::date from generate_series(date_trunc('month', m::timestamp), date_trunc('month', m::timestamp) + interval '1 month - 1 day', '1 day') g where not extract(dow from g)::int = any ((select off from public.hr_shift_on(emp, g::date))::int[]) $$;
-- قيد رفضه المدير في الخزينة أو حُذف منها: كأنه لم يُقيَّد، فيُعاد تسجيله. الحذف يفرّغ الرابط، فالرابط الفارغ حكمه حكم المرفوض
create function public.hr_payroll_void(p_entry uuid) returns boolean language sql stable security definer set search_path = '' as $$ select not exists (select 1 from public.treasury_entries where id = p_entry and status <> 'rejected') $$;
-- قيود الرواتب والسلف التي سقطت، أو تنتظر اعتماد المدير
create function public.hr_payroll_entries() returns table (id uuid, kind text, state text) language sql stable security definer set search_path = '' as $$
 select x.id, x.kind, case when public.hr_payroll_void(x.entry) then 'void' else 'pending' end from (
   select r.id, 'run' as kind, r.treasury_entry_id as entry, null::uuid as emp from public.payroll_runs r where r.treasury_entry_id is not null
   union all select a.id, 'advance', a.treasury_entry_id, a.employee_id from public.hr_advances a where a.paid_on is not null
   union all select p.id, 'repay', p.treasury_entry_id, p.employee_id from public.hr_advance_repayments p) x
 where (public.hr_is_admin() or public.hr_is_accountant() or x.emp = public.hr_my_employee()) and (public.hr_payroll_void(x.entry) or exists (select 1 from public.treasury_entries t where t.id = x.entry and t.status = 'pending')) $$;
-- اعتماد المدير لقيد سجله المحاسب، من صفحات الرواتب والسلف، لأن صفحة الخزينة مخفية. لا يمس قيداً غير مرتبط بها
create function public.hr_payroll_entry_decide(p_kind text, p_id uuid, p_ok boolean) returns void language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  if not public.hr_is_manager() then raise exception 'اعتماد القيد للمدير' using errcode = '42501'; end if; if p_ok is null then raise exception 'حدد القرار'; end if; perform pg_advisory_xact_lock(hashtext('payroll'));
  v := case p_kind when 'run' then (select treasury_entry_id from public.payroll_runs where id = p_id) when 'advance' then (select treasury_entry_id from public.hr_advances where id = p_id) when 'repay' then (select treasury_entry_id from public.hr_advance_repayments where id = p_id) end;
  update public.treasury_entries set status = case when p_ok then 'approved' else 'rejected' end where id = v and status = 'pending'; if not found then raise exception 'القيد لا ينتظر الاعتماد. حدّث الصفحة'; end if;
end $$;
-- المتبقي: لا ينقصه قسط في مسودة ولا في مسير لم يُعتمد. ومن يحسب مسيراً أو سداداً يحدد ما يحجزه
create function public.hr_advance_left(p_id uuid, p_except uuid default null, p_status text[] default '{approved,paid}') returns numeric language sql stable security definer set search_path = '' as $$
 select a.amount - coalesce((select sum(amount) from public.hr_advance_repayments where advance_id = a.id and not public.hr_payroll_void(treasury_entry_id)), 0)
   - coalesce((select sum(l.amount) from public.payroll_lines l join public.payroll_slips s on s.id = l.slip_id join public.payroll_runs r on r.id = s.run_id where l.kind = 'advance' and l.applied and not s.excluded and r.status = any (p_status) and a.id = any (l.sources) and s.run_id is distinct from p_except), 0)
 from public.hr_advances a where a.id = p_id $$;

-- أقساط السلف ثم المجاميع. لا قسط قبل أن يعتمد المدير قيد الصرف في الخزينة. تُستدعى بعد كل تغيير في بنود القسيمة
create function public.hr_slip_total(p_slip uuid) returns void language plpgsql security definer set search_path = '' as $$
declare s public.payroll_slips; m date; earned numeric; cap numeric; a record; v numeric; g numeric; d numeric; b text[];
begin
  select * into s from public.payroll_slips where id = p_slip; select month into m from public.payroll_runs where id = s.run_id;
  delete from public.payroll_lines where slip_id = p_slip and kind = 'advance';
  select coalesce(sum(case when kind in ('basic','allowance') then amount when kind in ('unpaid','sick','absence') then -amount else 0 end), 0) into earned from public.payroll_lines where slip_id = p_slip and applied;
  cap := trunc(greatest(earned, 0) * public.hr_setting('advance_cap')::numeric / 100, 3) - coalesce((select sum(amount) from public.payroll_lines where slip_id = p_slip and kind = 'debt' and applied), 0);
  b := array_remove(s.blockers, 'دين للشركة فوق حد الاستقطاع'); if cap < 0 then b := b || 'دين للشركة فوق حد الاستقطاع'::text; end if;
  if not s.excluded then
    for a in select * from public.hr_advances where employee_id = s.employee_id and status = 'approved' and paid_on < m + interval '1 month' and start_month <= m and exists (select 1 from public.treasury_entries where id = treasury_entry_id and status = 'approved') order by created_at loop
      v := least(a.installment, public.hr_advance_left(a.id, s.run_id, '{draft,submitted,approved,paid}'), cap); continue when v is null or v <= 0;
      insert into public.payroll_lines (slip_id, employee_id, kind, label, amount, sources) values (p_slip, s.employee_id, 'advance', 'قسط السلفة رقم ' || a.no, v, array[a.id]); cap := cap - v;
    end loop;
  end if;
  select coalesce(sum(amount) filter (where kind in ('basic','allowance','overtime','bonus')), 0), coalesce(sum(amount) filter (where kind not in ('basic','allowance','overtime','bonus')), 0) into g, d from public.payroll_lines where slip_id = p_slip and applied;
  b := array_remove(b, 'الاستقطاع أكثر من المستحق'); if d > g then b := b || 'الاستقطاع أكثر من المستحق'::text; end if;
  update public.payroll_slips set gross = g, deductions = d, net = g - d, blockers = b where id = p_slip;
end $$;

-- الحساب نفسه بلا فحص صلاحية ولا حالة. يستدعيه الإعداد، والاعتماد ليتأكد أن شيئاً لم يتغير بعد الرفع
create function public.hr_payroll_fill(p_run uuid) returns void language plpgsql security definer set search_path = '' as $$
declare r public.payroll_runs; m date; z date; e record; v_slip uuid; w int; n int; q numeric; earned numeric; was record; ids uuid[]; keep boolean; b text[]; a text[]; x record;
begin
  select * into r from public.payroll_runs where id = p_run; m := r.month; z := (m + interval '1 month - 1 day')::date;
  delete from public.payroll_slips s using public.employees p where s.run_id = r.id and p.id = s.employee_id and (coalesce(p.start_date, p.hire_date) > z or p.ended_on < m);
  for e in select p.*, coalesce(p.start_date, p.hire_date) as from_day from public.employees p where (coalesce(p.start_date, p.hire_date) is null or coalesce(p.start_date, p.hire_date) <= z) and (p.ended_on is null or p.ended_on >= m) order by p.employee_no loop
    insert into public.payroll_slips (run_id, employee_id) values (r.id, e.id) on conflict (run_id, employee_id) do update set month_days = 0 returning id into v_slip;
    select applied, undecided, sources, note, created_by into was from public.payroll_lines where slip_id = v_slip and kind = 'absence';
    delete from public.payroll_lines where slip_id = v_slip and auto; b := '{}'; a := '{}';
    select count(*) into w from public.hr_pay_days(e.id, m); if w = 0 then raise exception 'لا أيام عمل في جدول أحد الموظفين هذا الشهر'; end if;
    select count(*) into n from public.hr_pay_days(e.id, m) g where g >= e.from_day and (e.ended_on is null or g <= e.ended_on);
    if e.from_day is null then b := b || 'بلا تاريخ مباشرة'::text; end if;
    insert into public.payroll_lines (slip_id, employee_id, kind, label, qty, amount)
      select v_slip, e.id, c.kind, c.label, count(*), round(sum(c.amount) / w, 3) from (
        select g, sc.kind, sc.label, sc.amount from public.hr_pay_days(e.id, m) g, lateral (select distinct on (s.kind, s.label) s.kind, s.label, s.amount from public.salary_components s where s.employee_id = e.id and s.status = 'approved' and s.effective_from <= g order by s.kind, s.label, s.effective_from desc, s.created_at desc) sc
        where g >= e.from_day and (e.ended_on is null or g <= e.ended_on)) c group by c.kind, c.label having sum(c.amount) > 0;
    select coalesce(sum(amount), 0) into earned from public.payroll_lines where slip_id = v_slip and auto;
    if not exists (select 1 from public.payroll_lines where slip_id = v_slip and kind = 'basic') then b := b || 'بلا راتب أساسي معتمد'::text;
    else
      select count(*) into n from public.hr_pay_days(e.id, m) g where g >= e.from_day and (e.ended_on is null or g <= e.ended_on) and not exists (select 1 from public.salary_components where employee_id = e.id and kind = 'basic' and status = 'approved' and effective_from <= g);
      if n > 0 then b := b || ('أيام خدمة بلا راتب معتمد: ' || n); end if;
    end if;
    if exists (select 1 from public.salary_components where employee_id = e.id and status = 'approved' and effective_from > greatest(m, e.from_day) and effective_from <= z) then a := a || 'تغيّر الراتب خلال الشهر، فحُسب كل يوم براتبه'::text; end if;
    if exists (select 1 from public.salary_components where employee_id = e.id and status = 'pending' and effective_from <= z) then a := a || 'تعديل راتب ينتظر الاعتماد'::text; end if;
    -- إجازة بلا أجر، ثم المرضية بشرائحها في السنة الميلادية
    select count(*), round(coalesce(sum(public.hr_wage_on(e.id, g)), 0) / w, 3) into n, q from public.hr_pay_days(e.id, m) g where g >= e.from_day and (e.ended_on is null or g <= e.ended_on)
      and exists (select 1 from public.hr_leaves l join public.hr_leave_types y on y.id = l.type_id where l.employee_id = e.id and l.status = 'approved' and y.pay_rule = 'none' and g between l.start_day and l.end_day);
    if n > 0 then insert into public.payroll_lines (slip_id, employee_id, kind, label, qty, amount) values (v_slip, e.id, 'unpaid', 'إجازة بلا أجر', n, least(q, earned)); end if;
    with sick as (select g::date as day, row_number() over (partition by extract(year from g) order by g) as k from (select distinct g from public.hr_leaves l join public.hr_leave_types y on y.id = l.type_id, generate_series(l.start_day::timestamp, l.end_day, '1 day') g where l.employee_id = e.id and l.status = 'approved' and y.pay_rule = 'sick') u)
      select count(*), round(coalesce(sum(public.hr_wage_on(e.id, day) * case when k <= 25 then 0.25 when k <= 35 then 0.5 when k <= 45 then 0.75 else 1 end), 0) / w, 3) into n, q from sick where k > 15 and day in (select public.hr_pay_days(e.id, m)) and day >= e.from_day and (e.ended_on is null or day <= e.ended_on);
    if n > 0 then insert into public.payroll_lines (slip_id, employee_id, kind, label, qty, amount) values (v_slip, e.id, 'sick', 'إجازة مرضية فوق 15 يوماً في السنة', n, least(q, earned)); end if;
    for x in select distinct y.name from public.hr_leaves l join public.hr_leave_types y on y.id = l.type_id where l.employee_id = e.id and l.status = 'approved' and y.pay_rule is null and l.start_day <= z and l.end_day >= m loop b := b || ('لم يُحدد أجر «' || x.name || '»'); end loop;
    if exists (select 1 from public.hr_leaves where employee_id = e.id and status = 'pending' and start_day <= z and end_day >= m) then a := a || 'طلب إجازة ينتظر القرار'::text; end if;
    -- الغياب بلا عذر يُعرض ولا يُخصم حتى يقرره مسؤول الموارد
    select count(*), round(coalesce(sum(public.hr_wage_on(e.id, h.day)), 0) / w, 3), array_agg(h.id) into n, q, ids from public.hr_attendance h where h.employee_id = e.id and h.day between m and z and h.status = 'absent' and not h.excused and h.day >= e.from_day and (e.ended_on is null or h.day <= e.ended_on) and not public.hr_off(e.id, h.day) and not public.hr_on_leave(e.id, h.day);
    -- القرار يخص الأيام التي رآها صاحبه. إن زاد عليها يوم سقط القرار، ولا يُرفع المسير حتى يقرر من جديد، ولو أُعيد الحساب
    if n > 0 then
      keep := coalesce(was.applied and ids <@ was.sources, false);
      insert into public.payroll_lines (slip_id, employee_id, kind, label, qty, amount, applied, undecided, sources, note, created_by) values (v_slip, e.id, 'absence', 'غياب بلا عذر', n, least(q, earned), keep, not keep and coalesce(was.applied or was.undecided, false), ids, case when keep then was.note end, case when keep then was.created_by end);
      if not keep then a := a || case when was.applied or was.undecided then 'غياب بلا عذر تغيّر بعد قرار خصمه' else 'غياب بلا عذر لم يُقرر خصمه' end::text; end if;
    end if;
    -- الإضافي المعتمد في الشهر، وما اعتُمد متأخراً من شهر أُغلق مسيره
    for x in select f.rate, sum(o.minutes) as mins, array_agg(o.id) as ids, round(sum(public.hr_wage_on(e.id, o.day) / (select count(*) from public.hr_pay_days(e.id, o.day)) / coalesce(k.minutes, extract(epoch from k.e - k.s) / 60 - case when k.e - k.s > interval '5 hours' then public.hr_setting('break_minutes')::int else 0 end) * o.minutes * public.hr_setting(f.rate)::numeric), 3) as amt
      from public.hr_requests o, lateral public.hr_shift_on(e.id, o.day) k, lateral (select case when exists (select 1 from public.hr_holidays where day = o.day and active) then 'ot_holiday_rate' when public.hr_off(e.id, o.day) then 'ot_rest_rate' else 'ot_rate' end as rate) f
      where o.employee_id = e.id and o.kind = 'overtime' and o.status = 'approved' and o.day <= z and (o.day >= m or exists (select 1 from public.payroll_runs c where c.month = date_trunc('month', o.day::timestamp)::date and c.status in ('approved','paid')))
        and not exists (select 1 from public.payroll_lines l join public.payroll_slips ls on ls.id = l.slip_id where l.kind = 'overtime' and o.id = any (l.sources) and l.slip_id <> v_slip and not ls.excluded) group by f.rate loop
      insert into public.payroll_lines (slip_id, employee_id, kind, label, qty, amount, sources) values (v_slip, e.id, 'overtime', case x.rate when 'ot_rate' then 'عمل إضافي' when 'ot_rest_rate' then 'عمل إضافي في الراحة الأسبوعية' else 'عمل إضافي في عطلة رسمية' end, round(x.mins / 60.0, 2), x.amt, x.ids);
    end loop;
    if exists (select 1 from public.hr_requests where employee_id = e.id and kind = 'overtime' and status = 'pending' and day between m and z) then a := a || 'عمل إضافي ينتظر القرار'::text; end if;
    if exists (select 1 from public.hr_advances v join public.treasury_entries t on t.id = v.treasury_entry_id where v.employee_id = e.id and v.status = 'approved' and v.start_month <= m and t.status = 'pending') then a := a || 'سلفة ينتظر قيد صرفها اعتماد المدير، فلا قسط لها بعد. يعتمده من صفحة السلف'::text; end if;
    if not exists (select 1 from public.hr_bank_accounts where employee_id = e.id) then a := a || 'بلا حساب بنكي مسجل'::text; end if;
    if e.status = 'suspended' then a := a || 'موقوف عن العمل'::text; end if;
    update public.payroll_slips set month_days = w, paid_days = (select count(*) from public.hr_pay_days(e.id, m) g where g >= e.from_day and (e.ended_on is null or g <= e.ended_on)), blockers = b, warnings = a where id = v_slip;
    perform public.hr_slip_total(v_slip);
  end loop;
end $$;
create function public.hr_payroll_build(p_month date) returns uuid language plpgsql security definer set search_path = '' as $$
declare m date := date_trunc('month', p_month::timestamp)::date; r public.payroll_runs; t date := public.hr_today();
begin
  if not public.hr_is_admin() then raise exception 'المسير يعدّه مسؤول الموارد أو المدير' using errcode = '42501'; end if;
  if p_month is null or m > t then raise exception 'لا يُعد مسير لشهر لم يبدأ'; end if;
  if m < date_trunc('month', t::timestamp)::date - interval '3 months' then raise exception 'الشهر أقدم من ثلاثة أشهر'; end if;
  perform pg_advisory_xact_lock(hashtext('payroll'));
  select * into r from public.payroll_runs where month = m;
  if r.id is null then insert into public.payroll_runs (month, created_by) values (m, public.hr_me()) returning * into r;
  elsif r.status <> 'draft' then raise exception 'المسير خرج من المسودة، فلا يُعاد حسابه'; else update public.payroll_runs set built_at = now() where id = r.id; end if;
  perform public.hr_payroll_fill(r.id);
  return r.id;
end $$;
-- بصمة كل قسيمة: أيامها وصافيها وبنودها
create function public.hr_payroll_print(p_run uuid) returns jsonb language sql stable security definer set search_path = '' as $$
 select coalesce(jsonb_object_agg(s.employee_id, md5(concat_ws('|', s.month_days, s.paid_days, s.net, (select string_agg(concat_ws('/', l.kind, l.label, l.qty, l.amount, l.applied), '|' order by l.kind, l.label, l.amount, l.qty, l.applied) from public.payroll_lines l where l.slip_id = s.id)))), '{}') from public.payroll_slips s where s.run_id = p_run and not s.excluded $$;


-- ===== تعديل المسودة =====
create function public.hr_draft_slip(p_slip uuid) returns public.payroll_slips language plpgsql security definer set search_path = '' as $$
declare s public.payroll_slips;
begin
  if not public.hr_is_admin() then raise exception 'المسير يعدّه مسؤول الموارد أو المدير' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtext('payroll'));
  select x.* into s from public.payroll_slips x join public.payroll_runs r on r.id = x.run_id where x.id = p_slip and r.status = 'draft'; if s.id is null then raise exception 'المسير ليس مسودة، فلا تُعدّل بنوده'; end if;
  return s;
end $$;
create function public.hr_payroll_add(p_slip uuid, p_kind text, p_label text, p_amount numeric, p_note text) returns uuid language plpgsql security definer set search_path = '' as $$
declare s public.payroll_slips := public.hr_draft_slip(p_slip); v uuid;
begin
  if p_kind is null or p_kind not in ('bonus','insurance','debt') then raise exception 'نوع البند غير معروف'; end if;
  if coalesce(p_amount, 0) <= 0 or p_amount <> round(p_amount, 3) then raise exception 'اكتب مبلغاً صحيحاً بثلاث خانات على الأكثر'; end if;
  if coalesce(btrim(p_label), '') = '' or coalesce(btrim(p_note), '') = '' then raise exception 'اكتب اسم البند وسببه'; end if;
  insert into public.payroll_lines (slip_id, employee_id, kind, label, amount, auto, note, created_by) values (p_slip, s.employee_id, p_kind, btrim(p_label), p_amount, false, btrim(p_note), public.hr_me()) returning id into v;
  perform public.hr_slip_total(p_slip);
  if exists (select 1 from public.payroll_slips where id = p_slip and 'دين للشركة فوق حد الاستقطاع' = any (blockers)) then raise exception 'الدين فوق حد الاستقطاع الشهري، وهو % في المئة من أجر الشهر', public.hr_setting('advance_cap'); end if;
  return v;
end $$;
create function public.hr_payroll_toggle(p_line uuid, p_on boolean, p_note text default null) returns void language plpgsql security definer set search_path = '' as $$
declare l public.payroll_lines;
begin
  select * into l from public.payroll_lines where id = p_line; if l.id is null then raise exception 'البند غير موجود'; end if; perform public.hr_draft_slip(l.slip_id);
  if l.auto and l.kind <> 'absence' then raise exception 'هذا البند محسوب من سجله، ويتغير بتغييره'; end if;
  if p_on is null then raise exception 'حدد القرار'; end if;
  if not l.auto and not p_on then delete from public.payroll_lines where id = p_line; else update public.payroll_lines set applied = p_on, undecided = false, note = nullif(btrim(p_note), ''), created_by = public.hr_me() where id = p_line; end if;
  if l.kind = 'absence' then update public.payroll_slips set warnings = array_remove(array_remove(warnings, 'غياب بلا عذر تغيّر بعد قرار خصمه'), 'غياب بلا عذر لم يُقرر خصمه') || case when p_on then '{}'::text[] else array['غياب بلا عذر لم يُقرر خصمه'] end where id = l.slip_id; end if;
  perform public.hr_slip_total(l.slip_id);
end $$;
create function public.hr_payroll_exclude(p_slip uuid, p_on boolean, p_note text default null) returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.hr_draft_slip(p_slip); if p_on and coalesce(btrim(p_note), '') = '' then raise exception 'اكتب سبب الاستثناء'; end if;
  update public.payroll_slips set excluded = p_on, exclude_note = case when p_on then btrim(p_note) end where id = p_slip; perform public.hr_slip_total(p_slip);
end $$;

-- ===== المسار: مسودة، ثم رفع، ثم اعتماد المدير، ثم الدفع =====
create function public.hr_payroll_submit(p_run uuid) returns void language plpgsql security definer set search_path = '' as $$
declare r public.payroll_runs; n text;
begin
  select * into r from public.payroll_runs where id = p_run; if r.id is null then raise exception 'المسير غير موجود'; end if; perform public.hr_payroll_build(r.month);
  if not exists (select 1 from public.payroll_slips where run_id = p_run and not excluded) then raise exception 'لا أحد في المسير'; end if;
  select string_agg(e.full_name_ar || ': ' || array_to_string(s.blockers, '، '), '، ') into n from public.payroll_slips s join public.employees e on e.id = s.employee_id where s.run_id = p_run and not s.excluded and s.blockers <> '{}';
  if n is not null then raise exception 'أكمل النواقص أولاً. %', n; end if;
  select string_agg(e.full_name_ar, '، ') into n from public.payroll_slips s join public.employees e on e.id = s.employee_id where s.run_id = p_run and not s.excluded and 'غياب بلا عذر تغيّر بعد قرار خصمه' = any (s.warnings);
  if n is not null then raise exception 'تغيّر الغياب بعد قرار خصمه. اضغط «إعادة الحساب»، ثم اختر الخصم أو عدمه: %', n; end if;
  update public.payroll_runs set status = 'submitted', submitted_by = public.hr_me(), submitted_at = now(), note = null where id = p_run;
end $$;
-- p_seen: وقت الرفع الذي رآه المدير. وp_net: الصافي الذي رآه. إن اختلف فالمسير تغير بعد فتحه الصفحة
create function public.hr_payroll_decide(p_run uuid, p_ok boolean, p_net numeric, p_note text default null, p_seen timestamptz default null) returns void language plpgsql security definer set search_path = '' as $$
declare r public.payroll_runs; old jsonb; now_ jsonb; who text;
begin
  if not public.hr_is_manager() then raise exception 'اعتماد المسير للمدير' using errcode = '42501'; end if; perform pg_advisory_xact_lock(hashtext('payroll'));
  select * into r from public.payroll_runs where id = p_run for update; if r.status is distinct from 'submitted' then raise exception 'المسير لا ينتظر الاعتماد'; end if;
  if p_ok is null or not p_ok and coalesce(btrim(p_note), '') = '' then raise exception 'اكتب سبب الإعادة'; end if;
  if p_ok and p_seen is distinct from r.submitted_at then raise exception 'رُفع المسير من جديد بعد فتح الصفحة. حدّثها وراجعه'; end if;
  if p_ok and p_net is distinct from (select sum(net) from public.payroll_slips where run_id = p_run and not excluded) then raise exception 'تغير المسير بعد فتح الصفحة. حدّثها وراجعه'; end if;
  if p_ok then
    old := public.hr_payroll_print(p_run); perform public.hr_payroll_fill(p_run); now_ := public.hr_payroll_print(p_run);
    select string_agg(e.full_name_ar, '، ' order by e.employee_no) into who from public.employees e where old -> e.id::text is distinct from now_ -> e.id::text or exists (select 1 from public.payroll_slips s where s.run_id = p_run and s.employee_id = e.id and not s.excluded and s.blockers <> '{}');
    if who is not null then raise exception 'تغيّرت سجلات بعد رفع المسير: %. أعده للتصحيح ليُحسب من جديد', who; end if;
  end if;
  update public.payroll_runs set status = case when p_ok then 'approved' else 'draft' end, decided_by = public.hr_me(), decided_at = now(), note = nullif(btrim(p_note), '') where id = p_run;
end $$;
create function public.hr_payroll_reopen(p_run uuid, p_note text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.hr_is_manager() then raise exception 'فتح المسير المعتمد للمدير' using errcode = '42501'; end if; if coalesce(btrim(p_note), '') = '' then raise exception 'اكتب سبب الفتح'; end if;
  perform pg_advisory_xact_lock(hashtext('payroll'));
  if exists (select 1 from public.payroll_slips where run_id = p_run and paid_on is not null) then raise exception 'سُجّل دفع في هذا المسير، فلا يُفتح. صحّح في مسير الشهر التالي'; end if;
  if exists (select 1 from public.payroll_runs a join public.payroll_runs b on b.month > a.month and b.status <> 'draft' where a.id = p_run) then raise exception 'رُفع مسير شهر بعده، فلا يُفتح'; end if;
  update public.payroll_runs set status = 'draft', note = btrim(p_note) where id = p_run and status = 'approved'; if not found then raise exception 'المسير ليس معتمداً'; end if;
end $$;
create function public.hr_payroll_pay(p_slips uuid[], p_method text, p_on date, p_ref text default null) returns integer language plpgsql security definer set search_path = '' as $$
declare v_run uuid; n int; c int; bad text;
begin
  if not (public.hr_is_manager() or public.hr_is_accountant()) then raise exception 'تسجيل الدفع للمدير أو المحاسب' using errcode = '42501'; end if; perform pg_advisory_xact_lock(hashtext('payroll'));
  if p_method is null or p_method not in ('bank','cash') then raise exception 'اختر طريقة الدفع'; end if; if p_on is null or p_on > public.hr_today() then raise exception 'تاريخ الدفع ليس في المستقبل'; end if;
  select count(distinct s.run_id), min(s.run_id::text)::uuid, count(*) into c, v_run, n from public.payroll_slips s join public.payroll_runs r on r.id = s.run_id where s.id = any (p_slips) and r.status = 'approved' and not s.excluded and s.paid_on is null;
  if n = 0 or n <> cardinality(p_slips) or c <> 1 then raise exception 'اختر قسائم معتمدة لم تُدفع من شهر واحد'; end if;
  if p_on < (select month from public.payroll_runs where id = v_run) then raise exception 'تاريخ الدفع قبل شهر المسير'; end if;
  -- قسط سلفة سقط قيد صرفها بعد اعتماد المسير: لا تُدفع القسيمة ناقصة
  select string_agg('السلفة رقم ' || a.no, '، ') into bad from public.payroll_lines l join public.hr_advances a on a.id = any (l.sources) where l.slip_id = any (p_slips) and l.kind = 'advance' and l.applied and public.hr_payroll_void(a.treasury_entry_id);
  if bad is not null then raise exception 'رُفض قيد الصرف أو حُذف بعد خصم القسط: %. أعد صرفها، أو يفتح المدير المسير للتصحيح فيسقط القسط', bad; end if;
  update public.payroll_slips set paid_on = p_on, method = p_method, pay_ref = nullif(btrim(p_ref), ''), paid_by = public.hr_me() where id = any (p_slips);
  if not exists (select 1 from public.payroll_slips where run_id = v_run and not excluded and paid_on is null) then update public.payroll_runs set status = 'paid' where id = v_run; end if;
  return n;
end $$;
create function public.hr_payroll_unpay(p_slip uuid, p_note text) returns void language plpgsql security definer set search_path = '' as $$
declare r public.payroll_runs;
begin
  if not public.hr_is_manager() then raise exception 'التراجع عن الدفع للمدير' using errcode = '42501'; end if; if coalesce(btrim(p_note), '') = '' then raise exception 'اكتب السبب'; end if; perform pg_advisory_xact_lock(hashtext('payroll'));
  select x.* into r from public.payroll_runs x join public.payroll_slips s on s.run_id = x.id where s.id = p_slip and s.paid_on is not null; if r.id is null then raise exception 'لا دفع مسجل'; end if;
  if r.treasury_entry_id is not null and not public.hr_payroll_void(r.treasury_entry_id) then raise exception 'قُيّد المسير في الخزينة، فلا يُتراجع عن الدفع'; end if;
  update public.payroll_slips set paid_on = null, method = null, pay_ref = null, paid_by = null where id = p_slip; update public.payroll_runs set status = 'approved', note = btrim(p_note) where id = r.id;
end $$;
-- قيد واحد بصافي المدفوع. اعتماده يتبع قواعد الخزينة القائمة: المدير فوراً، والمحاسب ينتظر المدير
create function public.hr_payroll_treasury(p_run uuid) returns uuid language plpgsql security definer set search_path = '' as $$
declare r public.payroll_runs; v numeric; n int; d date; i uuid;
begin
  if not (public.hr_is_manager() or public.hr_is_accountant()) then raise exception 'القيد في الخزينة للمدير أو المحاسب' using errcode = '42501'; end if; perform pg_advisory_xact_lock(hashtext('payroll'));
  select * into r from public.payroll_runs where id = p_run for update; if r.status is distinct from 'paid' then raise exception 'يُقيَّد المسير بعد دفع كل قسائمه'; end if;
  if exists (select 1 from public.treasury_entries where id = r.treasury_entry_id and status <> 'rejected') then raise exception 'المسير مقيد في الخزينة'; end if;
  select sum(net), count(*), max(paid_on) into v, n, d from public.payroll_slips where run_id = p_run and not excluded; if v <= 0 then raise exception 'لا مبلغ يُقيَّد'; end if;
  insert into public.treasury_entries (entry_type, amount_kwd, entry_date, description) values ('expense', v, d, 'رواتب ' || to_char(r.month, 'YYYY-MM') || '، عدد الموظفين ' || n) returning id into i;
  update public.payroll_runs set treasury_entry_id = i where id = p_run; return i;
end $$;

-- ===== السلف =====
create function public.hr_advance_request(p_employee uuid, p_amount numeric, p_installment numeric, p_start date, p_reason text) returns uuid language plpgsql security definer set search_path = '' as $$
declare v uuid; m date := date_trunc('month', p_start::timestamp)::date;
begin
  if p_employee is distinct from public.hr_my_employee() and not public.hr_is_admin() then raise exception 'لا تملك صلاحية طلب سلفة لغيرك' using errcode = '42501'; end if;
  if not exists (select 1 from public.employees where id = p_employee and status not in ('ended','suspended')) then raise exception 'الموظف غير موجود أو ملفه غير نشط'; end if;
  if coalesce(p_amount, 0) <= 0 or p_amount <> round(p_amount, 3) then raise exception 'اكتب مبلغ السلفة'; end if; if coalesce(p_installment, 0) <= 0 or p_installment > p_amount or p_installment <> round(p_installment, 3) then raise exception 'القسط أكبر من صفر ولا يزيد على السلفة'; end if;
  if m is null or m < date_trunc('month', public.hr_today()::timestamp)::date or m > public.hr_today() + 366 then raise exception 'اختر شهر أول قسط، من هذا الشهر إلى سنة'; end if; if coalesce(btrim(p_reason), '') = '' then raise exception 'اكتب السبب'; end if;
  if exists (select 1 from public.hr_advances where employee_id = p_employee and status = 'pending') then raise exception 'طلب سلفة سابق ينتظر القرار'; end if;
  insert into public.hr_advances (employee_id, amount, installment, start_month, reason, requested_by) values (p_employee, p_amount, p_installment, m, btrim(p_reason), public.hr_me()) returning id into v; return v;
end $$;
create function public.hr_advance_decide(p_id uuid, p_ok boolean, p_note text default null, p_installment numeric default null) returns void language plpgsql security definer set search_path = '' as $$
declare a public.hr_advances;
begin
  if not public.hr_is_manager() then raise exception 'السلف يعتمدها المدير' using errcode = '42501'; end if; select * into a from public.hr_advances where id = p_id for update; if a.status is distinct from 'pending' then raise exception 'الطلب لا ينتظر القرار'; end if;
  if a.employee_id = public.hr_my_employee() then raise exception 'لا تعتمد سلفة لنفسك' using errcode = '42501'; end if; if p_ok is null or not p_ok and coalesce(btrim(p_note), '') = '' then raise exception 'اكتب سبب الرفض'; end if;
  if p_ok and a.amount > public.hr_setting('spend_cap')::numeric and coalesce(btrim(p_note), '') = '' then raise exception 'السلفة فوق حد المدير منفرداً، وهو % د.ك. اكتب موافقة الشريك وتاريخها', public.hr_setting('spend_cap'); end if;
  if p_installment is not null and (p_installment <= 0 or p_installment > a.amount or p_installment <> round(p_installment, 3)) then raise exception 'القسط أكبر من صفر ولا يزيد على السلفة'; end if;
  update public.hr_advances set status = case when p_ok then 'approved' else 'rejected' end, installment = coalesce(p_installment, installment), decided_by = public.hr_me(), decided_at = now(), decision_note = nullif(btrim(p_note), '') where id = p_id;
end $$;
create function public.hr_advance_cancel(p_id uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.hr_advances set status = 'cancelled', paid_on = null, method = null where id = p_id and (paid_on is null or public.hr_payroll_void(treasury_entry_id) and public.hr_advance_left(id, null, '{draft,submitted,approved,paid}') = amount) and (status = 'pending' and employee_id = public.hr_my_employee() or status in ('pending','approved') and public.hr_is_manager()); if not found then raise exception 'لا يمكن إلغاء هذه السلفة'; end if;
end $$;
create function public.hr_advance_pay(p_id uuid, p_method text, p_on date) returns void language plpgsql security definer set search_path = '' as $$
declare a public.hr_advances; i uuid;
begin
  if not (public.hr_is_manager() or public.hr_is_accountant()) then raise exception 'صرف السلفة للمدير أو المحاسب' using errcode = '42501'; end if; select * into a from public.hr_advances where id = p_id for update; if a.status is distinct from 'approved' or a.paid_on is not null and not public.hr_payroll_void(a.treasury_entry_id) then raise exception 'السلفة ليست معتمدة تنتظر الصرف'; end if;
  if p_method is null or p_method not in ('bank','cash') then raise exception 'اختر طريقة الصرف'; end if; if p_on is null or p_on > public.hr_today() or p_on < a.decided_at::date - 1 then raise exception 'تاريخ الصرف بين الاعتماد واليوم'; end if;
  insert into public.treasury_entries (entry_type, amount_kwd, entry_date, description) values ('expense', a.amount, p_on, 'سلفة موظف رقم ' || a.no) returning id into i;
  update public.hr_advances set paid_on = p_on, method = p_method, treasury_entry_id = i where id = p_id;
end $$;
create function public.hr_advance_repay(p_id uuid, p_amount numeric, p_on date, p_note text default null) returns void language plpgsql security definer set search_path = '' as $$
declare a public.hr_advances; i uuid; v numeric;
begin
  if not (public.hr_is_manager() or public.hr_is_accountant()) then raise exception 'تسجيل السداد للمدير أو المحاسب' using errcode = '42501'; end if; perform pg_advisory_xact_lock(hashtext('payroll')); select * into a from public.hr_advances where id = p_id for update; if a.paid_on is null or public.hr_payroll_void(a.treasury_entry_id) then raise exception 'السلفة لم تُصرف'; end if;
  if not exists (select 1 from public.treasury_entries where id = a.treasury_entry_id and status = 'approved') then raise exception 'قيد صرف السلفة ينتظر اعتماد المدير، فلا سداد قبله'; end if; v := public.hr_advance_left(p_id, null, '{submitted,approved,paid}');
  if coalesce(p_amount, 0) <= 0 or p_amount <> round(p_amount, 3) or p_amount > v then raise exception 'المبلغ بين صفر والمتبقي، وهو %', v || case when v < public.hr_advance_left(p_id) then '، بعد قسط في مسير ينتظر الاعتماد' else '' end; end if; if p_on is null or p_on > public.hr_today() or p_on < a.paid_on then raise exception 'تاريخ السداد بين الصرف واليوم'; end if;
  -- ضغطة مكررة لا تُسجَّل سدادين
  if exists (select 1 from public.hr_advance_repayments where advance_id = p_id and amount = p_amount and paid_on = p_on and coalesce(note, '') = coalesce(btrim(p_note), '') and not public.hr_payroll_void(treasury_entry_id)) then raise exception 'سُجّل سداد بهذا المبلغ في اليوم نفسه. إن كان هذا سداداً ثانياً فاكتب ذلك في الملاحظة'; end if;
  insert into public.treasury_entries (entry_type, amount_kwd, entry_date, description) values ('income', p_amount, p_on, 'سداد من السلفة رقم ' || a.no) returning id into i;
  insert into public.hr_advance_repayments (advance_id, employee_id, amount, paid_on, note, treasury_entry_id, recorded_by) values (p_id, a.employee_id, p_amount, p_on, nullif(btrim(p_note), ''), i, public.hr_me());
end $$;
create function public.hr_advances_left() returns table (id uuid, left_amount numeric) language sql stable security definer set search_path = '' as $$
 select a.id, public.hr_advance_left(a.id) from public.hr_advances a where a.paid_on is not null and not public.hr_payroll_void(a.treasury_entry_id) and (public.hr_is_admin() or public.hr_is_accountant() or a.employee_id = public.hr_my_employee()) $$;

create function public.hr_save_bank(p_employee uuid, p_bank text, p_iban text) returns void language plpgsql security definer set search_path = '' as $$
declare v text := upper(regexp_replace(coalesce(p_iban, ''), '\s', '', 'g')); k text; r numeric;
begin
  if not public.hr_is_admin() then raise exception 'الحساب البنكي يسجله مسؤول الموارد أو المدير' using errcode = '42501'; end if; if v !~ '^KW[0-9]{2}[A-Z]{4}[A-Z0-9]{22}$' then raise exception 'رقم الآيبان الكويتي 30 خانة تبدأ بـ KW'; end if;
  select string_agg(case when c ~ '[0-9]' then c else (ascii(c) - 55)::text end, '' order by i) into k from regexp_split_to_table(substr(v, 5) || left(v, 4), '') with ordinality x(c, i); r := k::numeric % 97; if r <> 1 then raise exception 'رقم الآيبان غير صحيح. راجع خاناته'; end if;
  insert into public.hr_bank_accounts (employee_id, bank_name, iban) values (p_employee, nullif(btrim(p_bank), ''), v) on conflict (employee_id) do update set bank_name = excluded.bank_name, iban = excluded.iban, updated_at = now();
end $$;
create function public.hr_set_leave_pay(p_type uuid, p_rule text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.hr_is_manager() then raise exception 'أجر الإجازة يحدده المدير' using errcode = '42501'; end if; if p_rule is not null and p_rule not in ('full','none') then raise exception 'اختر بأجر كامل أو بلا أجر'; end if;
  if exists (select 1 from public.hr_leave_types where id = p_type and source like 'المادة%' and pay_rule is not null) then raise exception 'أجر هذه الإجازة محدد في القانون'; end if; update public.hr_leave_types set pay_rule = p_rule where id = p_type;
end $$;

create or replace function public.hr_audit() returns trigger language plpgsql security definer set search_path = '' as $$
declare o jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) else '{}' end; n jsonb := to_jsonb(new); c jsonb;
  hidden text[] := array['civil_id','number','address','emergency_name','emergency_phone','email','phone','payload','result','iban'];
begin
  select jsonb_object_agg(k, case when k = any(hidden) then to_jsonb('محجوب'::text) else jsonb_build_array(o->k, n->k) end) into c
  from jsonb_object_keys(n) k where n->k is distinct from o->k and k not in ('updated_at','created_at','seen_at','built_at') and not (tg_op = 'INSERT' and n->k = 'null');
  if c is null then return null; end if;
  insert into public.hr_audit_log(actor, table_name, row_id, employee_id, action, changes)
  values (public.hr_me(), tg_table_name, coalesce(n->>'id', n->>'employee_id', n->>'app_user_id', n->>'key'),
          case when tg_table_name = 'employees' then (n->>'id')::uuid else (n->>'employee_id')::uuid end, lower(tg_op), c);
  return null;
end $$;

-- ===== الصلاحيات =====
create function public.hr_run_final(p_run uuid) returns boolean language sql stable security definer set search_path = '' as $$ select exists (select 1 from public.payroll_runs where id = p_run and status in ('approved','paid')) $$;
do $$ declare t text; f text; begin
  foreach t in array array['hr_bank_accounts','hr_advances','hr_advance_repayments','payroll_runs','payroll_slips','payroll_lines'] loop
    execute format('alter table public.%I enable row level security', t); execute format('revoke all on public.%I from anon, authenticated', t); execute format('grant select on public.%I to authenticated', t);
    if t not in ('payroll_slips','payroll_lines') then execute format('create trigger hr_audit after insert or update on public.%I for each row execute function public.hr_audit()', t); end if;
  end loop;
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'hr\_payroll\_%' or p.proname like 'hr\_advance%' or p.proname in ('hr_pay_setting_guard','hr_wage_on','hr_pay_days','hr_slip_total','hr_draft_slip','hr_save_bank','hr_set_leave_pay','hr_run_final')) loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    if f !~ '(hr_pay_setting_guard|hr_wage_on|hr_pay_days|hr_slip_total|hr_draft_slip|hr_advance_left|hr_payroll_fill|hr_payroll_print|hr_payroll_void)\(' then execute format('grant execute on function %s to authenticated', f); end if;
  end loop;
end $$;
create trigger hr_audit after insert or update on public.payroll_lines for each row when (not new.auto or new.created_by is not null) execute function public.hr_audit();
create trigger hr_audit after update of paid_on, excluded on public.payroll_slips for each row when (old.paid_on is distinct from new.paid_on or old.excluded <> new.excluded) execute function public.hr_audit();
create policy r on public.hr_bank_accounts for select to authenticated using ((select public.hr_is_admin()) or (select public.hr_is_accountant()) or employee_id = (select public.hr_my_employee()));
create policy r on public.hr_advances for select to authenticated using ((select public.hr_is_admin()) or (status = 'approved' and (select public.hr_is_accountant())) or employee_id = (select public.hr_my_employee()));
create policy r on public.hr_advance_repayments for select to authenticated using ((select public.hr_is_admin()) or (select public.hr_is_accountant()) or employee_id = (select public.hr_my_employee()));
create policy r on public.payroll_runs for select to authenticated using ((select public.hr_is_admin()) or (status in ('approved','paid') and (select public.hr_me()) is not null));
create policy r on public.payroll_slips for select to authenticated using ((select public.hr_is_admin()) or (((select public.hr_is_accountant()) or employee_id = (select public.hr_my_employee())) and public.hr_run_final(run_id)));
create policy r on public.payroll_lines for select to authenticated using (exists (select 1 from public.payroll_slips s where s.id = slip_id));
-- قُرئت مواد المرحلة 3 نفسها من النسخة المحدثة، ولم تتغير قيمها
update public.hr_settings set source = regexp_replace(source, '، نسخة 2010 في موقع القوى العاملة\. تُراجع التعديلات|، النسخة نفسها|\. النص الأصلي تسعة أشهر، يُراجع النص المنشور', '') || '، نسخة القوى العاملة يناير 2025', verified_on = '2026-12-29'
  where key in ('ot_day_hours','ot_week_days','ot_year_hours','ot_year_days','annual_leave_days','annual_leave_after_months');
commit;
