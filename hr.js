// بوابة الموارد البشرية في لباس. الصلاحيات تفرضها قاعدة البيانات؛ ما هنا يخفي الأزرار فقط.
"use strict";
// صفحة قديمة محفوظة في المتصفح مع ملف جديد: تُطلب الصفحة الجديدة مرة واحدة
if (typeof loadMore !== "function" && !location.search.includes("v=4")) location.replace("hr.html?v=4" + location.hash);
const sb = supabase.createClient("https://yfaxfwsguepysqhtzifd.supabase.co", "sb_publishable_0QK8Ki285VMpOqofRF9kCw_Y0sPHUnO");
const $ = (s, r = document) => r.querySelector(s), $$ = (s, r = document) => [...r.querySelectorAll(s)];
const esc = s => String(s ?? "").replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const kwd = n => `<span class="kw"><span class="num">${Number(n).toLocaleString("en", { minimumFractionDigits: 3, maximumFractionDigits: 3 })}</span> د.ك</span>`;
const digits = s => String(s ?? "").replace(/[٠-٩]/g, d => "٠١٢٣٤٥٦٧٨٩".indexOf(d)).replace(/[۰-۹]/g, d => "۰۱۲۳۴۵۶۷۸۹".indexOf(d));
const norm = s => digits(s).toLowerCase().replace(/[أإآ]/g, "ا").replace(/ى/g, "ي").replace(/ة/g, "ه").replace(/[\u064B-\u0652\u0640]/g, "");
const TODAY = new Intl.DateTimeFormat("en-CA", { timeZone: "Asia/Kuwait" }).format(new Date());
const daysTo = d => Math.round((Date.parse(d) - Date.parse(TODAY)) / 864e5);
const fdate = d => d ? `<span class="num">${esc(d.slice(0, 10).split("-").reverse().join("/"))}</span>` : "";
const td = d => `\u2066${d.slice(0, 10).split("-").reverse().join("/")}\u2069`; // تاريخ داخل نص
const ftime = t => new Intl.DateTimeFormat("ar-KW-u-nu-latn", { timeZone: "Asia/Kuwait", dateStyle: "medium", timeStyle: "short" }).format(new Date(t));
const dayGen = n => n === 2 ? "يومين" : dayWord(n); // بعد «منذ» و«بعد»
const dayWord = n => n === 0 ? "اليوم" : n === 1 ? "يوم واحد" : n === 2 ? "يومان" : n <= 10 ? `${n} أيام` : `${n} يوماً`;

const ROLE = { manager: "المدير", supervisor: "مشرف", accountant: "محاسب", agent: "مندوب", call_center: "كول سنتر", partner: "شريك" };
const STATUS = { active: ["على رأس العمل", "ok"], on_leave: ["في إجازة", "y"], suspended: ["موقوف", "o"], ended: ["انتهت الخدمة", ""] };
const MODE = { fixed: "دوام ثابت", flexible: "دوام مرن", field: "ميداني", remote: "عن بُعد" };
const CONTRACT = { open: "غير محدد المدة", fixed: "محدد المدة", part_time: "دوام جزئي", temporary: "مؤقت" };
const CAT = { vehicle: "مركبة أو باص", phone: "هاتف", sim: "شريحة", scale: "ميزان", computer: "حاسب", key: "مفتاح", card: "بطاقة", other: "أخرى" };
const ASTAT = { available: ["متاحة", "ok"], assigned: ["بعهدة موظف", ""], maintenance: ["في الصيانة", "y"], lost: ["مفقودة", "r"], retired: ["مستبعدة", ""] };
const DSTAT = { pending: ["تنتظر المراجعة", "y"], current: ["سارية", "ok"], superseded: ["نسخة سابقة", ""], rejected: ["مرفوضة", "r"] };
const tag = ([t, c]) => `<span class="tag ${c}">${t}</span>`;
const opts = (o, v, blank) => (blank != null ? `<option value="">${blank}</option>` : "") + (Array.isArray(o) ? o : Object.entries(o)).map(([k, t]) => `<option value="${esc(k)}" ${String(k) === String(v ?? "") ? "selected" : ""}>${esc(Array.isArray(t) ? t[0] : t)}</option>`).join("");

let me, D = {}, photos = {}, ui = { emp: { q: "", dep: "", status: "", mode: "", sort: "employee_no", dir: 1 }, doc: { q: "", type: "", level: "" }, ast: { q: "", cat: "", status: "" }, att: { mode: "day", day: TODAY, month: TODAY.slice(0, 7) }, cal: { month: TODAY.slice(0, 7), dep: "" }, req: "" };

// ---------- البيانات ----------
async function all(table, order = "id") {
  let out = [];
  for (let i = 0; ; i += 1000) {
    const { data, error } = await sb.from(table).select("*").order(order).range(i, i + 999);
    if (error) throw error;
    out = out.concat(data);
    if (data.length < 1000) return out;
  }
}
async function rpc(fn, args) { const { data, error } = await sb.rpc(fn, args); if (error) throw error; return data; }
async function load() {
  const [emps, priv, terms, sal, docs, types, deps, titles, assets, asg, cash, users, settings, team, time, more, pay, agents] = await Promise.all([
    all("employees", "employee_no"), all("employee_private", "employee_id"), all("employment_terms", "start_date"), all("salary_components", "effective_from"),
    all("employee_documents", "created_at"), all("document_types", "sort"), all("hr_departments", "name"), all("hr_job_titles", "name"),
    all("hr_assets", "asset_no"), all("asset_assignments", "handed_on"), rpc("hr_cash_custodies"), me.admin ? rpc("hr_users") : [], me.admin ? all("hr_settings", "key") : [], me.leads ? rpc("hr_team_documents") : [], loadTime(), loadMore(), loadPay(),
    me.admin ? sb.from("agents").select("id,status").then(r => r.data || []) : []]);
  D = { emps, priv, terms, sal, docs, types, deps, titles, assets, asg, cash, users, settings, team, ...time, ...more, ...pay, gone: new Set(agents.filter(a => a.status === "inactive").map(a => a.id)) }; // دفعة واحدة، فلا تُرسم شاشة ببيانات ناقصة
  const by = a => Object.fromEntries(a.map(x => [x.id, x]));
  D.E = by(emps); D.T = by(types); D.DEP = by(deps); D.JT = by(titles); D.A = by(assets); D.U = by(users); D.P = Object.fromEntries(priv.map(x => [x.employee_id, x]));
  const paths = emps.map(e => e.photo_path).filter(p => p && !photos[p]);
  if (paths.length) { const { data } = await sb.storage.from("hr-files").createSignedUrls(paths, 3600); (data || []).forEach(x => { if (x.signedUrl) photos[x.path] = x.signedUrl; }); }
}
const set = (k, d) => (D.settings.find(s => s.key === k) || {}).value ?? d;
const alertDays = () => set("doc_alert_days", "90,60,30,15,7").split(",").map(Number).filter(n => n > 0).sort((a, b) => b - a);
// مستوى الوثيقة: أخضر، أصفر، برتقالي، أحمر، ومعه نص دائماً
function level(expiry) {
  if (!expiry) return { c: "ok", t: "بلا تاريخ انتهاء", n: Infinity };
  const n = daysTo(expiry), a = alertDays(), hot = a[a.length - 1], warm = a.filter(x => x <= 30)[0] ?? hot;
  if (n < 0) return { c: "r", t: `منتهية منذ ${dayGen(-n)}`, n };
  if (n <= hot) return { c: "r", t: n ? `تنتهي بعد ${dayGen(n)}` : "تنتهي اليوم", n };
  if (n <= warm) return { c: "o", t: `تنتهي بعد ${dayGen(n)}`, n };
  if (n <= a[0]) return { c: "y", t: `تنتهي بعد ${dayGen(n)}`, n };
  return { c: "ok", t: "سارية", n };
}
const no = e => String(e.employee_no).padStart(4, "0");
const title = e => D.JT[e.job_title_id]?.name || "";
const dep = e => D.DEP[e.department_id]?.name || "";
const live = () => D.emps.filter(e => e.status !== "ended");
const cur = (emp, type) => D.docs.find(d => d.employee_id === emp && d.status === "current" && (!type || D.T[d.type_id].name === type));
const held = emp => D.asg.filter(a => a.employee_id === emp && !a.returned_on);
const term = emp => D.terms.filter(t => t.employee_id === emp && t.start_date <= TODAY).pop() || D.terms.find(t => t.employee_id === emp);
function salary(emp, on = TODAY) { // آخر قيمة معتمدة لكل بند في التاريخ
  const m = {}; D.sal.filter(s => s.employee_id === emp && s.status === "approved" && s.effective_from <= on).forEach(s => m[s.label] = s);
  const l = Object.values(m).filter(s => +s.amount > 0 || s.kind === "basic"); return { lines: l, total: l.reduce((a, s) => a + Math.round(s.amount * 1000), 0) / 1000 };
}
const WFILE = { company: "على الشركة", external: "على شركة أخرى" };
const needs = (e, t) => !t?.external_only || e.work_file === "external"; // إذن العمل لا يلزم من ملفه على الشركة
const missingDocs = e => D.types.filter(t => t.required && needs(e, t) && !cur(e.id, t.name) && !D.docs.some(d => d.employee_id === e.id && d.type_id === t.id && d.status === "pending"));

// تكامل الوثائق والملف: الرقم المدني يُكتب مرة واحدة، في الملف أو مع البطاقة، ويظهر في الموضعين وفي النماذج
const CIVIL = "البطاقة المدنية", isCivil = d => D.T[d.type_id]?.name === CIVIL, docNo = d => d.number || (isCivil(d) && d.status === "current" ? D.P[d.employee_id]?.civil_id : "") || "";
function checkCivil(emp, typeId, n) {
  if (D.T[typeId]?.name !== CIVIL || !n) return; const old = D.P[emp]?.civil_id;
  if (!/^\d{12}$/.test(n)) throw new Error("الرقم المدني 12 رقماً."); if (old && old !== n) throw new Error("هذا الرقم يختلف عن الرقم المدني المسجل في ملف الموظف. راجع البطاقة، وصحّح الملف إن كان الخطأ فيه.");
}
async function savePrivate(emp, v) { ok(await (D.P[emp] ? sb.from("employee_private").update(v).eq("employee_id", emp) : sb.from("employee_private").insert({ employee_id: emp, ...v }))); D.P[emp] = { employee_id: emp, ...D.P[emp], ...v }; }
const linkCivil = async (emp, typeId, n) => { if (me.admin && n && D.T[typeId]?.name === CIVIL && !D.P[emp]?.civil_id) await savePrivate(emp, { civil_id: n }); };
const paidStaff = e => D.sal.some(s => s.employee_id === e.id && s.status !== "rejected");
const lacks = e => [[!D.P[e.id]?.civil_id, "الرقم المدني"], [!D.P[e.id]?.nationality, "الجنسية"], [!e.hire_date && paidStaff(e), "تاريخ التعيين"]].filter(x => x[0]).map(x => x[1]);

function attention() {
  const L = [], push = (rank, c, label, text, sub, href) => L.push({ rank, c, label, text, sub, href });
  if (me.admin) {
    timeAttention(push); moreAttention(push); payAttention(push);
    const L0 = live().filter(e => lacks(e).length); if (L0.length) push(3, "y", "بيانات ناقصة", `${L0.length === 1 ? "موظف واحد" : L0.length === 2 ? "موظفان" : `${L0.length} ${L0.length < 11 ? "موظفين" : "موظفاً"}`} بلا رقم مدني أو جنسية أو تاريخ تعيين`, "اكتبها مرة واحدة وصورة البطاقة أمامك، فتظهر في كل النماذج", "#/data");
    D.sal.filter(s => s.status === "pending").forEach(s => push(1, "y", "ينتظر الاعتماد", `${s.label} لـ${D.E[s.employee_id].full_name_ar}`, `${Number(s.amount).toFixed(3)} د.ك اعتباراً من ${td(s.effective_from)}`, salCan(s) ? "#/salaries" : `#/employees/${s.employee_id}/salary`));
    D.docs.filter(d => d.status === "pending").forEach(d => push(1, "y", "تنتظر المراجعة", `${D.T[d.type_id].name} رفعها ${D.E[d.employee_id].full_name_ar}`, "راجع الملف ثم اعتمده أو ارفضه مع السبب", `#/employees/${d.employee_id}/docs`));
    live().forEach(e => {
      D.docs.filter(d => d.employee_id === e.id && d.status === "current" && d.expiry_date).forEach(d => { const v = level(d.expiry_date); if (v.c !== "ok") push(v.n < 0 ? 0 : 2 + v.n / 1000, v.c, v.t, `${D.T[d.type_id].name}، ${e.full_name_ar}`, `تاريخ الانتهاء ${td(d.expiry_date)}`, `#/employees/${e.id}/docs`); });
      const t = term(e.id);
      if (t?.end_date && daysTo(t.end_date) <= +set("contract_alert_days", 90)) { const n = daysTo(t.end_date); push(n < 0 ? 0 : 2 + n / 1000, n <= 30 ? "o" : "y", n < 0 ? `انتهى منذ ${dayGen(-n)}` : `ينتهي بعد ${dayGen(n)}`, `عقد ${e.full_name_ar}`, `تاريخ الانتهاء ${td(t.end_date)}`, `#/employees/${e.id}/job`); }
      if (t?.probation_end && daysTo(t.probation_end) >= 0 && daysTo(t.probation_end) <= +set("probation_alert_days", 21)) push(2 + daysTo(t.probation_end) / 1000, "y", `تنتهي بعد ${dayGen(daysTo(t.probation_end))}`, `فترة تجربة ${e.full_name_ar}`, "قرر التثبيت أو الإنهاء قبل هذا التاريخ", `#/employees/${e.id}/job`);
      const m = missingDocs(e); if (m.length) push(4, "", "ملف ناقص", e.full_name_ar, `لم تُرفع: ${m.map(x => x.name).join("، ")}`, `#/employees/${e.id}/docs`);
    });
    D.asg.filter(a => !a.returned_on && !a.confirmed_at && D.E[a.employee_id].app_user_id).forEach(a => push(3, "", "بلا تأكيد استلام", `${D.A[a.asset_id].name}، ${D.E[a.employee_id].full_name_ar}`, `سُلّمت في ${td(a.handed_on)}`, `#/employees/${a.employee_id}/assets`));
  } else if (me.employee_id) {
    if (me.accountant) deskAttention(push); myNews(push);
    D.docs.filter(d => d.employee_id === me.employee_id && d.status === "current" && d.expiry_date).forEach(d => { const v = level(d.expiry_date); if (v.c !== "ok") push(v.n, v.c, v.t, D.T[d.type_id].name, "ارفع النسخة المجددة حين تستلمها", "#/me"); });
    held(me.employee_id).filter(a => !a.confirmed_at).forEach(a => push(-1, "y", "تنتظر تأكيدك", D.A[a.asset_id].name, "أكد أنك استلمتها بالحالة المكتوبة", "#/me"));
    D.docs.filter(d => d.employee_id === me.employee_id && d.status === "rejected" && !D.docs.some(x => x.employee_id === d.employee_id && x.type_id === d.type_id && x.created_at > d.created_at)).forEach(d => push(0, "r", "رُفضت", D.T[d.type_id].name, d.review_note, "#/me"));
  }
  return L.sort((a, b) => a.rank - b.rank);
}

// ---------- قطع مشتركة ----------
const av = (e, x = "") => photos[e.photo_path] ? `<img class="av ${x}" src="${esc(photos[e.photo_path])}" alt="" />` : `<span class="av ${x}" aria-hidden="true">${esc([...e.full_name_ar.trim()][0])}</span>`;
const person = e => `<div class="per">${av(e)}<div>${me.admin || me.accountant ? `<a href="#/employees/${e.id}">${esc(e.full_name_ar)}</a>` : `<b>${esc(e.full_name_ar)}</b>`}<small>${esc([title(e), dep(e)].filter(Boolean).join("، ") || "لم يحدد المسمى")}</small></div></div>`;
const empty = (t, s, b = "") => `<div class="empty"><b>${t}</b>${s}${b ? `<br>${b}` : ""}</div>`;
const field = (t, v) => `<div><dt>${t}</dt><dd class="${v ? "" : "no"}">${v || "غير مسجل"}</dd></div>`;
const head = (t, s, a = "") => `<div class="head"><div><h1>${t}</h1>${s ? `<p>${s}</p>` : ""}</div><div class="acts">${a}</div></div>`;
const attList = l => `<ul class="att">${l.map(a => `<li><div><a href="${a.href}"><b>${esc(a.text)}</b></a><small>${esc(a.sub || "")}</small></div><span class="tag ${a.c}">${esc(a.label)}</span><a class="btn g s" href="${a.href}" aria-label="فتح ${esc(a.text)}">فتح</a></li>`).join("")}</ul>`;
function toast(t, bad) { const e = $("#toast"); e.textContent = t; e.className = "on" + (bad ? " r" : ""); clearTimeout(toast.t); toast.t = setTimeout(() => e.className = "", bad ? 6000 : 3200); }
function msg(e) {
  const m = e?.message || String(e);
  if (/iban_key/.test(m)) return "هذا الآيبان مسجل لموظف آخر.";
  if (/employee_private_civil_id/.test(m)) return "هذا الرقم المدني مسجل لموظف آخر.";
  if (/civil_id_check/.test(m)) return "الرقم المدني يتكون من 12 رقماً.";
  if (/app_user_id_key/.test(m)) return "هذا الحساب مرتبط بموظف آخر.";
  if (/agent_id_key/.test(m)) return "سجل المندوب هذا مرتبط بموظف آخر.";
  if (/employment_terms_employee_id_start_date/.test(m)) return "يوجد عقد يبدأ في التاريخ نفسه.";
  if (/salary_components/.test(m) && e.code === "23505") return "يوجد بند بالاسم والتاريخ نفسيهما.";
  if (e?.code === "23505") return "هذه القيمة مسجلة من قبل.";
  if (e?.code === "23514") return "إحدى القيم غير صحيحة. راجع التواريخ والمبالغ.";
  if (e?.code === "42501" && !/[ء-ي]/.test(m)) return "لا تملك صلاحية هذه العملية.";
  if (/exceeded the maximum/.test(m)) return "الملف أكبر من 10 ميغابايت.";
  if (/fetch|network/i.test(m)) return "تعذر الاتصال. تحقق من الإنترنت ثم أعد المحاولة.";
  return /[ء-ي]/.test(m) ? m : "تعذر الحفظ. أعد المحاولة، وإن تكرر فأبلغ المدير.";
}

// ---------- الملفات ----------
const KINDS = { "image/jpeg": ["jpg", [0xff, 0xd8, 0xff]], "image/png": ["png", [0x89, 0x50, 0x4e, 0x47]], "image/webp": ["webp", [0x52, 0x49, 0x46, 0x46]], "application/pdf": ["pdf", [0x25, 0x50, 0x44, 0x46]] };
async function upload(emp, file, kind) {
  if (file.size > 10485760) throw new Error("الملف أكبر من 10 ميغابايت.");
  const b = new Uint8Array(await file.slice(0, 4).arrayBuffer()), type = Object.keys(KINDS).find(k => KINDS[k][1].every((x, i) => b[i] === x));
  if (!type || (kind === "photo" && type === "application/pdf")) throw new Error(kind === "photo" ? "اختر صورة JPG أو PNG." : "الملف ليس صورة أو PDF سليماً.");
  let body = file, t = type;
  if (type !== "application/pdf") { // تصغير الصورة، ويزيل بيانات الموقع المخزنة فيها
    const im = await createImageBitmap(file), max = kind === "photo" ? 512 : 2000, k = Math.min(1, max / Math.max(im.width, im.height)), c = document.createElement("canvas");
    c.width = im.width * k; c.height = im.height * k; c.getContext("2d").drawImage(im, 0, 0, c.width, c.height); body = await new Promise(r => c.toBlob(r, "image/jpeg", .86)); t = "image/jpeg";
  }
  const path = `${emp}/${kind}-${crypto.randomUUID()}.${KINDS[t][0]}`;
  const { error } = await sb.storage.from("hr-files").upload(path, body, { contentType: t }); if (error) throw error;
  return path;
}
async function openFile(path) {
  const w = window.open("", "_blank"); const { data, error } = await sb.storage.from("hr-files").createSignedUrl(path, 60);
  if (error) { w?.close(); return toast("تعذر فتح الملف.", true); } if (w) { w.opener = null; w.location = data.signedUrl; } else location.href = data.signedUrl;
}
function csv(name, headers, rows) {
  const c = v => { let s = String(v ?? "").replace(/<[^>]+>/g, ""); if (/^[=+\-@\t\r]/.test(s)) s = "'" + s; return `"${s.replace(/"/g, '""')}"`; };
  const a = document.createElement("a"); a.href = URL.createObjectURL(new Blob(["\ufeff" + [headers, ...rows].map(r => r.map(c).join(",")).join("\r\n")], { type: "text/csv;charset=utf-8" })); a.download = `${name}-${TODAY}.csv`; a.click(); setTimeout(() => URL.revokeObjectURL(a.href), 2000);
}
const who = () => me.name || ROLE[me.role];
const printDoc = (title, body, o = {}) => LebasReport.print({ title, body, by: who(), ...o });
const PB = act => `<button class="btn g" data-act="${act}">طباعة</button>`;

// ---------- الشاشات ----------
function vHome() {
  const L = attention(), E = live(), n = s => E.filter(e => st(e) === s).length, lv = { ok: 0, y: 0, o: 0, r: 0 };
  const docs = D.docs.filter(d => d.status === "current" && d.expiry_date && D.E[d.employee_id].status !== "ended"); docs.forEach(d => lv[level(d.expiry_date).c]++);
  const pay = E.reduce((a, e) => a + Math.round(salary(e.id).total * 1000), 0) / 1000, noPay = E.filter(e => !salary(e.id).lines.length).length;
  const dc = D.deps.map(d => [d, E.filter(e => e.department_id === d.id).length]).filter(x => x[1]).sort((a, b) => b[1] - a[1]), mx = Math.max(1, ...dc.map(x => x[1]));
  if (!D.emps.length) return head("الموارد البشرية") + `<div class="panel">${empty("لا يوجد موظفون بعد", "ابدأ بإضافة أول موظف. ستظهر المؤشرات والتنبيهات من بياناته.", `<button class="btn" data-act="emp-new">إضافة موظف</button>`)}</div>`;
  const NAMES = { r: `منتهية أو خلال ${alertDays().at(-1)} أيام`, o: "خلال 30 يوماً", y: `خلال ${alertDays()[0]} يوماً`, ok: "سارية" };
  return head("الموارد البشرية", new Intl.DateTimeFormat("ar-KW-u-nu-latn", { timeZone: "Asia/Kuwait", dateStyle: "full" }).format(new Date()), `<button class="btn" data-act="emp-new">إضافة موظف</button>${PB("home-print")}`) + `
  <div class="kpis"><a href="#/employees"><b>${E.length}</b><span>في الخدمة</span></a><a href="#/employees/s/on_leave"><b>${n("on_leave")}</b><span>في إجازة</span></a><a href="#/assets/assigned"><b>${D.assets.filter(a => a.status === "assigned").length}</b><span>عهدة بحوزة الموظفين</span></a><a href="#/salaries"><b><span class="num" style="all:unset">${pay.toLocaleString("en", { minimumFractionDigits: 3 })}</span></b><span>د.ك رواتب تعاقدية شهرياً${noPay ? ` (بلا راتب معتمد: ${noPay})` : ""}</span></a></div>
  <div class="cols"><div><section class="panel"><h2>يحتاج إلى اهتمامك اليوم${L.length ? ` (${L.length})` : ""}</h2>${L.length ? attList(L.slice(0, 7)) + (L.length > 7 ? `<button class="btn g" data-act="bell">عرض الكل</button>` : "") : empty("لا شيء ينتظرك", "الوثائق سارية ولا طلبات معلقة.")}</section>
  <section class="panel"><h2>جاهزية المناديب</h2>${ready()}</section></div>
  <div>${homeToday()}<section class="panel"><h2>صلاحية الوثائق</h2>${docs.length ? `<div class="seg">${["r", "o", "y", "ok"].filter(k => lv[k]).map(k => `<a class="${k}" style="flex:${lv[k]}" href="#/documents/${k}" title="${NAMES[k]}: ${lv[k]}" aria-label="${NAMES[k]}: ${lv[k]}"></a>`).join("")}</div><div class="leg">${["r", "o", "y", "ok"].map(k => `<a href="#/documents/${k}"><span class="tag ${k}">${NAMES[k]}</span><b>${lv[k]}</b></a>`).join("")}</div>` : empty("لا وثائق بعد", "ارفع وثائق الموظفين لتظهر صلاحيتها هنا.")}</section>
  <section class="panel"><h2>الموظفون حسب القسم</h2><div class="bars">${dc.map(([d, c]) => `<a href="#/employees/d/${d.id}" title="${esc(d.name)}: ${c}"><span>${esc(d.name)}</span><i style="width:${c / mx * 100}%"></i><b>${c}</b></a>`).join("") || "لم تُحدد الأقسام بعد."}</div></section>
  <section class="panel"><h2>آخر مسير رواتب</h2>${(r => r ? `<a href="#/payroll/${r.month.slice(0, 7)}"><b>${mname(r.month.slice(0, 7))}</b></a> ${tag(RUN[r.status])}<p style="margin:6px 0 0">الصافي ${kwd(runNet(r))}</p>` : `<p style="margin:0">لم يُعد أي مسير بعد. <a href="#/payroll">إعداد المسير</a></p>`)(D.runs.at(-1))}</section></div></div>`;
}
// كل ما يحتاجه المندوب ليخرج إلى الميدان
function ready() {
  const f = live().filter(e => e.agent_id || (e.work_mode === "field" && title(e) === "مندوب")); if (!f.length) return empty("لا مناديب مسجلون", "اربط الموظف بسجل المندوب ليظهر هنا.");
  return `<div class="tw"><table class="st"><thead><tr><th class="p">المندوب</th><th class="p">رخصة القيادة</th><th class="p">إذن العمل</th><th class="p">المركبة</th><th class="p">الهاتف</th></tr></thead><tbody>${f.map(e => {
    const doc = t => { const d = cur(e.id, t); if (!d) return needs(e, D.types.find(x => x.name === t)) ? tag(["غير مرفوعة", "r"]) : tag(["على ملف الشركة", ""]); const v = level(d.expiry_date); return `<span class="tag ${v.c}">${v.t}</span>`; };
    const as = c => { const a = held(e.id).find(x => D.A[x.asset_id].category === c); return a ? `<span class="tag ok">${esc(D.A[a.asset_id].name)}</span>` : tag(["لم تُسلَّم", ""]); };
    return `<tr><td class="per-c">${person(e)}</td><td data-l="رخصة القيادة">${doc("رخصة القيادة")}</td><td data-l="إذن العمل">${doc("إذن العمل")}</td><td data-l="المركبة">${as("vehicle")}</td><td data-l="الهاتف">${as("phone")}</td></tr>`; }).join("")}</tbody></table></div>`;
}
const EC = { employee_no: ["الرقم", e => e.employee_no], full_name_ar: ["الموظف", e => e.full_name_ar], dep: ["القسم", dep], hire_date: ["التعيين", e => e.hire_date || ""], status: ["الحالة", e => STATUS[st(e)][0]] };
function empRows() {
  const f = ui.emp, q = norm(f.q);
  return D.emps.filter(e => (!q || norm([e.full_name_ar, e.full_name_en, e.phone, no(e), title(e), dep(e), D.P[e.id]?.civil_id].join(" ")).includes(q)) && (!f.dep || e.department_id === f.dep) && (f.status ? st(e) === f.status : e.status !== "ended") && (!f.mode || e.work_mode === f.mode))
    .sort((a, b) => { const g = EC[f.sort][1], x = g(a), y = g(b); return (typeof x === "number" ? x - y : String(x).localeCompare(String(y), "ar")) * f.dir; });
}
function empTable() {
  const R = empRows(), f = ui.emp; if (!R.length) return D.emps.length ? empty("لا نتائج", "غيّر البحث أو أزل المرشحات.") : empty("لا يوجد موظفون بعد", "أضف أول موظف لتبدأ.", me.admin ? `<button class="btn" data-act="emp-new">إضافة موظف</button>` : "");
  return `<div class="tw"><table class="st"><thead><tr>${Object.entries(EC).map(([k, [t]]) => `<th aria-sort="${f.sort === k ? (f.dir > 0 ? "ascending" : "descending") : "none"}"><button data-act="sort" data-k="${k}">${t}${f.sort === k ? (f.dir > 0 ? " ▲" : " ▼") : ""}</button></th>`).join("")}${me.admin ? '<th class="p">الوثائق</th>' : '<th class="p">الراتب المعتمد</th>'}</tr></thead><tbody>${R.map(e => {
    const w = D.docs.filter(d => d.employee_id === e.id && d.status === "current" && d.expiry_date).map(d => level(d.expiry_date)).sort((a, b) => a.n - b.n)[0], m = missingDocs(e).length;
    return `<tr class="go" data-href="#/employees/${e.id}"><td data-l="الرقم" class="num">${no(e)}</td><td class="per-c">${person(e)}</td><td data-l="القسم">${esc(dep(e))}</td><td data-l="التعيين">${fdate(e.hire_date)}</td><td data-l="الحالة">${tag(STATUS[st(e)])}</td><td data-l="${me.admin ? "الوثائق" : "الراتب المعتمد"}">${me.admin ? (w && w.c !== "ok" ? `<span class="tag ${w.c}">${w.t}</span>` : m ? tag([`ينقصه ${m}`, ""]) : tag(["مكتملة", "ok"])) : salary(e.id).lines.length ? kwd(salary(e.id).total) : "غير مسجل"}</td></tr>`; }).join("")}</tbody></table></div>`;
}
function vEmployees() {
  const f = ui.emp;
  return head("الموظفون", `${live().length} في الخدمة`, `${me.admin ? `<button class="btn" data-act="emp-new">إضافة موظف</button><a class="btn g" href="#/data">إكمال البيانات</a><a class="btn g" href="#/org">الهيكل التنظيمي</a>` : ""}<button class="btn g" data-act="emp-csv">تصدير Excel</button><button class="btn g" data-act="emp-print">طباعة</button>`) + `<section class="panel"><div class="filters" data-f="emp"><input type="search" name="q" value="${esc(f.q)}" placeholder="الاسم أو الرقم أو الهاتف" aria-label="بحث في الموظفين" /><select name="dep" aria-label="القسم">${opts(D.deps.map(d => [d.id, d.name]), f.dep, "كل الأقسام")}</select><select name="status" aria-label="الحالة">${opts(STATUS, f.status, "كل من في الخدمة")}</select><select name="mode" aria-label="نوع الدوام">${opts(MODE, f.mode, "كل أنواع الدوام")}</select></div><div id="list">${empTable()}</div></section>`;
}
async function vData(id) {
  const L = id ? D.emps.filter(e => e.id === id) : live().filter(e => lacks(e).length), card = e => D.docs.filter(d => d.employee_id === e.id && isCivil(d) && d.status === "current" && d.file_path).pop(), paths = L.map(card).filter(Boolean).map(d => d.file_path), url = {};
  if (paths.length) { const { data } = await sb.storage.from("hr-files").createSignedUrls(paths, 3600); (data || []).forEach(x => { if (x.signedUrl) url[x.path] = x.signedUrl; }); }
  const pic = e => { const d = card(e), u = d && url[d.file_path]; return !d ? `<div class="note">لم تُرفع بطاقته المدنية بعد.</div><button type="button" class="btn g s" data-act="doc-new" data-id="${e.id}" data-type="${D.types.find(t => t.name === CIVIL)?.id || ""}">رفع البطاقة</button>` : !u ? `<div class="note r">تعذر عرض البطاقة.</div>` : `${/\.pdf$/i.test(d.file_path) ? `<iframe src="${esc(u)}#toolbar=0&view=FitH" title="بطاقة ${esc(e.full_name_ar)}"></iframe>` : `<img src="${esc(u)}" alt="بطاقة ${esc(e.full_name_ar)}" />`}<button type="button" class="btn g s" data-act="file" data-path="${esc(d.file_path)}">فتح البطاقة بحجم أكبر</button>${D.P[e.id]?.civil_id ? "" : `<button type="button" class="btn s" data-act="civil-read" data-id="${e.id}" data-url="${esc(u)}">اقرأ الرقم من البطاقة</button><p class="hint" role="status"></p>`}`; };
  return head("إكمال بيانات الموظفين", "اكتب ما في البطاقة مرة واحدة، فيظهر في ملف الموظف ووثائقه وكل النماذج.", `<a class="btn g" href="#/employees">رجوع إلى الموظفين</a>`) + (L.length ? L.map(e => { const p = D.P[e.id] || {}, m = lacks(e);
    return `<section class="panel fillc"><div class="pic">${pic(e)}</div><form data-fill="${e.id}" novalidate><h2>${esc(e.full_name_ar)}</h2><p>${m.length ? `ينقصه: ${m.join("، ")}` : "بياناته الأساسية مكتملة."}</p><div class="f">${inp("full_name_ar", "الاسم كما في البطاقة", e.full_name_ar, "required data-w")}${inp("civil_id", "الرقم المدني", p.civil_id, 'inputmode="numeric" pattern="[0-9٠-٩]{12}" autocomplete="off" dir="ltr"', "12 رقماً")}${inp("nationality", "الجنسية", p.nationality)}${inp("hire_date", "تاريخ التعيين", e.hire_date, 'type="date"')}${sel("manager_id", "المدير المباشر", live().filter(x => x.id !== e.id).map(x => [x.id, x.full_name_ar]), e.manager_id, "بلا")}${inp("branch", "مكان العمل", e.branch)}${inp("address", "عنوان السكن", p.address, "data-w")}</div><div class="err" role="alert"></div><button class="btn" type="submit">حفظ</button></form></section>`; }).join("") : `<section class="panel">${empty("بيانات الموظفين مكتملة", "الرقم المدني والجنسية وتاريخ التعيين مسجلة لكل من في الخدمة.")}</section>`);
}
document.addEventListener("submit", async ev => {
  const f = ev.target.closest("[data-fill]"); if (!f) return; ev.preventDefault();
  const id = f.dataset.fill, e = D.E[id], p = D.P[id] || {}, err = $(".err", f), b = $("[type=submit]", f), bad = $$("input,select", f).find(i => !i.checkValidity());
  if (bad) { err.textContent = bad.name === "civil_id" ? "الرقم المدني 12 رقماً." : `أكمل خانة ${bad.closest("label").childNodes[0].textContent.replace("*", "").trim()}.`; return bad.focus(); }
  const v = {}; new FormData(f).forEach((x, k) => v[k] = x.trim() === "" ? null : digits(x.trim())); const diff = (o, ks) => Object.fromEntries(ks.filter(k => (o[k] ?? null) !== v[k]).map(k => [k, v[k]])), P = diff(p, ["civil_id", "nationality", "address"]), E = diff(e, ["full_name_ar", "hire_date", "manager_id", "branch"]);
  if (!Object.keys(P).length && !Object.keys(E).length) return toast("لم يتغير شيء."); b.disabled = true; err.textContent = "";
  try { // الملف أولاً: خطأ الرقم المدني المكرر يظهر قبل أن يتغير شيء
    if (Object.keys(P).length) await savePrivate(id, P); if (Object.keys(E).length) ok(await sb.from("employees").update(E).eq("id", id));
    const keep = $$("[data-fill]").filter(x => x !== f).map(x => [x.dataset.fill, [...new FormData(x)]]); await refresh(); keep.forEach(([k, F]) => { const x = $(`[data-fill="${k}"]`); if (x) F.forEach(([n, w]) => { if (x.elements[n]) x.elements[n].value = w; }); }); toast("حُفظت البيانات.");
  } catch (x) { if (!/[ء-ي]/.test(x?.message)) console.error(x); err.textContent = msg(x); b.disabled = false; }
});
async function readCards() { for (const b of $$("[data-act=civil-read]")) if (b.isConnected && !b.disabled) await ACT["civil-read"](b, true); } // تُقرأ البطاقات تباعاً عند فتح الصفحة
function vOrg() {
  const E = live(), kids = p => E.filter(e => (E.some(x => x.id === e.manager_id) ? e.manager_id : null) === p), tree = p => { const k = kids(p); return k.length ? `<ul>${k.map(e => `<li>${person(e)}${tree(e.id)}</li>`).join("")}</ul>` : ""; };
  return head("الهيكل التنظيمي", "مبني على خانة المدير المباشر في ملف كل موظف", `<a class="btn g" href="#/employees">رجوع إلى الموظفين</a>`) + `<section class="panel tw">${E.length ? tree(null).replace("<ul>", '<ul class="org" style="border:0;margin:0;padding:0">') : empty("لا يوجد موظفون بعد", "")}</section>`;
}
const salCan = x => x.status === "pending" && x.employee_id !== me.employee_id && (me.manager || (me.admin && D.U[D.E[x.employee_id].app_user_id]?.role === "manager"));
const salBtns = x => salCan(x) ? `<span class="acts"><button class="btn s" data-act="sal-ok" data-id="${x.id}">اعتماد</button><button class="btn r s" data-act="sal-no" data-id="${x.id}">رفض</button></span>` : "";
function salQueue() {
  const Q = D.sal.filter(salCan).sort((a, b) => D.E[a.employee_id].employee_no - D.E[b.employee_id].employee_no); if (!Q.length) return "";
  return `<section class="panel" id="sal-queue"><h2>رواتب تنتظر اعتمادك: <span class="num">${Q.length}</span></h2><p>اعتماد الراتب نهائي. لتغييره بعد ذلك يُضاف بند جديد بتاريخ جديد.</p><div class="tw"><table class="st"><thead><tr><th class="p">الموظف</th><th class="p">البند</th><th class="p">المبلغ</th><th class="p">يسري من</th><th></th></tr></thead><tbody>${Q.map(x => `<tr><td class="per-c">${person(D.E[x.employee_id])}</td><td data-l="البند">${esc(x.label)}</td><td data-l="المبلغ"><b>${kwd(x.amount)}</b></td><td data-l="يسري من">${fdate(x.effective_from)}</td><td>${salBtns(x)}</td></tr>`).join("")}</tbody></table></div></section>`;
}
function vSalaries() {
  const E = live(), months = [...Array(12)].map((_, i) => { const d = new Date(Date.UTC(+TODAY.slice(0, 4), +TODAY.slice(5, 7) - 11 + i, 0)); return d.toISOString().slice(0, 10); });
  const T = months.map(m => D.emps.filter(e => (!e.ended_on || e.ended_on > m)).reduce((a, e) => a + Math.round(salary(e.id, m).total * 1000), 0) / 1000), mx = Math.max(1, ...T);
  return head("الرواتب التعاقدية", "القيم المعتمدة في ملفات الموظفين. ليست مسيّر رواتب ولا مبالغ مصروفة.", `<button class="btn g" data-act="sal-csv">تصدير Excel</button>${PB("sal-print")}`) + payTabs("salaries") + salQueue() + `<section class="panel"><h2>الإجمالي في نهاية كل شهر</h2><div class="bars">${months.map((m, i) => `<a style="grid-template-columns:70px 1fr 90px" title="${m.slice(0, 7)}: ${T[i].toFixed(3)} د.ك"><span class="num">${m.slice(0, 7)}</span><i style="width:${T[i] / mx * 100}%"></i><b class="num">${T[i].toFixed(3)}</b></a>`).join("")}</div></section>
  <section class="panel"><div class="tw"><table class="st"><thead><tr><th class="p">الموظف</th><th class="p">الأساسي</th><th class="p">البدلات</th><th class="p">الإجمالي</th></tr></thead><tbody>${E.map(e => { const s = salary(e.id), b = +(s.lines.find(l => l.kind === "basic")?.amount || 0); return `<tr class="go" data-href="#/employees/${e.id}/salary"><td class="per-c">${person(e)}</td><td data-l="الأساسي">${s.lines.length ? kwd(b) : "غير مسجل"}</td><td data-l="البدلات">${s.lines.length ? kwd(s.total - b) : ""}</td><td data-l="الإجمالي">${s.lines.length ? `<b>${kwd(s.total)}</b>` : ""}</td></tr>`; }).join("")}</tbody></table></div></section>`;
}

const TABS = { info: "البيانات الشخصية", job: "الوظيفة والعقد", salary: "الراتب", att: "الحضور والإجازات", docs: "الوثائق", assets: "العهد", time: "السجل الزمني" };
async function vEmployee(id, tab = me.admin ? "info" : "salary") {
  const e = D.E[id]; if (!e) return empty("الموظف غير موجود", "ربما لا تملك صلاحية عرض ملفه.", `<a class="btn" href="#/employees">الموظفون</a>`);
  const allowed = me.admin ? Object.keys(TABS) : ["job", "salary", "assets"]; if (!allowed.includes(tab)) tab = allowed[0];
  return `<section class="panel idc">${av(e, "xl")}<div><h1>${esc(e.full_name_ar)}</h1><p>${esc([title(e), dep(e), e.branch].filter(Boolean).join("، ") || "لم يحدد المسمى والقسم")}، الرقم الوظيفي <span class="num">${no(e)}</span></p>${tag(STATUS[st(e)])} <span class="tag">${MODE[e.work_mode]}</span></div>${me.admin ? `<div class="acts"><button class="btn" data-act="emp-edit" data-id="${id}">تعديل الملف</button><button class="btn g" data-act="emp-file" data-id="${id}">طباعة الملف</button></div>` : ""}</section>
  <nav class="tabs" aria-label="أقسام الملف">${allowed.map(k => `<a href="#/employees/${id}/${k}" class="${k === tab ? "on" : ""}" ${k === tab ? 'aria-current="page"' : ""}>${TABS[k]}</a>`).join("")}</nav><section class="panel">${await ({ info: tInfo, job: tJob, salary: tSalary, att: tAtt, docs: tDocs, assets: tAssets, time: tTime })[tab](e)}</section>`;
}
function tInfo(e) {
  const p = D.P[e.id] || {};
  return `<dl>${field("الاسم بالعربية", esc(e.full_name_ar))}${field("الاسم بالإنجليزية", esc(e.full_name_en))}${field("الجنسية", esc(p.nationality))}${field("الرقم المدني", p.civil_id && `<span class="num">${esc(p.civil_id)}</span>`)}${field("الهاتف", e.phone && `<span class="num">${esc(e.phone)}</span>`)}${field("البريد", esc(p.email))}${field("العنوان", esc(p.address))}${field("جهة الطوارئ", esc(p.emergency_name))}${field("هاتف الطوارئ", p.emergency_phone && `<span class="num">${esc(p.emergency_phone)}</span>`)}</dl>`;
}
function tJob(e) {
  const T = D.terms.filter(t => t.employee_id === e.id).reverse(), u = D.U[e.app_user_id];
  return `<dl>${field("المسمى الوظيفي", esc(title(e)))}${field("القسم", esc(dep(e)))}${field("الفرع أو الموقع", esc(e.branch))}${field("المدير المباشر", esc(D.E[e.manager_id]?.full_name_ar))}${field("ملف العمل", WFILE[e.work_file])}${field("تاريخ التعيين", fdate(e.hire_date))}${field("تاريخ المباشرة", fdate(e.start_date))}${field("الدوام", `${esc(shiftOf(e, TODAY).name)}، ${shiftText(shiftOf(e, TODAY))}`)}${me.admin ? field("حساب لباس", u ? `${esc(u.full_name)} (${ROLE[u.role]})` : "") + field("مرتبط بسجل المندوب", e.agent_id ? "نعم" : "") : ""}</dl>${me.admin ? `<div class="head" style="margin:24px 0 8px"><h2 style="margin:0">العقود</h2><button class="btn g s" data-act="term-new" data-id="${e.id}">إضافة عقد أو تجديد</button></div>${T.length ? `<div class="tw"><table class="st"><thead><tr><th class="p">النوع</th><th class="p">البداية</th><th class="p">النهاية</th><th class="p">نهاية التجربة</th><th class="p">ملاحظات</th></tr></thead><tbody>${T.map(t => `<tr><td data-l="النوع">${CONTRACT[t.contract_type]}</td><td data-l="البداية">${fdate(t.start_date)}</td><td data-l="النهاية">${fdate(t.end_date) || "مفتوح"}</td><td data-l="نهاية التجربة">${fdate(t.probation_end) || "لا توجد"}</td><td data-l="ملاحظات">${esc(t.notes)}</td></tr>`).join("")}</tbody></table></div>` : empty("لا عقد مسجل", "أضف العقد ليعمل التنبيه قبل انتهائه.")}` : ""}`;
}
function tSalary(e) {
  const s = salary(e.id), L = D.sal.filter(x => x.employee_id === e.id).reverse();
  return `<div class="head"><div><h2 style="margin:0">الراتب المعتمد الحالي: ${s.lines.length ? kwd(s.total) : "غير مسجل"}</h2><p>${s.lines.map(l => `${esc(l.label)} ${kwd(l.amount)}`).join("، ")}</p></div>${me.admin ? `<button class="btn" data-act="sal-new" data-id="${e.id}">إضافة أو تغيير بند</button>` : ""}</div>${L.length ? `<div class="tw"><table class="st"><thead><tr><th class="p">البند</th><th class="p">المبلغ</th><th class="p">يسري من</th><th class="p">السبب</th><th class="p">الحالة</th><th></th></tr></thead><tbody>${L.map(x => `<tr><td data-l="البند">${esc(x.label)}</td><td data-l="المبلغ">${kwd(x.amount)}</td><td data-l="يسري من">${fdate(x.effective_from)}</td><td data-l="السبب">${esc(x.reason)}</td><td data-l="الحالة">${tag({ approved: x.effective_from > TODAY ? ["معتمد لاحقاً", "ok"] : ["معتمد", "ok"], pending: ["ينتظر الاعتماد", "y"], rejected: ["مرفوض", "r"] }[x.status])}</td><td>${salBtns(x)}</td></tr>`).join("")}</tbody></table></div>` : empty("لا بنود راتب", me.admin ? "أضف الراتب الأساسي ثم البدلات." : "لم يُعتمد راتب لهذا الموظف بعد.")}${bankLine(e)}`;
}
function docTable(L, withEmp, review) {
  return `<div class="tw"><table class="st"><thead><tr>${withEmp ? '<th class="p">الموظف</th>' : ""}<th class="p">الوثيقة</th><th class="p">الرقم</th><th class="p">تنتهي في</th><th class="p">الحالة</th><th></th></tr></thead><tbody>${L.map(d => { const v = level(d.expiry_date); return `<tr>${withEmp ? `<td class="per-c">${person(D.E[d.employee_id])}</td>` : ""}<td data-l="الوثيقة"><b>${esc(D.T[d.type_id].name)}</b></td><td data-l="الرقم" class="num">${esc(docNo(d))}</td><td data-l="تنتهي في">${fdate(d.expiry_date)}</td><td data-l="الحالة">${d.status === "current" ? `<span class="tag ${v.c}">${v.t}</span>` : tag(DSTAT[d.status])}${d.review_note ? `<br><small>${esc(d.review_note)}</small>` : ""}</td><td><span class="acts">${d.file_path ? `<button class="btn g s" data-act="file" data-path="${esc(d.file_path)}">فتح الملف</button>` : ""}${review && d.status === "pending" && d.employee_id !== me.employee_id ? `<button class="btn s" data-act="doc-ok" data-id="${d.id}">اعتماد</button><button class="btn r s" data-act="doc-no" data-id="${d.id}">رفض</button>` : ""}${d.status === "current" ? `<button class="btn g s" data-act="doc-new" data-id="${d.employee_id}" data-type="${d.type_id}">تجديد</button>` : ""}</span></td></tr>`; }).join("")}</tbody></table></div>`;
}
function tDocs(e, self) {
  const A = D.docs.filter(d => d.employee_id === e.id), now = A.filter(d => ["pending", "current"].includes(d.status)), old = A.filter(d => !now.includes(d)).reverse(), m = missingDocs(e);
  return `<div class="head"><h2 style="margin:0">${self ? "وثائقي" : "وثائق الموظف"}</h2><button class="btn" data-act="doc-new" data-id="${e.id}">رفع وثيقة</button></div>${m.length ? `<div class="note">لم تُرفع بعد: ${m.map(x => esc(x.name)).join("، ")}</div>` : ""}${now.length ? docTable(now, false, me.admin) : empty("لا وثائق بعد", "ارفع البطاقة المدنية والجواز وإذن العمل.")}${old.length ? `<h3>النسخ السابقة والمرفوضة</h3>${docTable(old)}` : ""}`;
}
function tAssets(e, self) {
  const L = D.asg.filter(a => a.employee_id === e.id).reverse(), H = L.filter(a => !a.returned_on), C = D.cash.filter(c => c.employee_id === e.id);
  const row = a => { const x = D.A[a.asset_id]; return `<tr><td data-l="العهدة"><b>${esc(x.name)}</b></td><td data-l="النوع">${CAT[x.category]}</td><td data-l="سُلّمت">${fdate(a.handed_on)}</td><td data-l="الحالة عند التسليم">${esc(a.condition_out)}</td><td data-l="${a.returned_on ? "أُعيدت" : "الاستلام"}">${a.returned_on ? `${fdate(a.returned_on)} <small>${esc(a.condition_in)}${a.damage_note ? `، ${esc(a.damage_note)}` : ""}</small>` : a.confirmed_at ? tag(["أكده الموظف", "ok"]) : tag(["بلا تأكيد", "y"])}</td><td><span class="acts">${a.photo_out ? `<button class="btn g s" data-act="file" data-path="${esc(a.photo_out)}">صورة التسليم</button>` : ""}${a.photo_in ? `<button class="btn g s" data-act="file" data-path="${esc(a.photo_in)}">صورة الإعادة</button>` : ""}${self && !a.returned_on && !a.confirmed_at ? `<button class="btn s" data-act="ast-confirm" data-id="${a.id}">أؤكد الاستلام</button>` : ""}${me.admin && !self ? `<button class="btn g s" data-act="ast-print" data-id="${a.id}">محضر</button>${!a.returned_on ? `<button class="btn g s" data-act="ast-return" data-id="${a.id}">استرجاع</button>` : ""}` : ""}</span></td></tr>`; };
  const table = l => `<div class="tw"><table class="st"><thead><tr><th class="p">العهدة</th><th class="p">النوع</th><th class="p">سُلّمت</th><th class="p">الحالة عند التسليم</th><th class="p">الاستلام أو الإعادة</th><th></th></tr></thead><tbody>${l.map(row).join("")}</tbody></table></div>`;
  return `<div class="head"><h2 style="margin:0">${self ? "بحوزتي" : "بحوزته"} الآن (${H.length})</h2>${me.admin && !self ? `<button class="btn" data-act="ast-give" data-emp="${e.id}">تسليم عهدة</button>` : ""}</div>${H.length ? table(H) : empty("لا عهد عينية", self ? "لم تُسلَّم لك مركبة أو هاتف أو غيرهما." : "لم تُسلَّم له مركبة أو هاتف أو غيرهما.")}${C.length ? `<h3>العهدة النقدية من الخزينة</h3>${cashTable(C)}` : ""}${L.length > H.length ? `<h3>عهد أُعيدت</h3>${table(L.filter(a => a.returned_on))}` : ""}`;
}
const cashTable = C => `<div class="tw"><table class="st"><thead><tr><th class="p">الاسم في الخزينة</th><th class="p">التاريخ</th><th class="p">المبلغ</th><th class="p">سُوّي منه</th><th class="p">المتبقي</th>${me.admin || me.accountant ? '<th class="p">الموظف</th>' : ""}</tr></thead><tbody>${C.map(c => `<tr><td data-l="الاسم في الخزينة">${esc(c.employee_name)}</td><td data-l="التاريخ">${fdate(c.advance_date)}</td><td data-l="المبلغ">${kwd(c.advance)}</td><td data-l="سُوّي منه">${kwd(c.settled)}</td><td data-l="المتبقي"><b>${kwd(c.advance - c.settled)}</b></td>${!(me.admin || me.accountant) ? "" : `<td data-l="الموظف">${me.manager ? `<select data-act-change="cash-link" data-id="${c.id}" aria-label="ربط العهدة بموظف">${opts(D.emps.map(e => [e.id, e.full_name_ar]), c.employee_id, "غير مرتبطة")}</select>` : esc(D.E[c.employee_id]?.full_name_ar || "غير مرتبطة")}</td>`}</tr>`).join("")}</tbody></table></div>`;
function tTime(e) {
  const L = [], a = (d, t, s = "") => d && L.push([d.slice(0, 10), t, s]);
  a(e.hire_date, "التعيين", title(e)); a(e.start_date !== e.hire_date && e.start_date, "المباشرة"); a(e.ended_on, "انتهاء الخدمة");
  D.terms.filter(t => t.employee_id === e.id).forEach(t => a(t.start_date, `بدء عقد ${CONTRACT[t.contract_type]}`, t.end_date ? `حتى ${td(t.end_date)}` : ""));
  D.sal.filter(s => s.employee_id === e.id && s.status === "approved").forEach(s => a(s.effective_from, `${s.label}: ${Number(s.amount).toFixed(3)} د.ك`, s.reason));
  D.docs.filter(d => d.employee_id === e.id && d.status !== "rejected").forEach(d => a(d.created_at, `رفع ${D.T[d.type_id].name}`, d.expiry_date ? `صالحة حتى ${td(d.expiry_date)}` : ""));
  D.asg.filter(x => x.employee_id === e.id).forEach(x => { a(x.handed_on, `تسلّم ${D.A[x.asset_id].name}`, x.condition_out); a(x.returned_on, `أعاد ${D.A[x.asset_id].name}`, x.condition_in); });
  return `<h2>من التعيين إلى اليوم</h2><ul class="tl">${L.sort((x, y) => y[0].localeCompare(x[0])).map(([d, t, s]) => `<li><small>${fdate(d)}</small><b>${esc(t)}</b>${s ? `<small>${esc(s)}</small>` : ""}</li>`).join("")}</ul>`;
}
function docRows() {
  const f = ui.doc, q = norm(f.q);
  return D.docs.filter(d => ["current", "pending"].includes(d.status) && D.E[d.employee_id].status !== "ended" && (!q || norm(D.E[d.employee_id].full_name_ar + " " + D.T[d.type_id].name + " " + docNo(d)).includes(q)) && (!f.type || d.type_id === f.type) && (!f.level || (f.level === "pending" ? d.status === "pending" : d.status === "current" && level(d.expiry_date).c === f.level))).sort((a, b) => (a.status === "pending" ? 0 : 1) - (b.status === "pending" ? 0 : 1) || level(a.expiry_date).n - level(b.expiry_date).n);
}
const docList = () => { const R = docRows(); return R.length ? docTable(R, true, true) : empty(D.docs.length ? "لا نتائج" : "لا وثائق بعد", D.docs.length ? "غيّر البحث أو أزل المرشحات." : "افتح ملف موظف وارفع وثائقه."); };
function vDocuments() {
  const f = ui.doc;
  return head("الوثائق", "الأقرب انتهاءً أولاً", `<button class="btn" data-act="doc-new">رفع وثيقة</button><button class="btn g" data-act="doc-csv">تصدير Excel</button>${PB("doc-print")}`) + `<section class="panel"><div class="filters" data-f="doc"><input type="search" name="q" value="${esc(f.q)}" placeholder="الموظف أو الوثيقة أو الرقم" aria-label="بحث في الوثائق" /><select name="type" aria-label="نوع الوثيقة">${opts(D.types.map(t => [t.id, t.name]), f.type, "كل الأنواع")}</select><select name="level" aria-label="الصلاحية">${opts({ pending: "تنتظر المراجعة", r: "حرجة: منتهية أو توشك", o: "خلال 30 يوماً", y: "قريبة الانتهاء", ok: "سارية" }, f.level, "كل الحالات")}</select></div><div id="list">${docList()}</div></section>`;
}
function astRows() { const f = ui.ast, q = norm(f.q); return D.assets.filter(a => (!q || norm([a.name, a.serial, a.asset_no, holder(a)?.full_name_ar].join(" ")).includes(q)) && (!f.cat || a.category === f.cat) && (!f.status || a.status === f.status)); }
const holder = a => D.E[D.asg.find(x => x.asset_id === a.id && !x.returned_on)?.employee_id];
function astList() {
  const R = astRows(); if (!R.length) return empty(D.assets.length ? "لا نتائج" : "لا عهد مسجلة", D.assets.length ? "غيّر البحث أو أزل المرشحات." : "سجّل المركبات والهواتف والموازين ثم سلّمها للموظفين.");
  return `<div class="tw"><table class="st"><thead><tr><th class="p">الرقم</th><th class="p">العهدة</th><th class="p">اللوحة أو الرقم التسلسلي</th><th class="p">القيمة</th><th class="p">الحالة</th><th class="p">بحوزة</th><th></th></tr></thead><tbody>${R.map(a => { const h = holder(a); return `<tr><td data-l="الرقم" class="num">${a.asset_no}</td><td data-l="العهدة"><span><b>${esc(a.name)}</b> <small>${CAT[a.category]}</small></span></td><td data-l="اللوحة أو التسلسلي">${esc(a.serial)}</td><td data-l="القيمة">${a.value != null ? kwd(a.value) : ""}</td><td data-l="الحالة">${tag(ASTAT[a.status])}</td><td data-l="بحوزة">${h ? `<a href="#/employees/${h.id}/assets">${esc(h.full_name_ar)}</a>` : ""}</td><td><span class="acts">${me.admin ? `${a.status === "available" ? `<button class="btn s" data-act="ast-give" data-id="${a.id}">تسليم</button>` : ""}${h ? `<button class="btn g s" data-act="ast-return" data-id="${D.asg.find(x => x.asset_id === a.id && !x.returned_on).id}">استرجاع</button>` : ""}<button class="btn g s" data-act="ast-edit" data-id="${a.id}">تعديل</button>` : ""}<button class="btn g s" data-act="ast-log" data-id="${a.id}">سجل التنقل</button></span></td></tr>`; }).join("")}</tbody></table></div>`;
}
function vAssets() {
  const f = ui.ast;
  return head("العهد", `${D.assets.length} مسجلة، ${D.assets.filter(a => a.status === "assigned").length} بحوزة الموظفين`, `${me.admin ? `<button class="btn" data-act="ast-edit">تسجيل عهدة</button>` : ""}<button class="btn g" data-act="ast-csv">تصدير Excel</button>${PB("asts-print")}`) + `<section class="panel"><div class="filters" data-f="ast"><input type="search" name="q" value="${esc(f.q)}" placeholder="العهدة أو اللوحة أو الموظف" aria-label="بحث في العهد" /><select name="cat" aria-label="النوع">${opts(CAT, f.cat, "كل الأنواع")}</select><select name="status" aria-label="الحالة">${opts(ASTAT, f.status, "كل الحالات")}</select></div><div id="list">${astList()}</div></section>
  ${D.cash.length ? `<section class="panel"><h2>العهد النقدية المفتوحة في الخزينة</h2>${cashTable(D.cash)}</section>` : ""}`;
}
const LOGT = { employees: "ملف موظف", employee_private: "بيانات الهوية", employment_terms: "عقد", salary_components: "بند راتب", employee_documents: "وثيقة", hr_assets: "عهدة", asset_assignments: "تسليم عهدة", hr_access: "صلاحية الموارد البشرية", hr_settings: "إعداد", hr_departments: "قسم", hr_job_titles: "مسمى وظيفي", document_types: "نوع وثيقة", company_documents: "ترخيص للشركة", company_document_files: "نسخة ترخيص", custodies: "ربط عهدة نقدية", hr_attendance: "حضور", hr_attendance_fixes: "طلب تصحيح حضور", hr_leaves: "إجازة", hr_leave_opening: "رصيد إجازات", hr_holidays: "عطلة رسمية", hr_leave_types: "نوع إجازة", hr_shifts: "جدول دوام", hr_employee_shifts: "دوام موظف", hr_requests: "طلب", hr_circulars: "تعميم", hr_advances: "سلفة", hr_advance_repayments: "سداد سلفة", payroll_runs: "مسير رواتب", payroll_slips: "قسيمة راتب", payroll_lines: "بند في القسيمة", hr_bank_accounts: "حساب بنكي" };
const LOGF = { month: "الشهر", iban: "الآيبان", bank_name: "البنك", installment: "القسط", paid_on: "تاريخ الدفع", excluded: "مستثنى", exclude_note: "سبب الاستثناء", applied: "محسوب", pay_rule: "أجر الإجازة", full_name_ar: "الاسم", full_name_en: "الاسم الإنجليزي", phone: "الهاتف", status: "الحالة", department_id: "القسم", job_title_id: "المسمى", manager_id: "المدير المباشر", hire_date: "التعيين", start_date: "البداية", end_date: "النهاية", civil_id: "الرقم المدني", nationality: "الجنسية", email: "البريد", address: "العنوان", emergency_name: "جهة الطوارئ", emergency_phone: "هاتف الطوارئ", amount: "المبلغ", label: "البند", effective_from: "يسري من", reason: "السبب", expiry_date: "الانتهاء", issue_date: "الإصدار", number: "رقم الوثيقة", review_note: "ملاحظة المراجعة", value: "القيمة", name: "الاسم", serial: "الرقم التسلسلي", notes: "ملاحظات", condition_out: "حالة التسليم", condition_in: "حالة الإعادة", returned_on: "تاريخ الإعادة", confirmed_at: "تأكيد الاستلام", damage_note: "التلف", contract_type: "نوع العقد", probation_end: "نهاية التجربة", work_mode: "الدوام", branch: "الفرع", ended_on: "انتهاء الخدمة", app_user_id: "حساب لباس", agent_id: "سجل المندوب", photo_path: "الصورة", file_path: "الملف", active: "مفعّل", handed_on: "تاريخ التسليم", day: "اليوم", start_day: "من", end_day: "إلى", check_in: "الحضور", check_out: "الانصراف", late_minutes: "دقائق التأخير", source: "التسجيل", note: "ملاحظة", decision_note: "الرد", days: "الأيام", as_of: "في تاريخ", type_id: "النوع", attendance_by: "من يسجّل حضوره", want_in: "حضور مطلوب", want_out: "انصراف مطلوب", kind: "النوع", shift_id: "الجدول", from_day: "ابتداءً من", from_time: "من الساعة", to_time: "إلى الساعة", minutes: "الدقائق", payload: "التفاصيل", result: "الشهادة", excused: "بعذر", excuse_note: "العذر", early_minutes: "دقائق الانصراف المبكر", place: "المكان", lead_ok: "رأي المدير المباشر", lead_note: "سببه", min_staff: "الحد الأدنى", title: "العنوان", max_days: "الحد بالأيام", pay: "حكم الأجر", counts: "عدّ الأيام" };
const LOGV = { draft: "مسودة", submitted: "مرفوع للمدير", paid: "مدفوع", full: "بأجر كامل", sick: "بشرائح القانون", present: "حاضر", late: "متأخر", absent: "غائب", none: "بلا تسجيل", cancelled: "ملغاة", self: "من جواله", call_center: "الكول سنتر", hr: "الموارد البشرية", fix: "تصحيح معتمد", active: "على رأس العمل", on_leave: "في إجازة", suspended: "موقوف", ended: "انتهت الخدمة", pending: "معلق", approved: "معتمد", rejected: "مرفوض", current: "سارية", superseded: "نسخة سابقة", available: "متاحة", assigned: "مسلّمة", maintenance: "صيانة", lost: "مفقودة", retired: "مستبعدة", true: "نعم", false: "لا", ...MODE, ...CONTRACT, office: "المقر", home: "عمل من المنزل", permission: "استئذان", overtime: "عمل إضافي", excuse: "عذر غياب", certificate: "شهادة راتب", data: "تعديل بيانات", work: "أيام العمل", calendar: "كل الأيام" };
// قيود الخزينة في السجل: القرار، ثم القيد ومبلغه، ثم السبب
const TRE_KIND = { expense: "مصروف", income: "إيراد", custody_advance: "سلفة عهدة", opening_balance: "رصيد افتتاحي" };
const TRE_ACT = r => `<b>${r.action === "delete" ? "حذف" : { approved: "اعتماد", rejected: "رفض", pending: "إعادة إلى الانتظار" }[r.changes.to] || "تعديل"} قيد خزينة</b>`;
const TRE_TXT = c => `${TRE_KIND[c.kind] || "قيد"} ${kwd(c.amount)}${c.note ? `، ${esc(c.note)}` : ""}${c.reason ? `<br><b>السبب:</b> ${esc(c.reason)}` : ""}`;
async function vLog() {
  const { data, error } = await sb.from("hr_audit_log").select("*").order("id", { ascending: false }).limit(200); if (error) throw error;
  const val = v => v == null ? "فارغ" : /^\d{4}-\d\d-\d\dT/.test(v) ? ftime(v) : /^\d{4}-\d\d-\d\d/.test(v) ? td(v) : LOGV[v] || D.DEP[v]?.name || D.LT[v]?.name || D.SH[v]?.name || D.T[v]?.name || D.JT[v]?.name || D.E[v]?.full_name_ar || D.U[v]?.full_name || (/^[0-9a-f-]{36}/.test(v) ? "مرفق" : v);
  return head("سجل التدقيق", "آخر 200 عملية. لا يمكن تعديله أو حذفه، والبيانات الحساسة محجوبة فيه.") + `<section class="panel">${data.length ? `<div class="tw"><table class="st"><thead><tr><th class="p">الوقت</th><th class="p">من</th><th class="p">العملية</th><th class="p">الموظف</th><th class="p">التغيير</th></tr></thead><tbody>${data.map(r => `<tr><td data-l="الوقت">${ftime(r.at)}</td><td data-l="من">${esc(D.U[r.actor]?.full_name || "النظام")}</td><td data-l="العملية">${r.table_name === "treasury_entries" ? TRE_ACT(r) : `${r.action === "insert" ? "إضافة" : "تعديل"} ${LOGT[r.table_name] || r.table_name}`}</td><td data-l="الموظف">${esc(D.E[r.employee_id]?.full_name_ar || "")}</td><td data-l="التغيير"><small>${r.table_name === "treasury_entries" ? TRE_TXT(r.changes) : Object.entries(r.changes).filter(([k]) => LOGF[k]).slice(0, 6).map(([k, v]) => Array.isArray(v) ? `${LOGF[k]}: ${r.action === "insert" ? "" : `من ${esc(val(v[0]))} إلى `}${esc(val(v[1]))}` : `${LOGF[k]}: محجوب`).join("، ")}</small></td></tr>`).join("")}</tbody></table></div>` : empty("لا عمليات بعد", "")}</section>`;
}
async function vSettings() {
  const { data: acc } = await sb.from("hr_access").select("*"); const on = id => acc?.find(a => a.app_user_id === id)?.active;
  const list = (t, k, L) => `<section class="panel"><h2>${t}</h2><p>${L.map(x => `<span class="tag">${esc(x.name)}</span>`).join(" ")}</p><form data-form="${k}" class="acts"><input name="name" required placeholder="اسم جديد" aria-label="${t}: اسم جديد" style="flex:1" /><button class="btn g">إضافة</button></form></section>`;
  return head("الإعدادات") + `<section class="panel"><h2>التنبيهات والسياسات</h2><div class="tw"><table class="st"><thead><tr><th class="p">السياسة</th><th class="p">القيمة</th><th class="p">المصدر</th><th></th></tr></thead><tbody>${D.settings.map(s => `<tr><td data-l="السياسة">${esc(s.label)}</td><td data-l="القيمة">${s.key === "weekly_off" ? s.value.split(",").map(x => DAYN[x]).join("، ") : s.key === "lead_review" ? (s.value === "1" ? "نعم" : "لا") : `<span class="num">${esc(s.value)}</span> ${s.unit === "الساعة" ? "" : esc(s.unit)}`}</td><td data-l="المصدر">${esc(s.source)}${s.verified_on ? `، تحقق ${fdate(s.verified_on)}` : ""}</td><td>${me.manager ? `<button class="btn g s" data-act="set-edit" data-k="${s.key}">تعديل</button>` : ""}</td></tr>`).join("")}</tbody></table></div>${me.manager ? "" : `<p>يعدّلها المدير.</p>`}</section>
  <section class="panel"><h2>من يدير الموارد البشرية</h2><p>المدير يملك الصلاحية دائماً. ومن يُضاف هنا يدير الملفات والوثائق والعهد، ولا يعتمد الرواتب، عدا راتب المدير الذي لا يعتمده المدير لنفسه.</p><ul class="att">${D.users.filter(u => !["manager", "partner"].includes(u.role) && (!D.gone.has(u.agent_id) || on(u.id))).map(u => `<li><div><b>${esc(u.full_name)}</b><small>${ROLE[u.role]}</small></div>${tag(on(u.id) ? ["مسؤول موارد بشرية", "ok"] : ["بلا صلاحية", ""])}${me.manager ? `<button class="btn g s" data-act="access" data-id="${u.id}" data-on="${on(u.id) ? 1 : ""}">${on(u.id) ? "سحب الصلاحية" : "منح الصلاحية"}</button>` : ""}</li>`).join("")}</ul></section><div class="cols" style="grid-template-columns:repeat(auto-fit,minmax(280px,1fr))">${list("الأقسام", "dep", D.deps)}${list("المسميات الوظيفية", "title", D.titles)}</div>`;
}
function vTeam() {
  const T = D.emps.filter(e => e.manager_id === me.employee_id && e.status !== "ended");
  return head("فريقي", `عدد من يتبعك مباشرة: ${T.length}`) + teamRequests() + (T.length ? `<div class="grid">${T.map(e => { const d = D.team.filter(x => x.employee_id === e.id), h = held(e.id); return `<section class="panel">${person(e)}<ul class="checks">${d.map(x => { const v = level(x.expiry_date); return `<li><span>${esc(x.type_name)}</span><span class="tag ${v.c}">${v.t}</span></li>`; }).join("") || "<li>لا وثائق مرفوعة</li>"}<li><span>العهد</span><b>${h.map(a => esc(D.A[a.asset_id]?.name)).join("، ") || "لا شيء"}</b></li></ul></section>`; }).join("")}</div>` : `<div class="panel">${empty("لا أحد في فريقك", "يحدد مسؤول الموارد المدير المباشر في ملف كل موظف.")}</div>`);
}
function vMe() {
  const e = D.E[me.employee_id]; if (!e) return head("خدماتي") + `<div class="panel">${empty("لا ملف وظيفي مرتبط بحسابك", "اطلب من مسؤول الموارد البشرية ربط حسابك بملفك.")}</div>`;
  const N = []; if (me.admin) myNews((rank, c, label, text, sub, href) => N.push({ c, label, text, sub, href })); const L = me.admin ? N : attention();
  return head("خدماتي", "") + `<section class="panel idc">${av(e, "xl")}<div><h2 style="font-size:21px;margin:0">${esc(e.full_name_ar)}</h2><p>${esc([title(e), dep(e)].filter(Boolean).join("، "))}، الرقم الوظيفي <span class="num">${no(e)}</span></p>${tag(STATUS[st(e)])}</div></section>${L.length ? `<section class="panel"><h2>يحتاج إلى إجراء منك</h2>${attList(L.map(x => ({ ...x, href: /payroll|advances/.test(x.href) ? x.href : "#/me" }))).replace(/<a class="btn g s" href="#\/me"[^>]*>فتح<\/a>/g, "")}${hasUnseen() ? `<button class="btn g" data-act="seen">اطلعت على الردود</button>` : ""}</section>` : ""}${meTime(e)}${meRequests(e)}${meCirculars()}<section class="panel">${tDocs(e, true)}</section><section class="panel">${tAssets(e, true)}</section>${mePay(e)}<section class="panel"><h2>بياناتي</h2>${tInfo(e)}<p class="hint">لتعديل الهاتف أو العنوان أو جهة الطوارئ اختر «تعديل بيانات» من طلباتي.</p></section>${meComplaints()}`;
}

// ---------- النوافذ والنماذج ----------
const dlg = $("#dlg");
const inp = (n, t, v, a = "", h = "") => `<label class="${/data-w/.test(a) ? "w" : ""}">${t}${/required/.test(a) ? " *" : ""}<input name="${n}" value="${esc(v)}" ${a}${/type="date"/.test(a) && !v ? ' class="nil"' : ""} />${h ? `<small>${h}</small>` : ""}</label>`;
const sel = (n, t, o, v, b, a = "") => `<label>${t}${/required/.test(a) ? " *" : ""}<select name="${n}" ${a}>${opts(o, v, b)}</select></label>`;
const FILE = `accept="image/jpeg,image/png,image/webp,application/pdf"`;
function form(titleText, body, submit, onSave) {
  dlg.innerHTML = `<form method="dialog" novalidate><div class="dh"><h2>${titleText}</h2><button type="button" class="x" data-act="close">إغلاق</button></div>${body}<div class="err" role="alert"></div><div class="acts"><button class="btn" type="submit">${submit}</button><button type="button" class="btn g" data-act="close">إلغاء</button></div></form>`;
  const f = $("form", dlg), err = $(".err", f), b = $("[type=submit]", f);
  f.onsubmit = async ev => {
    ev.preventDefault(); const bad = $$("input,select,textarea", f).find(i => !i.checkValidity());
    if (bad) { const l = bad.closest("label")?.childNodes[0].textContent.replace("*", "").trim(); err.textContent = bad.validity.valueMissing ? `أكمل خانة ${l}.` : `قيمة ${l} غير صحيحة.`; bad.focus(); return; }
    const v = {}; new FormData(f).forEach((x, k) => v[k] = x instanceof File ? (x.size ? x : null) : (x.trim() === "" ? null : digits(x.trim())));
    b.disabled = true; const t = b.textContent; b.textContent = "جارِ الحفظ"; err.textContent = "";
    try { const m = await onSave(v); dlg.close(); await refresh(); toast(m || "حُفظ."); } catch (e) { if (!/[ء-ي]/.test(e?.message)) console.error(e); err.textContent = msg(e); } finally { b.disabled = false; b.textContent = t; }
  };
  dlg.showModal();
}
const ok = r => { if (r.error) throw r.error; return r; };
function fEmployee(e) {
  const p = D.P[e?.id] || {}, used = new Set(D.emps.filter(x => x.id !== e?.id).map(x => x.app_user_id)), usr = D.users.filter(u => u.role !== "partner" && !used.has(u.id) && (!D.gone.has(u.agent_id) || u.id === e?.app_user_id)); // حساب من ترك العمل لا يُعرض للربط
  form(e ? `تعديل ملف ${esc(e.full_name_ar)}` : "إضافة موظف", `<fieldset><legend>البيانات الشخصية</legend><div class="f">${inp("full_name_ar", "الاسم بالعربية", e?.full_name_ar, "required")}${inp("full_name_en", "الاسم بالإنجليزية", e?.full_name_en, 'dir="ltr"')}${inp("civil_id", "الرقم المدني", p.civil_id, 'inputmode="numeric" pattern="[0-9٠-٩]{12}" dir="ltr"', "12 رقماً")}${inp("nationality", "الجنسية", p.nationality)}${inp("phone", "الهاتف", e?.phone, 'type="tel" dir="ltr"')}${inp("email", "البريد", p.email, 'type="email" dir="ltr"')}${inp("address", "العنوان", p.address, "data-w")}${inp("emergency_name", "جهة الطوارئ", p.emergency_name)}${inp("emergency_phone", "هاتف الطوارئ", p.emergency_phone, 'type="tel" dir="ltr"')}${inp("photo", "الصورة", "", 'type="file" accept="image/jpeg,image/png,image/webp" data-w', "اختيارية")}</div></fieldset>
  <fieldset><legend>الوظيفة</legend><div class="f">${sel("job_title_id", "المسمى الوظيفي", D.titles.map(t => [t.id, t.name]), e?.job_title_id, "اختر")}${sel("department_id", "القسم", D.deps.map(t => [t.id, t.name]), e?.department_id, "اختر")}${inp("branch", "الفرع أو الموقع", e?.branch)}${sel("manager_id", "المدير المباشر", live().filter(x => x.id !== e?.id).map(x => [x.id, x.full_name_ar]), e?.manager_id, "بلا")}${inp("hire_date", "تاريخ التعيين", e?.hire_date, 'type="date" required')}${inp("start_date", "تاريخ المباشرة", e?.start_date, 'type="date"')}${sel("work_file", "ملف العمل", WFILE, e?.work_file || "company")}${sel("work_mode", "نوع الدوام", MODE, e?.work_mode || "fixed")}${sel("attendance_by", "من يسجّل حضوره", BYW, e?.attendance_by || "self")}${e ? sel("status", "الحالة", STATUS, e.status) + inp("ended_on", "تاريخ انتهاء الخدمة", e.ended_on, 'type="date"', "عند اختيار انتهت الخدمة") : ""}${sel("app_user_id", "حساب لباس", usr.map(u => [u.id, `${u.full_name} (${ROLE[u.role]})`]), e?.app_user_id, "بلا حساب")}</div></fieldset>
  ${e ? "" : `<fieldset><legend>العقد</legend><div class="f">${sel("contract_type", "نوع العقد", CONTRACT, "open")}${inp("end_date", "نهاية العقد", "", 'type="date"', "للعقد محدد المدة")}${inp("probation_end", "نهاية فترة التجربة", "", 'type="date"', `الحد القانوني ${esc(set("probation_max_days", "100"))} يوم عمل`)}</div></fieldset>`}`, e ? "حفظ التعديلات" : "إضافة الموظف", async v => {
    if (e && (v.status === "ended") !== !!v.ended_on) throw new Error(v.ended_on ? "تاريخ انتهاء الخدمة يُكتب فقط عند اختيار «انتهت الخدمة»." : "اكتب تاريخ انتهاء الخدمة.");
    if (!e && v.contract_type === "fixed" && !v.end_date) throw new Error("العقد محدد المدة يحتاج تاريخ نهاية.");
    const E = { photo_path: e?.photo_path ?? null, agent_id: v.app_user_id ? D.U[v.app_user_id]?.agent_id ?? null : e?.agent_id ?? null, status: v.status || "active", ended_on: v.ended_on ?? null }; ["full_name_ar", "full_name_en", "phone", "job_title_id", "department_id", "branch", "manager_id", "hire_date", "start_date", "work_mode", "work_file", "attendance_by", "app_user_id"].forEach(k => E[k] = v[k]);
    const P = {}; ["civil_id", "nationality", "email", "address", "emergency_name", "emergency_phone"].forEach(k => P[k] = v[k]);
    if (e && v.photo) E.photo_path = await upload(e.id, v.photo, "photo");
    const id = await rpc("hr_save_employee", { p_id: e?.id ?? null, e: E, p: P, t: e ? null : { contract_type: v.contract_type, start_date: v.hire_date, end_date: v.end_date, probation_end: v.probation_end } });
    let m = e ? "حُفظت التعديلات." : "أُضيف الموظف.";
    if (!e && v.photo) try { ok(await sb.from("employees").update({ photo_path: await upload(id, v.photo, "photo") }).eq("id", id)); } catch (x) { m = "أُضيف الموظف، لكن الصورة لم تُحفظ: " + msg(x); }
    if (!e) location.hash = `#/employees/${id}`; return m;
  });
  const f = $("form", dlg); f.elements.job_title_id.onchange = ev => { if (!e) f.elements.attendance_by.value = D.JT[ev.target.value]?.name === "مندوب" ? "call_center" : "self"; };
}
function fTerm(id) {
  form("إضافة عقد أو تجديد", `<div class="f">${sel("contract_type", "نوع العقد", CONTRACT, "fixed")}${inp("start_date", "البداية", "", 'type="date" required')}${inp("end_date", "النهاية", "", 'type="date"')}${inp("probation_end", "نهاية التجربة", "", 'type="date"')}${inp("notes", "ملاحظات", "", "data-w")}</div>`, "حفظ العقد", async v => { if (v.contract_type === "fixed" && !v.end_date) throw new Error("العقد محدد المدة يحتاج تاريخ نهاية."); ok(await sb.from("employment_terms").insert({ employee_id: id, ...v })); return "حُفظ العقد."; });
}
function fSalary(id) {
  const labels = [...new Set(D.sal.filter(s => s.kind === "allowance").map(s => s.label).concat("بدل مركبة", "بدل هاتف", "بدل سكن"))];
  form(`بند راتب لـ${esc(D.E[id].full_name_ar)}`, `<div class="note">لا يُعدَّل بند معتمد. التغيير بند جديد بتاريخ سريانه، ويبقى القديم في السجل. لإيقاف بدل اكتب مبلغه صفراً.</div><div class="f">${sel("kind", "النوع", { basic: "الراتب الأساسي", allowance: "بدل" }, "basic")}${inp("label", "اسم البدل", "", 'list="lbl"', "للبدلات فقط")}<datalist id="lbl">${labels.map(l => `<option value="${esc(l)}">`).join("")}</datalist>${inp("amount", "المبلغ (د.ك)", "", 'required inputmode="decimal" pattern="[0-9٠-٩]+([.٫][0-9٠-٩]{1,3})?" dir="ltr"')}${inp("effective_from", "يسري من", TODAY, 'type="date" required')}${inp("reason", "السبب", "", "data-w", "مثل: زيادة سنوية")}</div>`, me.manager && id !== me.employee_id ? "حفظ واعتماد" : "إرسال للاعتماد", async v => {
    if (v.kind === "allowance" && !v.label) throw new Error("اكتب اسم البدل.");
    ok(await sb.from("salary_components").insert({ employee_id: id, kind: v.kind, label: v.kind === "basic" ? "الراتب الأساسي" : v.label, amount: v.amount.replace("٫", "."), effective_from: v.effective_from, reason: v.reason })); return me.manager && id !== me.employee_id ? "حُفظ البند واعتُمد." : "أُرسل للاعتماد.";
  });
}
function fDoc(id, type) {
  form("رفع وثيقة", `<div class="f">${id ? "" : sel("emp", "الموظف", live().map(e => [e.id, e.full_name_ar]), "", "اختر", "required")}${sel("type_id", "نوع الوثيقة", D.types.map(t => [t.id, t.name]), type, "اختر", "required")}${inp("number", "رقم الوثيقة", "", 'dir="ltr"')}${inp("issue_date", "تاريخ الإصدار", "", 'type="date"')}${inp("expiry_date", "تاريخ الانتهاء", "", 'type="date"')}${inp("file", "الملف", "", `type="file" required data-w ${FILE}`, "صورة أو PDF حتى 10 ميغابايت")}</div>`, "رفع", async v => {
    const e = id || v.emp; checkCivil(e, v.type_id, v.number); if (D.T[v.type_id].has_expiry && !v.expiry_date) throw new Error("أدخل تاريخ الانتهاء."); if (v.issue_date && v.expiry_date && v.expiry_date < v.issue_date) throw new Error("تاريخ الانتهاء يسبق تاريخ الإصدار.");
    ok(await sb.from("employee_documents").insert({ employee_id: e, type_id: v.type_id, number: v.number, issue_date: v.issue_date, expiry_date: v.expiry_date, file_path: await upload(e, v.file, "doc") })); if (e !== me.employee_id) await linkCivil(e, v.type_id, v.number); return me.admin && e !== me.employee_id ? "رُفعت الوثيقة، وبقيت النسخة السابقة محفوظة." : "رُفعت، وتنتظر مراجعة مسؤول الموارد.";
  });
  const F = $("form", dlg).elements, auto = () => { const e = id || F.emp?.value, n = me.admin && D.T[F.type_id.value]?.name === CIVIL ? D.P[e]?.civil_id || "" : ""; if (n && !F.number.value) { F.number.value = n; F.number.dataset.auto = n; } else if (F.number.dataset.auto && F.number.value === F.number.dataset.auto && n !== F.number.value) { F.number.value = n; F.number.dataset.auto = n; } };
  F.type_id.addEventListener("change", auto); F.emp?.addEventListener("change", auto); auto();
}
function fAsset(a) {
  form(a ? "تعديل عهدة" : "تسجيل عهدة", `<div class="f">${sel("category", "النوع", CAT, a?.category, "اختر", "required")}${inp("name", "الوصف", a?.name, "required")}${inp("serial", "اللوحة أو الرقم التسلسلي", a?.serial)}${inp("value", "القيمة (د.ك)", a?.value, 'inputmode="decimal" pattern="[0-9٠-٩]+([.٫][0-9٠-٩]{1,3})?" dir="ltr"')}${a && a.status !== "assigned" ? sel("status", "الحالة", Object.entries(ASTAT).filter(([k]) => k !== "assigned" && (me.manager || !["lost", "retired"].includes(k) || k === a.status)), a.status) : ""}${inp("notes", "ملاحظات", a?.notes, "data-w")}</div>`, "حفظ", async v => { if (v.value) v.value = v.value.replace("٫", "."); ok(await (a ? sb.from("hr_assets").update(v).eq("id", a.id) : sb.from("hr_assets").insert(v))); return "حُفظت العهدة."; });
}
function fGive(asset, emp) {
  const free = D.assets.filter(a => a.status === "available"); if (!free.length) return toast("لا عهدة متاحة للتسليم. سجّل عهدة أولاً.", true);
  form("تسليم عهدة", `<div class="f">${sel("a", "العهدة", free.map(a => [a.id, `${a.name}${a.serial ? `، ${a.serial}` : ""}`]), asset, "اختر", "required")}${sel("e", "الموظف", live().map(e => [e.id, e.full_name_ar]), emp, "اختر", "required")}${inp("on", "تاريخ التسليم", TODAY, `type="date" required max="${TODAY}"`)}${inp("c", "الحالة عند التسليم", "", "required data-w", "مثل: سليم، خدش في الباب الأيمن")}${inp("photo", "صورة العهدة", "", 'type="file" accept="image/jpeg,image/png,image/webp" data-w', "تحمي الموظف والشركة عند الخلاف")}</div>`, "تسليم", async v => { await rpc("hr_assign_asset", { p_asset: v.a, p_employee: v.e, p_condition: v.c, p_photo: v.photo ? await upload(v.e, v.photo, "asset") : null, p_on: v.on }); return "سُلّمت العهدة. يؤكد الموظف استلامها من خدماتي."; });
}
function fReturn(id) {
  const g = D.asg.find(x => x.id === id), a = D.A[g.asset_id];
  form(`استرجاع ${esc(a.name)}`, `<p>من ${esc(D.E[g.employee_id].full_name_ar)}، حالتها عند التسليم: ${esc(g.condition_out)}</p><div class="f">${inp("c", "الحالة عند الإعادة", "", "required data-w")}${inp("d", "تلف أو نقص", "", "data-w", "اتركها فارغة إن لم يوجد")}${sel("to", "تصبح بعد الاسترجاع", me.manager ? { available: "متاحة للتسليم", maintenance: "في الصيانة", lost: "مفقودة" } : { available: "متاحة للتسليم", maintenance: "في الصيانة" }, "available")}${inp("photo", "صورة عند الإعادة", "", 'type="file" accept="image/jpeg,image/png,image/webp"')}</div>`, "تأكيد الاسترجاع", async v => { await rpc("hr_return_asset", { p_assignment: id, p_condition: v.c, p_damage: v.d, p_photo: v.photo ? await upload(g.employee_id, v.photo, "asset") : null, p_to: v.to }); return "استُرجعت العهدة."; });
}
const info = (t, h) => { dlg.innerHTML = `<div class="in"><div class="dh"><h2>${t}</h2><button class="x" data-act="close">إغلاق</button></div>${h}</div>`; dlg.showModal(); };
async function run(b, f, m) { b.disabled = true; try { await f(); await refresh(); toast(m); } catch (e) { if (!/[ء-ي]/.test(e?.message)) console.error(e); toast(msg(e), true); b.disabled = false; } }

const ACT = {
  close: () => dlg.close(), "emp-new": () => fEmployee(), "emp-edit": b => fEmployee(D.E[b.dataset.id]), "term-new": b => fTerm(b.dataset.id), "sal-new": b => fSalary(b.dataset.id), file: b => openFile(b.dataset.path),
  "doc-new": b => fDoc(b.dataset.id, b.dataset.type), "ast-edit": b => fAsset(D.A[b.dataset.id]), "ast-give": b => fGive(b.dataset.id, b.dataset.emp), "ast-return": b => fReturn(b.dataset.id),
  sort: b => { const f = ui.emp, k = b.dataset.k; f.dir = f.sort === k ? -f.dir : 1; f.sort = k; $("#list").innerHTML = empTable(); },
  "civil-read": async (b, auto) => { const out = b.nextElementSibling, f = $(`[data-fill="${b.dataset.id}"]`).elements, was = b.textContent; b.disabled = true; b.textContent = "جارٍ القراءة…"; out.className = "hint"; out.textContent = "تُقرأ الصورة على جهازك ولا تُرسل إلى أحد. قد تأخذ المرة الأولى وقتاً أطول.";
    try { const { n, sure } = await readCivil(b.dataset.url); if (!n) { out.className = "hint warn"; out.textContent = "لم يتضح الرقم في الصورة. اكتبه من البطاقة."; } else { if (auto === true && f.civil_id.value) { b.disabled = false; b.textContent = was; out.textContent = ""; return; } f.civil_id.value = n; out.className = `hint ${sure ? "good" : "warn"}`; out.textContent = sure ? "وُضع الرقم في خانته. طابقه مع البطاقة ثم اضغط «حفظ»." : "وُضع رقم في الخانة، لكن القراءة غير مؤكدة. راجعه رقماً رقماً قبل الحفظ."; if (auto !== true) f.civil_id.focus({ preventScroll: true }); } }
    catch (e) { out.className = "hint warn"; out.textContent = /[ء-ي]/.test(e?.message) ? e.message : "تعذرت القراءة. اكتب الرقم من البطاقة."; } b.disabled = false; b.textContent = was; },
  bell: () => { const L = attention(); info("التنبيهات", L.length ? attList(L) : empty("لا تنبيهات", "كل شيء في وقته.")); },
  "sal-ok": b => run(b, async () => ok(await sb.from("salary_components").update({ status: "approved" }).eq("id", b.dataset.id)), "اعتُمد البند."),
  "sal-no": b => run(b, async () => ok(await sb.from("salary_components").update({ status: "rejected" }).eq("id", b.dataset.id)), "رُفض البند."),
  "doc-ok": b => { const d = D.docs.find(x => x.id === b.dataset.id); form(`اعتماد ${esc(D.T[d.type_id].name)}`, `<p>تأكد أن البيانات تطابق الملف.</p><div class="f">${inp("number", "رقم الوثيقة", d.number, 'dir="ltr"')}${inp("issue_date", "تاريخ الإصدار", d.issue_date, 'type="date"')}${inp("expiry_date", "تاريخ الانتهاء", d.expiry_date, 'type="date"')}</div>`, "اعتماد", async v => { checkCivil(d.employee_id, d.type_id, v.number); ok(await sb.from("employee_documents").update({ ...v, status: "current" }).eq("id", d.id)); await linkCivil(d.employee_id, d.type_id, v.number); return "اعتُمدت الوثيقة."; }); },
  "doc-no": b => form("رفض الوثيقة", `<div class="f">${inp("review_note", "السبب", "", "required data-w", "يظهر للموظف، مثل: الصورة غير واضحة")}</div>`, "رفض", async v => { ok(await sb.from("employee_documents").update({ status: "rejected", review_note: v.review_note }).eq("id", b.dataset.id)); return "رُفضت، ويرى الموظف السبب."; }),
  "ast-confirm": b => run(b, () => rpc("hr_confirm_asset", { p_assignment: b.dataset.id }), "سُجّل تأكيدك."),
  "ast-log": b => { const L = D.asg.filter(x => x.asset_id === b.dataset.id).reverse(); info(`سجل ${esc(D.A[b.dataset.id].name)}`, L.length ? `<ul class="tl">${L.map(x => `<li><b>${esc(D.E[x.employee_id]?.full_name_ar)}</b><small>من ${fdate(x.handed_on)} ${x.returned_on ? `إلى ${fdate(x.returned_on)}` : "وما زالت بحوزته"}</small><small>عند التسليم: ${esc(x.condition_out)}${x.condition_in ? `، عند الإعادة: ${esc(x.condition_in)}` : ""}${x.damage_note ? `، تلف: ${esc(x.damage_note)}` : ""}</small></li>`).join("")}</ul>` : empty("لم تُسلَّم من قبل", "")); },
  "ast-print": b => { const x = D.asg.find(y => y.id === b.dataset.id), a = D.A[x.asset_id], e = D.E[x.employee_id]; printDoc("محضر تسليم عهدة", `<table><tr><th>الموظف</th><td>${esc(e.full_name_ar)}</td><th>الرقم الوظيفي</th><td>${no(e)}</td></tr><tr><th>العهدة</th><td>${esc(a.name)}</td><th>النوع</th><td>${CAT[a.category]}</td></tr><tr><th>اللوحة أو التسلسلي</th><td>${esc(a.serial)}</td><th>القيمة</th><td>${a.value != null ? kwd(a.value) : ""}</td></tr><tr><th>تاريخ التسليم</th><td>${fdate(x.handed_on)}</td><th>الحالة</th><td>${esc(x.condition_out)}</td></tr>${x.returned_on ? `<tr><th>تاريخ الإعادة</th><td>${fdate(x.returned_on)}</td><th>الحالة</th><td>${esc(x.condition_in)} ${esc(x.damage_note)}</td></tr>` : ""}</table><div class="sig"><div>المستلم</div><div>المسلّم</div></div>`); },
  "emp-file": b => { const e = D.E[b.dataset.id], docs = D.docs.filter(d => d.employee_id === e.id && d.status === "current"); printDoc(`ملف الموظف ${e.full_name_ar}`, `<h2>البيانات الشخصية</h2>${tInfo(e)}<h2>الوظيفة</h2>${tJob(e).replace(/<button[^>]*>.*?<\/button>/g, "")}<h2>الوثائق</h2>${LebasReport.table(["الوثيقة", "الرقم", "تنتهي في", "الحالة"], docs.map(d => [esc(D.T[d.type_id].name), `<span class="n">${esc(docNo(d))}</span>`, fdate(d.expiry_date), level(d.expiry_date).t]))}<h2>العهد</h2>${LebasReport.table(["العهدة", "سُلّمت", "الحالة عند التسليم"], held(e.id).map(a => [esc(D.A[a.asset_id].name), fdate(a.handed_on), esc(a.condition_out)]))}`); },
  "emp-csv": () => csv("الموظفون", ["الرقم", "الاسم", "المسمى", "القسم", "الهاتف", "التعيين", "الحالة"], empRows().map(e => [no(e), e.full_name_ar, title(e), dep(e), e.phone, e.hire_date, STATUS[st(e)][0]])),
  "emp-print": () => { const R = empRows(), f = ui.emp; printDoc("كشف الموظفين", LebasReport.table(["الرقم", "الاسم", "المسمى", "القسم", "الهاتف", "التعيين", "الحالة"], R.map(e => [no(e), esc(e.full_name_ar), esc(title(e)), esc(dep(e)), `<span class="n">${esc(e.phone)}</span>`, fdate(e.hire_date), STATUS[st(e)][0]])), { meta: [["القسم", D.deps.find(d => d.id === f.dep)?.name || "كل الأقسام"], ["الحالة", f.status ? STATUS[f.status][0] : "كل من في الخدمة"]], kpis: [["عدد الموظفين", R.length], ["على رأس العمل", R.filter(e => st(e) === "active").length], ["في إجازة", R.filter(e => st(e) === "on_leave").length]] }); },
  "sal-print": () => { const E = live(), b = s => +(s.lines.find(l => l.kind === "basic")?.amount || 0), S = E.map(e => [e, salary(e.id)]), sum = f => S.reduce((a, [, s]) => a + Math.round(f(s) * 1000), 0) / 1000; printDoc("كشف الرواتب التعاقدية", LebasReport.table(["الرقم", "الموظف", "المسمى", "الأساسي", "البدلات", "الإجمالي"], S.map(([e, s]) => [no(e), esc(e.full_name_ar), esc(title(e)), ...(s.lines.length ? [kwd(b(s)), kwd(s.total - b(s)), `<b>${kwd(s.total)}</b>`] : ["غير مسجل", "", ""])]), ["", "الإجمالي", "", kwd(sum(b)), kwd(sum(s => s.total - b(s))), kwd(sum(s => s.total))]), { sub: "القيم المعتمدة في ملفات الموظفين. ليست مسيّر رواتب ولا مبالغ مصروفة." }); },
  "doc-print": () => { const R = docRows(), n = c => R.filter(d => d.status === "current" && level(d.expiry_date).c === c).length; printDoc("كشف وثائق الموظفين", LebasReport.table(["الموظف", "الوثيقة", "الرقم", "تنتهي في", "الحالة"], R.map(d => [esc(D.E[d.employee_id].full_name_ar), esc(D.T[d.type_id].name), `<span class="n">${esc(docNo(d))}</span>`, fdate(d.expiry_date), d.status === "pending" ? "تنتظر المراجعة" : level(d.expiry_date).t])), { sub: "الأقرب انتهاءً أولاً", kpis: [["عدد الوثائق", R.length], ["حرجة", n("r"), "منتهية أو توشك"], ["خلال 30 يوماً", n("o")], ["تنتظر المراجعة", R.filter(d => d.status === "pending").length]] }); },
  "asts-print": () => { const R = astRows(), n = s => R.filter(a => a.status === s).length; printDoc("كشف العهد", LebasReport.table(["الرقم", "العهدة", "النوع", "اللوحة أو التسلسلي", "القيمة", "الحالة", "بحوزة"], R.map(a => [a.asset_no, esc(a.name), CAT[a.category], `<span class="n">${esc(a.serial)}</span>`, a.value != null ? kwd(a.value) : "", ASTAT[a.status][0], esc(holder(a)?.full_name_ar || "")])), { kpis: [["عدد العهد", R.length], ["بحوزة الموظفين", n("assigned")], ["متاحة", n("available")], ["قيمة العهد", (R.reduce((s, a) => s + Math.round((a.value || 0) * 1000), 0) / 1000).toFixed(3), "د.ك، لما سُجلت قيمته"]] }); },
  "home-print": () => { const E = live(), L = attention(), c = D.deps.map(d => [d.name, E.filter(e => e.department_id === d.id).length]).filter(x => x[1]).sort((a, b) => b[1] - a[1]); printDoc("ملخص الموارد البشرية", `<h2>يحتاج إلى متابعة (${L.length})</h2>${LebasReport.table(["الموضوع", "التفاصيل", "الحالة"], L.map(a => [esc(a.text), esc(a.sub || ""), esc(a.label)]))}<h2>الموظفون حسب القسم</h2>${LebasReport.bars(c)}`, { kpis: [["في الخدمة", E.length], ["في إجازة", E.filter(e => st(e) === "on_leave").length], ["عهد بحوزة الموظفين", D.assets.filter(a => a.status === "assigned").length], ["رواتب تعاقدية", (E.reduce((a, e) => a + Math.round(salary(e.id).total * 1000), 0) / 1000).toFixed(3), "د.ك شهرياً"]] }); },
  "sal-csv": () => csv("الرواتب-التعاقدية", ["الرقم", "الاسم", "الإجمالي (د.ك)"], live().map(e => [no(e), e.full_name_ar, salary(e.id).lines.length ? salary(e.id).total.toFixed(3) : "غير مسجل"])),
  "doc-csv": () => csv("الوثائق", ["الموظف", "الوثيقة", "الرقم", "الانتهاء", "الحالة"], docRows().map(d => [D.E[d.employee_id].full_name_ar, D.T[d.type_id].name, docNo(d), d.expiry_date, d.status === "pending" ? "تنتظر المراجعة" : level(d.expiry_date).t])),
  "ast-csv": () => csv("العهد", ["الرقم", "العهدة", "النوع", "التسلسلي", "القيمة", "الحالة", "بحوزة"], astRows().map(a => [a.asset_no, a.name, CAT[a.category], a.serial, a.value, ASTAT[a.status][0], holder(a)?.full_name_ar])),
  "set-edit": b => { const s = D.settings.find(x => x.key === b.dataset.k), list = s.key === "doc_alert_days", time = /^work_(start|end)$/.test(s.key);
    if (s.key === "lead_review") return form(esc(s.label), `<p>عند اختيار نعم يرى المدير المباشر طلبات فريقه ويكتب رأيه. ولا يرى نوع الإجازة ولا سببها.</p><div class="f">${sel("value", "القيمة", [["0", "لا"], ["1", "نعم"]], s.value)}</div>`, "حفظ", async v => { ok(await sb.from("hr_settings").update({ value: v.value }).eq("key", s.key)); return "حُفظ الإعداد."; });
    if (s.key === "weekly_off") return form(esc(s.label), `<div class="f">${sel("value", "اليوم", DAYN.map((d, i) => [i, d]), s.value.split(",")[0])}</div>`, "حفظ", async v => { ok(await sb.from("hr_settings").update({ value: v.value }).eq("key", s.key)); return "حُفظ الإعداد."; });
    form(esc(s.label), `<div class="f">${inp("value", `القيمة (${esc(s.unit)})`, s.value, `required dir="ltr" ${time ? 'type="time"' : ""} pattern="${time ? ".*" : list ? "[0-9٠-٩]+(\\s*[,،]\\s*[0-9٠-٩]+)*" : /_rate$|_cap$/.test(s.key) ? "[0-9٠-٩]+([.٫][0-9٠-٩]{1,2})?" : "[0-9٠-٩]+"}"`, list ? "أيام مفصولة بفواصل" : "")}</div>`, "حفظ", async v => { ok(await sb.from("hr_settings").update({ value: v.value.replace(/٫/g, ".").replace(/،/g, ",").replace(/\s/g, "") }).eq("key", s.key)); return "حُفظ الإعداد."; }); },
  access: b => run(b, async () => { const id = b.dataset.id, { data } = await sb.from("hr_access").select("*").eq("app_user_id", id); ok(await (data?.length ? sb.from("hr_access").update({ active: !b.dataset.on }).eq("app_user_id", id) : sb.from("hr_access").insert({ app_user_id: id }))); }, b.dataset.on ? "سُحبت الصلاحية." : "مُنحت الصلاحية."),
  ...TIME_ACT, ...MORE_ACT, ...PAY_ACT,
  logout: async () => { await sb.auth.signOut({ scope: 'local' }); location.replace("index.html"); }
};
document.addEventListener("click", ev => { const b = ev.target.closest("[data-act]"); if (b) { ev.preventDefault(); return ACT[b.dataset.act](b); } if (ev.target === dlg) return; const l = ev.target.closest("dialog a[href^='#']"); if (l) dlg.close(); const r = ev.target.closest("tr.go"); if (r && !ev.target.closest("a,button,select")) location.hash = r.dataset.href; if (!ev.target.closest(".search")) $("#search-results").hidden = true; });
document.addEventListener("submit", async ev => { const f = ev.target.closest("[data-form]"); if (!f) return; ev.preventDefault(); const n = f.name.value.trim?.() ?? f.elements.name.value.trim(); if (n) run($("button", f), async () => ok(await sb.from(f.dataset.form === "dep" ? "hr_departments" : "hr_job_titles").insert({ name: n })), "أُضيف."); });
document.addEventListener("change", ev => { const s = ev.target.closest("[data-act-change]"); if (s) run(s, () => rpc("hr_link_custody", { p_custody: s.dataset.id, p_employee: s.value || null }), "رُبطت العهدة."); });
document.addEventListener("input", ev => {
  const f = ev.target.closest("[data-f]"); if (f) { ui[f.dataset.f][ev.target.name] = ev.target.value; $("#list").innerHTML = { emp: empTable, doc: docList, ast: astList }[f.dataset.f](); return; }
  if (ev.target.id === "search") {
    const q = norm(ev.target.value.trim()), R = $("#search-results"); if (q.length < 2) { R.hidden = true; return; }
    const hit = (t, s, h, k) => norm(k).includes(q) ? `<a href="${h}">${esc(t)}<small>${esc(s)}</small></a>` : "";
    const o = D.emps.map(e => hit(e.full_name_ar, `موظف، ${title(e)}`, `#/employees/${e.id}`, [e.full_name_ar, e.full_name_en, e.phone, no(e), D.P[e.id]?.civil_id].join(" "))).concat(D.docs.filter(d => d.status === "current").map(d => hit(`${D.T[d.type_id].name}، ${D.E[d.employee_id].full_name_ar}`, "وثيقة", `#/employees/${d.employee_id}/docs`, `${D.T[d.type_id].name} ${d.number || ""}`)), D.assets.map(a => hit(a.name, `عهدة، ${holder(a)?.full_name_ar || ASTAT[a.status][0]}`, holder(a) ? `#/employees/${holder(a).id}/assets` : "#/assets", `${a.name} ${a.serial || ""}`))).filter(Boolean);
    R.innerHTML = o.slice(0, 12).join("") || `<div class="empty">لا نتائج</div>`; R.hidden = false;
  }
});

// ---------- التنقل ----------
function menu() {
  if (me.admin) return [["", "الرئيسية"], ["employees", "الموظفون"], ["attendance", "الحضور"], ["leaves", "الإجازات"], ["requests", "الطلبات"], ["circulars", "التعاميم"], ["documents", "الوثائق"], ["payroll", "الرواتب"], ["assets", "العهد"], ["log", "السجل"], ["settings", "الإعدادات"], ["me", "خدماتي"]];
  return [...(me.accountant ? [["employees", "الموظفون"], ["payroll", "الرواتب"], ["assets", "العهد"]] : []), ...(me.leads ? [["team", "فريقي"]] : []), ["me", "خدماتي"]];
}
async function render() {
  const turn = render.n = (render.n || 0) + 1;
  const p = location.hash.replace(/^#\/?/, "").split("/"), M = menu(); let r = p[0]; const okR = M.some(m => m[0] === r) || (me.admin && ["org", "shifts", "data"].includes(r)) || ((me.admin || me.accountant) && ["salaries", "advances"].includes(r)); if (!okR) r = me.admin ? "" : M[0][0];
  if (r === "employees" && p[1] === "s") { ui.emp = { ...ui.emp, status: p[2], dep: "" }; p.length = 1; } if (r === "employees" && p[1] === "d") { ui.emp = { ...ui.emp, dep: p[2], status: "" }; p.length = 1; }
  if (r === "documents" && p[1]) ui.doc = { q: "", type: "", level: p[1] }; if (r === "assets" && p[1]) ui.ast = { q: "", cat: "", status: p[1] };
  const A = attention().length, at = { org: "employees", data: "employees", shifts: "attendance", salaries: "payroll", advances: "payroll" }[r] ?? r;
  $("#nav").innerHTML = M.map(([k, t]) => `<a href="#/${k}" class="${k === at ? "on" : ""}" ${k === at ? 'aria-current="page"' : ""}>${t}${A && k === (me.admin ? "" : "me") ? `<i aria-label="${A} تنبيهات">${A}</i>` : ""}</a>`).join("");
  $("#nav .on")?.scrollIntoView({ inline: "center", block: "nearest" }); $("#search-box").hidden = !me.admin; $$(".back,.back-m").forEach(a => a.hidden = ["agent", "supervisor", "accountant"].includes(me.role)); const bell = $("#bell"); bell.hidden = !A; bell.textContent = `التنبيهات ${A}`; bell.dataset.act = "bell"; $("#search-results").hidden = true;
  $("#who").innerHTML = `${esc(me.name)}<small>${me.admin && !me.manager ? "مسؤول الموارد البشرية" : ROLE[me.role]}</small>`;
  const V = $("#view");
  try { const html = r === "employees" && p[1] ? await vEmployee(p[1], p[2]) : await ({ "": vHome, employees: vEmployees, org: vOrg, data: () => vData(p[1]), salaries: vSalaries, payroll: () => vPayroll(p[1]), advances: vAdvances, attendance: vAttendance, leaves: vLeaves, shifts: vShifts, requests: vRequests, circulars: vCirculars, documents: vDocuments, assets: vAssets, log: vLog, settings: vSettings, team: vTeam, me: vMe })[r](); if (turn === render.n) { V.innerHTML = html; V.dataset.view = r; if (r === "data") readCards(); } }
  catch (e) { console.error(e); V.innerHTML = `<div class="note r">${esc(msg(e))}</div><button class="btn" data-act="retry">إعادة المحاولة</button>`; }
}
async function refresh() { await load(); await render(); }
ACT.retry = () => location.reload();
document.addEventListener("input", e => { if (e.target.type === "date") e.target.classList.toggle("nil", !e.target.value); });
window.addEventListener("hashchange", () => {
  const h = location.hash.replace(/^#\/?/, ""); // فتح القسم من القائمة يبدأ بلا مرشحات سابقة
  if (h === "employees") Object.assign(ui.emp, { q: "", dep: "", status: "", mode: "" }); if (h === "documents") ui.doc = { q: "", type: "", level: "" }; if (h === "assets") ui.ast = { q: "", cat: "", status: "" };
  render(); scrollTo(0, 0); $("#view").focus({ preventScroll: true }); });
(async () => {
  try {
    const { data: { session } } = await sb.auth.getSession(); if (!session) return location.replace("index.html");
    me = await rpc("hr_whoami"); if (!me || me.must_change || me.role === "partner") return location.replace("index.html");
    // قفل البصمة في لباس: من فعّله يفتح من الصفحة الرئيسية أولاً
    if (localStorage.getItem(`lebas_bio_cred_${me.id}`) && sessionStorage.getItem("lebas_unlocked") !== me.id) return location.replace("index.html");
    await refresh();
  } catch (e) { console.error(e); $("#view").innerHTML = `<div class="note r">${esc(msg(e))}</div><button class="btn" data-act="retry">إعادة المحاولة</button>`; }
})();
