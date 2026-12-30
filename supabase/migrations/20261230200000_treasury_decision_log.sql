-- سجل اعتماد قيود الخزينة (ملاحظة المراجعة ن8): من اعتمد القيد أو رفضه أو حذفه، ومتى، ولماذا.
-- يُكتب في سجل التدقيق القائم، وهو لا يُعدَّل ولا يُحذف. لا يغيّر جدولاً ولا بيانات قائمة.
create function public.treasury_audit() returns trigger language plpgsql security definer set search_path = '' as $$
declare why text := nullif(btrim(coalesce(current_setting('lebas.reason', true), '')), '');
begin
  if tg_op = 'UPDATE' and new.status is not distinct from old.status then return null; end if;
  insert into public.hr_audit_log(actor, table_name, row_id, employee_id, action, changes)
  values (public.hr_me(), 'treasury_entries', old.id::text, null, lower(tg_op),
          jsonb_strip_nulls(jsonb_build_object('from', old.status, 'to', case when tg_op = 'UPDATE' then new.status end, 'kind', old.entry_type,
                                               'amount', old.amount_kwd, 'day', old.entry_date, 'note', old.description, 'reason', why)));
  return null;
end $$;
revoke all on function public.treasury_audit() from public, anon, authenticated;
create trigger treasury_audit after update of status or delete on public.treasury_entries for each row execute function public.treasury_audit();

-- الرفض بسببه. النسخة القديمة بثلاثة معطيات تبقى كما هي لمن لم يحدّث صفحته
create function public.hr_payroll_entry_decide(p_kind text, p_id uuid, p_ok boolean, p_reason text) returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_ok is false and length(btrim(coalesce(p_reason, ''))) < 3 then raise exception 'اكتب سبب الرفض'; end if;
  perform set_config('lebas.reason', left(btrim(coalesce(p_reason, '')), 300), true);
  perform public.hr_payroll_entry_decide(p_kind, p_id, p_ok);
  perform set_config('lebas.reason', '', true);
end $$;
revoke all on function public.hr_payroll_entry_decide(text, uuid, boolean, text) from public, anon;
grant execute on function public.hr_payroll_entry_decide(text, uuid, boolean, text) to authenticated;
