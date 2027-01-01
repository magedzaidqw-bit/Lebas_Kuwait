-- كشف المخزن: حركة كل يوم بحسب المصدر (منازل، كل مورد، تبرع، شحنة، جرد) مع رصيد أول المدة. قراءة فقط، على مشروع البوت.
begin;
set local lock_timeout = '5s';
create function public.cc_stock_ledger(p_from date, p_to date) returns jsonb language plpgsql stable set search_path = '' as $$
declare t date := (now() at time zone 'Asia/Kuwait')::date;
begin
  if p_from is null or p_to is null or p_from > p_to or p_to > t or p_to - p_from > 400 then raise exception 'اختر مدة صحيحة'; end if;
  return jsonb_build_object('from', p_from, 'to', p_to, 'open', (public.cc_stock_calc(p_from, p_from - 1) ->> 'balance')::numeric,
    'rows', (select coalesce(jsonb_agg(to_jsonb(q) - 'o' order by q.d, q.o, q.name), '[]') from (
      select due_day as d, 1 as o, 'buy' as k, null::text as name, coalesce(sum(weight_kg), 0) as kg, count(*) as n, count(*) filter (where weight_kg is null) as miss, null::numeric as exp, null::text as note
        from public.cc_buy where due_day between p_from and p_to group by due_day
      union all select day, case when value_kwd = 0 then 3 else 2 end, case when value_kwd = 0 then 'gift' else 'supply' end, supplier, sum(weight_kg), count(*), 0, null, null
        from public.cc_supply where day between p_from and p_to group by day, supplier, (value_kwd = 0), case when value_kwd = 0 then 3 else 2 end, case when value_kwd = 0 then 'gift' else 'supply' end
      union all select day, 4, 'ship', null, weight_kg, 1, 0, null, note from public.cc_ship where day between p_from and p_to
      union all select day, 5, 'count', by_name, weight_kg, 1, 0, expected_kg, note from public.cc_count where day between p_from and p_to) q));
end $$;
revoke all on function public.cc_stock_ledger(date,date) from public, anon, authenticated;
grant execute on function public.cc_stock_ledger(date,date) to service_role;
commit;
