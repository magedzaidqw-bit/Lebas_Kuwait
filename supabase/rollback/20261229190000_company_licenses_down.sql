-- تراجع عن 20261229190000_company_licenses. يحذف سجلات تراخيص الشركة، فلا يُشغَّل إلا بموافقة ماجد.
-- الملفات المرفوعة تبقى في حاوية company-files دون وصول إليها.
begin;
drop policy company_files_select on storage.objects; drop policy company_files_insert on storage.objects;
drop function public.hr_expiring();
drop table public.company_document_files; drop table public.company_documents;
drop function public.hr_company_file_guard();
delete from public.hr_settings where key = 'company_doc_alert_days';
commit;
