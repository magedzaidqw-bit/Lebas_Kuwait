-- لماذا لم تُنفَّذ الطلبات، ومن راسل البوت ولم يكمل. تُطبَّق على مشروع البوت (Lebas-bot).
-- إضافة فقط: لا يتغير جدول requests ولا conversation_state، ولا يتأثر البوت، ولا تُرسل رسالة إلى أحد.
begin;
set local lock_timeout = '5s';
alter table public.cc_followup add column note text check (length(note) <= 300);
alter table public.cc_followup_log add column note text;
create or replace view public.cc_work with (security_invoker = true) as
select x.id, x.reference, x.phone, x.address, x.pickup_time, x.created_at, x.governorate_id, x.assigned_agent_id, x.arrived, x.due_day, x.status, x.reason, x.postponed_to, x.postpone_count, x.mode, x.changed_by, x.changed_at, x.today, x.start, case when x.status in ('تم التنفيذ','ملغي من العميل','مرفوض من المندوب') then x.status
    when x.status = 'مؤجل' and x.due_day > x.today then 'مؤجل'
    when x.due_day < x.start then 'قبل المتابعة' else 'لم يُحسم' end as state, x.note
from (select r.id, r.reference, r.phone, r.address, r.pickup_time, r.created_at, r.governorate_id, r.assigned_agent_id,
    (r.created_at at time zone 'Asia/Kuwait')::date as arrived, coalesce(f.postponed_to, public.cc_base_day(r.created_at)) as due_day,
    coalesce(f.status, 'جديد') as status, f.reason, f.postponed_to, coalesce(f.postpone_count, 0) as postpone_count, f.mode, f.changed_by, f.changed_at, f.note, c.today, c.start
  from public.requests r left join public.cc_followup f on f.request_id = r.id cross join (select public.cc_today() as today, public.cc_start() as start offset 0) c) x;

-- نتيجة التواصل مع من لم يكمل. سجل يُضاف إليه فقط، وآخر سطر هو المعتمد. إن راسل العميل البوت من جديد عاد بلا نتيجة
create table public.cc_lead_log (
  id bigint generated always as identity primary key, phone text not null, seen_at timestamptz not null,
  result text not null check (btrim(result) <> '' and length(result) <= 120), note text check (length(note) <= 300),
  by_id uuid, by_name text not null, by_role text not null, at timestamptz not null default now());
create index cc_lead_log_phone on public.cc_lead_log (phone, id desc);
-- البوت يحفظ لكل رقم آخر خطوة وصل إليها فقط. من له طلب خلال ثلاثة أيام قبلها أو بعدها لا يظهر، ومن راسل قبل أقل من نصف ساعة قد يكون ما زال يكتب
create view public.cc_lead with (security_invoker = true) as
select c.phone, c.updated_at as seen_at, (c.updated_at at time zone 'Asia/Kuwait')::date as day, c.step as stage,
  case when c.step in ('ask_governorate','ask_address','ask_details','ask_location','ask_time','confirm') then 'mid' when c.step in ('start','inquiry_wait') then 'inquiry' else 'menu' end as kind,
  c.data->>'governorate' as governorate, c.data->>'address' as address, l.result, l.note, l.by_name, l.at as result_at
from public.conversation_state c left join lateral (select * from public.cc_lead_log x where x.phone = c.phone and x.seen_at = c.updated_at order by x.id desc limit 1) l on true
where c.updated_at < now() - interval '30 minutes' and not exists (select 1 from public.requests r where r.phone = c.phone and r.created_at >= c.updated_at - interval '3 days');

create function public.cc_leads(p_from date, p_to date, p_kind text, p_open boolean, p_page int) returns jsonb language sql stable set search_path = '' as $$
with a as materialized (select * from public.cc_lead where (p_from is null or day >= p_from) and (p_to is null or day <= p_to)),
m as (select * from a where (coalesce(p_kind, '') = '' or kind = p_kind) and (not coalesce(p_open, false) or result is null)),
pg as (select * from m order by seen_at desc, phone limit 50 offset (greatest(p_page, 1) - 1) * 50)
select jsonb_build_object('total', (select count(*) from m), 'page', p_page, 'pageSize', 50,
 'counts', (select jsonb_build_object('mid', count(*) filter (where kind = 'mid'), 'inquiry', count(*) filter (where kind = 'inquiry'), 'menu', count(*) filter (where kind = 'menu')) from a),
 'rows', coalesce((select jsonb_agg(to_jsonb(pg) || jsonb_build_object('orders', (select count(*) from public.requests r where r.phone = pg.phone)) order by pg.seen_at desc, pg.phone) from pg), '[]')) $$;
create function public.cc_lead_save(p_phone text, p_seen timestamptz, p_result text, p_note text, p_by_id uuid, p_by text, p_role text) returns jsonb language plpgsql set search_path = '' as $$
begin
  if coalesce(btrim(p_result), '') = '' then raise exception 'اختر النتيجة'; end if;
  if not exists (select 1 from public.conversation_state where phone = p_phone and updated_at = p_seen) then raise exception 'راسل هذا العميل البوت من جديد. حدّث القائمة'; end if;
  insert into public.cc_lead_log (phone, seen_at, result, note, by_id, by_name, by_role) values (p_phone, p_seen, btrim(p_result), nullif(btrim(p_note), ''), p_by_id, p_by, p_role);
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.cc_days(p_from date) returns jsonb language sql stable set search_path = '' as $$
with w as materialized (select * from public.cc_work),
g as (select w.arrived, coalesce(g.name_ar, 'غير محددة') as name, count(*) as n from w left join public.governorates g on g.id = w.governorate_id where w.arrived >= p_from group by 1, 2),
a as (select arrived, count(*) as n, count(distinct coalesce(phone, '#' || id)) as customers from w where arrived >= p_from group by 1),
moved as (select l.from_day as d, count(distinct l.request_id) as n from public.cc_followup_log l join w on w.id = l.request_id where l.to_status = 'مؤجل' and l.from_day <> w.due_day group by 1),
k as (select due_day as d, count(*) as due, count(*) filter (where state = 'تم التنفيذ') as done, count(*) filter (where state = 'ملغي من العميل') as cancelled,
  count(*) filter (where state = 'مرفوض من المندوب') as rejected, count(*) filter (where state in ('لم يُحسم','مؤجل')) as open,
  count(*) filter (where postpone_count > 0) as carried, count(*) filter (where state = 'تم التنفيذ' and mode = 'day') as bulk
  from w where due_day between start and today group by 1),
-- أسباب ما لم يُنفَّذ. الملغي والمرفوض في يوم استحقاقه، والمؤجل في اليوم الذي أُجّل منه، فيطابق المجموع أعمدة الجدول
pp as (select distinct on (l.request_id, l.from_day) l.from_day as d, w.assigned_agent_id as a, coalesce(l.reason, 'بلا سبب مسجّل') as reason from public.cc_followup_log l join w on w.id = l.request_id
  where l.to_status = 'مؤجل' and l.from_day <> w.due_day order by l.request_id, l.from_day, l.id desc),
wy as (select due_day as d, state, coalesce(reason, 'بلا سبب مسجّل') as reason, count(*) as n from w where state in ('ملغي من العميل','مرفوض من المندوب') and due_day between start and today group by 1, 2, 3
  union all select d, 'مؤجل', reason, count(*) from pp group by 1, 3),
aw as (select d, a, sum(due) as due, sum(done) as done, sum(cancelled) as cancelled, sum(rejected) as rejected, sum(open) as open, sum(postponed) as postponed from (
  select due_day as d, assigned_agent_id as a, count(*) as due, count(*) filter (where state = 'تم التنفيذ') as done, count(*) filter (where state = 'ملغي من العميل') as cancelled, count(*) filter (where state = 'مرفوض من المندوب') as rejected,
    count(*) filter (where state in ('لم يُحسم','مؤجل')) as open, 0 as postponed from w where due_day between start and today group by 1, 2
  union all select d, a, 0, 0, 0, 0, 0, count(*) from pp group by 1, 2) q group by 1, 2),
ld as (select day as d, kind, stage, coalesce(result, '') as result, count(*) as n from public.cc_lead where day >= greatest(p_from, public.cc_today() - 90) group by 1, 2, 3, 4),
rs as (select due_day as d, jsonb_object_agg(reason, n) as reasons from (select due_day, reason, count(*) as n from w where state = 'مرفوض من المندوب' and due_day >= start group by 1, 2) q group by 1)
select jsonb_build_object('now', now(), 'today', public.cc_today(), 'start', public.cc_start(),
 'tracking', exists (select 1 from public.cc_followup_log),
 'settings', (select jsonb_build_object('day_end', to_char(day_end, 'HH24:MI'), 'off_days', off_days) from public.cc_settings order by effective_from desc limit 1),
 'governorates', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name_ar', name_ar) order by id), '[]') from public.governorates),
 'agents', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name), '[]') from public.agents),
 'upcoming', (select count(*) from w where due_day > today and state in ('مؤجل','لم يُحسم')),
 'overdue', (select count(*) from w where due_day < today and state = 'لم يُحسم'),
 'days', (select coalesce(jsonb_agg(jsonb_build_object('d', a.arrived, 'n', a.n, 'customers', a.customers, 'gov', (select jsonb_object_agg(g.name, g.n) from g where g.arrived = a.arrived)) order by a.arrived), '[]') from a),
 'why', (select coalesce(jsonb_agg(to_jsonb(wy)), '[]') from wy),
 'agent_work', (select coalesce(jsonb_agg(to_jsonb(aw) - 'a' || jsonb_build_object('name', coalesce(g.name, 'بلا مندوب'))), '[]') from aw left join public.agents g on g.id = aw.a),
 'leads', (select coalesce(jsonb_agg(to_jsonb(ld)), '[]') from ld),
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
  'reason', pg.reason, 'note', pg.note, 'postpone_count', pg.postpone_count, 'mode', pg.mode, 'changed_by', pg.changed_by, 'changed_at', pg.changed_at,
  'agents', case when a.id is not null then jsonb_build_object('name', a.name, 'phone', a.phone) end, 'governorates', case when g.id is not null then jsonb_build_object('name_ar', g.name_ar) end) order by pg.id desc)
  from pg left join public.agents a on a.id = pg.assigned_agent_id left join public.governorates g on g.id = pg.governorate_id), '[]')) $$;

create or replace function public.cc_history(p_id bigint) returns jsonb language sql stable set search_path = '' as $$
 select coalesce(jsonb_agg(jsonb_build_object('at', at, 'by', by_name, 'status', to_status, 'reason', reason, 'note', note, 'to_day', to_day, 'mode', mode) order by id desc), '[]') from public.cc_followup_log where request_id = p_id $$;

-- السبب إلزامي للمؤجل والملغي والمرفوض، ومعه ملاحظة اختيارية
drop function public.cc_set_status(bigint[],date,bigint,bigint,text,text,date,uuid,text,text);
create function public.cc_set_status(p_ids bigint[], p_day date, p_agent bigint, p_max_id bigint, p_status text, p_reason text, p_to date, p_by_id uuid, p_by text, p_role text, p_note text default null) returns jsonb language plpgsql set search_path = '' as $$
declare v_today date := public.cc_today(); v_batch uuid := gen_random_uuid(); v_mode text; n int;
begin
  perform pg_advisory_xact_lock(hashtext('cc_followup'));
  if p_status not in ('جديد','تم التنفيذ','ملغي من العميل','مرفوض من المندوب','مؤجل') or p_status is null then raise exception 'حالة غير معروفة'; end if;
  if p_status in ('مؤجل','ملغي من العميل','مرفوض من المندوب') and coalesce(btrim(p_reason), '') = '' then raise exception 'اختر السبب. إن لم تظهر لك قائمة الأسباب فحدّث الصفحة'; end if;
  if p_status not in ('مؤجل','ملغي من العميل','مرفوض من المندوب') then p_reason := null; p_note := null; end if;
  p_reason := btrim(p_reason); p_note := nullif(btrim(p_note), '');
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
    where w.id = any(p_ids) and (w.status <> p_status or (p_status = 'مؤجل' and w.postponed_to <> p_to) or w.reason is distinct from p_reason or w.note is distinct from p_note);
  insert into public.cc_followup as f (request_id, status, reason, note, postponed_to, postpone_count, mode, changed_by, changed_at)
  select id, p_status, p_reason, p_note,
    case when p_status = 'مؤجل' then p_to when p_status = 'جديد' then case when status = 'مؤجل' then null else postponed_to end else least(postponed_to, v_today) end,
    postpone_count + case when p_status = 'مؤجل' and status = 'مؤجل' and postponed_to = p_to then 0 when p_status = 'مؤجل' then 1 when p_status = 'جديد' and status = 'مؤجل' then -1 else 0 end, v_mode, p_by, now() from _cc
  on conflict (request_id) do update set status = excluded.status, reason = excluded.reason, note = excluded.note, postponed_to = excluded.postponed_to, postpone_count = greatest(excluded.postpone_count, 0), mode = excluded.mode, changed_by = excluded.changed_by, changed_at = excluded.changed_at;
  insert into public.cc_followup_log (request_id, reference, from_status, to_status, from_day, to_day, reason, note, mode, batch, by_id, by_name, by_role)
  select c.id, c.reference, c.status, p_status, c.due_day, coalesce(f.postponed_to, c.due_day), f.reason, f.note, v_mode, v_batch, p_by_id, p_by, p_role from _cc c join public.cc_followup f on f.request_id = c.id;
  get diagnostics n = row_count; drop table _cc;
  return jsonb_build_object('changed', n);
end $$;

alter table public.cc_lead_log enable row level security;
revoke all on public.cc_lead_log, public.cc_lead from public, anon, authenticated, service_role;
grant select, insert on public.cc_lead_log to service_role; grant select on public.cc_lead to service_role;
revoke all on function public.cc_leads(date,date,text,boolean,int), public.cc_lead_save(text,timestamptz,text,text,uuid,text,text), public.cc_set_status(bigint[],date,bigint,bigint,text,text,date,uuid,text,text,text) from public, anon, authenticated;
grant execute on function public.cc_leads(date,date,text,boolean,int), public.cc_lead_save(text,timestamptz,text,text,uuid,text,text), public.cc_set_status(bigint[],date,bigint,bigint,text,text,date,uuid,text,text,text) to service_role;
commit;
