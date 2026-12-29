-- تراجع عن المرحلة 4. يحذف سجلات السلف والمسيرات والحسابات البنكية، فلا يُشغَّل إلا بموافقة ماجد وبعد نسخة احتياطية.
-- قيود الخزينة التي أنشأتها تبقى كما هي.
begin;
do $$ declare f text; begin
  drop function public.hr_draft_slip(uuid);
  drop table public.payroll_lines, public.payroll_slips, public.payroll_runs, public.hr_advance_repayments, public.hr_advances, public.hr_bank_accounts;
  drop trigger hr_pay_setting_guard on public.hr_settings;
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'hr\_payroll\_%' or p.proname like 'hr\_advance%' or p.proname in ('hr_pay_setting_guard','hr_wage_on','hr_pay_days','hr_slip_total','hr_save_bank','hr_set_leave_pay','hr_run_final')) loop execute 'drop function ' || f; end loop;
end $$;
-- الدالة كما كانت قبل المرحلة 4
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
alter table public.hr_leave_types drop column pay_rule;
delete from public.hr_settings where key in ('ot_rate','ot_rest_rate','ot_holiday_rate','advance_cap','pay_day','spend_cap','break_minutes');
commit;
