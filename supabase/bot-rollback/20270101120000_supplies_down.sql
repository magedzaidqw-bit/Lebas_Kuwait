-- تراجع: يزيل سجل التوريدات. يرفض إن سُجّل فيه شيء: صدّر cc_supply_log أولاً ثم أفرغه
begin;
do $$ begin if exists (select 1 from public.cc_supply_log) then raise exception 'في cc_supply_log توريدات مسجّلة. صدّرها أولاً'; end if; end $$;
drop function public.cc_supplies(date);
drop function public.cc_supply_save(bigint,text,date,numeric,numeric,text,boolean,boolean,uuid,text,text);
drop view public.cc_supply; drop table public.cc_supply_log; drop sequence public.cc_supply_no;
commit;
