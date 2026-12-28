-- تراجع عن المرحلة 3. يحذف سجلات الحضور والإجازات، فخذ نسخة احتياطية قبله ولا تنفّذه إلا بموافقة ماجد.
-- الأسلم عند خلل في الواجهة: إعادة ملفات الموقع السابقة وترك هذه الجداول، فالصفحة القديمة تعمل معها.
begin;
drop trigger hr_setting_guard on public.hr_settings;
drop function public.hr_leave_balances(), public.hr_set_opening(uuid,date,numeric), public.hr_cancel_leave(uuid,text), public.hr_decide_leave(uuid,boolean,text), public.hr_request_leave(uuid,uuid,date,date,text,text),
  public.hr_decide_fix(uuid,boolean,text), public.hr_request_fix(date,time,time,text), public.hr_set_attendance(uuid,date,text,time,time,text), public.hr_write_day(uuid,date,text,time,time,text,text), public.hr_link_bot_agent(uuid,bigint),
  public.hr_mark_agent(uuid,date,text,text), public.hr_agents_day(date), public.hr_can_mark(), public.hr_clock(text), public.hr_on_leave(uuid,date), public.hr_late(uuid,timestamptz), public.hr_work_rules(), public.hr_count_days(date,date,text), public.hr_is_off(date), public.hr_setting_guard(), public.hr_setting(text);
drop table public.hr_leave_opening, public.hr_leaves, public.hr_leave_types, public.hr_attendance_fixes, public.hr_attendance, public.hr_holidays;
delete from public.hr_settings where key in ('work_start','work_end','weekly_off','late_grace','annual_leave_days','annual_leave_after_months');
commit;
-- ثم يُعاد تعريف hr_save_employee من ملف المرحلتين 1 و2، وبعده:
-- alter table public.employees drop column attendance_by, drop column bot_agent_id;
