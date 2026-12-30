-- طلبات ما بعد الدوام تظهر ضمن طلبات يوم وصولها ما دامت لم تُحسم. لا يتغير العدّاد ولا يوم العمل ولا أي بيانات.
begin;
create or replace function public.cc_list(p_q text, p_gov bigint, p_agent bigint, p_state text, p_from date, p_to date, p_page int) returns jsonb language sql stable set search_path = '' as $$
with m as materialized (select w.* from public.cc_work w where (coalesce(p_q, '') = '' or strpos(lower(coalesce(w.reference, '')), lower(p_q)) > 0 or strpos(coalesce(w.phone, ''), p_q) > 0)
   and (p_gov is null or w.governorate_id = p_gov) and (p_agent is null or w.assigned_agent_id = p_agent) and (coalesce(p_state, '') = '' or w.state = p_state)
   and (((p_from is null or w.due_day >= p_from) and (p_to is null or w.due_day <= p_to))
     -- ما وصل خارج الدوام ولم يُحسم بعد يظهر أيضاً في يوم وصوله، ليُسجَّل تنفيذه إن نُفّذ في يومه
     or (w.due_day > w.today and w.postpone_count = 0 and w.state = 'لم يُحسم' and (p_from is null or w.arrived >= p_from) and (p_to is null or w.arrived <= p_to)))),
pg as (select * from m order by id desc limit 50 offset (greatest(p_page, 1) - 1) * 50)
select jsonb_build_object('total', (select count(*) from m), 'page', p_page, 'pageSize', 50, 'rows', coalesce((select jsonb_agg(jsonb_build_object(
  'id', pg.id, 'reference', pg.reference, 'phone', pg.phone, 'address', pg.address, 'pickup_time', pg.pickup_time, 'created_at', pg.created_at, 'status', pg.state, 'due_day', pg.due_day, 'arrived', pg.arrived,
  'reason', pg.reason, 'note', pg.note, 'postpone_count', pg.postpone_count, 'mode', pg.mode, 'changed_by', pg.changed_by, 'changed_at', pg.changed_at,
  'source', d.source, 'added_by', d.by_name, 'added_note', d.note,
  'agents', case when a.id is not null then jsonb_build_object('name', a.name, 'phone', a.phone) end, 'governorates', case when g.id is not null then jsonb_build_object('name_ar', g.name_ar) end) order by pg.id desc)
  from pg left join public.agents a on a.id = pg.assigned_agent_id left join public.governorates g on g.id = pg.governorate_id left join public.cc_added d on d.request_id = pg.id), '[]')) $$;
commit;
