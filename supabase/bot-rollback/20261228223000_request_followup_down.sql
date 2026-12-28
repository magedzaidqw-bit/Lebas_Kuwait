-- يزيل متابعة التنفيذ من مشروع البوت. جدول requests لا يتأثر. صدّر cc_followup_log أولاً إن استُعملت.
begin;
drop function public.cc_save_settings(time,int[],text), public.cc_set_status(bigint[],date,bigint,bigint,text,text,date,uuid,text,text), public.cc_history(bigint), public.cc_list(text,bigint,bigint,text,date,date,int), public.cc_days(date);
drop view public.cc_work; drop function public.cc_start(), public.cc_base_day(timestamptz), public.cc_today();
drop table public.cc_settings, public.cc_followup_log, public.cc_followup;
commit;
