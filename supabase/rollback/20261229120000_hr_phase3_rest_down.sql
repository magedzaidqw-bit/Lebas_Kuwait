-- تراجع عن بقية المرحلة 3. يحذف الطلبات والشكاوى والتعاميم والجداول، فخذ نسخة احتياطية قبله ولا تنفّذه إلا بموافقة ماجد.
-- الأسلم عند خلل في الواجهة: إعادة ملفات الموقع السابقة وترك هذه الجداول، فالصفحة القديمة تعمل معها.
begin;
drop trigger hr_attendance_fill on public.hr_attendance;
drop trigger hr_track on public.hr_leaves; drop trigger hr_unseen on public.hr_leaves; drop trigger hr_track on public.hr_attendance_fixes; drop trigger hr_unseen on public.hr_attendance_fixes;
create or replace function public.hr_setting_guard() returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.key in ('work_start','work_end') and new.value !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'اكتب الوقت هكذا: 10:00'; end if;
  if new.key = 'weekly_off' and new.value !~ '^[0-6](,[0-6]){0,2}$' then raise exception 'اختر يوماً من 0 إلى 6'; end if;
  if new.key in ('late_grace','annual_leave_days','annual_leave_after_months') and new.value !~ '^[0-9]{1,3}$' then raise exception 'اكتب رقماً صحيحاً'; end if;
  if new.key = 'work_start' and new.value >= public.hr_setting('work_end') or new.key = 'work_end' and new.value <= public.hr_setting('work_start') then raise exception 'نهاية الدوام بعد بدايته'; end if;
  return new;
end $$;
create or replace function public.hr_late(emp uuid, t timestamptz) returns integer language sql stable security definer set search_path = '' as $$
 select case when e.work_mode <> 'fixed' or public.hr_is_off(k.t::date) or k.late <= public.hr_setting('late_grace')::int then 0 else k.late end
 from public.employees e, lateral (select t at time zone 'Asia/Kuwait' as t, floor(extract(epoch from ((t at time zone 'Asia/Kuwait')::time - public.hr_setting('work_start')::time)) / 60)::int as late) k where e.id = emp $$;
create or replace function public.hr_work_rules() returns jsonb language sql stable security definer set search_path = '' as
$$ select case when public.hr_me() is null then null else jsonb_build_object('start', public.hr_setting('work_start'), 'end', public.hr_setting('work_end'), 'off', to_jsonb(string_to_array(public.hr_setting('weekly_off'), ',')::int[]),
   'grace', public.hr_setting('late_grace')::int, 'since', (select min(day) from public.hr_attendance), 'months', public.hr_setting('annual_leave_after_months')::int,
   'holidays', (select coalesce(jsonb_object_agg(day, name), '{}') from public.hr_holidays where active)) end $$;
create or replace function public.hr_agents_day(p_day date) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare v_today date := public.hr_today();
begin
  if not public.hr_can_mark() then raise exception 'لا تملك صلاحية حضور المناديب' using errcode = '42501'; end if;
  return jsonb_build_object('day', p_day, 'today', v_today, 'off', public.hr_is_off(p_day), 'holiday', (select name from public.hr_holidays where day = p_day and active),
    'editable', p_day <= v_today and (public.hr_is_admin() or p_day >= v_today - 3), 'link', public.hr_is_manager(),
    'agents', (select coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'name', e.full_name_ar, 'bot', e.bot_agent_id, 'leave', public.hr_on_leave(e.id, p_day),
        'status', coalesce(a.status, 'none'), 'note', a.note, 'by', u.full_name, 'at', case when a.status <> 'none' then a.updated_at end) order by e.employee_no), '[]')
      from public.employees e left join public.hr_attendance a on a.employee_id = e.id and a.day = p_day left join public.app_users u on u.id = a.recorded_by
      where e.attendance_by = 'call_center' and e.status <> 'suspended' and (e.ended_on is null or e.ended_on >= p_day) and (e.hire_date is null or e.hire_date <= p_day)));
end $$;
create or replace function public.hr_request_leave(p_employee uuid, p_type uuid, p_start date, p_end date, p_reason text default null, p_file text default null) returns uuid language plpgsql security definer set search_path = '' as $$
declare own boolean := coalesce(p_employee = public.hr_my_employee(), false); t public.hr_leave_types; v uuid;
begin
  if not own and not public.hr_is_admin() then raise exception 'لا تملك صلاحية تسجيل إجازة لغيرك' using errcode = '42501'; end if;
  if not exists (select 1 from public.employees where id = p_employee and status <> 'ended') then raise exception 'الموظف غير موجود أو انتهت خدمته'; end if;
  select * into t from public.hr_leave_types where id = p_type and active;
  if t.id is null then raise exception 'اختر نوع الإجازة'; end if;
  if p_start is null or p_end is null or p_end < p_start then raise exception 'نهاية الإجازة تسبق بدايتها'; end if;
  if p_end - p_start > 366 then raise exception 'المدة أطول من سنة'; end if;
  if own and p_start < public.hr_today() - 31 then raise exception 'الإجازة أقدم من شهر. يسجّلها مسؤول الموارد البشرية'; end if;
  if public.hr_count_days(p_start, p_end, t.counts) = 0 then raise exception 'هذه الأيام إجازة رسمية أو أسبوعية أصلاً'; end if;
  if p_file is not null and split_part(p_file, '/', 1) <> p_employee::text then raise exception 'مسار الملف لا يخص هذا الموظف'; end if;
  perform pg_advisory_xact_lock(hashtext('hr_leave' || p_employee));
  if exists (select 1 from public.hr_leaves where employee_id = p_employee and status in ('pending','approved') and daterange(start_day, end_day, '[]') && daterange(p_start, p_end, '[]')) then raise exception 'توجد إجازة أو طلب في هذه الأيام'; end if;
  insert into public.hr_leaves (employee_id, type_id, start_day, end_day, reason, file_path, status, requested_by, decided_by, decided_at)
  values (p_employee, p_type, p_start, p_end, nullif(btrim(p_reason), ''), p_file, case when own then 'pending' else 'approved' end, public.hr_me(), case when not own then public.hr_me() end, case when not own then now() end) returning id into v;
  return v;
end $$;
create or replace function public.hr_leave_balances() returns table (employee_id uuid, needs_opening boolean, as_of date, opening numeric, accrued numeric, used integer, pending integer, balance numeric, first_leave date)
language sql stable security definer set search_path = '' as $$
 select e.id, x.need, x.base, coalesce(o.days, 0), x.acc, coalesce(u.used, 0), coalesce(u.pend, 0), case when x.need or x.base is null then null else round(coalesce(o.days, 0) + x.acc - coalesce(u.used, 0), 1) end,
   (coalesce(e.start_date, e.hire_date) + make_interval(months => public.hr_setting('annual_leave_after_months')::int))::date
 from public.employees e left join public.hr_leave_opening o on o.employee_id = e.id
 cross join lateral (select coalesce(o.as_of, e.start_date, e.hire_date) as base) b
 cross join lateral (select b.base, o.employee_id is null and (b.base is null or b.base < (e.created_at at time zone 'Asia/Kuwait')::date - 31) as need,
   round(greatest(least(public.hr_today(), coalesce(e.ended_on, public.hr_today())) - b.base, 0) * public.hr_setting('annual_leave_days')::numeric / 365, 2) as acc) x
 left join lateral (select sum(public.hr_count_days(greatest(l.start_day, x.base + case when o.employee_id is null then 0 else 1 end), l.end_day, 'work')) filter (where l.status = 'approved')::int as used,
     sum(public.hr_count_days(greatest(l.start_day, x.base + case when o.employee_id is null then 0 else 1 end), l.end_day, 'work')) filter (where l.status = 'pending')::int as pend
   from public.hr_leaves l join public.hr_leave_types t on t.id = l.type_id and t.from_balance where l.employee_id = e.id and l.status in ('approved','pending')) u on true
 where public.hr_is_admin() or e.id = public.hr_my_employee() $$;
create or replace function public.hr_audit() returns trigger language plpgsql security definer set search_path = '' as $$
declare o jsonb := case when tg_op = 'UPDATE' then to_jsonb(old) else '{}' end; n jsonb := to_jsonb(new); c jsonb;
  hidden text[] := array['civil_id','number','address','emergency_name','emergency_phone','email','phone'];
begin
  select jsonb_object_agg(k, case when k = any(hidden) then to_jsonb('محجوب'::text) else jsonb_build_array(o->k, n->k) end) into c
  from jsonb_object_keys(n) k where n->k is distinct from o->k and k not in ('updated_at','created_at') and not (tg_op = 'INSERT' and n->k = 'null');
  if c is null then return null; end if;
  insert into public.hr_audit_log(actor, table_name, row_id, employee_id, action, changes)
  values (public.hr_me(), tg_table_name, coalesce(n->>'id', n->>'employee_id', n->>'app_user_id', n->>'key'),
          case when tg_table_name = 'employees' then (n->>'id')::uuid else (n->>'employee_id')::uuid end, lower(tg_op), c);
  return null;
end $$;
drop table public.hr_circular_reads, public.hr_circulars, public.hr_complaints, public.hr_request_events, public.hr_requests, public.hr_employee_shifts, public.hr_shifts;
drop function public.hr_save_leave_type(uuid,jsonb), public.hr_read_circular(uuid), public.hr_for_me(uuid), public.hr_withdraw_circular(uuid), public.hr_publish_circular(text,text,uuid), public.hr_answer_complaint(uuid,text,text), public.hr_complain(text,text,text), public.hr_seen(),
  public.hr_lead_opinion(text,uuid,boolean,text), public.hr_team_requests(), public.hr_cancel_request(uuid,text), public.hr_decide_request(uuid,boolean,text,integer), public.hr_request(uuid,text,jsonb), public.hr_apply_request(uuid), public.hr_request_unseen(), public.hr_request_track(),
  public.hr_set_excuse(uuid,date,boolean,text), public.hr_assign_shift(uuid[],uuid,date), public.hr_save_shift(uuid,jsonb), public.hr_recalc(uuid,date,date), public.hr_attendance_fill(), public.hr_place(uuid,date), public.hr_early(uuid,timestamptz,timestamptz), public.hr_permitted(uuid,date,time,time), public.hr_leave_days(uuid,date,date,text), public.hr_off(uuid,date), public.hr_shift_on(uuid,date);
alter table public.hr_attendance drop column early_minutes, drop column place, drop column excused, drop column excuse_note;
alter table public.hr_leaves drop column lead_ok, drop column lead_by, drop column lead_at, drop column lead_note, drop column seen_at;
alter table public.hr_attendance_fixes drop column seen_at;
alter table public.hr_departments drop column min_staff;
delete from public.hr_settings where key in ('early_grace','lead_review','ot_day_hours','ot_week_days','ot_year_hours','ot_year_days');
-- نوع «إجازة طارئة» يُحذف إن لم يُستعمل، وإلا يبقى موقوفاً
update public.hr_leave_types set active = false where name = 'إجازة طارئة';
delete from public.hr_leave_types t where name = 'إجازة طارئة' and not exists (select 1 from public.hr_leaves where type_id = t.id);
commit;
