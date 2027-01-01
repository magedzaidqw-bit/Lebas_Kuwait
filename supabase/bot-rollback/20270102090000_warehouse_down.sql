-- تراجع: يزيل المخزن. يرفض إن سُجّل فيه جرد أو شحنة: صدّر cc_count_log و cc_ship_log أولاً ثم أفرغهما
begin;
do $$ begin if exists (select 1 from public.cc_count_log) or exists (select 1 from public.cc_ship_log) then raise exception 'في المخزن جرد أو شحنات مسجّلة. صدّرها أولاً'; end if; end $$;
drop function public.cc_stock(); drop function public.cc_ship_save(bigint,date,numeric,text,boolean,boolean,uuid,text,text); drop function public.cc_count_save(date,numeric,text,uuid,text,text);
drop function public.cc_ship_at_save(numeric,text,text); drop function public.cc_stock_calc(date,date);
drop view public.cc_ship; drop view public.cc_count; drop table public.cc_ship_log; drop table public.cc_count_log; drop table public.cc_stock_set; drop sequence public.cc_ship_no;
commit;
