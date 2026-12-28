-- الموارد البشرية، المرحلتان 1 و2: الموظفون، الراتب التعاقدي، الوثائق، العهد، سجل التدقيق.
-- إضافة فقط: لا يحذف ولا يغيّر جدولاً قائماً، عدا عمود اختياري في custodies.
begin;
set local lock_timeout = '5s';

-- ===== الصلاحيات =====
create table public.hr_access (
  app_user_id uuid primary key references public.app_users(id),
  active boolean not null default true,
  granted_at timestamptz not null default now()
);
create function public.hr_me() returns uuid language sql stable security definer set search_path = '' as
$$ select a.id from auth.users u join public.app_users a on a.email = u.email where u.id = auth.uid() $$;
create function public.hr_is_manager() returns boolean language sql stable security definer set search_path = '' as
$$ select coalesce((select role = 'manager' from public.app_users where id = public.hr_me()), false) $$;
create function public.hr_is_accountant() returns boolean language sql stable security definer set search_path = '' as
$$ select coalesce((select role = 'accountant' from public.app_users where id = public.hr_me()), false) $$;
create function public.hr_is_admin() returns boolean language sql stable security definer set search_path = '' as
$$ select public.hr_is_manager() or exists (select 1 from public.hr_access where app_user_id = public.hr_me() and active) $$;
create function public.hr_today() returns date language sql stable set search_path = '' as
$$ select (now() at time zone 'Asia/Kuwait')::date $$;

-- ===== الهيكل =====
create table public.hr_departments (id uuid primary key default gen_random_uuid(), name text not null unique check (btrim(name) <> ''), active boolean not null default true);
create table public.hr_job_titles (id uuid primary key default gen_random_uuid(), name text not null unique check (btrim(name) <> ''), active boolean not null default true);

create table public.employees (
  id uuid primary key default gen_random_uuid(),
  employee_no integer generated always as identity unique,
  full_name_ar text not null check (btrim(full_name_ar) <> ''),
  full_name_en text,
  phone text,
  photo_path text,
  app_user_id uuid unique references public.app_users(id),
  agent_id uuid unique references public.agents(id),
  department_id uuid references public.hr_departments(id),
  job_title_id uuid references public.hr_job_titles(id),
  branch text,
  manager_id uuid references public.employees(id) check (manager_id <> id),
  hire_date date,
  start_date date,
  work_mode text not null default 'fixed' check (work_mode in ('fixed','flexible','field','remote')),
  status text not null default 'active' check (status in ('active','on_leave','suspended','ended')),
  ended_on date,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check ((status = 'ended') = (ended_on is not null))
);
create index on public.employees (department_id); create index on public.employees (job_title_id); create index on public.employees (manager_id);

create function public.hr_my_employee() returns uuid language sql stable security definer set search_path = '' as
$$ select id from public.employees where app_user_id = public.hr_me() $$;
create function public.hr_leads(emp uuid) returns boolean language sql stable security definer set search_path = '' as
$$ select exists (select 1 from public.employees where id = emp and manager_id = public.hr_my_employee()) $$;

-- بيانات الهوية معزولة: لا يراها المشرف ولا المحاسب
create table public.employee_private (
  employee_id uuid primary key references public.employees(id),
  civil_id text check (civil_id ~ '^[0-9]{12}$'),
  nationality text, email text, address text, emergency_name text, emergency_phone text,
  updated_at timestamptz not null default now()
);
create unique index on public.employee_private (civil_id);

create table public.employment_terms (
  id uuid primary key default gen_random_uuid(),
  employee_id uuid not null references public.employees(id),
  contract_type text not null check (contract_type in ('open','fixed','part_time','temporary')),
  start_date date not null,
  end_date date check (end_date >= start_date),
  probation_end date check (probation_end >= start_date),
  notes text,
  created_at timestamptz not null default now(),
  check (contract_type <> 'fixed' or end_date is not null),
  unique (employee_id, start_date)
);

create table public.salary_components (
  id uuid primary key default gen_random_uuid(),
  employee_id uuid not null references public.employees(id),
  kind text not null check (kind in ('basic','allowance')),
  label text not null check (btrim(label) <> ''),
  amount numeric(12,3) not null check (amount >= 0),
  effective_from date not null,
  reason text,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_by uuid references public.app_users(id),
  decided_by uuid references public.app_users(id),
  decided_at timestamptz,
  created_at timestamptz not null default now(),
  check (kind <> 'basic' or label = 'الراتب الأساسي')
);
create index on public.salary_components (employee_id, label, effective_from);
-- قيمة واحدة سارية لكل بند في التاريخ نفسه
create unique index on public.salary_components (employee_id, label, effective_from) where status <> 'rejected';

create table public.hr_settings (
  key text primary key, label text not null, value text not null, unit text,
  source text, verified_on date, updated_at timestamptz not null default now()
);

-- ===== الوثائق =====
create table public.document_types (
  id uuid primary key default gen_random_uuid(), name text not null unique,
  has_expiry boolean not null default true, required boolean not null default false, sort integer not null default 100
);
create table public.employee_documents (
  id uuid primary key default gen_random_uuid(),
  employee_id uuid not null references public.employees(id),
  type_id uuid not null references public.document_types(id),
  number text, issue_date date, expiry_date date,
  file_path text,
  status text not null default 'pending' check (status in ('pending','current','superseded','rejected')),
  review_note text,
  uploaded_by uuid references public.app_users(id),
  reviewed_by uuid references public.app_users(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  check (expiry_date is null or issue_date is null or expiry_date >= issue_date)
);
create index on public.employee_documents (employee_id, type_id); create index on public.employee_documents (type_id);
create unique index employee_documents_one_current on public.employee_documents (employee_id, type_id) where status = 'current';

-- ===== العهد العينية =====
create table public.hr_assets (
  id uuid primary key default gen_random_uuid(),
  asset_no integer generated always as identity unique,
  category text not null check (category in ('vehicle','phone','sim','scale','computer','key','card','other')),
  name text not null check (btrim(name) <> ''),
  serial text, value numeric(12,3) check (value >= 0), notes text,
  status text not null default 'available' check (status in ('available','assigned','maintenance','lost','retired')),
  created_at timestamptz not null default now()
);
create table public.asset_assignments (
  id uuid primary key default gen_random_uuid(),
  asset_id uuid not null references public.hr_assets(id),
  employee_id uuid not null references public.employees(id),
  handed_on date not null, condition_out text not null, photo_out text,
  handed_by uuid references public.app_users(id),
  confirmed_at timestamptz,
  returned_on date check (returned_on >= handed_on), condition_in text, photo_in text, damage_note text,
  received_by uuid references public.app_users(id),
  created_at timestamptz not null default now()
);
create unique index asset_one_holder on public.asset_assignments (asset_id) where returned_on is null;
create index on public.asset_assignments (employee_id);

-- العهدة النقدية تبقى في الخزينة القائمة، ويُضاف الربط بالموظف فقط
alter table public.custodies add column hr_employee_id uuid references public.employees(id);
create index on public.custodies (hr_employee_id);

-- ===== سجل التدقيق (إضافة فقط) =====
create table public.hr_audit_log (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(), actor uuid, table_name text not null, row_id text not null,
  employee_id uuid, action text not null, changes jsonb not null
);
create index on public.hr_audit_log (employee_id, id desc);
create function public.hr_audit() returns trigger language plpgsql security definer set search_path = '' as $$
declare o jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) else '{}' end; n jsonb := to_jsonb(new); c jsonb;
  hidden text[] := array['civil_id','number','address','emergency_name','emergency_phone','email','phone'];
begin
  select jsonb_object_agg(k, case when k = any(hidden) then to_jsonb('محجوب'::text) else jsonb_build_array(o->k, n->k) end) into c
  from jsonb_object_keys(n) k where n->k is distinct from o->k and k not in ('updated_at','created_at') and not (tg_op = 'INSERT' and n->k = 'null');
  if c is null then return null; end if;
  insert into public.hr_audit_log(actor, table_name, row_id, employee_id, action, changes)
  values (public.hr_me(), tg_table_name, coalesce(n->>'id', n->>'employee_id', n->>'app_user_id', n->>'key'),
          case when tg_table_name = 'employees' then (n->>'id')::uuid else (n->>'employee_id')::uuid end, lower(tg_op), c);
  return null;
end $$;
create function public.hr_audit_locked() returns trigger language plpgsql set search_path = '' as $$ begin raise exception 'سجل التدقيق لا يُعدَّل ولا يُحذف'; end $$;
create trigger hr_audit_locked before update or delete or truncate on public.hr_audit_log for each statement execute function public.hr_audit_locked();

-- ===== الحراس =====
create function public.hr_employee_guard() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  new.updated_at := now();
  if tg_op = 'UPDATE' and not public.hr_is_manager() then
    if old.id = public.hr_my_employee() then raise exception 'ملفك الوظيفي يعدّله المدير'; end if;
    if old.app_user_id is distinct from new.app_user_id and old.app_user_id is not null then raise exception 'تغيير الحساب المرتبط للمدير'; end if;
  end if;
  if new.manager_id is not null and exists (
    with recursive up(id) as (select new.manager_id union select e.manager_id from public.employees e join up on e.id = up.id where e.manager_id is not null)
    select 1 from up where id = new.id) then raise exception 'المدير المباشر المختار يتبع هذا الموظف نفسه'; end if;
  if tg_op = 'UPDATE' and new.status = 'ended' and old.status <> 'ended'
     and exists (select 1 from public.asset_assignments where employee_id = new.id and returned_on is null) then
    raise exception 'لا يمكن إنهاء الخدمة: على الموظف عهد لم تُسترجع';
  end if;
  return new;
end $$;
create trigger hr_employee_guard before insert or update on public.employees for each row execute function public.hr_employee_guard();

create function public.hr_terms_guard() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.employee_id = public.hr_my_employee() and not public.hr_is_manager()
     and (tg_op = 'UPDATE' or exists (select 1 from public.employment_terms where employee_id = new.employee_id)) then
    raise exception 'عقدك يعدّله المدير';
  end if;
  return new;
end $$;
create trigger hr_terms_guard before insert or update on public.employment_terms for each row execute function public.hr_terms_guard();

create function public.hr_salary_guard() returns trigger language plpgsql security definer set search_path = '' as $$
declare own boolean := coalesce(new.employee_id = public.hr_my_employee(), false);
  boss boolean := exists (select 1 from public.employees e join public.app_users u on u.id = e.app_user_id where e.id = new.employee_id and u.role = 'manager');
begin
  if tg_op = 'INSERT' then
    -- قاعدة الشخصين: راتب المدير يدخله المدير ويعتمده مسؤول الموارد البشرية
    if boss and not public.hr_is_manager() then raise exception 'راتب المدير يدخله المدير بنفسه، ثم تعتمده أنت'; end if;
    new.created_by := public.hr_me(); new.decided_by := null; new.decided_at := null; new.status := 'pending';
    if public.hr_is_manager() and not own then new.status := 'approved'; new.decided_by := public.hr_me(); new.decided_at := now(); end if;
    return new;
  end if;
  if old.status <> 'pending' then raise exception 'قرار الراتب نهائي. أضف بنداً جديداً بتاريخ سريان جديد'; end if;
  if own then raise exception 'لا يعتمد أحد راتبه بنفسه'; end if;
  if not boss and not public.hr_is_manager() then raise exception 'اعتماد الراتب للمدير'; end if;
  if new.status not in ('approved','rejected') then raise exception 'القرار: اعتماد أو رفض'; end if;
  if (new.employee_id, new.kind, new.label, new.amount, new.effective_from) is distinct from (old.employee_id, old.kind, old.label, old.amount, old.effective_from) then
    raise exception 'لا يتغير المبلغ أثناء الاعتماد'; end if;
  new.created_by := old.created_by; new.decided_by := public.hr_me(); new.decided_at := now();
  return new;
end $$;
create trigger hr_salary_guard before insert or update on public.salary_components for each row execute function public.hr_salary_guard();

create function public.hr_document_guard() returns trigger language plpgsql security definer set search_path = '' as $$
declare own boolean := coalesce(new.employee_id = public.hr_my_employee(), false);
begin
  if tg_op = 'INSERT' then
    new.uploaded_by := public.hr_me(); new.reviewed_by := null; new.reviewed_at := null; new.review_note := null; new.status := 'pending';
    if public.hr_is_admin() and not own then new.status := 'current'; new.reviewed_by := public.hr_me(); new.reviewed_at := now(); end if;
  elsif pg_trigger_depth() > 1 and old.status = 'current' and new.status = 'superseded' then return new;
  else
    if old.status <> 'pending' then raise exception 'هذه النسخة روجعت من قبل. ارفع نسخة جديدة'; end if;
    if own then raise exception 'لا يعتمد أحد وثيقته بنفسه'; end if;
    if new.status not in ('current','rejected') then raise exception 'القرار: اعتماد أو رفض'; end if;
    if new.status = 'rejected' and coalesce(btrim(new.review_note), '') = '' then raise exception 'اكتب سبب الرفض'; end if;
    if (new.employee_id, new.type_id, new.file_path) is distinct from (old.employee_id, old.type_id, old.file_path) then raise exception 'لا يتغير الملف أثناء المراجعة'; end if;
    new.uploaded_by := old.uploaded_by; new.reviewed_by := public.hr_me(); new.reviewed_at := now();
  end if;
  if new.file_path is not null and split_part(new.file_path, '/', 1) <> new.employee_id::text then raise exception 'مسار الملف لا يخص هذا الموظف'; end if;
  if new.status = 'current' then
    if new.expiry_date is null and (select has_expiry from public.document_types where id = new.type_id) then raise exception 'أدخل تاريخ الانتهاء'; end if;
    update public.employee_documents set status = 'superseded' where employee_id = new.employee_id and type_id = new.type_id and status = 'current' and id <> new.id;
  end if;
  return new;
end $$;
create trigger hr_document_guard before insert or update on public.employee_documents for each row execute function public.hr_document_guard();

create function public.hr_asset_guard() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then new.status := 'available'; return new; end if;
  if new.status is distinct from old.status and coalesce(current_setting('hr.asset_flow', true), '') <> 'on' then
    if old.status = 'assigned' or new.status = 'assigned' then raise exception 'تتغير حالة العهدة المسلَّمة بالتسليم والإعادة فقط'; end if;
    if new.status in ('lost','retired') and not public.hr_is_manager() then raise exception 'الفقد والاستبعاد يعتمدهما المدير'; end if;
  end if;
  return new;
end $$;
create trigger hr_asset_guard before insert or update on public.hr_assets for each row execute function public.hr_asset_guard();

-- ===== العمليات المركبة =====
create function public.hr_assign_asset(p_asset uuid, p_employee uuid, p_condition text, p_photo text default null, p_on date default null) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid; s text;
begin
  if not public.hr_is_admin() then raise exception 'لا تملك صلاحية تسليم العهد' using errcode = '42501'; end if;
  if coalesce(btrim(p_condition), '') = '' then raise exception 'اكتب حالة العهدة عند التسليم'; end if;
  select status into s from public.hr_assets where id = p_asset for update;
  if s is distinct from 'available' then raise exception 'العهدة غير متاحة للتسليم'; end if;
  if not exists (select 1 from public.employees where id = p_employee and status <> 'ended') then raise exception 'الموظف غير موجود أو انتهت خدمته'; end if;
  if p_photo is not null and split_part(p_photo, '/', 1) <> p_employee::text then raise exception 'مسار الصورة لا يخص هذا الموظف'; end if;
  insert into public.asset_assignments(asset_id, employee_id, handed_on, condition_out, photo_out, handed_by)
  values (p_asset, p_employee, coalesce(p_on, public.hr_today()), p_condition, p_photo, public.hr_me()) returning id into v;
  perform set_config('hr.asset_flow', 'on', true);
  update public.hr_assets set status = 'assigned' where id = p_asset;
  perform set_config('hr.asset_flow', '', true);
  return v;
end $$;
create function public.hr_return_asset(p_assignment uuid, p_condition text, p_damage text default null, p_photo text default null, p_to text default 'available') returns void
language plpgsql security definer set search_path = '' as $$
declare a public.asset_assignments;
begin
  if not public.hr_is_admin() then raise exception 'لا تملك صلاحية استلام العهد' using errcode = '42501'; end if;
  select * into a from public.asset_assignments where id = p_assignment for update;
  if a.id is null or a.returned_on is not null then raise exception 'هذه العهدة ليست بحوزة موظف'; end if;
  if a.employee_id = public.hr_my_employee() then raise exception 'لا يستلم أحد عهدته من نفسه'; end if;
  if coalesce(btrim(p_condition), '') = '' then raise exception 'اكتب حالة العهدة عند الإعادة'; end if;
  if p_to not in ('available','maintenance','lost') then raise exception 'حالة غير معروفة'; end if;
  if p_to = 'lost' and not public.hr_is_manager() then raise exception 'الفقد يعتمده المدير'; end if;
  if p_photo is not null and split_part(p_photo, '/', 1) <> a.employee_id::text then raise exception 'مسار الصورة لا يخص هذا الموظف'; end if;
  update public.asset_assignments set returned_on = greatest(public.hr_today(), handed_on), condition_in = p_condition, damage_note = nullif(btrim(p_damage), ''), photo_in = p_photo, received_by = public.hr_me() where id = a.id;
  perform set_config('hr.asset_flow', 'on', true);
  update public.hr_assets set status = p_to where id = a.asset_id;
  perform set_config('hr.asset_flow', '', true);
end $$;
create function public.hr_confirm_asset(p_assignment uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  update public.asset_assignments set confirmed_at = now() where id = p_assignment and employee_id = public.hr_my_employee() and confirmed_at is null and returned_on is null;
  if not found then raise exception 'لا توجد عهدة تنتظر تأكيدك'; end if;
end $$;
-- المشرف يرى صلاحية وثائق فريقه فقط، دون رقم أو ملف
create function public.hr_team_documents() returns table (employee_id uuid, type_name text, expiry_date date) language sql stable security definer set search_path = '' as
$$ select d.employee_id, t.name, d.expiry_date from public.employee_documents d join public.document_types t on t.id = d.type_id where d.status = 'current' and public.hr_leads(d.employee_id) $$;
create function public.hr_cash_custodies() returns table (id uuid, employee_name text, employee_id uuid, advance_date date, advance numeric, settled numeric, approved boolean) language sql stable security definer set search_path = '' as
$$ select c.id, c.employee_name, c.hr_employee_id, c.advance_date, c.advance_amount,
     coalesce((select sum(s.amount_kwd) from public.custody_settlements s where s.custody_id = c.id and s.status = 'approved'), 0),
     coalesce((select t.status = 'approved' from public.treasury_entries t where t.id = c.treasury_entry_id), false)
   from public.custodies c where c.status = 'open' and (public.hr_is_manager() or public.hr_is_accountant() or c.hr_employee_id = public.hr_my_employee()
     or (public.hr_is_admin() and c.hr_employee_id is not null)) $$;
create function public.hr_link_custody(p_custody uuid, p_employee uuid) returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.hr_is_manager() then raise exception 'ربط العهدة النقدية للمدير' using errcode = '42501'; end if;
  update public.custodies set hr_employee_id = p_employee where id = p_custody;
  if not found then raise exception 'العهدة غير موجودة'; end if;
  insert into public.hr_audit_log(actor, table_name, row_id, employee_id, action, changes) values (public.hr_me(), 'custodies', p_custody::text, p_employee, 'update', jsonb_build_object('hr_employee_id', p_employee));
end $$;
create function public.hr_whoami() returns jsonb language sql stable security definer set search_path = '' as
$$ select jsonb_build_object('id', a.id, 'name', a.full_name, 'role', a.role, 'must_change', a.must_change_password,
     'manager', public.hr_is_manager(), 'admin', public.hr_is_admin(), 'accountant', public.hr_is_accountant(), 'employee_id', public.hr_my_employee(),
     'leads', exists (select 1 from public.employees where manager_id = public.hr_my_employee()))
   from public.app_users a where a.id = public.hr_me() $$;
-- حفظ ملف الموظف دفعة واحدة. تعمل بصلاحية المستدعي، فتحكمها سياسات الجداول
create function public.hr_save_employee(p_id uuid, e jsonb, p jsonb, t jsonb default null) returns uuid language plpgsql security invoker set search_path = '' as $$
declare x public.employees := jsonb_populate_record(null::public.employees, e); y public.employee_private := jsonb_populate_record(null::public.employee_private, p);
  z public.employment_terms; v uuid := coalesce(p_id, gen_random_uuid());
begin
  if p_id is null then
    insert into public.employees (id, full_name_ar, full_name_en, phone, photo_path, app_user_id, agent_id, department_id, job_title_id, branch, manager_id, hire_date, start_date, work_mode, status, ended_on)
    values (v, x.full_name_ar, x.full_name_en, x.phone, x.photo_path, x.app_user_id, x.agent_id, x.department_id, x.job_title_id, x.branch, x.manager_id, x.hire_date, x.start_date, coalesce(x.work_mode, 'fixed'), coalesce(x.status, 'active'), x.ended_on);
  else
    update public.employees set (full_name_ar, full_name_en, phone, photo_path, app_user_id, agent_id, department_id, job_title_id, branch, manager_id, hire_date, start_date, work_mode, status, ended_on)
      = (x.full_name_ar, x.full_name_en, x.phone, x.photo_path, x.app_user_id, x.agent_id, x.department_id, x.job_title_id, x.branch, x.manager_id, x.hire_date, x.start_date, x.work_mode, x.status, x.ended_on) where id = v;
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
-- أسماء الحسابات للربط ولعرض منفّذ العملية، دون رقم مدني أو بريد
create function public.hr_users() returns table (id uuid, full_name text, role text, agent_id uuid) language sql stable security definer set search_path = '' as
$$ select id, full_name, role, agent_id from public.app_users where public.hr_is_admin() $$;

-- ===== RLS =====
do $$ declare t text; begin
  foreach t in array array['hr_access','hr_departments','hr_job_titles','employees','employee_private','employment_terms','salary_components','hr_settings','document_types','employee_documents','hr_assets','asset_assignments','hr_audit_log'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
    if t <> 'hr_audit_log' and t <> 'asset_assignments' then execute format('grant insert, update on public.%I to authenticated', t); end if;
    if t not in ('hr_audit_log') then execute format('create trigger hr_audit after insert or update on public.%I for each row execute function public.hr_audit()', t); end if;
  end loop;
end $$;
create policy r on public.hr_access for select to authenticated using ((select public.hr_is_admin()) or app_user_id = (select public.hr_me()));
create policy i on public.hr_access for insert to authenticated with check ((select public.hr_is_manager()));
create policy u on public.hr_access for update to authenticated using ((select public.hr_is_manager())) with check ((select public.hr_is_manager()));

create policy r on public.hr_departments for select to authenticated using ((select public.hr_me()) is not null);
create policy r on public.hr_job_titles for select to authenticated using ((select public.hr_me()) is not null);
create policy r on public.document_types for select to authenticated using ((select public.hr_me()) is not null);
create policy r on public.hr_settings for select to authenticated using ((select public.hr_is_admin()));
create policy i on public.hr_departments for insert to authenticated with check ((select public.hr_is_admin()));
create policy u on public.hr_departments for update to authenticated using ((select public.hr_is_admin())) with check ((select public.hr_is_admin()));
create policy i on public.hr_job_titles for insert to authenticated with check ((select public.hr_is_admin()));
create policy u on public.hr_job_titles for update to authenticated using ((select public.hr_is_admin())) with check ((select public.hr_is_admin()));
create policy i on public.document_types for insert to authenticated with check ((select public.hr_is_admin()));
create policy u on public.document_types for update to authenticated using ((select public.hr_is_admin())) with check ((select public.hr_is_admin()));
create policy u on public.hr_settings for update to authenticated using ((select public.hr_is_manager())) with check ((select public.hr_is_manager()));

create policy r on public.employees for select to authenticated using ((select public.hr_is_admin()) or (select public.hr_is_accountant()) or id = (select public.hr_my_employee()) or manager_id = (select public.hr_my_employee()));
create policy i on public.employees for insert to authenticated with check ((select public.hr_is_admin()));
create policy u on public.employees for update to authenticated using ((select public.hr_is_admin())) with check ((select public.hr_is_admin()));
create policy r on public.employee_private for select to authenticated using ((select public.hr_is_admin()) or employee_id = (select public.hr_my_employee()));
create policy i on public.employee_private for insert to authenticated with check ((select public.hr_is_admin()));
create policy u on public.employee_private for update to authenticated using ((select public.hr_is_admin())) with check ((select public.hr_is_admin()));
create policy r on public.employment_terms for select to authenticated using ((select public.hr_is_admin()) or employee_id = (select public.hr_my_employee()));
create policy i on public.employment_terms for insert to authenticated with check ((select public.hr_is_admin()));
create policy u on public.employment_terms for update to authenticated using ((select public.hr_is_admin())) with check ((select public.hr_is_admin()));
create policy r on public.salary_components for select to authenticated using ((select public.hr_is_admin()) or (status = 'approved' and ((select public.hr_is_accountant()) or employee_id = (select public.hr_my_employee()))));
create policy i on public.salary_components for insert to authenticated with check ((select public.hr_is_admin()));
create policy u on public.salary_components for update to authenticated using ((select public.hr_is_admin())) with check ((select public.hr_is_admin()));
create policy r on public.employee_documents for select to authenticated using ((select public.hr_is_admin()) or employee_id = (select public.hr_my_employee()));
create policy i on public.employee_documents for insert to authenticated with check ((select public.hr_is_admin()) or employee_id = (select public.hr_my_employee()));
create policy u on public.employee_documents for update to authenticated using ((select public.hr_is_admin())) with check ((select public.hr_is_admin()));
create policy r on public.asset_assignments for select to authenticated using ((select public.hr_is_admin()) or (select public.hr_is_accountant()) or employee_id = (select public.hr_my_employee()) or public.hr_leads(employee_id));
create policy r on public.hr_assets for select to authenticated using ((select public.hr_is_admin()) or (select public.hr_is_accountant()) or exists (select 1 from public.asset_assignments a where a.asset_id = hr_assets.id));
create policy i on public.hr_assets for insert to authenticated with check ((select public.hr_is_admin()));
create policy u on public.hr_assets for update to authenticated using ((select public.hr_is_admin())) with check ((select public.hr_is_admin()));
create policy r on public.hr_audit_log for select to authenticated using ((select public.hr_is_manager()) or ((select public.hr_is_admin()) and table_name <> 'hr_access'));

-- الدوال: للمسجلين فقط
do $$ declare f text; begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'hr\_%' loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;

-- ===== الملفات =====
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('hr-files', 'hr-files', false, 10485760, array['image/jpeg','image/png','image/webp','application/pdf']) on conflict (id) do nothing;
create policy hr_files_select on storage.objects for select to authenticated using (bucket_id = 'hr-files' and ((select public.hr_is_admin()) or (storage.foldername(name))[1] = (select public.hr_my_employee())::text));
create policy hr_files_insert on storage.objects for insert to authenticated with check (bucket_id = 'hr-files' and ((select public.hr_is_admin()) or (storage.foldername(name))[1] = (select public.hr_my_employee())::text));

-- ===== بيانات أساسية (لا أسماء ولا رواتب) =====
insert into public.document_types (name, has_expiry, required, sort) values
 ('البطاقة المدنية', true, true, 1), ('جواز السفر', true, true, 2), ('الإقامة', true, false, 3), ('إذن العمل', true, true, 4),
 ('رخصة القيادة', true, false, 5), ('دفتر المركبة', true, false, 6), ('عقد العمل', false, true, 7), ('شهادة', false, false, 8), ('مرفق آخر', false, false, 9);
insert into public.hr_departments (name) values ('الإدارة'), ('المناديب'), ('الكول سنتر'), ('المحاسبة'), ('المخزن'), ('الموارد البشرية');
insert into public.hr_job_titles (name) values ('مدير عام'), ('مشرف'), ('مندوب'), ('موظف كول سنتر'), ('محاسب'), ('أمين مخزن'), ('سائق'), ('عامل'), ('مسؤول موارد بشرية');
insert into public.hr_settings (key, label, value, unit, source, verified_on) values
 ('doc_alert_days', 'مواعيد تنبيه الوثائق قبل انتهائها', '90,60,30,15,7', 'يوم', 'سياسة داخلية', null),
 ('contract_alert_days', 'التنبيه قبل انتهاء العقد', '90', 'يوم', 'سياسة داخلية', null),
 ('probation_alert_days', 'التنبيه قبل انتهاء التجربة', '21', 'يوم', 'سياسة داخلية', null),
 ('probation_max_days', 'الحد الأعلى لفترة التجربة', '100', 'يوم عمل', 'قانون العمل 6/2010، المادة 32، الهيئة العامة للقوى العاملة', '2026-12-28');
commit;
