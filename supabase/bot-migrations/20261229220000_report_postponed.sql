-- تقرير الطلبات يعدّ المؤجل مع بقية الطلبات. دالة قراءة فقط: لا يتغير جدول ولا صف، ولا يتأثر البوت.
create or replace function public.cc_report(p_from date, p_to date) returns jsonb language sql stable set search_path = '' as $$
with lim as (select (select min((created_at at time zone 'Asia/Kuwait')::date) from public.requests) as first, public.cc_today() as today, public.cc_start() as start),
p as (select greatest(coalesce(p_from, first), first) as a, least(coalesce(p_to, today), today) as z, first, today, start from lim),
w as materialized (select w.*, coalesce(w.phone, '#' || w.id) as who, coalesce(d.source, 'البوت') as source, coalesce(g.name_ar, 'غير محددة') as gov, coalesce(ag.name, 'بلا مندوب') as agent,
   min(w.arrived) over (partition by coalesce(w.phone, '#' || w.id)) as since from public.cc_work w left join public.cc_added d on d.request_id = w.id left join public.governorates g on g.id = w.governorate_id left join public.agents ag on ag.id = w.assigned_agent_id),
r as materialized (select w.* from w, p where w.arrived between p.a and p.z),
full_days as (select a, least(z, today - 1) as z, least(z, today - 1) - a + 1 as n, first from p),
k as (select w.* from w, p where w.due_day between greatest(p.a, p.start) and p.z),
-- المؤجل يُحسب في اليوم الذي أُجّل منه بسببه الأخير، كما في cc_days
pp as (select distinct on (l.request_id, l.from_day) w.gov, w.agent, coalesce(l.reason, 'بلا سبب مسجّل') as reason from public.cc_followup_log l join w on w.id = l.request_id cross join p
  where l.to_status = 'مؤجل' and l.from_day <> w.due_day and l.from_day between greatest(p.a, p.start) and p.z order by l.request_id, l.from_day, l.id desc),
grp as (select 'gov' as dim, gov as name, count(*) as n from r group by 2 union all select 'agent', agent, count(*) from r group by 2 union all select 'time', coalesce(pickup_time, 'غير محدد'), count(*) from r group by 2 union all select 'source', source, count(*) from r group by 2),
ex as (select dim, name, count(*) filter (where state <> 'أُجّل منه') as due, count(*) filter (where state = 'تم التنفيذ') as done, count(*) filter (where state = 'ملغي من العميل') as cancelled, count(*) filter (where state = 'مرفوض من المندوب') as rejected, count(*) filter (where state in ('لم يُحسم','مؤجل')) as open, count(*) filter (where state = 'أُجّل منه') as postponed
  from (select 'agent' as dim, agent as name, state from k union all select 'gov', gov, state from k union all select 'all', 'all', state from k
    union all select 'agent', agent, 'أُجّل منه' from pp union all select 'gov', gov, 'أُجّل منه' from pp union all select 'all', 'all', 'أُجّل منه' from pp) q group by 1, 2)
select jsonb_build_object('now', now(), 'today', p.today, 'first', p.first, 'from', p.a, 'to', p.z, 'start', p.start, 'tracking', exists (select 1 from public.cc_followup_log),
 'total', (select count(*) from r), 'customers', (select count(distinct who) from r), 'returning', (select count(distinct who) from r where since < p.a),
 'repeat', (select count(*) from (select who from r group by 1 having count(*) > 1) q),
 'full', (select jsonb_build_object('days', greatest(n, 0), 'n', (select count(*) from r where arrived <= f.z),
    'prev', case when f.n > 0 and f.a - f.n >= f.first then (select count(*) from w where arrived between f.a - f.n and f.a - 1) end) from full_days f),
 'days', (select coalesce(jsonb_agg(jsonb_build_object('d', d, 'n', n) order by d), '[]') from (select arrived as d, count(*) as n from r group by 1) q),
 'hours', (select coalesce(jsonb_agg(jsonb_build_object('h', h, 'n', n) order by h), '[]') from (select extract(hour from created_at at time zone 'Asia/Kuwait')::int as h, count(*) as n from r group by 1) q),
 'weekdays', (select coalesce(jsonb_agg(jsonb_build_object('w', w, 'n', n, 'days', days) order by w), '[]') from (select extract(dow from g.d)::int as w, count(r.id) as n, count(distinct g.d) as days
    from full_days f cross join lateral generate_series(f.a, f.z, interval '1 day') g(d) left join r on r.arrived = g.d::date group by 1) q),
 'groups', (select coalesce(jsonb_agg(to_jsonb(grp) order by n desc, name), '[]') from grp), 'work', (select coalesce(jsonb_agg(to_jsonb(ex) order by due + postponed desc, name), '[]') from ex),
 'reasons', (select coalesce(jsonb_agg(to_jsonb(q) order by n desc, reason), '[]') from (select state, coalesce(reason, 'بلا سبب مسجّل') as reason, count(*) as n from k where state in ('ملغي من العميل','مرفوض من المندوب') group by 1, 2 union all select 'مؤجل', reason, count(*) from pp group by 2) q)) from p $$;
