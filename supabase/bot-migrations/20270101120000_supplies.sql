-- ما يورّده الموردون: المورد واليوم والوزن والقيمة. تُطبَّق على مشروع البوت (Lebas-bot).
-- إضافة فقط: لا يتغير جدول ولا دالة قائمة، ولا يتأثر البوت ولا أرقام الطلبات.
begin;
set local lock_timeout = '5s';
create sequence public.cc_supply_no;
-- سجل يُضاف إليه فقط، وآخر سطر لكل توريد هو المعتمد. التصحيح والإلغاء سطران جديدان، فيبقى ما كُتب قبلهما ومن كتبه
create table public.cc_supply_log (
  id bigint generated always as identity primary key, supply_id bigint not null, supplier text not null check (length(supplier) between 2 and 60), day date not null,
  weight_kg numeric(8,2) not null check (weight_kg > 0 and weight_kg <= 50000), value_kwd numeric(9,3) check (value_kwd >= 0 and value_kwd <= 50000), note text, void boolean not null default false,
  by_id uuid, by_name text not null, by_role text not null, at timestamptz not null default now());
create index cc_supply_log_supply on public.cc_supply_log (supply_id, id desc);
alter table public.cc_supply_log enable row level security;
revoke all on public.cc_supply_log from public, anon, authenticated, service_role; grant select, insert on public.cc_supply_log to service_role;
revoke all on sequence public.cc_supply_no from public, anon, authenticated, service_role; grant usage on sequence public.cc_supply_no to service_role;
create view public.cc_supply with (security_invoker = true) as
select * from (select distinct on (supply_id) supply_id, supplier, day, weight_kg, value_kwd, note, void, by_name, at from public.cc_supply_log order by supply_id, id desc) q where not void;
revoke all on public.cc_supply from public, anon, authenticated, service_role; grant select on public.cc_supply to service_role;
create function public.cc_supply_save(p_id bigint, p_supplier text, p_day date, p_weight numeric, p_value numeric, p_note text, p_void boolean, p_force boolean, p_by_id uuid, p_by text, p_role text) returns jsonb language plpgsql set search_path = '' as $$
declare s text := btrim(regexp_replace(coalesce(p_supplier, ''), '\s+', ' ', 'g')); t date := (now() at time zone 'Asia/Kuwait')::date; o record; n bigint := p_id;
begin
  perform pg_advisory_xact_lock(hashtext('cc_supply'));
  if p_id is not null then
    select * into o from public.cc_supply where supply_id = p_id;
    if not found then raise exception 'التوريد غير موجود أو أُلغي. حدّث الصفحة'; end if;
    if p_void then
      insert into public.cc_supply_log (supply_id, supplier, day, weight_kg, value_kwd, note, void, by_id, by_name, by_role) values (p_id, o.supplier, o.day, o.weight_kg, o.value_kwd, o.note, true, p_by_id, p_by, p_role);
      return jsonb_build_object('ok', true);
    end if;
  end if;
  if length(s) < 2 or length(s) > 60 then raise exception 'اكتب اسم المورد'; end if;
  if p_day is null or p_day > t or p_day < t - 365 then raise exception 'اختر يوم التوريد، ولا يكون بعد اليوم'; end if;
  if p_weight is null or p_weight <= 0 or p_weight > 50000 or p_weight <> round(p_weight, 2) then raise exception 'اكتب الوزن بالكيلو، أكبر من صفر'; end if;
  if p_value < 0 or p_value > 50000 or p_value <> round(p_value, 3) then raise exception 'اكتب القيمة بالدينار'; end if;
  -- المورد نفسه بالوزن نفسه في اليوم نفسه: غالباً ضغطة مكررة، فيُسأل قبل الحفظ
  if p_id is null and not coalesce(p_force, false) and exists (select 1 from public.cc_supply where supplier = s and day = p_day and weight_kg = p_weight) then return jsonb_build_object('duplicate', true); end if;
  if n is null then n := nextval('public.cc_supply_no'); end if;
  insert into public.cc_supply_log (supply_id, supplier, day, weight_kg, value_kwd, note, by_id, by_name, by_role) values (n, s, p_day, p_weight, p_value, nullif(btrim(coalesce(p_note, '')), ''), p_by_id, p_by, p_role);
  return jsonb_build_object('ok', true);
end $$;
create function public.cc_supplies(p_from date) returns jsonb language sql stable set search_path = '' as $$
select jsonb_build_object(
 'suppliers', (select coalesce(jsonb_agg(supplier order by last desc), '[]') from (select supplier, max(day) as last from public.cc_supply group by 1) q),
 'days', (select coalesce(jsonb_agg(to_jsonb(q) order by d), '[]') from (select day as d, supplier, count(*) as n, sum(weight_kg) as kg, coalesce(sum(value_kwd), 0) as paid, coalesce(sum(weight_kg) filter (where value_kwd is not null), 0) as priced_kg, count(*) filter (where value_kwd is null) as unpriced from public.cc_supply where day >= p_from group by 1, 2) q),
 'rows', (select coalesce(jsonb_agg(to_jsonb(q) order by day desc, supply_id desc), '[]') from (select supply_id, supplier, day, weight_kg, value_kwd, note, by_name from public.cc_supply order by day desc, supply_id desc limit 30) q)) $$;
revoke all on function public.cc_supply_save(bigint,text,date,numeric,numeric,text,boolean,boolean,uuid,text,text), public.cc_supplies(date) from public, anon, authenticated;
grant execute on function public.cc_supply_save(bigint,text,date,numeric,numeric,text,boolean,boolean,uuid,text,text), public.cc_supplies(date) to service_role;
commit;
