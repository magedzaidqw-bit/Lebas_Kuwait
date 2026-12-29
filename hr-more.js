// بقية خدمات الموارد البشرية: جداول الدوام، والطلبات، والشكاوى، والتعاميم، وتقويم الإجازات. يُحمَّل قبل hr.js ويستعمل أدواته.
// القرار دائماً للمسؤول: ما هنا يعرض الأرقام بجانب الطلب ولا يقرر، ولا علاقة له بالراتب المصروف.
"use strict";
const RK = { permission: "استئذان", overtime: "عمل إضافي", home: "عمل من المنزل", excuse: "عذر غياب", certificate: "شهادة راتب", data: "تعديل بيانات" };
const RSTAT = { pending: ["ينتظر القرار", "y"], approved: ["معتمد", "ok"], rejected: ["مرفوض", "r"], cancelled: ["ملغى", ""] };
const CSTAT = { new: ["وصلت", "y"], reviewing: ["قيد المتابعة", "l"], closed: ["أُغلقت", "ok"] };
const STEP = { sent: "أُرسل الطلب", recorded: "سجّله المسؤول معتمداً", approved: "اعتُمد", rejected: "رُفض", cancelled: "أُلغي", lead_yes: "المدير المباشر: موافق", lead_no: "المدير المباشر: غير موافق" };
const PLACE = { home: "من المنزل", field: "ميداني" };
const DATAF = { phone: "الهاتف", email: "البريد", address: "العنوان", emergency_name: "جهة الطوارئ", emergency_phone: "هاتف الطوارئ", full_name_en: "الاسم بالإنجليزية" };
const area = (n, t, a = "", h = "") => `<label class="w">${t}${/required/.test(a) ? " *" : ""}<textarea name="${n}" rows="5" ${a}></textarea>${h ? `<small>${h}</small>` : ""}</label>`;
const mins = (a, b) => (+b.slice(0, 2) * 60 + +b.slice(3, 5)) - (+a.slice(0, 2) * 60 + +a.slice(3, 5));
const dur = m => { const h = Math.floor(m / 60), r = m % 60, H = h === 1 ? "ساعة" : h === 2 ? "ساعتان" : h && h <= 10 ? `${h} ساعات` : h ? `${h} ساعة` : ""; return [H, r ? `${r} دقيقة` : ""].filter(Boolean).join(" و") || "0"; };

async function loadMore() {
  const [shifts, empShifts, reqs, events, complaints, circulars, reads, teamReq] = await Promise.all([all("hr_shifts", "name"), all("hr_employee_shifts", "from_day"), all("hr_requests", "no"), all("hr_request_events"), all("hr_complaints", "no"), all("hr_circulars", "no"), all("hr_circular_reads", "read_at"), me.leads ? rpc("hr_team_requests") : []]);
  return { shifts, empShifts, reqs, events, complaints, circulars, reads, teamReq, SH: Object.fromEntries(shifts.map(s => [s.id, s])) };
}

// ---------- الدوام ----------
function shiftOf(e, d) {
  const a = e && D.empShifts.filter(x => x.employee_id === e.id && x.from_day <= d).at(-1), h = a && D.SH[a.shift_id];
  return h ? { ...h, off: h.off_days, home: h.home_days } : { name: "دوام الشركة", kind: !e || e.work_mode === "fixed" ? "fixed" : "free", start_time: D.rules.start, end_time: D.rules.end, off: D.rules.off, home: [] };
}
const days = L => L.map(x => DAYN[x]).join(" و") || "لا يوجد";
const shiftText = s => s.kind === "flexible" ? `مرن، ${dur(s.minutes)} في اليوم` : `من ${wclock(s.start_time)} إلى ${wclock(s.end_time)}${s.kind === "free" ? "، بلا احتساب تأخير" : ""}`;
function vShifts() {
  const E = live(), n = s => E.filter(e => shiftOf(e, TODAY).id === s.id).length;
  return head("جداول الدوام", `دوام الشركة ${shiftText(shiftOf(null, TODAY))}، والراحة: ${days(D.rules.off)}`, `<button class="btn" data-act="shift-new">جدول جديد</button><a class="btn g" href="#/attendance">رجوع إلى الحضور</a>`) +
    `<section class="panel"><h2>الجداول</h2>${D.shifts.length ? `<ul class="att">${D.shifts.map(s => `<li><div><b>${esc(s.name)}</b><small>${shiftText(s)}. الراحة: ${days(s.off_days)}${s.home_days.length ? `. من المنزل: ${days(s.home_days)}` : ""}</small></div><span class="tag ${s.active ? "ok" : ""}">${s.active ? `عليه الآن: ${n(s)}` : "موقوف"}</span><button class="btn g s keep" data-act="shift-edit" data-id="${s.id}">تعديل</button></li>`).join("")}</ul>` : empty("الكل على دوام الشركة", "أنشئ جدولاً لمن يختلف دوامه أو راحته، أو لشهر رمضان.")}</section>
    <section class="panel"><div class="head"><h2 style="margin:0">دوام كل موظف</h2>${E.length ? `<button class="btn" data-act="shift-give">نقل موظفين إلى جدول</button>` : ""}</div>${E.length ? `<div class="tw"><table class="st"><thead><tr><th class="p">الموظف</th><th class="p">الآن</th><th class="p">الدوام</th><th class="p">القادم</th></tr></thead><tbody>${E.map(e => { const s = shiftOf(e, TODAY), x = D.empShifts.find(a => a.employee_id === e.id && a.from_day > TODAY); return `<tr><td class="per-c">${person(e)}</td><td data-l="الآن">${esc(s.name)}</td><td data-l="الدوام">${e.attendance_by === "none" ? "لا يُسجَّل حضوره" : shiftText(s)}</td><td data-l="القادم">${x ? `<span>${esc(D.SH[x.shift_id]?.name || "دوام الشركة")} <small>من ${fdate(x.from_day)}</small></span>` : ""}</td></tr>`; }).join("")}</tbody></table></div>` : empty("لا موظفين بعد", "")}</section>`;
}
function fShift(s) {
  const used = s && D.empShifts.some(a => a.shift_id === s.id), dis = used ? "disabled" : "", box = (n, L) => DAYN.map((d, i) => `<label class="ck"><input type="checkbox" name="${n}${i}" ${L.includes(i) ? "checked" : ""} ${dis} /> ${d}</label>`).join("");
  form(s ? `تعديل ${esc(s.name)}` : "جدول دوام جديد", `${used ? `<div class="note">عمل به موظفون، فلا تتغير ساعاته. لتغييرها أنشئ جدولاً جديداً وانقلهم إليه.</div>` : ""}<div class="f">${inp("name", "الاسم", s?.name, 'required maxlength="60"', "مثل: دوام رمضان")}${sel("kind", "النوع", { fixed: "ثابت بوقت محدد", flexible: "مرن بعدد ساعات" }, s?.kind || "fixed", null, dis)}${inp("start_time", "البداية", s?.start_time?.slice(0, 5) || D.rules.start, `type="time" ${dis}`)}${inp("end_time", "النهاية", s?.end_time?.slice(0, 5) || D.rules.end, `type="time" ${dis}`)}${inp("hours", "الساعات المطلوبة", s?.minutes ? s.minutes / 60 : 8, `type="number" min="1" max="16" step="0.5" ${dis}`)}${s ? sel("active", "الحالة", { 1: "مستعمل", 0: "موقوف" }, s.active ? 1 : 0) : ""}</div><fieldset><legend>أيام الراحة</legend><div class="cks">${box("o", s?.off_days || D.rules.off)}</div></fieldset><fieldset><legend>أيام العمل من المنزل</legend><div class="cks">${box("h", s?.home_days || [])}</div></fieldset>`, "حفظ", async v => {
    const L = n => DAYN.map((_, i) => i).filter(i => v[n + i]), fixed = (used ? s.kind : v.kind) === "fixed";
    const o = used ? { ...s, name: v.name, active: v.active === "1" } : { name: v.name, kind: v.kind, start_time: fixed ? v.start_time : null, end_time: fixed ? v.end_time : null, minutes: fixed ? null : Math.round(v.hours * 60), off_days: L("o"), home_days: L("h"), active: v.active !== "0" };
    await rpc("hr_save_shift", { p_id: s?.id ?? null, s: o }); return "حُفظ الجدول.";
  });
  const f = $("form", dlg), sw = () => { const x = f.elements.kind.value === "fixed"; ["start_time", "end_time"].forEach(k => f.elements[k].closest("label").hidden = !x); f.elements.hours.closest("label").hidden = x; }; f.elements.kind.onchange = sw; sw();
}
function fGiveShift() {
  const E = live().filter(e => e.id !== me.employee_id || me.manager);
  form("نقل موظفين إلى جدول", `<div class="f">${sel("shift", "الجدول", [["", "دوام الشركة"], ...D.shifts.filter(s => s.active).map(s => [s.id, s.name])], D.shifts.find(s => s.active)?.id)}${inp("from", "ابتداءً من", TODAY, `type="date" required min="${addD(TODAY, -31)}"`, "إن كان ماضياً يُعاد حساب التأخير من هذا اليوم")}</div><fieldset><legend>الموظفون</legend><div class="cks">${E.map(e => `<label class="ck"><input type="checkbox" name="e_${e.id}" /> ${esc(e.full_name_ar)}</label>`).join("")}</div></fieldset>`, "نقل", async v => {
    const L = E.filter(e => v["e_" + e.id]).map(e => e.id); if (!L.length) throw new Error("اختر موظفاً واحداً على الأقل.");
    await rpc("hr_assign_shift", { p_employees: L, p_shift: v.shift, p_from: v.from }); return `نُقلوا إلى الجدول، وعددهم ${L.length}.`;
  });
}

// ---------- الطلبات ----------
const reqWhen = r => r.kind === "home" ? (r.day === r.end_day ? dname(r.day) : `من ${dname(r.day)} إلى ${dname(r.end_day)}`) : r.kind === "excuse" ? dname(r.day) : r.kind === "certificate" ? `إلى ${esc(r.payload.to)}` : r.kind === "data" ? Object.keys(r.payload).map(k => DATAF[k]).join("، ") : `${dname(r.day)}، من ${wclock(r.from_time)} إلى ${wclock(r.to_time)}، ${r.kind === "overtime" && r.status === "approved" ? "المعتمد " : ""}${dur(r.kind === "overtime" ? r.minutes : mins(r.from_time, r.to_time))}`;
const okReq = (id, kind) => D.reqs.filter(r => r.employee_id === id && r.kind === kind && r.status === "approved");
const otMin = (id, m) => okReq(id, "overtime").filter(r => r.day.slice(0, 7) === m).reduce((a, r) => a + r.minutes, 0);
const leadTag = r => r.lead_ok == null ? "" : `<span class="tag wrap ${r.lead_ok ? "ok" : "o"}">المدير المباشر: ${r.lead_ok ? "موافق" : "غير موافق"}${r.lead_note ? `، ${esc(r.lead_note)}` : ""}</span>`;
function reqNotes(r) {
  const L = [], id = r.employee_id, a = r.day && D.att[id + r.day], t = (x, c = "") => L.push(`<span class="tag wrap ${c}">${esc(x)}</span>`);
  if (r.kind === "permission") { const P = okReq(id, "permission").filter(x => x.day.slice(0, 7) === r.day.slice(0, 7)); t(P.length ? `له هذا الشهر ${P.length} استئذان، مجموعها ${dur(P.reduce((s, x) => s + mins(x.from_time, x.to_time), 0))}` : "أول استئذان له هذا الشهر"); }
  if (r.kind === "overtime") {
    const O = okReq(id, "overtime"), wk = d => addD(d, -new Date(d).getUTCDay()), same = O.filter(x => x.day === r.day).reduce((s, x) => s + x.minutes, 0), u = f => new Set([...O.filter(f).map(x => x.day), r.day]).size, y = O.filter(x => x.day.slice(0, 4) === r.day.slice(0, 4)), S = k => +set(k, 0);
    if (r.day <= TODAY) t(a?.check_in ? `المسجّل: حضر ${clock(a.check_in)}${a.check_out ? ` وانصرف ${clock(a.check_out)}` : " ولم يسجّل انصرافه"}` : "لا ساعات مسجلة له في هذا اليوم", a?.check_out ? "" : "y");
    if (S("ot_day_hours") && same + r.minutes > S("ot_day_hours") * 60) t(`يتجاوز ${dur(S("ot_day_hours") * 60)} في اليوم`, "o");
    if (S("ot_week_days") && u(x => wk(x.day) === wk(r.day)) > S("ot_week_days")) t(`يتجاوز ${S("ot_week_days")} أيام في الأسبوع`, "o");
    if (S("ot_year_hours") && y.reduce((s, x) => s + x.minutes, 0) + r.minutes > S("ot_year_hours") * 60) t(`يتجاوز ${S("ot_year_hours")} ساعة في السنة`, "o");
    if (S("ot_year_days") && u(x => x.day.slice(0, 4) === r.day.slice(0, 4)) > S("ot_year_days")) t(`يتجاوز ${S("ot_year_days")} يوماً في السنة`, "o");
    if (isOff(r.day, D.E[id])) t("في يوم راحته أو عطلة", "y");
  }
  if (r.kind === "excuse") { t(a?.status === "absent" ? "مسجّل غائباً" : "لا تسجيل في هذا اليوم"); if (!r.file_path) t("بلا مرفق"); }
  if (r.kind === "certificate") t(salary(id).lines.length ? "له راتب معتمد" : "لا راتب معتمد في ملفه", salary(id).lines.length ? "ok" : "o");
  return L.join(" ") + leadTag(r);
}
const dataDiff = r => `<dl class="diff">${Object.entries(r.payload).map(([k, v]) => { const old = ["phone", "full_name_en"].includes(k) ? D.E[r.employee_id][k] : D.P[r.employee_id]?.[k]; return `<div><dt>${DATAF[k]}</dt><dd>${esc(v)}</dd><small>${r.status === "pending" ? `المسجّل الآن: ${esc(old || "لا شيء")}` : ""}</small></div>`; }).join("")}</dl>`;
const pathBtn = id => D.events.some(x => x.ref === id) ? `<button class="btn g s keep" data-act="path" data-id="${id}">المسار</button>` : "";
const fileBtn = p => p ? `<button class="btn g s keep" data-act="file" data-path="${esc(p)}">المرفق</button>` : "";
function reqRow(r, withEmp, act) {
  const own = r.employee_id === me.employee_id, can = act && (r.status === "pending" && own || r.status === "approved" && !["certificate", "data"].includes(r.kind) && (own ? me.manager : me.admin));
  return `<li><div><b>${withEmp ? `${esc(D.E[r.employee_id].full_name_ar)}، ` : ""}${RK[r.kind]}</b><small>${reqWhen(r)}</small>${r.reason ? `<small>السبب: ${esc(r.reason)}</small>` : ""}${r.decision_note ? `<small>الرد: ${esc(r.decision_note)}</small>` : ""}${r.kind === "certificate" && r.status === "approved" && !me.admin ? "<small>تتسلمها موقعة من الموارد البشرية.</small>" : ""}</div>${tag(RSTAT[r.status])}<span class="acts keep">${fileBtn(r.file_path)}${r.kind === "certificate" && r.status === "approved" && me.admin ? `<button class="btn g s keep" data-act="cert-print" data-id="${r.id}">طباعة الشهادة</button>` : ""}${pathBtn(r.id)}${can ? `<button class="btn g s keep" data-act="req-cancel" data-id="${r.id}">إلغاء</button>` : ""}</span></li>`;
}
function vRequests() {
  const P = D.reqs.filter(r => r.status === "pending"), f = ui.req, O = D.reqs.filter(r => r.status !== "pending" && (!f || r.kind === f)).reverse(), C = [...D.complaints].reverse();
  return head("الطلبات", "", `<button class="btn" data-act="req-for">تسجيل طلب لموظف</button>`) +
    `<section class="panel"><h2>تنتظر القرار${P.length ? ` (${P.length})` : ""}</h2>${P.length ? `<ul class="att">${P.map(r => `<li><div><b>${esc(D.E[r.employee_id].full_name_ar)}، ${RK[r.kind]}</b>${r.kind === "data" ? dataDiff(r) : `<small>${reqWhen(r)}</small>`}${r.reason ? `<small>السبب: ${esc(r.reason)}</small>` : ""}<div class="notes">${reqNotes(r)}</div></div>${fileBtn(r.file_path)}${r.employee_id === me.employee_id ? tag(["يقرره غيرك", ""]) : `<span class="acts keep"><button class="btn s" data-act="req-ok" data-id="${r.id}">اعتماد</button><button class="btn r s" data-act="req-no" data-id="${r.id}">رفض</button></span>`}</li>`).join("")}</ul>` : empty("لا طلبات معلقة", "تظهر هنا طلبات الموظفين من خدماتي. وطلبات الإجازة في صفحة الإجازات.")}</section>` +
    (me.manager ? `<section class="panel"><h2>الشكاوى والملاحظات السرية</h2>${C.length ? `<ul class="att">${C.map(c => `<li><div><b>${esc(c.subject)}</b><small>${esc(D.E[c.employee_id].full_name_ar)}، ${c.kind === "note" ? "ملاحظة" : "شكوى"}، ${ftime(c.created_at)}</small></div>${tag(CSTAT[c.status])}<button class="btn g s keep" data-act="comp-open" data-id="${c.id}">${c.status === "closed" ? "عرض" : "قراءة ورد"}</button></li>`).join("")}</ul>` : empty("لا شكاوى", "")}<p class="hint">تظهر للمدير وحده، ولا تظهر لمسؤول الموارد ولا في سجل التدقيق.</p></section>` : "") +
    `<section class="panel"><div class="head"><h2 style="margin:0">ما حُسم</h2><select data-req-kind aria-label="نوع الطلب" style="width:auto">${opts(RK, f, "كل الأنواع")}</select></div>${O.length ? `<ul class="att">${O.slice(0, 100).map(r => reqRow(r, true, true)).join("")}</ul>` : empty("لا شيء بعد", "")}</section>`;
}
function fReq(kind, id) {
  const own = id === me.employee_id, e = D.E[id], P = D.P[id] || {}, E = live().filter(x => x.id !== me.employee_id), day = kind === "home" ? addD(TODAY, 1) : TODAY;
  const reason = inp("reason", "السبب", "", 'required data-w maxlength="300"');
  const body = {
    permission: inp("day", "اليوم", day, 'type="date" required') + inp("from_time", "من", "", 'type="time" required') + inp("to_time", "إلى", "", 'type="time" required') + reason,
    overtime: inp("day", "اليوم", day, 'type="date" required') + inp("from_time", "من", "", 'type="time" required') + inp("to_time", "إلى", "", 'type="time" required', "قبل الدوام أو بعده، أو في يوم راحة") + reason,
    home: inp("day", "من", day, 'type="date" required') + inp("end_day", "إلى", day, 'type="date" required') + reason,
    excuse: inp("day", "يوم الغياب", day, `type="date" required max="${TODAY}"`) + reason + inp("file", "المرفق", "", `type="file" data-w ${FILE}`, "اختياري"),
    certificate: inp("to", "الجهة التي تُقدَّم إليها", "", 'required data-w maxlength="120"', "مثل اسم البنك أو السفارة"),
    data: Object.keys(DATAF).map(k => inp(k, DATAF[k], (["phone", "full_name_en"].includes(k) ? e?.[k] : P[k]) || "", `${/phone/.test(k) ? 'type="tel" dir="ltr"' : k === "email" ? 'type="email" dir="ltr"' : k === "full_name_en" ? 'dir="ltr"' : ""} maxlength="200"${k === "address" ? " data-w" : ""}`)).join("")
  }[kind];
  form(own ? `طلب ${RK[kind]}` : `تسجيل ${RK[kind]}`, `${kind === "data" ? "<p>غيّر ما تريد تعديله واترك الباقي. لا يتغير ملفك إلا بعد الموافقة.</p>" : ""}<div class="f">${id ? "" : sel("emp", "الموظف", E.map(x => [x.id, x.full_name_ar]), "", "اختر", "required")}${body}</div>${own ? "" : `<p class="hint">يُسجَّل معتمداً باسمك.</p>`}`, own ? "إرسال الطلب" : "تسجيل", async v => {
    const emp = id || v.emp, p = { payload: {} };
    ["day", "end_day", "from_time", "to_time", "reason"].forEach(k => { if (v[k]) p[k] = v[k]; });
    if (kind === "certificate") p.payload.to = v.to;
    if (kind === "data") { Object.keys(DATAF).forEach(k => { const old = ["phone", "full_name_en"].includes(k) ? e[k] : P[k]; if (v[k] && v[k] !== (old || "")) p.payload[k] = v[k]; }); if (!Object.keys(p.payload).length) throw new Error("لم تغيّر شيئاً."); }
    if (v.file) p.file_path = await upload(emp, v.file, "request");
    await rpc("hr_request", { p_employee: emp, p_kind: kind, p }); return own ? "أُرسل طلبك، وتجد الرد هنا في خدماتي." : "سُجّل معتمداً.";
  });
}
function printCert(r) {
  const x = r.result, L = x.lines; if (!x) return;
  printDoc("شهادة راتب", `<p>إلى: <b>${esc(r.payload.to)}</b></p><p>تفيد شركة زيرو ويست، لباس الكويت، بأن الموظف المذكورة بياناته أدناه يعمل لديها، وأن راتبه الشهري بموجب المسجّل المعتمد في ملفه كما يلي:</p><table><tr><th>الاسم</th><td>${esc(x.name)}</td><th>الرقم الوظيفي</th><td>${String(x.no).padStart(4, "0")}</td></tr><tr><th>المسمى</th><td>${esc(x.title || "غير محدد")}</td><th>تاريخ المباشرة</th><td>${fdate(x.hired)}</td></tr></table><h2>الراتب الشهري</h2>${LebasReport.table(["البند", "المبلغ"], L.map(l => [esc(l.label), kwd(l.amount)]), ["الإجمالي", kwd(x.total)])}<p>أُعطيت هذه الشهادة بناءً على طلب الموظف، دون أدنى مسؤولية على الشركة تجاه حقوق الغير.</p><div class="sig"><div>اسم المخوّل وتوقيعه</div><div>ختم الشركة</div></div>`, { internal: false, by: "", meta: [["رقم الشهادة", r.no], ["تاريخ الإصدار", td(x.on)]], sub: "لا تُعتمد إلا بتوقيع الشركة وختمها" });
}

// ---------- تقويم تداخل الإجازات ----------
const calStaff = (d, dep) => staffOn(d).filter(e => !dep || e.department_id === dep);
function dayForce(d, dep, extra) { // من يعمل في هذا اليوم ومن يغيب، دون عدّ من هو في راحته
  const S = calStaff(d, dep).filter(e => !isOff(d, e)), on = (e, s) => D.leaves.some(l => l.employee_id === e.id && l.status === s && l.start_day <= d && l.end_day >= d), away = S.filter(e => on(e, "approved") || extra === e.id), wait = S.filter(e => !away.includes(e) && on(e, "pending"));
  return { all: S.length, away, wait, free: S.length - away.length };
}
const lowDeps = (d, dep) => d < TODAY ? [] : D.deps.filter(x => x.min_staff && (!dep || x.id === dep)).filter(x => { const f = dayForce(d, x.id); return f.all && f.free < x.min_staff; });
function leaveCal() {
  const c = ui.cal, m = c.month, first = new Date(m + "-01").getUTCDay(), R = range(m + "-01", monthEnd(m)), dep = D.DEP[c.dep], short = e => e.full_name_ar.split(" ")[0];
  const cells = R.map(d => { const f = dayForce(d, c.dep), low = lowDeps(d, c.dep), k = !f.all ? "n" : low.length ? "r" : f.away.length > 1 ? "y" : f.away.length ? "l" : "ok", names = [...f.away.map(e => e.full_name_ar), ...f.wait.map(e => `${e.full_name_ar} (ينتظر القرار)`)];
    return `<div role="listitem" class="${k}${d === TODAY ? " t" : ""}" title="${dname(d)}: ${f.all ? `المتاحون ${f.free} من ${f.all}` : "راحة أو عطلة"}${names.length ? `. في إجازة: ${esc(names.join("، "))}` : ""}"><span class="num">${+d.slice(8)}</span>${f.all ? `<em>${[...f.away.map(e => esc(short(e))), ...f.wait.map(e => esc(short(e)) + "؟")].slice(0, 3).join("، ")}</em><small><span class="num">${f.free}/${f.all}</span></small>` : "<small>راحة</small>"}</div>`; }).join("");
  // الأيام المتتالية ذات الحال الواحدة في سطر واحد
  const rows = []; R.filter(d => d >= TODAY).forEach(d => { const f = dayForce(d, c.dep), low = lowDeps(d, c.dep); if (!f.all || (f.away.length + f.wait.length < 2 && !low.length)) return; const key = [f.away.map(e => e.id), f.wait.map(e => e.id), low.map(x => x.id)].join("|"), last = rows.at(-1); if (last?.key === key && last.free === f.free) last.b = d; else rows.push({ a: d, b: d, key, ...f, low }); });
  const months = [...Array(15)].map((_, i) => new Date(Date.UTC(+TODAY.slice(0, 4), +TODAY.slice(5, 7) - 3 + i, 1)).toISOString().slice(0, 7));
  return `<section class="panel"><div class="head"><h2 style="margin:0">تقويم الإجازات والمتاحون للعمل</h2><div class="acts"><select data-cal="month" aria-label="شهر التقويم" style="width:auto">${opts(months.map(x => [x, mname(x)]), m)}</select><select data-cal="dep" aria-label="قسم التقويم" style="width:auto">${opts(D.deps.map(x => [x.id, x.name]), c.dep, "كل الأقسام")}</select>${dep ? `<button class="btn g" data-act="min-staff" data-id="${dep.id}">${dep.min_staff ? `الحد الأدنى: ${dep.min_staff}` : "تحديد الحد الأدنى"}</button>` : ""}</div></div>
    <div class="cal lc" role="list" aria-label="${mname(m)}">${DAYN.map(n => `<b aria-hidden="true">${n.replace("ال", "")}</b>`).join("")}${"<i></i>".repeat(first)}${cells}</div>
    <p class="hint">الرقم أسفل اليوم: المتاحون من المفترض عملهم. الأزرق إجازة واحدة، والأصفر أكثر من إجازة، والأحمر أقل من الحد الأدنى للقسم. وعلامة ؟ طلب ينتظر القرار.</p>
    <h3>أيام تحتاج إلى انتباه</h3>${rows.length ? `<ul class="att">${rows.map(r => `<li><div><b>${r.a === r.b ? dname(r.a) : `من ${dname(r.a)} إلى ${dname(r.b)}`}</b><small>${[...r.away.map(e => e.full_name_ar), ...r.wait.map(e => `${e.full_name_ar} (ينتظر القرار)`)].map(esc).join("، ")}</small></div><span class="tag wrap ${r.low.length ? "r" : "y"}">المتاحون ${r.free} من ${r.all}${r.low.length ? `، دون الحد في ${esc(r.low.map(x => x.name).join("، "))}` : ""}</span></li>`).join("")}</ul>` : `<p>${monthEnd(m) < TODAY ? "انتهى هذا الشهر." : "لا تداخل فيما بقي من هذا الشهر."}</p>`}</section>`;
}
// أثر الطلب على القسم، يظهر بجانبه عند القرار
function leaveImpact(l) {
  const e = D.E[l.employee_id]; if (!e.department_id) return ""; let w;
  range(l.start_day, l.end_day).forEach(d => { if (isOff(d, e)) return; const f = dayForce(d, e.department_id, e.id); if (f.all > 1 && (!w || f.free < w.free)) w = { ...f, d }; }); if (!w) return "";
  const min = D.DEP[e.department_id].min_staff; return `<span class="tag wrap ${min && w.free < min ? "r" : ""}">يبقى في القسم ${w.free} من ${w.all}${min && w.free < min ? `، والحد الأدنى ${min}` : ""}</span>`;
}
function leaveTypes() {
  return `<section class="panel"><div class="head"><h2 style="margin:0">أنواع الإجازات</h2>${me.manager ? `<button class="btn g s" data-act="lt-edit">نوع جديد</button>` : ""}</div><ul class="att">${D.ltypes.map(t => `<li><div><b>${esc(t.name)}</b><small>${esc(t.pay)}. ${t.max_days ? `الحد ${dayWord(t.max_days)}، ` : ""}تُحسب ${t.counts === "work" ? "بأيام العمل" : "بكل الأيام"}${t.needs_file ? "، وتحتاج مرفقاً" : ""}.</small>${t.source ? `<small>المصدر: ${esc(t.source)}</small>` : ""}</div>${t.active ? "" : tag(["موقوف", ""])}${t.pay_rule ? "" : tag(["أجرها غير محدد", "y"])}${me.manager ? `${t.pay_rule && /^المادة/.test(t.source || "") ? "" : `<button class="btn g s keep" data-act="lt-pay" data-id="${t.id}">أجرها</button>`}<button class="btn g s keep" data-act="lt-edit" data-id="${t.id}">تعديل</button>` : ""}</li>`).join("")}</ul>${me.manager ? "" : `<p class="hint">يعدّلها المدير.</p>`}</section>`;
}
function fLeaveType(t) {
  form(t ? `تعديل ${esc(t.name)}` : "نوع إجازة جديد", `${t?.source && /المادة/.test(t.source) ? `<div class="note">هذا النوع مأخوذ من القانون. راجع ${esc(t.source)} قبل تقليل حدّه أو أجره.</div>` : ""}<div class="f">${inp("name", "الاسم", t?.name, 'required maxlength="60"')}${inp("max_days", "الحد الأقصى بالأيام", t?.max_days ?? "", 'type="number" min="1" max="366"', "اتركه فارغاً إن لم يكن له حد")}${sel("counts", "عدّ الأيام", { work: "أيام العمل فقط", calendar: "كل الأيام" }, t?.counts || "work")}${sel("needs_file", "المرفق", { 0: "غير مطلوب", 1: "مطلوب" }, t?.needs_file ? 1 : 0)}${inp("pay", "حكم الأجر", t?.pay, 'required data-w maxlength="200"', "نص يظهر للموظف. أما الحساب في المسير فمن زر «أجرها»")}${inp("source", "المصدر", t?.source || "سياسة داخلية", 'data-w maxlength="200"')}${t && !t.from_balance ? sel("active", "الحالة", { 1: "متاحة للطلب", 0: "موقوفة" }, t.active ? 1 : 0) : ""}</div>`, "حفظ", async v => { await rpc("hr_save_leave_type", { p_id: t?.id ?? null, s: { name: v.name, pay: v.pay, counts: v.counts, max_days: v.max_days ? +v.max_days : null, needs_file: v.needs_file === "1", source: v.source, active: v.active !== "0" } }); return "حُفظ النوع."; });
}

// ---------- التعاميم ----------
const target = c => c.department_id ? live().filter(e => e.department_id === c.department_id) : live();
const didRead = (c, id) => D.reads.find(r => r.circular_id === c.id && r.employee_id === id);
function vCirculars() {
  const L = [...D.circulars].reverse();
  return head("التعاميم", "تصل إلى الموظفين في خدماتي", `<button class="btn" data-act="circ-new">تعميم جديد</button>`) + `<section class="panel">${L.length ? `<ul class="att">${L.map(c => { const T = target(c), n = T.filter(e => didRead(c, e.id)).length; return `<li><div><b>${esc(c.title)}</b><small>رقم ${c.no}، ${ftime(c.created_at)}، إلى ${c.department_id ? esc(D.DEP[c.department_id].name) : "كل الموظفين"}</small></div>${c.active ? `<span class="tag ${n === T.length ? "ok" : "y"}">قرأه ${n} من ${T.length}</span>` : tag(["مسحوب", ""])}<span class="acts keep"><button class="btn g s keep" data-act="circ-open" data-id="${c.id}">فتح</button>${c.active ? `<button class="btn g s keep" data-act="circ-off" data-id="${c.id}">سحب</button>` : ""}</span></li>`; }).join("")}</ul>` : empty("لا تعاميم بعد", "اكتب أول تعميم، وتابع من قرأه.")}</section>`;
}

// ---------- خدماتي ----------
const isMine = r => r.employee_id === me.employee_id, unseen = L => L.filter(r => isMine(r) && r.status !== "pending" && !r.seen_at && (r.decided_at));
const myCirculars = () => { const e = D.E[me.employee_id]; return e ? D.circulars.filter(c => c.active && (!c.department_id || c.department_id === e.department_id)) : []; };
function myNews(push) {
  if (!me.employee_id) return;
  const say = s => ({ approved: ["اعتُمد", "ok"], rejected: ["رُفض", "r"], cancelled: ["أُلغي", ""] })[s];
  unseen(D.reqs).forEach(r => push(-2, say(r.status)[1], say(r.status)[0], RK[r.kind], r.decision_note || "", "#/me"));
  unseen(D.leaves).forEach(l => push(-2, say(l.status)[1], say(l.status)[0], `${D.LT[l.type_id].name}، من ${td(l.start_day)} إلى ${td(l.end_day)}`, l.decision_note || "", "#/me"));
  unseen(D.fixes).forEach(f => push(-2, say(f.status)[1], say(f.status)[0], `تصحيح حضور ${td(f.day)}`, f.decision_note || "", "#/me"));
  D.complaints.filter(c => isMine(c) && c.replied_at && !c.seen_at).forEach(c => push(-2, "l", "وصل رد", c.subject, "اقرأ الرد أسفل الصفحة", "#/me"));
  myCirculars().filter(c => !didRead(c, me.employee_id)).forEach(c => push(-2, "y", "تعميم جديد", c.title, "اقرأه ثم أكد القراءة", "#/me"));
}
const hasUnseen = () => [D.reqs, D.leaves, D.fixes].some(L => unseen(L).length) || D.complaints.some(c => isMine(c) && c.replied_at && !c.seen_at);
function moreAttention(push) {
  D.reqs.filter(r => r.status === "pending").forEach(r => push(1, "y", "ينتظر القرار", `${RK[r.kind]}، ${D.E[r.employee_id].full_name_ar}`, r.day ? td(r.day) : "", "#/requests"));
  if (me.manager) D.complaints.filter(c => c.status === "new").forEach(c => push(1, "o", "رسالة سرية", c.subject, "تظهر لك وحدك", "#/requests"));
}
function meCirculars() {
  const L = myCirculars().reverse(); if (!L.length) return "";
  return `<section class="panel"><h2>التعاميم</h2><ul class="att">${L.slice(0, 20).map(c => { const r = didRead(c, me.employee_id); return `<li><div><b>${esc(c.title)}</b><small>${ftime(c.created_at)}</small></div>${r ? tag(["قرأته", "ok"]) : tag(["جديد", "y"])}<button class="btn ${r ? "g " : ""}s keep" data-act="circ-open" data-id="${c.id}">قراءة</button></li>`; }).join("")}</ul></section>`;
}
function meRequests(e) {
  const L = D.reqs.filter(r => r.employee_id === e.id).reverse(), ks = Object.keys(RK).filter(k => k !== "home" || e.attendance_by === "self");
  return `<section class="panel"><h2>طلباتي</h2><div class="acts reqs">${ks.map(k => `<button class="btn g" data-act="req-new" data-k="${k}">${RK[k]}</button>`).join("")}</div>${L.length ? `<ul class="att" style="margin-top:12px">${L.slice(0, 15).map(r => reqRow(r, false, true)).join("")}</ul>` : `<p class="hint">اختر نوع الطلب. ترى هنا حالته ومن قرر فيه وسبب القرار.</p>`}</section>`;
}
function meComplaints() {
  const L = D.complaints.filter(isMine).reverse();
  return `<section class="panel"><div class="head"><h2 style="margin:0">شكوى أو ملاحظة سرية</h2><button class="btn g" data-act="comp-new">كتابة رسالة</button></div><p class="hint" style="margin:0">يقرؤها المدير وحده، ومعها اسمك. لا يراها زملاؤك ولا مسؤول الموارد.</p>${L.length ? `<ul class="att">${L.map(c => `<li><div><b>${esc(c.subject)}</b><small>${ftime(c.created_at)}</small>${c.reply ? `<small>الرد: ${esc(c.reply)}</small>` : ""}</div>${tag(CSTAT[c.status])}</li>`).join("")}</ul>` : ""}</section>`;
}
function teamRequests() {
  if (!D.rules.lead) return ""; const L = D.teamReq;
  return `<section class="panel"><h2>طلبات فريقي${L.length ? ` (${L.length})` : ""}</h2>${L.length ? `<ul class="att">${L.map(r => `<li><div><b>${esc(D.E[r.employee_id].full_name_ar)}، ${r.kind === "leave" ? "إجازة" : RK[r.kind]}</b><small>${r.from_time ? `${dname(r.day)}، من ${wclock(r.from_time)} إلى ${wclock(r.to_time)}` : r.day === r.end_day ? dname(r.day) : `من ${dname(r.day)} إلى ${dname(r.end_day)}`}</small>${r.reason ? `<small>السبب: ${esc(r.reason)}</small>` : ""}${leadTag(r)}</div><span class="acts keep"><button class="btn s keep" data-act="lead-yes" data-src="${r.src}" data-id="${r.id}">موافق</button><button class="btn r s keep" data-act="lead-no" data-src="${r.src}" data-id="${r.id}">غير موافق</button></span></li>`).join("")}</ul>` : empty("لا طلبات تنتظر رأيك", "")}<p class="hint">رأيك يظهر لصاحب القرار، والقرار النهائي للموارد البشرية.</p></section>`;
}

const MORE_ACT = {
  "shift-new": () => fShift(), "shift-edit": b => fShift(D.SH[b.dataset.id]), "shift-give": () => fGiveShift(),
  "req-new": b => fReq(b.dataset.k, me.employee_id),
  "req-for": () => { info("تسجيل طلب لموظف", `<p>اختر النوع. يُسجَّل معتمداً باسمك، ويصل إشعاره إلى الموظف.</p><div class="acts">${Object.keys(RK).filter(k => k !== "data").map(k => `<button class="btn g" data-act="req-for-k" data-k="${k}">${RK[k]}</button>`).join("")}</div>`); },
  "req-for-k": b => { dlg.close(); fReq(b.dataset.k); },
  "req-ok": b => { const r = D.reqs.find(x => x.id === b.dataset.id); if (r.kind !== "overtime") return run(b, () => rpc("hr_decide_request", { p_id: r.id, p_ok: true }), "اعتُمد الطلب.");
    form("اعتماد العمل الإضافي", `<p>${esc(D.E[r.employee_id].full_name_ar)}، ${reqWhen(r)}</p><div class="f">${inp("m", "الدقائق المعتمدة", r.minutes, `type="number" required min="1" max="${r.minutes}"`, `المطلوب ${dur(r.minutes)}`)}${inp("n", "ملاحظة", "", 'data-w maxlength="300"')}</div>`, "اعتماد", async v => { await rpc("hr_decide_request", { p_id: r.id, p_ok: true, p_note: v.n, p_minutes: +v.m }); return "اعتُمد العمل الإضافي."; }); },
  "req-no": b => form("رفض الطلب", `<div class="f">${inp("n", "السبب", "", 'required data-w maxlength="300"', "يظهر للموظف")}</div>`, "رفض", async v => { await rpc("hr_decide_request", { p_id: b.dataset.id, p_ok: false, p_note: v.n }); return "رُفض الطلب."; }),
  "req-cancel": b => { const r = D.reqs.find(x => x.id === b.dataset.id), own = isMine(r); form("إلغاء الطلب", `<p>${RK[r.kind]}، ${reqWhen(r)}. يبقى في السجل ملغى.</p><div class="f">${inp("n", "السبب", "", `${own ? "" : "required "}data-w maxlength="300"`)}</div>`, "تأكيد الإلغاء", async v => { await rpc("hr_cancel_request", { p_id: r.id, p_note: v.n }); return "أُلغي الطلب."; }); },
  path: b => info("مسار الطلب", `<ul class="tl">${D.events.filter(x => x.ref === b.dataset.id).map(x => `<li><b>${STEP[x.step] || esc(x.step)}</b><small>${ftime(x.at)}${x.actor_name ? `، ${esc(x.actor_name)}` : ""}</small>${x.note ? `<small>${esc(x.note)}</small>` : ""}</li>`).join("")}</ul>`),
  "cert-print": b => printCert(D.reqs.find(x => x.id === b.dataset.id)),
  "excuse-set": b => { const e = D.E[b.dataset.id], on = !b.dataset.on; form(on ? "قبول عذر الغياب" : "إلغاء العذر", `<p>${esc(e.full_name_ar)}، ${dname(b.dataset.day)}</p><div class="f">${inp("n", on ? "العذر" : "السبب", "", 'required data-w maxlength="300"')}</div>`, "حفظ", async v => { await rpc("hr_set_excuse", { p_employee: e.id, p_day: b.dataset.day, p_on: on, p_note: v.n }); return on ? "سُجّل غياباً بعذر." : "أُلغي العذر."; }); },
  "min-staff": b => { const d = D.DEP[b.dataset.id]; form(`الحد الأدنى في ${esc(d.name)}`, `<p>أقل عدد يكفي ليسير العمل في اليوم. يظهر تنبيه أحمر إن نزل المتاحون عنه، ولا يمنع اعتماد الإجازة.</p><div class="f">${inp("n", "العدد", d.min_staff ?? "", 'type="number" min="1" max="500"', "اتركه فارغاً لإلغائه")}</div>`, "حفظ", async v => { ok(await sb.from("hr_departments").update({ min_staff: v.n ? +v.n : null }).eq("id", d.id)); return "حُفظ الحد الأدنى."; }); },
  "lt-edit": b => fLeaveType(D.LT[b.dataset.id]),
  "circ-new": () => form("تعميم جديد", `<div class="f">${inp("title", "العنوان", "", 'required maxlength="120"')}${sel("dep", "إلى", D.deps.map(d => [d.id, d.name]), "", "كل الموظفين")}${area("body", "النص", 'required maxlength="5000"')}</div><p class="hint">لا يُعدَّل بعد نشره. إن وجدت خطأ فاسحبه وانشر غيره.</p>`, "نشر", async v => { await rpc("hr_publish_circular", { p_title: v.title, p_body: v.body, p_department: v.dep }); return "نُشر التعميم."; }),
  "circ-open": b => { const c = D.circulars.find(x => x.id === b.dataset.id), mine = myCirculars().includes(c) && !didRead(c, me.employee_id), T = target(c), no = T.filter(e => !didRead(c, e.id)); info(esc(c.title), `<p class="hint" style="margin-top:0">${ftime(c.created_at)}</p><p class="txt">${esc(c.body)}</p>${mine ? `<button class="btn" data-act="circ-read" data-id="${c.id}">قرأت التعميم</button>` : ""}${me.admin && c.active ? `<h3>لم يقرأه بعد (${no.length})</h3><p>${no.map(e => esc(e.full_name_ar)).join("، ") || "قرأه الجميع."}</p>` : ""}`); },
  "circ-read": b => { dlg.close(); run(b, () => rpc("hr_read_circular", { p_id: b.dataset.id }), "سُجّلت قراءتك."); },
  "circ-off": b => form("سحب التعميم", "<p>يختفي من خدماتي عند الجميع، ويبقى في السجل مسحوباً.</p>", "سحب", async () => { await rpc("hr_withdraw_circular", { p_id: b.dataset.id }); return "سُحب التعميم."; }),
  "comp-new": () => form("رسالة سرية إلى المدير", `<div class="f">${sel("kind", "النوع", { complaint: "شكوى", note: "ملاحظة أو اقتراح" }, "complaint")}${inp("subject", "العنوان", "", 'required maxlength="120"')}${area("body", "التفاصيل", 'required maxlength="3000"')}</div><p class="hint">يقرؤها المدير وحده، ومعها اسمك.</p>`, "إرسال", async v => { const n = await rpc("hr_complain", { p_kind: v.kind, p_subject: v.subject, p_body: v.body }); return `أُرسلت، ورقمها ${n}.`; }),
  "comp-open": b => { const c = D.complaints.find(x => x.id === b.dataset.id), h = `<p class="hint" style="margin-top:0">${esc(D.E[c.employee_id].full_name_ar)}، ${ftime(c.created_at)}</p><p class="txt">${esc(c.body)}</p>`; if (c.status === "closed") return info(esc(c.subject), `${h}<h3>الرد</h3><p class="txt">${esc(c.reply)}</p>`);
    form(esc(c.subject), `${h}<div class="f">${sel("s", "تصبح", { reviewing: "قيد المتابعة", closed: "مغلقة" }, "reviewing")}${area("r", "الرد", 'required maxlength="2000"', "يصل إلى صاحب الرسالة وحده")}</div>`, "إرسال الرد", async v => { await rpc("hr_answer_complaint", { p_id: c.id, p_status: v.s, p_reply: v.r }); return "وصل الرد إلى صاحبها."; }); if (c.reply) $("textarea", dlg).value = c.reply; },
  seen: b => run(b, () => rpc("hr_seen"), "تم."),
  "lead-yes": b => run(b, () => rpc("hr_lead_opinion", { p_src: b.dataset.src, p_id: b.dataset.id, p_ok: true }), "سُجّل رأيك."),
  "lead-no": b => form("غير موافق", `<div class="f">${inp("n", "السبب", "", 'required data-w maxlength="300"', "يظهر لصاحب القرار وللموظف")}</div>`, "حفظ", async v => { await rpc("hr_lead_opinion", { p_src: b.dataset.src, p_id: b.dataset.id, p_ok: false, p_note: v.n }); return "سُجّل رأيك."; })
};
document.addEventListener("change", ev => { const c = ev.target.closest("[data-cal]"); if (c) { ui.cal[c.dataset.cal] = c.value; render(); } const k = ev.target.closest("[data-req-kind]"); if (k) { ui.req = k.value; render(); } });
