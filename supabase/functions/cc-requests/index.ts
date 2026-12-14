// وسيط آمن لبوابة الكول سنتر: يتحقق من دخول الموظف في مشروع lebas_kuwait ودوره،
// ثم يقرأ جدول requests بمفتاح الخدمة (الذي لا يغادر الخادم). يُنشر في مشروعي البوتين.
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

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS });
  try {
    const role = await staffRole(req);
    if (role !== "manager" && role !== "call_center") return reply({ message: "غير مصرّح" }, 401);
    const db = { apikey: SERVICE_KEY, Authorization: `Bearer ${SERVICE_KEY}` };
    const params = new URL(req.url).searchParams;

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
