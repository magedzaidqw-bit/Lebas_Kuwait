-- وزن ما استُلم والمبلغ المدفوع للعميل، يُسجَّلان مع «نُفّذ». تُطبَّق على مشروع البوت (Lebas-bot).
-- إضافة فقط: لا يتغير جدول requests ولا أي صف قائم، ولا يتأثر البوت، ولا تُرسل رسالة إلى أحد.
begin;
set local lock_timeout = '5s';
-- سجل يُضاف إليه فقط، وآخر سطر هو المعتمد، فيبقى ما كُتب قبل التصحيح ومن كتبه. بلا مفتاح أجنبي، فيبقى وإن حُذف الطلب
create table public.cc_weight_log (
  id bigint generated always as identity primary key, request_id bigint not null, reference text,
  weight_kg numeric(7,2) not null check (weight_kg > 0 and weight_kg <= 2000), paid_kwd numeric(8,3) not null check (paid_kwd >= 0 and paid_kwd <= 2000),
  by_id uuid, by_name text not null, by_role text not null, at timestamptz not null default now());
create index cc_weight_log_request on public.cc_weight_log (request_id, id desc);
alter table public.cc_weight_log enable row level security;
revoke all on public.cc_weight_log from public, anon, authenticated, service_role; grant select, insert on public.cc_weight_log to service_role;
create view public.cc_weight with (security_invoker = true) as
select distinct on (request_id) request_id, weight_kg, paid_kwd, by_name, at from public.cc_weight_log order by request_id, id desc;
-- المنفَّذ ووزنه إن سُجّل. ما نُفّذ قبل أول وزن مسجّل لا يُعدّ ناقصاً
create view public.cc_buy with (security_invoker = true) as
select w.id as request_id, w.due_day, b.weight_kg, b.paid_kwd from public.cc_work w left join public.cc_weight b on b.request_id = w.id
where w.state = 'تم التنفيذ' and (b.request_id is not null or w.due_day >= (select (min(at) at time zone 'Asia/Kuwait')::date from public.cc_weight_log));
revoke all on public.cc_weight, public.cc_buy from public, anon, authenticated, service_role; grant select on public.cc_weight, public.cc_buy to service_role;
-- الوزن والمبلغ معاً، ومعهما «تم التنفيذ» في عملية واحدة: إما أن يُحفظ الكل أو لا شيء
create function public.cc_weight_save(p_id bigint, p_weight numeric, p_paid numeric, p_by_id uuid, p_by text, p_role text) returns jsonb language plpgsql set search_path = '' as $$
declare r record; w record;
begin
  perform pg_advisory_xact_lock(hashtext('cc_followup'));
  if p_weight is null or p_weight <= 0 or p_weight > 2000 or p_weight <> round(p_weight, 2) then raise exception 'اكتب الوزن بالكيلو، أكبر من صفر'; end if;
  if p_paid is null or p_paid < 0 or p_paid > 2000 or p_paid <> round(p_paid, 3) then raise exception 'اكتب المبلغ المدفوع بالدينار'; end if;
  select id, reference, state into r from public.cc_work where id = p_id;
  if not found then raise exception 'الطلب غير موجود. حدّث الصفحة'; end if;
  if r.state <> 'تم التنفيذ' then perform public.cc_set_status(array[p_id], null, null, null, 'تم التنفيذ', null, null, p_by_id, p_by, p_role, null); end if;
  select * into w from public.cc_weight where request_id = p_id;
  if not found or w.weight_kg <> p_weight or w.paid_kwd <> p_paid then
    insert into public.cc_weight_log (request_id, reference, weight_kg, paid_kwd, by_id, by_name, by_role) values (p_id, r.reference, p_weight, p_paid, p_by_id, p_by, p_role);
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.cc_weight_save(bigint,numeric,numeric,uuid,text,text) from public, anon, authenticated; grant execute on function public.cc_weight_save(bigint,numeric,numeric,uuid,text,text) to service_role;
create or replace function public.cc_list(p_q text, p_gov bigint, p_agent bigint, p_state text, p_from date, p_to date, p_page int) returns jsonb language sql stable set search_path = '' as $$
with m as materialized (select w.* from public.cc_work w where (coalesce(p_q, '') = '' or strpos(lower(coalesce(w.reference, '')), lower(p_q)) > 0 or strpos(coalesce(w.phone, ''), p_q) > 0)
   and (p_gov is null or w.governorate_id = p_gov) and (p_agent is null or w.assigned_agent_id = p_agent) and (coalesce(p_state, '') = '' or w.state = p_state or (p_state = 'ينقصه الوزن' and w.id in (select b.request_id from public.cc_buy b where b.weight_kg is null)))
   and (((p_from is null or w.due_day >= p_from) and (p_to is null or w.due_day <= p_to))
     -- ما وصل خارج الدوام ولم يُحسم بعد يظهر أيضاً في يوم وصوله، ليُسجَّل تنفيذه إن نُفّذ في يومه
     or (w.due_day > w.today and w.postpone_count = 0 and w.state = 'لم يُحسم' and (p_from is null or w.arrived >= p_from) and (p_to is null or w.arrived <= p_to)))),
pg as (select * from m order by id desc limit 50 offset (greatest(p_page, 1) - 1) * 50)
select jsonb_build_object('total', (select count(*) from m), 'page', p_page, 'pageSize', 50, 'rows', coalesce((select jsonb_agg(jsonb_build_object(
  'id', pg.id, 'reference', pg.reference, 'phone', pg.phone, 'address', pg.address, 'pickup_time', pg.pickup_time, 'created_at', pg.created_at, 'status', pg.state, 'due_day', pg.due_day, 'arrived', pg.arrived,
  'reason', pg.reason, 'note', pg.note, 'postpone_count', pg.postpone_count, 'mode', pg.mode, 'changed_by', pg.changed_by, 'changed_at', pg.changed_at,
  'weight_kg', b.weight_kg, 'paid_kwd', b.paid_kwd, 'weighed_by', b.by_name, 'weighed_at', b.at, 'source', d.source, 'added_by', d.by_name, 'added_note', d.note,
  'agents', case when a.id is not null then jsonb_build_object('name', a.name, 'phone', a.phone) end, 'governorates', case when g.id is not null then jsonb_build_object('name_ar', g.name_ar) end) order by pg.id desc)
  from pg left join public.agents a on a.id = pg.assigned_agent_id left join public.governorates g on g.id = pg.governorate_id left join public.cc_added d on d.request_id = pg.id left join public.cc_weight b on b.request_id = pg.id), '[]')) $$;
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
 'buy', (select coalesce(jsonb_agg(to_jsonb(q) order by d), '[]') from (select due_day as d, count(weight_kg) as n, coalesce(sum(weight_kg), 0) as kg, coalesce(sum(paid_kwd), 0) as paid, count(*) filter (where weight_kg is null) as missing from public.cc_buy where due_day >= p_from group by 1) q),
 'leads', (select coalesce(jsonb_agg(to_jsonb(ld)), '[]') from ld),
 'work', (select coalesce(jsonb_agg(jsonb_build_object('d', d, 'due', coalesce(k.due, 0), 'done', coalesce(k.done, 0), 'cancelled', coalesce(k.cancelled, 0), 'rejected', coalesce(k.rejected, 0), 'open', coalesce(k.open, 0),
    'carried', coalesce(k.carried, 0), 'bulk', coalesce(k.bulk, 0), 'postponed', coalesce(moved.n, 0), 'reasons', coalesce(rs.reasons, '{}')) order by d), '[]')
   from k full join moved using (d) left join rs using (d) where d >= public.cc_start())) $$;
commit;
