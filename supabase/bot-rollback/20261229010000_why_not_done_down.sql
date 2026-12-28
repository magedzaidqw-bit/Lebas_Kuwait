-- تراجع عن 20261229010000_why_not_done على مشروع البوت. يحذف نتائج الاتصال بمن لم يكملوا، فلا يُشغَّل إلا بموافقة ماجد.
-- حالات الطلبات وأسبابها تبقى، وعمود الملاحظة يبقى بلا استعمال. تُعاد معه نسخة cc-requests السابقة.
begin;
drop function public.cc_leads(date,date,text,boolean,int); drop function public.cc_lead_save(text,timestamptz,text,text,uuid,text,text);
create or replace function public.cc_days(p_from date) returns jsonb language sql stable set search_path = '' as $$
with w as materialized (select * from public.cc_work),
g as (select w.arrived, coalesce(g.name_ar, 'غير محددة') as name, count(*) as n from w left join public.governorates g on g.id = w.governorate_id where w.arrived >= p_from group by 1, 2),
a as (select arrived, count(*) as n, count(distinct coalesce(phone, '#' || id)) as customers from w where arrived >= p_from group by 1),
moved as (select l.from_day as d, count(distinct l.request_id) as n from public.cc_followup_log l join w on w.id = l.request_id where l.to_status = 'مؤجل' and l.from_day <> w.due_day group by 1),
k as (select due_day as d, count(*) as due, count(*) filter (where state = 'تم التنفيذ') as done, count(*) filter (where state = 'ملغي من العميل') as cancelled,
  count(*) filter (where state = 'مرفوض من المندوب') as rejected, count(*) filter (where state in ('لم يُحسم','مؤجل')) as open,
  count(*) filter (where postpone_count > 0) as carried, count(*) filter (where state = 'تم التنفيذ' and mode = 'day') as bulk
  from w where due_day between start and today group by 1),
rs as (select due_day as d, jsonb_object_agg(reason, n) as reasons from (select due_day, reason, count(*) as n from w where state = 'مرفوض من المندوب' and due_day >= start group by 1, 2) q group by 1)
select jsonb_build_object('now', now(), 'today', public.cc_today(), 'start', public.cc_start(),
 'tracking', exists (select 1 from public.cc_followup_log),
 'settings', (select jsonb_build_object('day_end', to_char(day_end, 'HH24:MI'), 'off_days', off_days) from public.cc_settings order by effective_from desc limit 1),
 'governorates', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name_ar', name_ar) order by id), '[]') from public.governorates),
 'agents', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name), '[]') from public.agents),
 'upcoming', (select count(*) from w where due_day > today and state in ('مؤجل','لم يُحسم')),
 'overdue', (select count(*) from w where due_day < today and state = 'لم يُحسم'),
 'days', (select coalesce(jsonb_agg(jsonb_build_object('d', a.arrived, 'n', a.n, 'customers', a.customers, 'gov', (select jsonb_object_agg(g.name, g.n) from g where g.arrived = a.arrived)) order by a.arrived), '[]') from a),
 'work', (select coalesce(jsonb_agg(jsonb_build_object('d', d, 'due', coalesce(k.due, 0), 'done', coalesce(k.done, 0), 'cancelled', coalesce(k.cancelled, 0), 'rejected', coalesce(k.rejected, 0), 'open', coalesce(k.open, 0),
    'carried', coalesce(k.carried, 0), 'bulk', coalesce(k.bulk, 0), 'postponed', coalesce(moved.n, 0), 'reasons', coalesce(rs.reasons, '{}')) order by d), '[]')
   from k full join moved using (d) left join rs using (d) where d >= public.cc_start())) $$;
create or replace function public.cc_list(p_q text, p_gov bigint, p_agent bigint, p_state text, p_from date, p_to date, p_page int) returns jsonb language sql stable set search_path = '' as $$
with m as materialized (select w.* from public.cc_work w where (coalesce(p_q, '') = '' or strpos(lower(coalesce(w.reference, '')), lower(p_q)) > 0 or strpos(coalesce(w.phone, ''), p_q) > 0)
   and (p_gov is null or w.governorate_id = p_gov) and (p_agent is null or w.assigned_agent_id = p_agent) and (coalesce(p_state, '') = '' or w.state = p_state)
   and (p_from is null or w.due_day >= p_from) and (p_to is null or w.due_day <= p_to)),
pg as (select * from m order by id desc limit 50 offset (greatest(p_page, 1) - 1) * 50)
select jsonb_build_object('total', (select count(*) from m), 'page', p_page, 'pageSize', 50, 'rows', coalesce((select jsonb_agg(jsonb_build_object(
  'id', pg.id, 'reference', pg.reference, 'phone', pg.phone, 'address', pg.address, 'pickup_time', pg.pickup_time, 'created_at', pg.created_at, 'status', pg.state, 'due_day', pg.due_day, 'arrived', pg.arrived,
  'reason', pg.reason, 'postpone_count', pg.postpone_count, 'mode', pg.mode, 'changed_by', pg.changed_by, 'changed_at', pg.changed_at,
  'agents', case when a.id is not null then jsonb_build_object('name', a.name, 'phone', a.phone) end, 'governorates', case when g.id is not null then jsonb_build_object('name_ar', g.name_ar) end) order by pg.id desc)
  from pg left join public.agents a on a.id = pg.assigned_agent_id left join public.governorates g on g.id = pg.governorate_id), '[]')) $$;
create or replace function public.cc_history(p_id bigint) returns jsonb language sql stable set search_path = '' as $$
 select coalesce(jsonb_agg(jsonb_build_object('at', at, 'by', by_name, 'status', to_status, 'reason', reason, 'to_day', to_day, 'mode', mode) order by id desc), '[]') from public.cc_followup_log where request_id = p_id $$;
drop function public.cc_set_status(bigint[],date,bigint,bigint,text,text,date,uuid,text,text,text);
create or replace function public.cc_set_status(p_ids bigint[], p_day date, p_agent bigint, p_max_id bigint, p_status text, p_reason text, p_to date, p_by_id uuid, p_by text, p_role text) returns jsonb language plpgsql set search_path = '' as $$
declare v_today date := public.cc_today(); v_batch uuid := gen_random_uuid(); v_mode text; n int;
begin
  perform pg_advisory_xact_lock(hashtext('cc_followup'));
  if p_status not in ('جديد','تم التنفيذ','ملغي من العميل','مرفوض من المندوب','مؤجل') or p_status is null then raise exception 'حالة غير معروفة'; end if;
  if p_status = 'مرفوض من المندوب' and coalesce(btrim(p_reason), '') = '' then raise exception 'اختر سبب الرفض'; end if;
  if p_status = 'مؤجل' and (p_to is null or p_to <= v_today or p_to > v_today + 90) then raise exception 'اختر موعداً بعد اليوم وخلال 90 يوماً'; end if;
  if p_day is not null then
    if p_ids is not null or p_status <> 'تم التنفيذ' or p_max_id is null then raise exception 'حسم اليوم للمنفّذ فقط'; end if;
    if p_day > v_today or p_day < public.cc_start() then raise exception 'لا يمكن حسم هذا اليوم دفعة واحدة'; end if;
    v_mode := 'day';
    select array_agg(id) into p_ids from public.cc_work where due_day = p_day and state = 'لم يُحسم' and id <= p_max_id and (p_agent is null or assigned_agent_id = p_agent);
  else
    if coalesce(cardinality(p_ids), 0) not between 1 and 200 then raise exception 'حدد من طلب إلى 200 طلب'; end if;
    v_mode := case when cardinality(p_ids) > 1 then 'selected' else 'single' end;
  end if;
  if p_ids is null then return jsonb_build_object('changed', 0); end if;
  create temp table _cc on commit drop as select w.id, w.reference, w.status, w.due_day, w.postponed_to, w.postpone_count from public.cc_work w
    where w.id = any(p_ids) and (w.status <> p_status or (p_status = 'مؤجل' and w.postponed_to <> p_to) or (p_status = 'مرفوض من المندوب' and w.reason is distinct from btrim(p_reason)));
  insert into public.cc_followup as f (request_id, status, reason, postponed_to, postpone_count, mode, changed_by, changed_at)
  select id, p_status, case when p_status = 'مرفوض من المندوب' then btrim(p_reason) end,
    case when p_status = 'مؤجل' then p_to when p_status = 'جديد' then case when status = 'مؤجل' then null else postponed_to end else least(postponed_to, v_today) end,
    postpone_count + case when p_status = 'مؤجل' then 1 when p_status = 'جديد' and status = 'مؤجل' then -1 else 0 end, v_mode, p_by, now() from _cc
  on conflict (request_id) do update set status = excluded.status, reason = excluded.reason, postponed_to = excluded.postponed_to, postpone_count = greatest(excluded.postpone_count, 0), mode = excluded.mode, changed_by = excluded.changed_by, changed_at = excluded.changed_at;
  insert into public.cc_followup_log (request_id, reference, from_status, to_status, from_day, to_day, reason, mode, batch, by_id, by_name, by_role)
  select c.id, c.reference, c.status, p_status, c.due_day, coalesce(f.postponed_to, c.due_day), f.reason, v_mode, v_batch, p_by_id, p_by, p_role from _cc c join public.cc_followup f on f.request_id = c.id;
  get diagnostics n = row_count; drop table _cc;
  return jsonb_build_object('changed', n);
end $$;
drop view public.cc_lead; drop table public.cc_lead_log;
revoke all on function public.cc_set_status(bigint[],date,bigint,bigint,text,text,date,uuid,text,text) from public, anon, authenticated;
grant execute on function public.cc_set_status(bigint[],date,bigint,bigint,text,text,date,uuid,text,text) to service_role;
commit;
