-- ملف العمل: على الشركة أم على شركة أخرى. إذن العمل لا يُطلب إلا ممن ملفه على شركة أخرى (ماجد، 29 ديسمبر 2026).
-- إضافة فقط: لا يتغير موظف ولا وثيقة.
begin;
set local lock_timeout = '5s';
alter table public.employees add column work_file text not null default 'company' check (work_file in ('company','external'));
alter table public.document_types add column external_only boolean not null default false;
update public.document_types set external_only = true where name = 'إذن العمل';
create or replace function public.hr_save_employee(p_id uuid, e jsonb, p jsonb, t jsonb default null) returns uuid language plpgsql security invoker set search_path = '' as $$
declare x public.employees := jsonb_populate_record(null::public.employees, e); y public.employee_private := jsonb_populate_record(null::public.employee_private, p);
  z public.employment_terms; v uuid := coalesce(p_id, gen_random_uuid());
begin
  if p_id is null then
    insert into public.employees (id, full_name_ar, full_name_en, phone, photo_path, app_user_id, agent_id, department_id, job_title_id, branch, manager_id, hire_date, start_date, work_mode, status, ended_on, work_file, attendance_by)
    values (v, x.full_name_ar, x.full_name_en, x.phone, x.photo_path, x.app_user_id, x.agent_id, x.department_id, x.job_title_id, x.branch, x.manager_id, x.hire_date, x.start_date, coalesce(x.work_mode, 'fixed'), coalesce(x.status, 'active'), x.ended_on, coalesce(x.work_file, 'company'),
      coalesce(x.attendance_by, case when x.agent_id is not null or exists (select 1 from public.hr_job_titles where id = x.job_title_id and name = 'مندوب') then 'call_center' else 'self' end));
  else
    update public.employees set (full_name_ar, full_name_en, phone, photo_path, app_user_id, agent_id, department_id, job_title_id, branch, manager_id, hire_date, start_date, work_mode, status, ended_on, work_file, attendance_by)
      = (x.full_name_ar, x.full_name_en, x.phone, x.photo_path, x.app_user_id, x.agent_id, x.department_id, x.job_title_id, x.branch, x.manager_id, x.hire_date, x.start_date, x.work_mode, x.status, x.ended_on, coalesce(x.work_file, employees.work_file), coalesce(x.attendance_by, employees.attendance_by)) where id = v;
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
commit;
