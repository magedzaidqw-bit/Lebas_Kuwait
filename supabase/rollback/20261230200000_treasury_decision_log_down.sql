-- تراجع سجل اعتماد قيود الخزينة. ما كُتب في سجل التدقيق يبقى، فهو لا يُحذف.
drop trigger if exists treasury_audit on public.treasury_entries;
drop function if exists public.hr_payroll_entry_decide(text, uuid, boolean, text);
drop function if exists public.treasury_audit();
