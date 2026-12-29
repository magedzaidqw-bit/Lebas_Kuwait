-- يوم الطلب لا يتغير بتسجيل نتيجته متأخراً، والتراجع يعيد كل شيء إلى ما كان، ولا يُقبل تأجيل إلى يوم الطلب أو ما قبله.
-- دوال وعرض للقراءة فقط: لا يتغير جدول ولا صف قائم، ولا يتأثر البوت.
begin;
set local lock_timeout = '5s';
-- التأجيلات القائمة. يسقط التأجيل إذا عاد الطلب بعده إلى اليوم الذي أُجّل منه أو ما قبله، أو أُجّل من جديد من ذلك اليوم أو ما قبله.
-- والتراجع بالدوال السابقة كان يعيد الطلب إلى يومه الأصلي ويكتب في السجل يومه المؤجل نفسه، فيُسقط كل ما قبله
create view public.cc_moves with (security_invoker = true) as
select l.id, l.request_id, l.from_day, l.to_day, l.reason from public.cc_followup_log l
where l.to_status = 'مؤجل' and l.to_day > l.from_day and not exists (select 1 from public.cc_followup_log x where x.request_id = l.request_id and x.id > l.id
  and (x.to_status = 'مؤجل' and least(x.to_day, x.from_day) <= l.from_day or x.from_status = 'مؤجل' and x.to_status = 'جديد' and (x.to_day <= l.from_day or x.to_day >= x.from_day)));
revoke all on public.cc_moves from public, anon, authenticated, service_role; grant select on public.cc_moves to service_role;
create or replace function public.cc_base_day(t timestamptz) returns date language plpgsql stable set search_path = '' as $$
declare k timestamp := t at time zone 'Asia/Kuwait'; d date := k::date; s public.cc_settings;
begin
  select * into s from public.cc_settings where effective_from <= d order by effective_from desc limit 1;
  -- ما قبل أول إعداد يأخذ حكم أول إعداد، فلا يبقى يوم بلا نهاية دوام ولا عطلة
  if not found then select * into s from public.cc_settings order by effective_from limit 1; end if;
  if s.day_end is not null and k::time >= s.day_end then d := d + 1; end if;
  while extract(dow from d)::int = any(coalesce(s.off_days, '{}')) loop d := d + 1; end loop;
  return d;
end $$;
create or replace function public.cc_set_status(p_ids bigint[], p_day date, p_agent bigint, p_max_id bigint, p_status text, p_reason text, p_to date, p_by_id uuid, p_by text, p_role text, p_note text default null) returns jsonb language plpgsql set search_path = '' as $$
declare v_today date := public.cc_today(); v_batch uuid := gen_random_uuid(); v_mode text; v_err text; n int;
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
  -- fd: اليوم الذي يُحسب عليه التسجيل. nd: يوم الطلب بعده. وbase يومه الأصلي
  create temp table _cc on commit drop as select c.*, case
      when p_status = 'مؤجل' then p_to
      -- التراجع عن تأجيل يعيده إلى اليوم الذي أُجّل منه، والتراجع عن نتيجة يعيده إلى يومه قبلها
      when p_status = 'جديد' and c.status = 'مؤجل' then coalesce(c.origin, c.base)
      when p_status = 'جديد' then coalesce((select l.from_day from public.cc_followup_log l where l.request_id = c.id and l.from_status in ('جديد','مؤجل') and l.to_status not in ('جديد','مؤجل') order by l.id desc limit 1), c.due_day)
      -- النتيجة تُسجَّل في يوم الطلب، ولو سُجّلت بعده. وما نُفّذ قبل موعده يُحسب على اليوم
      else least(c.due_day, v_today) end as nd,
    -- لا يُؤجَّل إلى يوم الطلب الأصلي أو ما قبله. وما نُفّذ قبل يومه الأصلي ثم أُجّل، فتأجيله من يومه الأصلي
    case when p_status <> 'مؤجل' then c.due_day when p_to <= c.base then null when p_to <= c.due_day then coalesce(c.origin, c.base) else greatest(c.due_day, c.base) end as fd
  from (select w.id, w.reference, w.status, w.due_day, public.cc_base_day(w.created_at) as base,
      (select max(m.from_day) from public.cc_moves m where m.request_id = w.id and (p_status <> 'مؤجل' or m.from_day < p_to)) as origin
    from public.cc_work w where w.id = any(p_ids) and (w.status <> p_status or (p_status = 'مؤجل' and w.due_day <> p_to) or w.reason is distinct from p_reason or w.note is distinct from p_note)) c;
  select 'الطلب ' || coalesce(reference, id::text) || ' محسوب على ' || to_char(base, 'DD-MM-YYYY') || ' من نفسه. اختر يوماً بعده' into v_err from _cc where fd is null order by id limit 1;
  if v_err is not null then raise exception '%', v_err; end if;
  insert into public.cc_followup as f (request_id, status, reason, note, postponed_to, mode, changed_by, changed_at)
  select id, p_status, p_reason, p_note, nullif(nd, base), v_mode, p_by, now() from _cc
  on conflict (request_id) do update set status = excluded.status, reason = excluded.reason, note = excluded.note, postponed_to = excluded.postponed_to, mode = excluded.mode, changed_by = excluded.changed_by, changed_at = excluded.changed_at;
  insert into public.cc_followup_log (request_id, reference, from_status, to_status, from_day, to_day, reason, note, mode, batch, by_id, by_name, by_role)
  select id, reference, status, p_status, fd, nd, p_reason, p_note, v_mode, v_batch, p_by_id, p_by, p_role from _cc;
  get diagnostics n = row_count;
  update public.cc_followup f set postpone_count = (select count(distinct m.from_day) from public.cc_moves m where m.request_id = f.request_id) from _cc c where f.request_id = c.id;
  drop table _cc;
  return jsonb_build_object('changed', n);
end $$;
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
create or replace function public.cc_report(p_from date, p_to date) returns jsonb language sql stable set search_path = '' as $$
with lim as (select (select min((created_at at time zone 'Asia/Kuwait')::date) from public.requests) as first, public.cc_today() as today, public.cc_start() as start),
p as (select greatest(coalesce(p_from, first), first) as a, least(coalesce(p_to, today), today) as z, first, today, start from lim),
w as materialized (select w.*, coalesce(w.phone, '#' || w.id) as who, coalesce(d.source, 'البوت') as source, coalesce(g.name_ar, 'غير محددة') as gov, coalesce(ag.name, 'بلا مندوب') as agent,
   min(w.arrived) over (partition by coalesce(w.phone, '#' || w.id)) as since from public.cc_work w left join public.cc_added d on d.request_id = w.id left join public.governorates g on g.id = w.governorate_id left join public.agents ag on ag.id = w.assigned_agent_id),
r as materialized (select w.* from w, p where w.arrived between p.a and p.z),
full_days as (select a, least(z, today - 1) as z, least(z, today - 1) - a + 1 as n, first from p),
k as (select w.* from w, p where w.due_day between greatest(p.a, p.start) and p.z),
-- المؤجل يُحسب في اليوم الذي أُجّل منه بسببه الأخير، كما في cc_days
pp as (select distinct on (l.request_id, l.from_day) w.gov, w.agent, coalesce(l.reason, 'بلا سبب مسجّل') as reason from public.cc_moves l join w on w.id = l.request_id cross join p
  where l.from_day <> w.due_day and l.from_day between greatest(p.a, p.start) and p.z order by l.request_id, l.from_day, l.id desc),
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
commit;
