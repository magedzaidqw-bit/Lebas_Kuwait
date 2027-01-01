-- المخزن: الجرد، والشحنات الخارجة إلى دبي، والرصيد المحسوب منهما ومن الوزن الداخل. تُطبَّق على مشروع البوت (Lebas-bot).
-- إضافة فقط: لا يتغير جدول ولا دالة قائمة، ولا يتأثر البوت ولا أرقام الطلبات.
begin;
set local lock_timeout = '5s';
create sequence public.cc_ship_no;
-- سجلات يُضاف إليها فقط. آخر سطر لكل شحنة هو المعتمد، والتصحيح والإلغاء سطران جديدان
create table public.cc_ship_log (
  id bigint generated always as identity primary key, ship_id bigint not null, day date not null,
  weight_kg numeric(8,2) not null check (weight_kg > 0 and weight_kg <= 99999), note text, void boolean not null default false,
  by_id uuid, by_name text not null, by_role text not null, at timestamptz not null default now());
create index cc_ship_log_ship on public.cc_ship_log (ship_id, id desc);
-- الجرد: وزن المخزن الفعلي في نهاية يومه. آخر سطر لليوم هو المعتمد. expected_kg ما كان لباس يحسبه لحظة الجرد
create table public.cc_count_log (
  id bigint generated always as identity primary key, day date not null, weight_kg numeric(8,2) not null check (weight_kg >= 0 and weight_kg <= 99999),
  expected_kg numeric(9,2), note text, by_id uuid, by_name text not null, by_role text not null, at timestamptz not null default now());
create index cc_count_log_day on public.cc_count_log (day desc, id desc);
-- حد الشحن: الوزن الذي تُطلب عنده سيارة دبي. آخر سطر هو المعتمد
create table public.cc_stock_set (id bigint generated always as identity primary key, ship_at_kg numeric(8,2) not null check (ship_at_kg > 0 and ship_at_kg <= 99999), by_name text not null, at timestamptz not null default now());
alter table public.cc_ship_log enable row level security; alter table public.cc_count_log enable row level security; alter table public.cc_stock_set enable row level security;
revoke all on public.cc_ship_log, public.cc_count_log, public.cc_stock_set from public, anon, authenticated, service_role;
grant select, insert on public.cc_ship_log, public.cc_count_log, public.cc_stock_set to service_role;
revoke all on sequence public.cc_ship_no from public, anon, authenticated, service_role; grant usage on sequence public.cc_ship_no to service_role;
create view public.cc_ship with (security_invoker = true) as
select * from (select distinct on (ship_id) ship_id, day, weight_kg, note, void, by_name, at from public.cc_ship_log order by ship_id, id desc) q where not void;
create view public.cc_count with (security_invoker = true) as
select distinct on (day) day, weight_kg, expected_kg, note, by_name, at from public.cc_count_log order by day, id desc;
revoke all on public.cc_ship, public.cc_count from public, anon, authenticated, service_role; grant select on public.cc_ship, public.cc_count to service_role;
-- الرصيد في نهاية p_to، محسوباً من آخر جرد قبل p_before. الجرد يُحسب نهاية يومه، فما دخل أو خرج في يوم الجرد نفسه داخل فيه
-- التبرع توريد قيمته صفر. وبلا جرد لا رصيد: لا يُعرض رقم لا أصل له
create function public.cc_stock_calc(p_before date, p_to date) returns jsonb language sql stable set search_path = '' as $$
with a as (select c.day, c.weight_kg, c.by_name from public.cc_count c where c.day < p_before order by c.day desc limit 1),
b as (select coalesce(sum(x.weight_kg), 0) as kg, count(*) filter (where x.weight_kg is null) as missing from public.cc_buy x, a where x.due_day > a.day and x.due_day <= p_to),
s as (select coalesce(sum(x.weight_kg) filter (where x.value_kwd is distinct from 0), 0) as kg, coalesce(sum(x.weight_kg) filter (where x.value_kwd = 0), 0) as gift from public.cc_supply x, a where x.day > a.day and x.day <= p_to),
o as (select coalesce(sum(x.weight_kg), 0) as kg, count(*) as n from public.cc_ship x, a where x.day > a.day and x.day <= p_to)
select jsonb_build_object('day', a.day, 'base', a.weight_kg, 'by', a.by_name, 'buy', b.kg, 'missing', b.missing, 'supply', s.kg, 'gift', s.gift, 'out', o.kg, 'ships', o.n,
  'balance', a.weight_kg + b.kg + s.kg + s.gift - o.kg) from a, b, s, o $$;
create function public.cc_stock() returns jsonb language sql stable set search_path = '' as $$
with t as (select (now() at time zone 'Asia/Kuwait')::date as d)
select jsonb_build_object('today', t.d, 'now', public.cc_stock_calc(t.d + 1, t.d),
 'ship_at', (select ship_at_kg from public.cc_stock_set order by id desc limit 1),
 'ships', (select coalesce(jsonb_agg(to_jsonb(q) order by day desc, ship_id desc), '[]') from (select ship_id, day, weight_kg, note, by_name from public.cc_ship order by day desc, ship_id desc limit 20) q),
 'counts', (select coalesce(jsonb_agg(to_jsonb(q) order by day desc), '[]') from (select day, weight_kg, expected_kg, note, by_name from public.cc_count order by day desc limit 12) q)) from t $$;
create function public.cc_ship_save(p_id bigint, p_day date, p_weight numeric, p_note text, p_void boolean, p_force boolean, p_by_id uuid, p_by text, p_role text) returns jsonb language plpgsql set search_path = '' as $$
declare t date := (now() at time zone 'Asia/Kuwait')::date; o record; n bigint := p_id;
begin
  perform pg_advisory_xact_lock(hashtext('cc_stock'));
  if p_id is not null then
    select * into o from public.cc_ship where ship_id = p_id;
    if not found then raise exception 'الشحنة غير موجودة أو أُلغيت. حدّث الصفحة'; end if;
    if p_void then
      insert into public.cc_ship_log (ship_id, day, weight_kg, note, void, by_id, by_name, by_role) values (p_id, o.day, o.weight_kg, o.note, true, p_by_id, p_by, p_role);
      return jsonb_build_object('ok', true);
    end if;
  end if;
  if p_day is null or p_day > t or p_day < t - 365 then raise exception 'اختر يوم الشحن، ولا يكون بعد اليوم'; end if;
  if p_weight is null or p_weight <= 0 or p_weight > 99999 or p_weight <> round(p_weight, 2) then raise exception 'اكتب الوزن بالكيلو، أكبر من صفر'; end if;
  -- الوزن نفسه في اليوم نفسه: غالباً ضغطة مكررة، فيُسأل قبل الحفظ
  if p_id is null and not coalesce(p_force, false) and exists (select 1 from public.cc_ship where day = p_day and weight_kg = p_weight) then return jsonb_build_object('duplicate', true); end if;
  if n is null then n := nextval('public.cc_ship_no'); end if;
  insert into public.cc_ship_log (ship_id, day, weight_kg, note, by_id, by_name, by_role) values (n, p_day, p_weight, nullif(btrim(coalesce(p_note, '')), ''), p_by_id, p_by, p_role);
  return jsonb_build_object('ok', true);
end $$;
create function public.cc_count_save(p_day date, p_weight numeric, p_note text, p_by_id uuid, p_by text, p_role text) returns jsonb language plpgsql set search_path = '' as $$
declare t date := (now() at time zone 'Asia/Kuwait')::date; e numeric;
begin
  if p_role is null or p_role not in ('manager', 'call_center') then raise exception 'الجرد للمدير والكول سنتر فقط'; end if;
  perform pg_advisory_xact_lock(hashtext('cc_stock'));
  if p_day is null or p_day > t or p_day < t - 60 then raise exception 'اختر يوم الجرد، ولا يكون بعد اليوم'; end if;
  if p_weight is null or p_weight < 0 or p_weight > 99999 or p_weight <> round(p_weight, 2) then raise exception 'اكتب وزن المخزن بالكيلو'; end if;
  e := (public.cc_stock_calc(p_day, p_day) ->> 'balance')::numeric;
  insert into public.cc_count_log (day, weight_kg, expected_kg, note, by_id, by_name, by_role) values (p_day, p_weight, e, nullif(btrim(coalesce(p_note, '')), ''), p_by_id, p_by, p_role);
  return jsonb_build_object('ok', true, 'expected', e);
end $$;
create function public.cc_ship_at_save(p_kg numeric, p_by text, p_role text) returns jsonb language plpgsql set search_path = '' as $$
begin
  if p_role is distinct from 'manager' then raise exception 'حد الشحن للمدير فقط'; end if;
  if p_kg is null or p_kg <= 0 or p_kg > 99999 or p_kg <> round(p_kg, 2) then raise exception 'اكتب حد الشحن بالكيلو'; end if;
  insert into public.cc_stock_set (ship_at_kg, by_name) values (p_kg, p_by);
  return jsonb_build_object('ok', true);
end $$;
-- حد الشحن الأول كما ذكره المدير (12 طناً)، ويغيّره من الصفحة
insert into public.cc_stock_set (ship_at_kg, by_name) values (12000, 'الإعداد الأول');
revoke all on function public.cc_stock_calc(date,date), public.cc_stock(), public.cc_ship_save(bigint,date,numeric,text,boolean,boolean,uuid,text,text), public.cc_count_save(date,numeric,text,uuid,text,text), public.cc_ship_at_save(numeric,text,text) from public, anon, authenticated;
grant execute on function public.cc_stock_calc(date,date), public.cc_stock(), public.cc_ship_save(bigint,date,numeric,text,boolean,boolean,uuid,text,text), public.cc_count_save(date,numeric,text,uuid,text,text), public.cc_ship_at_save(numeric,text,text) to service_role;
commit;
