// وسيط آمن لبوابة الكول سنتر: يتحقق من دخول الموظف في مشروع lebas_kuwait ودوره،
// ثم يقرأ جدول requests بمفتاح الخدمة (الذي لا يغادر الخادم). يُنشر في مشروع بوت لباس (بلا تحقق JWT من المنصة، لأن الجلسة من مشروع آخر).
const MAIN_URL = "https://yfaxfwsguepysqhtzifd.supabase.co";
const MAIN_KEY = "sb_publishable_0QK8Ki285VMpOqofRF9kCw_Y0sPHUnO"; // مفتاح عام (نفسه الموجود في index.html)
const DB_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const CORS = {
  "Access-Control-Allow-Origin": "https://magedzaidqw-bit.github.io",
  "Access-Control-Allow-Headers": "authorization, content-type",
  "Access-Control-Allow-Methods": "GET, DELETE, OPTIONS",
};

const reply = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json", "Cache-Control": "no-store" },
  });

async function staffRole(req: Request): Promise<string | null> {
  const auth = req.headers.get("Authorization") || "";
  if (!auth.startsWith("Bearer ")) return null;
  const headers = { apikey: MAIN_KEY, Authorization: auth };
  const u = await fetch(`${MAIN_URL}/auth/v1/user`, { headers });
  if (!u.ok) return null;
  const { email } = await u.json();
  if (!email) return null;
  const p = await fetch(`${MAIN_URL}/rest/v1/app_users?select=role&email=eq.${encodeURIComponent(email)}`, { headers });
  if (!p.ok) return null;
  const rows = await p.json();
  return rows[0]?.role ?? null;
}

// اليوم بتوقيت الكويت (UTC+3 طوال السنة)
const kuwaitDay = (t: string | number) => new Date(new Date(t).getTime() + 3 * 3600000).toISOString().slice(0, 10);
const isDay = (v: string | null): v is string => !!v && /^\d{4}-\d{2}-\d{2}$/.test(v) && !isNaN(Date.parse(v));
const nextDay = (d: string) => new Date(Date.parse(d) + 86400000).toISOString().slice(0, 10);

// حدود التاريخ والمحافظة، من قيم مفحوصة فقط
function filters(params: URLSearchParams): string {
  const from = params.get("from"), to = params.get("to"), gov = params.get("gov") || "";
  let f = "";
  if (isDay(from)) f += `&created_at=gte.${from}T00:00:00%2B03:00`;
  if (isDay(to)) f += `&created_at=lt.${nextDay(to)}T00:00:00%2B03:00`;
  if (/^\d{1,6}$/.test(gov)) f += `&governorate_id=eq.${gov}`;
  return f;
}

// أعداد الطلبات لكل يوم ومحافظة. أعداد فقط: لا يخرج منها هاتف ولا عنوان.
async function dailyCounts(params: URLSearchParams, db: Record<string, string>) {
  const days = new Map<string, { d: string; n: number; phones: Set<string>; gov: Record<string, number> }>();
  const PAGE = 1000;
  let lastId = 0;
  for (;;) {
    const r = await fetch(
      `${DB_URL}/rest/v1/requests?select=id,created_at,phone,governorates:governorate_id(name_ar)&order=id.asc&id=gt.${lastId}&limit=${PAGE}${filters(params)}`,
      { headers: db },
    );
    if (!r.ok) throw new Error(`stats read failed ${r.status} ${await r.text()}`);
    const rows = await r.json();
    if (!rows.length) break;
    for (const x of rows) {
      const d = kuwaitDay(x.created_at);
      const day = days.get(d) ?? { d, n: 0, phones: new Set<string>(), gov: {} };
      const g = x.governorates?.name_ar ?? "غير محددة";
      day.n++;
      day.phones.add(x.phone ?? `#${x.id}`);
      day.gov[g] = (day.gov[g] ?? 0) + 1;
      days.set(d, day);
    }
    lastId = rows[rows.length - 1].id;
  }
  return [...days.values()].sort((a, b) => (a.d < b.d ? -1 : 1)).map(({ phones, ...x }) => ({ ...x, customers: phones.size }));
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS });
  try {
    const role = await staffRole(req);
    if (role !== "manager" && role !== "call_center") return reply({ message: "غير مصرّح" }, 401);
    const db = { apikey: SERVICE_KEY, Authorization: `Bearer ${SERVICE_KEY}` };
    const params = new URL(req.url).searchParams;

    if (req.method === "GET" && params.get("view") === "days") {
      const [days, g] = await Promise.all([
        dailyCounts(params, db),
        fetch(`${DB_URL}/rest/v1/governorates?select=id,name_ar&order=id`, { headers: db }),
      ]);
      return reply({ now: new Date().toISOString(), days, governorates: g.ok ? await g.json() : [] });
    }

    if (req.method === "GET" && params.get("view") === "list") {
      const PAGE = 50;
      const page = Math.min(Math.max(Math.trunc(Number(params.get("page"))) || 1, 1), 10000);
      // حروف وأرقام وشرطة فقط، حتى لا يغيّر نص البحث معنى الاستعلام
      const q = (params.get("q") || "").replace(/[^A-Za-z0-9-]/g, "").slice(0, 30);
      const select = "id,reference,phone,address,pickup_time,status,assigned_date,completed_at,created_at," +
        "agents:assigned_agent_id(name,phone),governorates:governorate_id(name_ar)";
      const search = q ? `&or=(reference.ilike.*${q}*,phone.ilike.*${q}*)` : "";
      const r = await fetch(
        `${DB_URL}/rest/v1/requests?select=${select}&order=id.desc&limit=${PAGE}&offset=${(page - 1) * PAGE}${filters(params)}${search}`,
        { headers: { ...db, Prefer: "count=exact" } },
      );
      if (r.status === 416) return reply({ rows: [], total: 0, page, pageSize: PAGE });
      if (!r.ok) {
        console.error("list failed", r.status, await r.text());
        return reply({ message: "تعذّرت قراءة الطلبات" }, 500);
      }
      const total = Number((r.headers.get("content-range") || "").split("/")[1]) || 0;
      return reply({ rows: await r.json(), total, page, pageSize: PAGE });
    }

    // الصيغة القديمة، تبقى حتى تتحدث كل الصفحات المفتوحة
    if (req.method === "GET") {
      const limit = Math.min(Math.max(Number(params.get("limit")) || 50, 1), 100);
      const select = "*,agents:assigned_agent_id(name,phone),governorates:governorate_id(name_ar)";
      const r = await fetch(`${DB_URL}/rest/v1/requests?select=${select}&order=id.desc&limit=${limit}`, { headers: db });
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
      const r = await fetch(`${DB_URL}/rest/v1/requests?id=eq.${id}`, { method: "DELETE", headers: db });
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
