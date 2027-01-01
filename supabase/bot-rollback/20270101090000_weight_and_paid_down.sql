-- تراجع: القائمة والعدّاد كما كانا قبل الوزن والمبلغ. يرفض إن سُجّلت أوزان: صدّر cc_weight_log أولاً ثم أفرغه، فلا يضيع سجل مبالغ بصمت
begin;
do $$ begin if exists (select 1 from public.cc_weight_log) then raise exception 'في cc_weight_log أوزان مسجّلة. صدّرها أولاً'; end if; end $$;
create or replace function public.cc_list(p_q text, p_gov bigint, p_agent bigint, p_state text, p_from date, p_to date, p_page int) returns jsonb language sql stable set search_path = '' as $$
with m as materialized (select w.* from public.cc_work w where (coalesce(p_q, '') = '' or strpos(lower(coalesce(w.reference, '')), lower(p_q)) > 0 or strpos(coalesce(w.phone, ''), p_q) > 0)
   and (p_gov is null or w.governorate_id = p_gov) and (p_agent is null or w.assigned_agent_id = p_agent) and (coalesce(p_state, '') = '' or w.state = p_state)
   and (((p_from is null or w.due_day >= p_from) and (p_to is null or w.due_day <= p_to))
     -- ما وصل خارج الدوام ولم يُحسم بعد يظهر أيضاً في يوم وصوله، ليُسجَّل تنفيذه إن نُفّذ في يومه
     or (w.due_day > w.today and w.postpone_count = 0 and w.state = 'لم يُحسم' and (p_from is null or w.arrived >= p_from) and (p_to is null or w.arrived <= p_to)))),
pg as (select * from m order by id desc limit 50 offset (greatest(p_page, 1) - 1) * 50)
select jsonb_build_object('total', (select count(*) from m), 'page', p_page, 'pageSize', 50, 'rows', coalesce((select jsonb_agg(jsonb_build_object(
  'id', pg.id, 'reference', pg.reference, 'phone', pg.phone, 'address', pg.address, 'pickup_time', pg.pickup_time, 'created_at', pg.created_at, 'status', pg.state, 'due_day', pg.due_day, 'arrived', pg.arrived,
  'reason', pg.reason, 'note', pg.note, 'postpone_count', pg.postpone_count, 'mode', pg.mode, 'changed_by', pg.changed_by, 'changed_at', pg.changed_at,
  'source', d.source, 'added_by', d.by_name, 'added_note', d.note,
  'agents', case when a.id is not null then jsonb_build_object('name', a.name, 'phone', a.phone) end, 'governorates', case when g.id is not null then jsonb_build_object('name_ar', g.name_ar) end) order by pg.id desc)
  from pg left join public.agents a on a.id = pg.assigned_agent_id left join public.governorates g on g.id = pg.governorate_id left join public.cc_added d on d.request_id = pg.id), '[]')) $$;
create or replace function public.cc_days(p_from date) returns jsonb language sql stable set search_path = '' as $$
with w as materialized (select * from public.cc_work),
g as (select w.arrived, coalesce(g.name_ar, 'غير محددة') as name, count(*) as n from w left join public.governorates g on g.id = w.governorate_id where w.arrived >= p_from group by 1, 2),
a as (select arrived, count(*) as n, count(distinct coalesce(phone, '#' || id)) as customers from w where arrived >= p_from group by 1),
moved as (select l.from_day as d, count(distinct l.request_id) as n from public.cc_moves l join w on w.id = l.request_id where l.from_day <> w.due_day group by 1),
k as (select due_day as d, count(*) as due, count(*) filter (where state = 'تم التنفيذ') as done, count(*) filter (where state = 'ملغي من العميل') as cancelled,
  count(*) filter (where state = 'مرفوض من المندوب') as rejected, count(*) filter (where state in ('لم يُحسم','مؤجل')) as open,
  count(*) filter (where postpone_count > 0) as carried, count(*) filter (where state = 'تم التنفيذ' and mode = 'day') as bulk
  from w where due_day between start and today group by 1),
-- أسباب ما لم يُنفَّذ. الملغي والمرفوض في يوم استحقاقه، والمؤجل في اليوم الذي أُجّل منه، فيطابق المجموع أعمدة الجدول
pp as (select distinct on (l.request_id, l.from_day) l.from_day as d, w.assigned_agent_id as a, coalesce(l.reason, 'بلا سبب مسجّل') as reason from public.cc_moves l join w on w.id = l.request_id
  where l.from_day <> w.due_day order by l.request_id, l.from_day, l.id desc),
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
drop function public.cc_weight_save(bigint,numeric,numeric,uuid,text,text);
drop view public.cc_buy; drop view public.cc_weight; drop table public.cc_weight_log;
commit;
