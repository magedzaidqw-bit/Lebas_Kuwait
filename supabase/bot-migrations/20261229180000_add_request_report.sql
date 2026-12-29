-- زر «إضافة طلب» للطلبات التي تصل من خارج البوت، وتقرير الطلبات. تُطبَّق على مشروع البوت (Lebas-bot).
-- هذه أول ميزة تكتب صفاً في جدول requests. لا يتغير صف قائم، ولا تُرسل رسالة إلى أحد: الصف يُحفظ مُبلَّغاً عنه، فلا تلتقطه إعادة التنبيه في البوت.
begin;
set local lock_timeout = '5s';
create table if not exists public.cc_added (
  request_id bigint primary key references public.requests(id) on delete cascade,
  source text not null check (btrim(source) <> '' and length(source) <= 60), note text check (length(note) <= 300),
  by_id uuid, by_name text not null, by_role text not null, at timestamptz not null default now());

create function public.cc_add_request(p_phone text, p_gov bigint, p_address text, p_time text, p_source text, p_note text, p_force boolean, p_by_id uuid, p_by text, p_role text) returns jsonb language plpgsql set search_path = '' as $$
declare v_phone text := regexp_replace(coalesce(p_phone, ''), '[^0-9]', '', 'g'); v_agent bigint; v_id bigint; v_ref text; d record;
begin
  perform pg_advisory_xact_lock(hashtext('cc_added'));
  v_phone := regexp_replace(v_phone, '^00', '');
  if length(v_phone) = 8 then v_phone := '965' || v_phone; end if; -- الصيغة التي يحفظ بها البوت
  if v_phone !~ '^[1-9][0-9]{9,14}$' or (v_phone like '965%' and v_phone !~ '^965[24569][0-9]{7}$') then raise exception 'رقم الهاتف غير صحيح'; end if;
  if not exists (select 1 from public.governorates where id = p_gov) then raise exception 'اختر المحافظة'; end if;
  if coalesce(btrim(p_address), '') = '' then raise exception 'اكتب العنوان'; end if;
  if coalesce(p_time, '') not in ('صباحًا','بعد الظهر','مساءً') then raise exception 'اختر وقت الاستلام'; end if;
  if coalesce(btrim(p_source), '') = '' then raise exception 'اختر كيف وصل الطلب'; end if;
  if exists (select 1 from public.cc_added a join public.requests r on r.id = a.request_id where r.phone = v_phone and a.at > now() - interval '1 minute') then raise exception 'أُضيف طلب لهذا الرقم قبل لحظات'; end if;
  if not coalesce(p_force, false) then
    select w.reference, w.created_at, w.state into d from public.cc_work w where w.phone = v_phone and w.status in ('جديد','مؤجل') and w.created_at > now() - interval '7 days' order by w.id desc limit 1;
    if found then return jsonb_build_object('duplicate', to_jsonb(d)); end if;
  end if;
  select agent_id into v_agent from public.agent_governorates where governorate_id = p_gov order by id limit 1;
  insert into public.requests (phone, governorate_id, address, pickup_time, status, agent_id, assigned_agent_id, assigned_date, notified, notify_tries)
  values (v_phone, p_gov, left(btrim(p_address), 600), p_time, 'جديد', v_agent, v_agent, public.cc_today(), true, 0) returning id into v_id;
  -- بادئة M تفصلها عن ترقيم البوت، فلا يتعارض مرجعان ولا يسقط طلب عميل
  v_ref := 'LBS-' || extract(year from public.cc_today())::int || '-M' || lpad(v_id::text, 4, '0');
  update public.requests set reference = v_ref where id = v_id;
  insert into public.cc_added (request_id, source, note, by_id, by_name, by_role) values (v_id, btrim(p_source), nullif(btrim(p_note), ''), p_by_id, p_by, p_role);
  return jsonb_build_object('id', v_id, 'reference', v_ref, 'agent', (select name from public.agents where id = v_agent), 'due_day', public.cc_base_day(now()), 'today', public.cc_today());
end $$;

-- القائمة: يُضاف مصدر الطلب ومن أضافه
create or replace function public.cc_list(p_q text, p_gov bigint, p_agent bigint, p_state text, p_from date, p_to date, p_page int) returns jsonb language sql stable set search_path = '' as $$
with m as materialized (select w.* from public.cc_work w where (coalesce(p_q, '') = '' or strpos(lower(coalesce(w.reference, '')), lower(p_q)) > 0 or strpos(coalesce(w.phone, ''), p_q) > 0)
   and (p_gov is null or w.governorate_id = p_gov) and (p_agent is null or w.assigned_agent_id = p_agent) and (coalesce(p_state, '') = '' or w.state = p_state)
   and (p_from is null or w.due_day >= p_from) and (p_to is null or w.due_day <= p_to)),
pg as (select * from m order by id desc limit 50 offset (greatest(p_page, 1) - 1) * 50)
select jsonb_build_object('total', (select count(*) from m), 'page', p_page, 'pageSize', 50, 'rows', coalesce((select jsonb_agg(jsonb_build_object(
  'id', pg.id, 'reference', pg.reference, 'phone', pg.phone, 'address', pg.address, 'pickup_time', pg.pickup_time, 'created_at', pg.created_at, 'status', pg.state, 'due_day', pg.due_day, 'arrived', pg.arrived,
  'reason', pg.reason, 'note', pg.note, 'postpone_count', pg.postpone_count, 'mode', pg.mode, 'changed_by', pg.changed_by, 'changed_at', pg.changed_at,
  'source', d.source, 'added_by', d.by_name, 'added_note', d.note,
  'agents', case when a.id is not null then jsonb_build_object('name', a.name, 'phone', a.phone) end, 'governorates', case when g.id is not null then jsonb_build_object('name_ar', g.name_ar) end) order by pg.id desc)
  from pg left join public.agents a on a.id = pg.assigned_agent_id left join public.governorates g on g.id = pg.governorate_id left join public.cc_added d on d.request_id = pg.id), '[]')) $$;

-- تقرير مدة. الوارد بيوم وصوله، والتنفيذ بيوم عمله ومن بدء المتابعة فقط. «سابق»: له طلب قبل أول يوم في المدة.
create function public.cc_report(p_from date, p_to date) returns jsonb language sql stable set search_path = '' as $$
with lim as (select (select min((created_at at time zone 'Asia/Kuwait')::date) from public.requests) as first, public.cc_today() as today, public.cc_start() as start),
p as (select greatest(coalesce(p_from, first), first) as a, least(coalesce(p_to, today), today) as z, first, today, start from lim),
w as materialized (select w.*, coalesce(w.phone, '#' || w.id) as who, coalesce(d.source, 'البوت') as source, coalesce(g.name_ar, 'غير محددة') as gov, coalesce(ag.name, 'بلا مندوب') as agent,
   min(w.arrived) over (partition by coalesce(w.phone, '#' || w.id)) as since from public.cc_work w left join public.cc_added d on d.request_id = w.id left join public.governorates g on g.id = w.governorate_id left join public.agents ag on ag.id = w.assigned_agent_id),
r as materialized (select w.* from w, p where w.arrived between p.a and p.z),
full_days as (select a, least(z, today - 1) as z, least(z, today - 1) - a + 1 as n, first from p),
k as (select w.* from w, p where w.due_day between greatest(p.a, p.start) and p.z),
grp as (select 'gov' as dim, gov as name, count(*) as n from r group by 2 union all select 'agent', agent, count(*) from r group by 2 union all select 'time', coalesce(pickup_time, 'غير محدد'), count(*) from r group by 2 union all select 'source', source, count(*) from r group by 2),
ex as (select dim, name, count(*) as due, count(*) filter (where state = 'تم التنفيذ') as done, count(*) filter (where state = 'ملغي من العميل') as cancelled, count(*) filter (where state = 'مرفوض من المندوب') as rejected, count(*) filter (where state in ('لم يُحسم','مؤجل')) as open
  from (select 'agent' as dim, agent as name, state from k union all select 'gov', gov, state from k union all select 'all', 'all', state from k) q group by 1, 2)
select jsonb_build_object('now', now(), 'today', p.today, 'first', p.first, 'from', p.a, 'to', p.z, 'start', p.start, 'tracking', exists (select 1 from public.cc_followup_log),
 'total', (select count(*) from r), 'customers', (select count(distinct who) from r), 'returning', (select count(distinct who) from r where since < p.a),
 'repeat', (select count(*) from (select who from r group by 1 having count(*) > 1) q),
 'full', (select jsonb_build_object('days', greatest(n, 0), 'n', (select count(*) from r where arrived <= f.z),
    'prev', case when f.n > 0 and f.a - f.n >= f.first then (select count(*) from w where arrived between f.a - f.n and f.a - 1) end) from full_days f),
 'days', (select coalesce(jsonb_agg(jsonb_build_object('d', d, 'n', n) order by d), '[]') from (select arrived as d, count(*) as n from r group by 1) q),
 'hours', (select coalesce(jsonb_agg(jsonb_build_object('h', h, 'n', n) order by h), '[]') from (select extract(hour from created_at at time zone 'Asia/Kuwait')::int as h, count(*) as n from r group by 1) q),
 'weekdays', (select coalesce(jsonb_agg(jsonb_build_object('w', w, 'n', n, 'days', days) order by w), '[]') from (select extract(dow from g.d)::int as w, count(r.id) as n, count(distinct g.d) as days
    from full_days f cross join lateral generate_series(f.a, f.z, interval '1 day') g(d) left join r on r.arrived = g.d::date group by 1) q),
 'groups', (select coalesce(jsonb_agg(to_jsonb(grp) order by n desc, name), '[]') from grp), 'work', (select coalesce(jsonb_agg(to_jsonb(ex) order by due desc, name), '[]') from ex),
 'reasons', (select coalesce(jsonb_agg(to_jsonb(q) order by n desc, reason), '[]') from (select state, coalesce(reason, 'بلا سبب مسجّل') as reason, count(*) as n from k where state in ('ملغي من العميل','مرفوض من المندوب','مؤجل') group by 1, 2) q)) from p $$;

alter table public.cc_added enable row level security;
revoke all on public.cc_added from public, anon, authenticated, service_role;
grant select, insert on public.cc_added to service_role;
revoke all on function public.cc_add_request(text,bigint,text,text,text,text,boolean,uuid,text,text), public.cc_report(date,date) from public, anon, authenticated;
grant execute on function public.cc_add_request(text,bigint,text,text,text,text,boolean,uuid,text,text), public.cc_report(date,date) to service_role;
commit;
