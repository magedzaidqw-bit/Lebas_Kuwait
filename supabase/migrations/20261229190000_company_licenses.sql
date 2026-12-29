-- «الشؤون الإدارية والتراخيص»: قسم مستقل عن الموارد البشرية لوثائق الشركة نفسها (اعتماد الجمارك والمرور والرخصة والمستخرج) بتنبيه قبل الانتهاء. طلبها ماجد 29 ديسمبر 2026.
-- يراها المدير وحده. إضافة فقط، ولا يتغير جدول قائم.
begin;
set local lock_timeout = '5s';
create table public.company_documents (
  id uuid primary key default gen_random_uuid(), name text not null unique check (btrim(name) <> '' and length(name) <= 80),
  has_expiry boolean not null default true, active boolean not null default true, sort integer not null default 100,
  responsible_id uuid references public.employees(id), created_at timestamptz not null default now());
create table public.company_document_files (
  id uuid primary key default gen_random_uuid(), document_id uuid not null references public.company_documents(id),
  number text check (length(number) <= 60), issue_date date, expiry_date date, file_path text, notes text check (length(notes) <= 300),
  status text not null default 'current' check (status in ('current','superseded')),
  uploaded_by uuid references public.app_users(id), created_at timestamptz not null default now(),
  check (expiry_date is null or issue_date is null or expiry_date >= issue_date));
create unique index company_document_files_one_current on public.company_document_files (document_id) where status = 'current';
create index on public.company_document_files (document_id, created_at desc); create index on public.company_document_files (uploaded_by); create index on public.company_documents (responsible_id);

create function public.hr_company_file_guard() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if not public.hr_is_manager() then raise exception 'تراخيص الشركة للمدير فقط' using errcode = '42501'; end if;
  new.status := 'current'; new.uploaded_by := public.hr_me(); new.created_at := now();
  if new.expiry_date is null and (select has_expiry from public.company_documents where id = new.document_id) then raise exception 'أدخل تاريخ الانتهاء'; end if;
  perform 1 from public.company_documents where id = new.document_id for update;
  update public.company_document_files set status = 'superseded' where document_id = new.document_id and status = 'current';
  return new;
end $$;
create trigger hr_company_file_guard before insert on public.company_document_files for each row execute function public.hr_company_file_guard();

-- ما ينتهي قريباً أو انتهى، من أوراق الشركة ووثائق الموظفين، لعدّاد بوابة المدير
create function public.hr_expiring() returns table (kind text, name text, owner text, expiry_date date, days integer) language sql stable security definer set search_path = '' as $$
 select q.*, q.expiry - (now() at time zone 'Asia/Kuwait')::date from (
  select 'company' as k, c.name, r.full_name_ar, f.expiry_date as expiry from public.company_document_files f join public.company_documents c on c.id = f.document_id left join public.employees r on r.id = c.responsible_id where f.status = 'current' and c.active
  union all select 'employee', t.name, e.full_name_ar, d.expiry_date from public.employee_documents d join public.document_types t on t.id = d.type_id join public.employees e on e.id = d.employee_id where d.status = 'current' and e.status <> 'ended') q
 where public.hr_is_manager() and q.expiry <= (now() at time zone 'Asia/Kuwait')::date + case q.k when 'company' then (select max(x::int) from unnest(string_to_array(public.hr_setting('company_doc_alert_days'), ',')) x) else 30 end
 order by q.expiry $$;

do $$ declare t text; begin foreach t in array array['company_documents','company_document_files'] loop
  execute format('alter table public.%I enable row level security', t); execute format('revoke all on public.%I from anon, authenticated', t);
  execute format('grant select, insert on public.%I to authenticated', t);
  execute format('create policy r on public.%I for select to authenticated using ((select public.hr_is_manager()))', t);
  execute format('create policy i on public.%I for insert to authenticated with check ((select public.hr_is_manager()))', t);
  execute format('create trigger hr_audit after insert or update on public.%I for each row execute function public.hr_audit()', t);
end loop; end $$;
grant update (name, has_expiry, active, sort, responsible_id) on public.company_documents to authenticated;
create policy u on public.company_documents for update to authenticated using ((select public.hr_is_manager())) with check ((select public.hr_is_manager()));
-- ملفاتها في حاوية خاصة مستقلة عن ملفات الموظفين
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values ('company-files', 'company-files', false, 10485760, array['image/jpeg','image/png','image/webp','application/pdf']) on conflict (id) do nothing;
create policy company_files_select on storage.objects for select to authenticated using (bucket_id = 'company-files' and (select public.hr_is_manager()));
create policy company_files_insert on storage.objects for insert to authenticated with check (bucket_id = 'company-files' and (select public.hr_is_manager()));
revoke all on function public.hr_company_file_guard(), public.hr_expiring() from public, anon, authenticated;
grant execute on function public.hr_expiring() to authenticated;

insert into public.company_documents (name, sort) values ('رخصة الشركة', 1), ('مستخرج الشركة', 2), ('اعتماد الجمارك', 3), ('اعتماد المرور', 4);
insert into public.hr_settings (key, label, value, unit, source, verified_on) values ('company_doc_alert_days', 'مواعيد تنبيه تراخيص الشركة قبل انتهائها', '60,30', 'يوم', 'سياسة داخلية', null);
commit;
