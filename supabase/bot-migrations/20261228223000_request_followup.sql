-- متابعة تنفيذ الطلبات. تُطبَّق على مشروع البوت (Lebas-bot)، لا على lebas_kuwait.
-- إضافة فقط: جدول requests وصفوفه لا يتغيران، فلا يتأثر البوت.
begin;
create table public.cc_followup (
  request_id bigint primary key references public.requests(id) on delete cascade,
  status text not null check (status in ('جديد','تم التنفيذ','ملغي من العميل','مرفوض من المندوب','مؤجل')),
  reason text check (length(reason) <= 120),
  postponed_to date, postpone_count int not null default 0,
  mode text not null check (mode in ('single','selected','day')),
  changed_by text not null, changed_at timestamptz not null default now(),
  check (status <> 'مؤجل' or postponed_to is not null), check (status <> 'مرفوض من المندوب' or reason is not null));
-- السجل بلا مفتاح أجنبي، فيبقى وإن حُذف الطلب
create table public.cc_followup_log (
  id bigint generated always as identity primary key, request_id bigint not null, reference text,
  from_status text, to_status text not null, from_day date, to_day date, reason text, mode text not null, batch uuid not null,
  by_id uuid, by_name text not null, by_role text not null, at timestamptz not null default now());
create index cc_followup_log_request on public.cc_followup_log(request_id, id);
-- نهاية الدوام وأيام العطلة. لكل تغيير تاريخ سريان، فلا تتبدل أرقام الأيام الماضية
create table public.cc_settings (
  effective_from date primary key, day_end time check (day_end >= '12:00'), off_days int[] not null default '{}' check (off_days <@ array[0,1,2,3,4,5,6] and cardinality(off_days) < 7),
  set_by text not null, set_at timestamptz not null default now());

-- الدوام حتى 7 مساءً والجمعة إجازة كما حدد ماجد، ويغيّرهما المدير من بوابته
insert into public.cc_settings (effective_from, day_end, off_days, set_by) values ((now() at time zone 'Asia/Kuwait')::date, '19:00', '{5}', 'الإعداد الأول');

create function public.cc_today() returns date language sql stable set search_path = '' as $$ select (now() at time zone 'Asia/Kuwait')::date $$;
-- يوم العمل المستحق: ما وصل بعد الدوام أو في عطلة ينتقل إلى يوم العمل التالي
create function public.cc_base_day(t timestamptz) returns date language plpgsql stable set search_path = '' as $$
declare k timestamp := t at time zone 'Asia/Kuwait'; d date := k::date; s public.cc_settings;
begin
  select * into s from public.cc_settings where effective_from <= d order by effective_from desc limit 1;
  if s.day_end is not null and k::time >= s.day_end then d := d + 1; end if;
  while extract(dow from d)::int = any(coalesce(s.off_days, '{}')) loop d := d + 1; end loop;
  return d;
end $$;
-- العد يبدأ من أول يوم سُجّلت فيه حالة، فلا تشوّه الطلبات القديمة النسبة
create function public.cc_start() returns date language sql stable set search_path = '' as $$ select coalesce((select (min(at) at time zone 'Asia/Kuwait')::date from public.cc_followup_log), public.cc_today()) $$;

create view public.cc_work with (security_invoker = true) as
select x.*, case when x.status in ('تم التنفيذ','ملغي من العميل','مرفوض من المندوب') then x.status
    when x.status = 'مؤجل' and x.due_day > x.today then 'مؤجل'
    when x.due_day < x.start then 'قبل المتابعة' else 'لم يُحسم' end as state
from (select r.id, r.reference, r.phone, r.address, r.pickup_time, r.created_at, r.governorate_id, r.assigned_agent_id,
    (r.created_at at time zone 'Asia/Kuwait')::date as arrived, coalesce(f.postponed_to, public.cc_base_day(r.created_at)) as due_day,
    coalesce(f.status, 'جديد') as status, f.reason, f.postponed_to, coalesce(f.postpone_count, 0) as postpone_count, f.mode, f.changed_by, f.changed_at, c.today, c.start
  from public.requests r left join public.cc_followup f on f.request_id = r.id cross join (select public.cc_today() as today, public.cc_start() as start offset 0) c) x;

create function public.cc_days(p_from date) returns jsonb language sql stable set search_path = '' as $$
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

create function public.cc_list(p_q text, p_gov bigint, p_agent bigint, p_state text, p_from date, p_to date, p_page int) returns jsonb language sql stable set search_path = '' as $$
with m as materialized (select w.* from public.cc_work w where (coalesce(p_q, '') = '' or strpos(lower(coalesce(w.reference, '')), lower(p_q)) > 0 or strpos(coalesce(w.phone, ''), p_q) > 0)
   and (p_gov is null or w.governorate_id = p_gov) and (p_agent is null or w.assigned_agent_id = p_agent) and (coalesce(p_state, '') = '' or w.state = p_state)
   and (p_from is null or w.due_day >= p_from) and (p_to is null or w.due_day <= p_to)),
pg as (select * from m order by id desc limit 50 offset (greatest(p_page, 1) - 1) * 50)
select jsonb_build_object('total', (select count(*) from m), 'page', p_page, 'pageSize', 50, 'rows', coalesce((select jsonb_agg(jsonb_build_object(
  'id', pg.id, 'reference', pg.reference, 'phone', pg.phone, 'address', pg.address, 'pickup_time', pg.pickup_time, 'created_at', pg.created_at, 'status', pg.state, 'due_day', pg.due_day, 'arrived', pg.arrived,
  'reason', pg.reason, 'postpone_count', pg.postpone_count, 'mode', pg.mode, 'changed_by', pg.changed_by, 'changed_at', pg.changed_at,
  'agents', case when a.id is not null then jsonb_build_object('name', a.name, 'phone', a.phone) end, 'governorates', case when g.id is not null then jsonb_build_object('name_ar', g.name_ar) end) order by pg.id desc)
  from pg left join public.agents a on a.id = pg.assigned_agent_id left join public.governorates g on g.id = pg.governorate_id), '[]')) $$;

create function public.cc_history(p_id bigint) returns jsonb language sql stable set search_path = '' as $$
 select coalesce(jsonb_agg(jsonb_build_object('at', at, 'by', by_name, 'status', to_status, 'reason', reason, 'to_day', to_day, 'mode', mode) order by id desc), '[]') from public.cc_followup_log where request_id = p_id $$;

-- p_ids: طلبات محددة. أو p_day: كل ما لم يُحسم في يوم، لمندوب أو للجميع، حتى p_max_id (فلا يدخل طلب وصل بعد العرض)
create function public.cc_set_status(p_ids bigint[], p_day date, p_agent bigint, p_max_id bigint, p_status text, p_reason text, p_to date, p_by_id uuid, p_by text, p_role text) returns jsonb language plpgsql set search_path = '' as $$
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

create function public.cc_save_settings(p_day_end time, p_off int[], p_by text) returns jsonb language plpgsql set search_path = '' as $$
begin
  if p_day_end < '12:00' then raise exception 'نهاية الدوام تكون بعد الظهر'; end if;
  if not (coalesce(p_off, '{}') <@ array[0,1,2,3,4,5,6]) or cardinality(coalesce(p_off, '{}')) > 6 then raise exception 'أيام العطلة غير صحيحة'; end if;
  insert into public.cc_settings (effective_from, day_end, off_days, set_by) values (public.cc_today(), p_day_end, coalesce(p_off, '{}'), p_by)
  on conflict (effective_from) do update set day_end = excluded.day_end, off_days = excluded.off_days, set_by = excluded.set_by, set_at = now();
  return jsonb_build_object('ok', true);
end $$;

-- لا يصل إليها أحد إلا الوسيط cc-requests بمفتاح الخدمة
alter table public.cc_followup enable row level security; alter table public.cc_followup_log enable row level security; alter table public.cc_settings enable row level security;
revoke all on public.cc_followup, public.cc_followup_log, public.cc_settings, public.cc_work from public, anon, authenticated, service_role;
grant select, insert, update on public.cc_followup, public.cc_settings to service_role; grant select, insert on public.cc_followup_log to service_role; grant select on public.cc_work to service_role;
revoke all on function public.cc_today(), public.cc_base_day(timestamptz), public.cc_start(), public.cc_days(date), public.cc_list(text,bigint,bigint,text,date,date,int), public.cc_history(bigint),
  public.cc_set_status(bigint[],date,bigint,bigint,text,text,date,uuid,text,text), public.cc_save_settings(time,int[],text) from public, anon, authenticated;
grant execute on function public.cc_today(), public.cc_base_day(timestamptz), public.cc_start(), public.cc_days(date), public.cc_list(text,bigint,bigint,text,date,date,int), public.cc_history(bigint),
  public.cc_set_status(bigint[],date,bigint,bigint,text,text,date,uuid,text,text), public.cc_save_settings(time,int[],text) to service_role;
commit;
