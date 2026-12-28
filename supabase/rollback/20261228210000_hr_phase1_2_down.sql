-- تراجع عن المرحلتين 1 و2. يحذف جداول الموارد البشرية وما فيها؛ صدّر بياناتها أولاً إن أُدخلت.
-- الحاوية hr-files لا تُحذف بـSQL (Supabase يمنع ذلك)؛ تُحذف من واجهة التخزين بعد إفراغها، وبقاؤها بلا سياسات يعني أنها مغلقة.
begin;
set local lock_timeout = '5s';
drop policy if exists hr_files_select on storage.objects;
drop policy if exists hr_files_insert on storage.objects;
alter table public.custodies drop column if exists hr_employee_id;
drop table if exists public.hr_audit_log, public.asset_assignments, public.hr_assets, public.employee_documents, public.document_types,
  public.hr_settings, public.salary_components, public.employment_terms, public.employee_private, public.employees,
  public.hr_job_titles, public.hr_departments, public.hr_access cascade;
do $$ declare f text; begin
  for f in select p.oid::regprocedure::text from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'hr\_%' loop
    execute format('drop function %s', f);
  end loop;
end $$;
commit;
