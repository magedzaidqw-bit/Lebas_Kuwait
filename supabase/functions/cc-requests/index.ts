// وسيط آمن لبوابة الكول سنتر: يتحقق من دخول الموظف في مشروع lebas_kuwait ودوره،
// ثم يقرأ جدول requests بمفتاح الخدمة (الذي لا يغادر الخادم). يُنشر في مشروع بوت لباس (بلا تحقق JWT من المنصة، لأن الجلسة من مشروع آخر).
const MAIN_URL = "https://yfaxfwsguepysqhtzifd.supabase.co";
const MAIN_KEY = "sb_publishable_0QK8Ki285VMpOqofRF9kCw_Y0sPHUnO"; // مفتاح عام (نفسه الموجود في index.html)
const DB_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const CORS = {
  "Access-Control-Allow-Origin": "https://magedzaidqw-bit.github.io",
  "Access-Control-Allow-Headers": "authorization, content-type",
  "Access-Control-Allow-Methods": "GET, POST, DELETE, OPTIONS",
};

const reply = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json", "Cache-Control": "no-store" },
  });

type Staff = { id: string; full_name: string; role: string };
async function staff(req: Request): Promise<Staff | null> {
  const auth = req.headers.get("Authorization") || "";
  if (!auth.startsWith("Bearer ")) return null;
  const headers = { apikey: MAIN_KEY, Authorization: auth };
  const u = await fetch(`${MAIN_URL}/auth/v1/user`, { headers });
  if (!u.ok) return null;
  const { email } = await u.json();
  if (!email) return null;
  const p = await fetch(`${MAIN_URL}/rest/v1/app_users?select=id,full_name,role&email=eq.${encodeURIComponent(email)}`, { headers });
  if (!p.ok) return null;
  const rows = await p.json();
  return rows[0] ?? null;
}

// بوابة Supabase ترفض أحياناً مفتاح الخدمة نفسه لحظياً (PGRST303، رمز داخلي توقيته سابق لساعة القاعدة).
// الرفض يقع قبل تنفيذ أي شيء، فإعادة المحاولة آمنة للقراءة والكتابة.
async function dbFetch(url: string, init: RequestInit): Promise<Response> {
  for (const wait of [400, 1200]) {
    const r = await fetch(url, init);
    if (r.status !== 401) return r;
    console.warn("retry after 401", (await r.text()).slice(0, 120));
    await new Promise((done) => setTimeout(done, wait));
  }
  return fetch(url, init);
}

// الأرقام العربية والفارسية في البحث تُقرأ كأنها كُتبت بالإنجليزية
const latin = (v: string) => v.replace(/[٠-٩]/g, (d) => String(d.charCodeAt(0) - 0x660)).replace(/[۰-۹]/g, (d) => String(d.charCodeAt(0) - 0x6f0));

const isDay = (v: unknown): v is string => typeof v === "string" && /^\d{4}-\d{2}-\d{2}$/.test(v) && !isNaN(Date.parse(v));
const day = (v: unknown) => (isDay(v) ? v : null);
const num = (v: unknown) => (/^\d{1,15}$/.test(String(v ?? "")) ? Number(v) : null);

const dec = (v: unknown) => { const s = latin(String(v ?? "")).replace("٫", ".").trim(); return /^\d{1,5}(\.\d{1,3})?$/.test(s) ? Number(s) : null; };

// كل الحساب والكتابة في دوال القاعدة. رسائلها المكتوبة للمستخدم (P0001) تصل كما هي، وما عداها يُسجَّل ولا يُعرض
async function rpc(name: string, args: unknown, db: Record<string, string>) {
  const r = await dbFetch(`${DB_URL}/rest/v1/rpc/${name}`, { method: "POST", headers: { ...db, "Content-Type": "application/json" }, body: JSON.stringify(args) });
  if (r.ok) return reply(await r.json());
  const e = await r.json().catch(() => null);
  if (e?.code === "P0001") return reply({ message: e.message }, 400);
  console.error(name, r.status, e?.code, e?.message);
  return reply({ message: "تعذّر الوصول إلى الطلبات" }, 500);
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS });
  try {
    const me = await staff(req), role = me?.role;
    if (!me || (role !== "manager" && role !== "call_center")) return reply({ message: "غير مصرّح" }, 401);
    const db = { apikey: SERVICE_KEY, Authorization: `Bearer ${SERVICE_KEY}` };
    const params = new URL(req.url).searchParams;

    const view = req.method === "GET" ? params.get("view") : null;
    if (view === "days") return await rpc("cc_days", { p_from: day(params.get("from")) ?? "2000-01-01" }, db);
    if (view === "supply") return await rpc("cc_supplies", { p_from: day(params.get("from")) ?? "2000-01-01" }, db);
    if (view === "stock") return await rpc("cc_stock", {}, db);
    if (view === "ledger") return await rpc("cc_stock_ledger", { p_from: day(params.get("from")), p_to: day(params.get("to")) }, db);
    if (view === "report" && role !== "manager") return reply({ message: "التقرير للمدير فقط" }, 403);
    if (view === "report") return await rpc("cc_report", { p_from: day(params.get("from")), p_to: day(params.get("to")) }, db);
    if (view === "history") return await rpc("cc_history", { p_id: num(params.get("id")) }, db);
    if (view === "leads") {
      return await rpc("cc_leads", {
        p_from: day(params.get("from")), p_to: day(params.get("to")), p_kind: (params.get("kind") || "").slice(0, 10), p_open: params.get("open") === "1",
        p_page: Math.min(Math.max(num(params.get("page")) || 1, 1), 10000),
      }, db);
    }
    if (view === "list") {
      const raw = (params.get("q") || "").trim(), q = latin(raw).replace(/[^A-Za-z0-9-]/g, "").slice(0, 30);
      // بحث لا يبقى منه رقم ولا مرجع لا يعني «اعرض الكل»
      if (raw && !q) return reply({ rows: [], total: 0, page: 1, pageSize: 50 });
      return await rpc("cc_list", {
        p_q: q, p_gov: num(params.get("gov")), p_agent: num(params.get("agent")),
        p_state: (params.get("state") || "").slice(0, 30), p_from: day(params.get("from")), p_to: day(params.get("to")),
        p_page: Math.min(Math.max(num(params.get("page")) || 1, 1), 10000),
      }, db);
    }

    if (req.method === "POST") {
      const b = await req.json().catch(() => null);
      if (b?.action === "status") {
        const ids = Array.isArray(b.ids) ? b.ids.map(num) : null;
        if (ids?.includes(null)) return reply({ message: "رقم غير صالح" }, 400);
        return await rpc("cc_set_status", {
          p_ids: ids, p_day: day(b.day), p_agent: num(b.agent), p_max_id: num(b.max_id), p_status: String(b.status ?? ""),
          p_reason: b.reason ? String(b.reason).slice(0, 120) : null, p_to: day(b.to), p_by_id: me.id, p_by: me.full_name || role, p_role: role,
          p_note: b.note ? String(b.note).slice(0, 300) : null,
        }, db);
      }
      if (b?.action === "weight") {
        const id = num(b.id), weight = dec(b.weight), paid = dec(b.paid);
        if (id === null || weight === null || paid === null) return reply({ message: "اكتب الوزن والمبلغ أرقاماً فقط" }, 400);
        return await rpc("cc_weight_save", { p_id: id, p_weight: weight, p_paid: paid, p_by_id: me.id, p_by: me.full_name || role, p_role: role }, db);
      }
      if (b?.action === "supply") {
        const id = b.id == null ? null : num(b.id), gone = b.void === true, weight = dec(b.weight), blank = String(b.value ?? "").trim() === "", value = blank ? null : dec(b.value);
        if (b.id != null && id === null) return reply({ message: "رقم غير صالح" }, 400);
        if (gone && id === null) return reply({ message: "رقم غير صالح" }, 400);
        if (!gone && (weight === null || (!blank && value === null))) return reply({ message: "اكتب الوزن والقيمة أرقاماً فقط" }, 400);
        return await rpc("cc_supply_save", {
          p_id: id, p_supplier: String(b.supplier ?? "").slice(0, 80), p_day: day(b.day), p_weight: weight, p_value: value, p_note: b.note ? String(b.note).slice(0, 300) : null,
          p_void: gone, p_force: b.force === true, p_by_id: me.id, p_by: me.full_name || role, p_role: role,
        }, db);
      }
      if (b?.action === "ship") {
        const id = b.id == null ? null : num(b.id), gone = b.void === true, weight = dec(b.weight);
        if ((b.id != null || gone) && id === null) return reply({ message: "رقم غير صالح" }, 400);
        if (!gone && weight === null) return reply({ message: "اكتب الوزن أرقاماً فقط" }, 400);
        return await rpc("cc_ship_save", {
          p_id: id, p_day: day(b.day), p_weight: weight, p_note: b.note ? String(b.note).slice(0, 300) : null,
          p_void: gone, p_force: b.force === true, p_by_id: me.id, p_by: me.full_name || role, p_role: role,
        }, db);
      }
      if (b?.action === "count" || b?.action === "ship_at") {
        if (b.action === "ship_at" && role !== "manager") return reply({ message: "حد الشحن للمدير فقط" }, 403);
        const weight = dec(b.weight);
        if (weight === null) return reply({ message: "اكتب الوزن أرقاماً فقط" }, 400);
        if (b.action === "ship_at") return await rpc("cc_ship_at_save", { p_kg: weight, p_by: me.full_name || role, p_role: role }, db);
        return await rpc("cc_count_save", { p_day: day(b.day), p_weight: weight, p_note: b.note ? String(b.note).slice(0, 300) : null, p_by_id: me.id, p_by: me.full_name || role, p_role: role }, db);
      }
      if (b?.action === "add") {
        return await rpc("cc_add_request", {
          p_phone: latin(String(b.phone ?? "")).slice(0, 30), p_gov: num(b.gov), p_address: String(b.address ?? "").slice(0, 600), p_time: String(b.time ?? ""),
          p_source: String(b.source ?? "").slice(0, 60), p_note: b.note ? String(b.note).slice(0, 300) : null, p_force: b.force === true,
          p_by_id: me.id, p_by: me.full_name || role, p_role: role,
        }, db);
      }
      if (b?.action === "lead") {
        if (!/^\d{6,20}$/.test(String(b.phone ?? "")) || isNaN(Date.parse(b.seen))) return reply({ message: "رقم غير صالح" }, 400);
        return await rpc("cc_lead_save", {
          p_phone: String(b.phone), p_seen: String(b.seen), p_result: String(b.result ?? "").slice(0, 120), p_note: b.note ? String(b.note).slice(0, 300) : null,
          p_by_id: me.id, p_by: me.full_name || role, p_role: role,
        }, db);
      }
      if (b?.action === "settings") {
        if (role !== "manager") return reply({ message: "الإعداد للمدير فقط" }, 403);
        const end = b.day_end ? String(b.day_end) : null;
        if (end && !/^([01]\d|2[0-3]):[0-5]\d$/.test(end)) return reply({ message: "الوقت غير صحيح" }, 400);
        return await rpc("cc_save_settings", { p_day_end: end, p_off: Array.isArray(b.off_days) ? b.off_days.map(Number).filter(Number.isInteger) : [], p_by: me.full_name || role }, db);
      }
      return reply({ message: "طلب غير معروف" }, 400);
    }

    // الصيغة القديمة، تبقى حتى تتحدث كل الصفحات المفتوحة
    if (req.method === "GET") {
      const limit = Math.min(Math.max(Number(params.get("limit")) || 50, 1), 100);
      const select = "*,agents:assigned_agent_id(name,phone),governorates:governorate_id(name_ar)";
      const r = await dbFetch(`${DB_URL}/rest/v1/requests?select=${select}&order=id.desc&limit=${limit}`, { headers: db });
      if (!r.ok) {
        console.error("read failed", r.status, await r.text());
        return reply({ message: "تعذّرت قراءة الطلبات" }, 500);
      }
      return reply(await r.json());
    }

    if (req.method === "DELETE") {
      if (role !== "manager") return reply({ message: "الحذف للمدير فقط" }, 403);
      const id = params.get("id") || "";
      if (!/^\d+$/.test(id)) return reply({ message: "رقم غير صالح" }, 400);
      const r = await dbFetch(`${DB_URL}/rest/v1/requests?id=eq.${id}`, { method: "DELETE", headers: db });
      if (!r.ok) {
        console.error("delete failed", r.status, await r.text());
        return reply({ message: "تعذّر الحذف" }, 500);
      }
      return reply({ ok: true });
    }

    return reply({ message: "طريقة غير مدعومة" }, 405);
  } catch (e) {
    console.error(e);
    return reply({ message: "خطأ في الخادم" }, 500);
  }
});
