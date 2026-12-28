// الحضور والإجازات في بوابة الموارد البشرية. يُحمَّل قبل hr.js ويستعمل أدواته.
// لا يُحتسب غياب من تلقاء النظام: اليوم الذي لا تسجيل فيه يظهر «بلا تسجيل» حتى يقرر المسؤول. ولا علاقة لما هنا بالراتب.
"use strict";
const DAYN = ["الأحد", "الاثنين", "الثلاثاء", "الأربعاء", "الخميس", "الجمعة", "السبت"];
const DS = { present: ["حاضر", "ok"], late: ["متأخر", "y"], absent: ["غائب", "r"], leave: ["في إجازة", "l"], off: ["عطلة", ""], none: ["بلا تسجيل", "o"], wait: ["لم يُسجّل بعد", ""] };
const DSHORT = { present: "حاضر", late: "متأخر", absent: "غائب", leave: "إجازة", off: "عطلة", none: "ناقص", wait: "اليوم" };
const LSTAT = { pending: ["تنتظر القرار", "y"], approved: ["معتمدة", "ok"], rejected: ["مرفوضة", "r"], cancelled: ["ملغاة", ""] };
const SRC = { self: "من جواله", call_center: "الكول سنتر", hr: "الموارد البشرية", fix: "تصحيح معتمد" };
const BYW = { self: "الموظف من جواله", call_center: "الكول سنتر", none: "لا يُسجَّل" };
const addD = (d, n) => new Date(Date.parse(d) + n * 864e5).toISOString().slice(0, 10);
const monthEnd = m => new Date(Date.UTC(+m.slice(0, 4), +m.slice(5, 7), 0)).toISOString().slice(0, 10);
const range = (a, b) => { const o = []; for (let d = a; d <= b; d = addD(d, 1)) o.push(d); return o; };
const mname = m => new Intl.DateTimeFormat("ar-KW-u-nu-latn", { timeZone: "UTC", month: "long", year: "numeric" }).format(new Date(m + "-01"));
const dname = d => new Intl.DateTimeFormat("ar-KW-u-nu-latn", { timeZone: "UTC", weekday: "long", day: "numeric", month: "long" }).format(new Date(d));
const clock = t => t ? new Intl.DateTimeFormat("ar-KW-u-nu-latn", { timeZone: "Asia/Kuwait", hour: "numeric", minute: "2-digit" }).format(new Date(t)) : "";
const hhmm = t => t ? new Intl.DateTimeFormat("en-GB", { timeZone: "Asia/Kuwait", hour: "2-digit", minute: "2-digit" }).format(new Date(t)) : "";
const hours = m => `<span class="num">${Math.floor(m / 60)}:${String(Math.round(m % 60)).padStart(2, "0")}</span>`;
const wclock = s => clock(`2026-01-01T${s.slice(0, 5)}:00+03:00`);
const nday = n => n == null ? "" : Number.isInteger(+n) ? dayWordN(+n) : `<span class="num">${n}</span> يوماً`;
const dayWordN = n => n === 0 ? "لا أيام" : dayWord(n);

const got = new Set(); // الأشهر المحمّلة
async function loadMonth(m, att = D.att) {
  if (got.has(m)) return; let out = [];
  for (let i = 0; ; i += 1000) { const { data, error } = await sb.from("hr_attendance").select("*").gte("day", m + "-01").lte("day", monthEnd(m)).order("id").range(i, i + 999); if (error) throw error; out = out.concat(data); if (data.length < 1000) break; }
  out.forEach(a => att[a.employee_id + a.day] = a); got.add(m);
}
async function loadTime() {
  const [fixes, leaves, ltypes, opening, bal, rules] = await Promise.all([all("hr_attendance_fixes", "created_at"), all("hr_leaves", "start_day"), all("hr_leave_types", "sort"), all("hr_leave_opening", "employee_id"), rpc("hr_leave_balances"), rpc("hr_work_rules")]);
  const att = {}; got.clear(); await Promise.all([...new Set([TODAY.slice(0, 7), ui.att.day.slice(0, 7), ui.att.month])].map(m => loadMonth(m, att)));
  return { fixes, leaves, ltypes, rules, att, LT: Object.fromEntries(ltypes.map(x => [x.id, x])), OP: Object.fromEntries(opening.map(x => [x.employee_id, x])), BAL: Object.fromEntries(bal.map(x => [x.employee_id, x])) };
}
const isOff = d => D.rules.holidays[d] || (D.rules.off.includes(new Date(d).getUTCDay()) ? "إجازة أسبوعية" : "");
const leaveOn = (id, d) => D.leaves.find(l => l.employee_id === id && l.status === "approved" && l.start_day <= d && l.end_day >= d);
const st = e => e.status === "active" && leaveOn(e.id, TODAY) ? "on_leave" : e.status; // من له إجازة معتمدة اليوم يظهر في إجازة
const ldays = l => D.LT[l.type_id].counts === "calendar" ? range(l.start_day, l.end_day).length : range(l.start_day, l.end_day).filter(d => !isOff(d)).length;
const employedOn = (e, d) => (!e.hire_date || e.hire_date <= d) && (!e.ended_on || e.ended_on >= d);
function dayState(e, d) {
  const a = D.att[e.id + d]; if (a && ["present", "late"].includes(a.status)) return { k: a.status, a };
  if (d > TODAY || !employedOn(e, d)) return leaveOn(e.id, d) ? { k: "leave" } : isOff(d) ? { k: "off" } : null;
  if (leaveOn(e.id, d)) return { k: "leave" }; if (a?.status === "absent") return { k: "absent", a }; if (isOff(d)) return { k: "off" };
  if (e.attendance_by === "none") return null;
  if (d === TODAY) return { k: "wait", a }; return D.rules.since && d >= D.rules.since ? { k: "none", a } : null; // قبل بدء التسجيل لا نقول شيئاً
}
function monthSum(e, m) {
  const o = { present: 0, late: 0, absent: 0, leave: 0, none: 0, off: 0, wait: 0, lateMin: 0, min: 0 };
  range(m + "-01", monthEnd(m)).filter(d => d <= TODAY).forEach(d => { const s = dayState(e, d); if (!s) return; o[s.k]++; if (s.k === "late") o.lateMin += s.a.late_minutes; if (s.a?.check_out) o.min += (Date.parse(s.a.check_out) - Date.parse(s.a.check_in)) / 6e4; });
  o.came = o.present + o.late; return o;
}
const monthStaff = m => D.emps.filter(e => range(m + "-01", monthEnd(m)).some(d => employedOn(e, d)));
const staffOn = d => D.emps.filter(e => employedOn(e, d) && e.status !== "suspended" && !(e.status === "ended" && !e.ended_on));

// ---------- التنبيهات ----------
function timeAttention(push) {
  D.leaves.filter(l => l.status === "pending").forEach(l => push(1, "y", "ينتظر القرار", `طلب ${D.LT[l.type_id].name}، ${D.E[l.employee_id].full_name_ar}`, `من ${td(l.start_day)} إلى ${td(l.end_day)}`, "#/leaves"));
  D.fixes.filter(f => f.status === "pending").forEach(f => push(1, "y", "ينتظر القرار", `تصحيح حضور، ${D.E[f.employee_id].full_name_ar}`, `ليوم ${td(f.day)}`, "#/attendance"));
  const n = live().filter(e => D.BAL[e.id]?.needs_opening).length; if (n) push(4, "", "بيانات ناقصة", "أرصدة الإجازات الافتتاحية", `لم تُدخل بعد، وعدد الموظفين: ${n}`, "#/leaves");
}
function homeToday() {
  const S = staffOn(TODAY).map(e => dayState(e, TODAY)?.k), n = k => S.filter(x => x === k).length, off = isOff(TODAY);
  return `<section class="panel"><h2>حضور اليوم</h2>${off ? `<p style="margin:0 0 8px">${esc(off)}.</p>` : ""}<div class="leg">${[["present", "ok"], ["late", "y"], ["absent", "r"], ["leave", "l"], ["wait", ""]].filter(([k]) => n(k)).map(([k, c]) => `<a href="#/attendance"><span class="tag ${c}">${DS[k][0]}</span><b>${n(k)}</b></a>`).join("") || (off ? "" : "لا موظفين بعد.")}</div></section>`;
}

// ---------- كشف الحضور ----------
const fixList = L => `<ul class="att">${L.map(f => { const e = D.E[f.employee_id]; return `<li><div><b>${esc(e.full_name_ar)}، ${dname(f.day)}</b><small>يطلب: ${f.want_in ? `حضور ${wclock(f.want_in)}${f.want_out ? `، انصراف ${wclock(f.want_out)}` : ""}` : "تسجيله حاضراً"}. المسجّل الآن: ${f.old_in ? `حضور ${clock(f.old_in)}${f.old_out ? `، انصراف ${clock(f.old_out)}` : ""}` : f.old_status === "absent" ? "غائب" : "لا شيء"}.</small><small>السبب: ${esc(f.reason)}</small></div>${f.employee_id === me.employee_id ? tag(["يقرره غيرك", ""]) : `<span class="acts keep"><button class="btn s" data-act="fix-ok" data-id="${f.id}">اعتماد</button><button class="btn r s" data-act="fix-no" data-id="${f.id}">رفض</button></span>`}</li>`; }).join("")}</ul>`;
async function vAttendance() {
  const u = ui.att; await loadMonth(u.mode === "day" ? u.day.slice(0, 7) : u.month);
  const P = D.fixes.filter(f => f.status === "pending"), day = u.mode === "day";
  return head("الحضور", day ? dname(u.day) + (isOff(u.day) ? `، ${esc(isOff(u.day))}` : "") : mname(u.month), `<button class="btn g" data-act="att-csv">تصدير Excel</button>${PB("att-print")}`) + (P.length ? `<section class="panel"><h2>طلبات تصحيح (${P.length})</h2>${fixList(P)}</section>` : "") +
    `<section class="panel"><div class="bar"><div class="sw" role="group" aria-label="طريقة العرض"><button data-act="att-mode" data-k="day" aria-pressed="${day}">يوم</button><button data-act="att-mode" data-k="month" aria-pressed="${!day}">شهر</button></div>${day ? `<button class="btn g s" data-act="att-go" data-n="-1">اليوم السابق</button><input type="date" data-pick="day" value="${u.day}" max="${TODAY}" aria-label="اليوم" /><button class="btn g s" data-act="att-go" data-n="1" ${u.day >= TODAY ? "disabled" : ""}>اليوم التالي</button>` : monthPick(u.month)}</div>${day ? attDay(u.day) : attMonth(u.month)}</section>`;
}
const srcText = a => a && a.status !== "none" ? [SRC[a.source], a.note].filter(Boolean).join("، ") : a?.note || "";
function attDay(d) {
  const S = staffOn(d); if (!S.length) return empty("لا موظفين في هذا اليوم", "أضف الموظفين أولاً.");
  return `<div class="tw"><table class="st"><thead><tr><th class="p">الموظف</th><th class="p">الحالة</th><th class="p">الحضور</th><th class="p">الانصراف</th><th class="p">التسجيل</th><th></th></tr></thead><tbody>${S.map(e => { const s = dayState(e, d), a = s?.a; return `<tr><td class="per-c">${person(e)}</td><td data-l="الحالة">${s ? tag(s.k === "late" && a.late_minutes ? [`متأخر ${a.late_minutes} د`, "y"] : DS[s.k]) : e.attendance_by === "none" ? "لا يُسجَّل حضوره" : "قبل بدء التسجيل"}</td><td data-l="الحضور">${clock(a?.check_in)}</td><td data-l="الانصراف">${a?.check_in && !a.check_out && d < TODAY ? "لم يُسجّل" : clock(a?.check_out)}</td><td data-l="التسجيل">${srcText(a) ? `<small>${esc(srcText(a))}</small>` : ""}</td><td>${e.id !== me.employee_id || me.manager ? `<button class="btn g s" data-act="att-edit" data-id="${e.id}" data-day="${d}">تصحيح</button>` : ""}</td></tr>`; }).join("")}</tbody></table></div>`;
}
function attMonth(m) {
  const S = monthStaff(m); if (!S.length) return empty("لا موظفين في هذا الشهر", "");
  return `<div class="tw"><table class="st"><thead><tr>${["الموظف", "حضر", "منها متأخراً", "دقائق التأخير", "غاب", "إجازة", "بلا تسجيل", "الساعات"].map(t => `<th class="p">${t}</th>`).join("")}</tr></thead><tbody>${S.map(e => { const s = monthSum(e, m), self = e.attendance_by === "self"; return `<tr class="go" data-href="#/employees/${e.id}/att"><td class="per-c">${person(e)}</td><td data-l="حضر" class="num">${s.came}</td><td data-l="منها متأخراً" class="num">${s.late}</td><td data-l="دقائق التأخير" class="num">${self ? s.lateMin : ""}</td><td data-l="غاب" class="num">${s.absent}</td><td data-l="إجازة" class="num">${s.leave}</td><td data-l="بلا تسجيل">${s.none ? `<span class="tag o">${s.none}</span>` : 0}</td><td data-l="الساعات">${self ? hours(s.min) : ""}</td></tr>`; }).join("")}</tbody></table></div><p class="hint">تُحسب الساعات من الأيام التي سُجّل فيها الحضور والانصراف معاً. وحضور المناديب تسجّله الكول سنتر بلا ساعات.</p>`;
}
// شهر موظف واحد: تقويم يُقرأ بالنص لا باللون وحده
function calendar(e, m) {
  const first = new Date(m + "-01").getUTCDay();
  return `<div class="cal" role="list" aria-label="${mname(m)}">${DAYN.map(n => `<b aria-hidden="true">${n.replace("ال", "")}</b>`).join("")}${"<i></i>".repeat(first)}${range(m + "-01", monthEnd(m)).map(d => { const s = dayState(e, d), a = s?.a; return `<div role="listitem" class="${s ? DS[s.k][1] || "n" : "n"}${d === TODAY ? " t" : ""}" title="${dname(d)}${s ? `: ${DS[s.k][0]}` : ""}${a?.check_in ? `، ${clock(a.check_in)}${a.check_out ? ` إلى ${clock(a.check_out)}` : ""}` : ""}"><span class="num">${+d.slice(8)}</span>${s ? `<small>${DSHORT[s.k]}</small>` : ""}</div>`; }).join("")}</div>`;
}
const sumLine = (e, m) => { const s = monthSum(e, m); return `<dl class="tight">${field("حضر", nday(s.came))}${field("منها متأخراً", nday(s.late))}${field("غاب", nday(s.absent))}${field("إجازة", nday(s.leave))}${s.none ? field("بلا تسجيل", nday(s.none)) : ""}${e.attendance_by === "self" ? field("الساعات المسجلة", hours(s.min)) : ""}</dl>`; };
// قائمة لا حقل شهر: متصفح سفاري على الماك لا يعرض حقل الشهر
const months24 = () => [...Array(24)].map((_, i) => new Date(Date.UTC(+TODAY.slice(0, 4), +TODAY.slice(5, 7) - 1 - i, 1)).toISOString().slice(0, 7));
const monthPick = m => `<select data-pick="month" aria-label="الشهر" style="width:auto">${opts(months24().map(x => [x, mname(x)]), m)}</select>`;

// ---------- الإجازات ----------
function balText(id) { const b = D.BAL[id]; return !b ? "" : b.needs_opening ? "لم يُدخل الرصيد الافتتاحي" : b.balance == null ? "" : `<b>${nday(+b.balance)}</b>`; }
// ما يحتاجه صاحب القرار أمامه، دون أن يقرر النظام عنه
function leaveNotes(l) {
  const e = D.E[l.employee_id], t = D.LT[l.type_id], b = D.BAL[l.employee_id], n = ldays(l), L = [];
  if (t.from_balance && b) { if (b.needs_opening) L.push(["لا رصيد مدخل لهذا الموظف", "y"]); else if (+b.balance < n) L.push([`الرصيد ${b.balance} والمطلوب ${n}`, "o"]); else L.push([`يبقى من رصيده ${Math.round((b.balance - n) * 10) / 10}`, "ok"]); if (b.first_leave && l.start_day < b.first_leave) L.push([`لم يكمل ${D.rules.months} أشهر عند بدايتها`, "y"]); }
  if (t.max_days) { const y = l.start_day.slice(0, 4), used = D.leaves.filter(x => x.employee_id === e.id && x.type_id === t.id && x.status === "approved" && x.id !== l.id && x.start_day.slice(0, 4) === y).reduce((s, x) => s + ldays(x), 0); if (used) L.push([`أخذ منها هذا العام ${used}`, ""]); if (used + n > t.max_days) L.push([`تتجاوز ${t.max_days} يوماً`, "o"]); }
  if (t.needs_file && !l.file_path) L.push(["بلا شهادة مرفقة", "y"]);
  const same = D.leaves.filter(x => x.id !== l.id && x.status === "approved" && x.employee_id !== e.id && D.E[x.employee_id].department_id && D.E[x.employee_id].department_id === e.department_id && x.start_day <= l.end_day && x.end_day >= l.start_day); if (same.length) L.push([`في القسم نفسه وقتها: ${[...new Set(same.map(x => D.E[x.employee_id].full_name_ar))].join("، ")}`, "y"]);
  return L.map(([t, c]) => `<span class="tag wrap ${c}">${esc(t)}</span>`).join(" ");
}
function leaveTable(L, withEmp, act) {
  return `<div class="tw"><table class="st"><thead><tr>${withEmp ? '<th class="p">الموظف</th>' : ""}<th class="p">النوع</th><th class="p">من</th><th class="p">إلى</th><th class="p">المدة</th><th class="p">الحالة</th><th></th></tr></thead><tbody>${L.map(l => { const own = l.employee_id === me.employee_id, can = act && ["pending", "approved"].includes(l.status) && (own ? l.status === "pending" || me.manager : me.admin);
    return `<tr>${withEmp ? `<td class="per-c">${person(D.E[l.employee_id])}</td>` : ""}<td data-l="النوع"><span><b>${esc(D.LT[l.type_id].name)}</b>${l.reason ? `<br><small>${esc(l.reason)}</small>` : ""}</span></td><td data-l="من">${fdate(l.start_day)}</td><td data-l="إلى">${fdate(l.end_day)}</td><td data-l="المدة">${nday(ldays(l))}${D.LT[l.type_id].counts === "work" ? " عمل" : ""}</td><td data-l="الحالة"><span>${tag(LSTAT[l.status])}${l.decision_note ? `<br><small>${esc(l.decision_note)}</small>` : ""}</span></td><td><span class="acts">${l.file_path ? `<button class="btn g s" data-act="file" data-path="${esc(l.file_path)}">المرفق</button>` : ""}${can ? `<button class="btn g s" data-act="leave-cancel" data-id="${l.id}">إلغاء</button>` : ""}</span></td></tr>`; }).join("")}</tbody></table></div>`;
}
function vLeaves() {
  const P = D.leaves.filter(l => l.status === "pending"), N = D.leaves.filter(l => l.status === "approved" && l.end_day >= TODAY), O = D.leaves.filter(l => !P.includes(l) && !N.includes(l)).reverse(), H = Object.entries(D.rules.holidays).filter(([d]) => d >= TODAY).sort();
  return head("الإجازات", "", `<button class="btn" data-act="leave-new">تسجيل إجازة</button>${PB("leave-print")}`) +
    `<section class="panel"><h2>طلبات تنتظر القرار${P.length ? ` (${P.length})` : ""}</h2>${P.length ? `<ul class="att">${P.map(l => `<li><div><b>${esc(D.E[l.employee_id].full_name_ar)}، ${esc(D.LT[l.type_id].name)}</b><small>من ${fdate(l.start_day)} إلى ${fdate(l.end_day)}، ${nday(ldays(l))}${D.LT[l.type_id].counts === "work" ? " عمل" : ""}</small>${l.reason ? `<small>السبب: ${esc(l.reason)}</small>` : ""}<div class="notes">${leaveNotes(l)}</div></div>${l.file_path ? `<button class="btn g s keep" data-act="file" data-path="${esc(l.file_path)}">المرفق</button>` : ""}${l.employee_id === me.employee_id ? tag(["يقرره غيرك", ""]) : `<span class="acts keep"><button class="btn s" data-act="leave-ok" data-id="${l.id}">اعتماد</button><button class="btn r s" data-act="leave-no" data-id="${l.id}">رفض</button></span>`}</li>`).join("")}</ul>` : empty("لا طلبات معلقة", "تظهر هنا الطلبات التي يرسلها الموظفون من خدماتي.")}</section>
    <section class="panel"><h2>في إجازة الآن والقادمون</h2>${N.length ? leaveTable(N, true, true) : empty("لا إجازات معتمدة قادمة", "")}</section>
    <section class="panel"><h2>أرصدة الإجازة السنوية</h2><div class="tw"><table class="st"><thead><tr>${["الموظف", "الافتتاحي", "استُحق بعده", "أُخذ", "ينتظر القرار", "الرصيد"].map(t => `<th class="p">${t}</th>`).join("")}<th></th></tr></thead><tbody>${live().map(e => { const b = D.BAL[e.id] || {}, o = D.OP[e.id]; return `<tr><td class="per-c">${person(e)}</td><td data-l="الافتتاحي">${o ? `<span><span class="num">${+o.days}</span> <small>في ${fdate(o.as_of)}</small></span>` : b.needs_opening ? "" : "من المباشرة"}</td><td data-l="استُحق بعده" class="num">${b.needs_opening ? "" : +b.accrued}</td><td data-l="أُخذ" class="num">${b.needs_opening ? "" : b.used}</td><td data-l="ينتظر القرار" class="num">${b.pending || ""}</td><td data-l="الرصيد">${b.needs_opening ? tag(["أدخل الافتتاحي", "y"]) : balText(e.id)}</td><td>${e.id !== me.employee_id || me.manager ? `<button class="btn g s" data-act="open-edit" data-id="${e.id}">${o ? "تعديل" : "إدخال"} الافتتاحي</button>` : ""}</td></tr>`; }).join("")}</tbody></table></div><p class="hint">يُحسب الرصيد بأيام العمل: لا تدخل فيه الإجازة الأسبوعية ولا العطل الرسمية.</p></section>
    <section class="panel"><div class="head"><h2 style="margin:0">العطل الرسمية القادمة</h2><button class="btn g s" data-act="hol-new">إضافة عطلة</button></div>${H.length ? `<ul class="att">${H.map(([d, n]) => `<li><div><b>${esc(n)}</b><small>${dname(d)} ${d.slice(0, 4)}</small></div><button class="btn g s keep" data-act="hol-off" data-day="${d}">إزالة</button></li>`).join("")}</ul>` : ""}<p class="hint">الأعياد الهجرية تُضاف حين يُعلن موعدها.</p></section>${O.length ? `<section class="panel"><details><summary><b>السابقة والمرفوضة والملغاة (${O.length})</b></summary>${leaveTable(O.slice(0, 100), true, false)}</details></section>` : ""}`;
}
// تبويب في ملف الموظف
async function tAtt(e) {
  const m = ui.att.month; await loadMonth(m); const L = D.leaves.filter(l => l.employee_id === e.id).reverse();
  return `<div class="head"><h2 style="margin:0">${mname(m)}</h2><div class="acts">${monthPick(m)}<button class="btn g" data-act="emp-att-print" data-id="${e.id}">طباعة</button></div></div>${sumLine(e, m)}${calendar(e, m)}<div class="head" style="margin:24px 0 8px"><h2 style="margin:0">الإجازات</h2>${e.id !== me.employee_id ? `<button class="btn g s" data-act="leave-new" data-id="${e.id}">تسجيل إجازة</button>` : ""}</div><p>رصيد السنوية: ${balText(e.id) || "غير محسوب"}</p>${L.length ? leaveTable(L, false, true) : empty("لا إجازات مسجلة", "")}`;
}

// ---------- خدماتي ----------
function meTime(e) {
  const a = D.att[e.id + TODAY], self = e.attendance_by === "self", lv = leaveOn(e.id, TODAY), off = isOff(TODAY), L = D.leaves.filter(l => l.employee_id === e.id).reverse(), F = D.fixes.filter(f => f.employee_id === e.id).reverse().slice(0, 5), m = ui.att.month, b = D.BAL[e.id];
  const stand = a?.check_out ? `حضرت ${clock(a.check_in)} وانصرفت ${clock(a.check_out)}` : a?.check_in ? `حضرت ${clock(a.check_in)}${a.late_minutes ? `، متأخراً ${a.late_minutes} دقيقة` : ""}` : a?.status === "absent" ? "سُجّلت غائباً" : self ? (lv ? "أنت في إجازة معتمدة" : off ? esc(off) : `الدوام من ${wclock(D.rules.start)} إلى ${wclock(D.rules.end)}`) : a && a.status !== "none" ? `سُجّل حضورك: ${DS[a.status][0]}` : lv ? "أنت في إجازة معتمدة" : e.attendance_by === "none" ? "لا يُسجَّل حضورك في النظام" : "لم يُسجّل حضورك بعد";
  return `<section class="panel clock"><div><h2>${dname(TODAY)}</h2><p>${stand}</p></div>${!self ? `<p class="hint">${e.attendance_by === "none" ? "" : "حضورك تسجّله الكول سنتر."}</p>` : a?.check_out || ["suspended", "ended"].includes(e.status) || a?.status === "absent" ? "" : a?.check_in ? `<button class="btn big" data-act="clock" data-k="out">انصرفت</button>` : `<button class="btn big${lv || off ? " g" : ""}" data-act="clock" data-k="in">حضرت</button>`}</section>
  <section class="panel"><div class="head"><h2 style="margin:0">إجازاتي</h2><button class="btn" data-act="leave-new" data-id="${e.id}">طلب إجازة</button></div><p>رصيد السنوية: ${b?.needs_opening ? "لم يُدخل بعد، راجع مسؤول الموارد البشرية" : balText(e.id) || "غير محسوب"}${b?.pending ? `، ومنه ${nday(b.pending)} تنتظر القرار` : ""}</p>${L.length ? leaveTable(L.slice(0, 10), false, true) : ""}</section>
  <section class="panel"><div class="head"><h2 style="margin:0">حضوري، ${mname(m)}</h2><div class="acts">${monthPick(m)}${e.attendance_by === "none" ? "" : `<button class="btn g" data-act="fix-new">طلب تصحيح</button>`}</div></div>${sumLine(e, m)}${calendar(e, m)}${F.length ? `<h3>طلبات التصحيح</h3><ul class="att">${F.map(f => `<li><div><b>${dname(f.day)}</b><small>${esc(f.reason)}${f.decision_note ? `. الرد: ${esc(f.decision_note)}` : ""}</small></div>${tag({ pending: ["ينتظر القرار", "y"], approved: ["اعتُمد", "ok"], rejected: ["رُفض", "r"] }[f.status])}</li>`).join("")}</ul>` : ""}</section>`;
}

// ---------- النماذج ----------
function fLeave(id) {
  const own = id && id === me.employee_id, T = D.ltypes.filter(t => t.active);
  form(own ? "طلب إجازة" : "تسجيل إجازة معتمدة", `<div class="f">${id ? "" : sel("emp", "الموظف", live().filter(e => e.id !== me.employee_id).map(e => [e.id, e.full_name_ar]), "", "اختر", "required")}${sel("type", "النوع", T.map(t => [t.id, t.name]), T[0]?.id, null, "required")}${inp("a", "من", "", 'type="date" required')}${inp("b", "إلى", "", 'type="date" required')}${inp("reason", "السبب أو ملاحظة", "", 'data-w maxlength="300"')}${inp("file", "المرفق", "", `type="file" data-w ${FILE}`, "الشهادة الطبية للمرضية")}</div><p class="note" id="lv-info" aria-live="polite"></p>`, own ? "إرسال الطلب" : "تسجيل", async v => {
    const e = id || v.emp; await rpc("hr_request_leave", { p_employee: e, p_type: v.type, p_start: v.a, p_end: v.b, p_reason: v.reason, p_file: v.file ? await upload(e, v.file, "leave") : null });
    return own ? "أُرسل طلبك، وتجد الرد هنا في خدماتي." : "سُجّلت الإجازة معتمدة.";
  });
  const f = $("form", dlg), show = () => { const t = D.LT[f.elements.type.value], a = f.elements.a.value, b = f.elements.b.value, e = id || f.elements.emp?.value, B = D.BAL[e], n = a && b && b >= a ? ldays({ type_id: t.id, start_day: a, end_day: b }) : null; $("#lv-info").innerHTML = `${esc(t.pay)}.${n != null ? ` المدة ${nday(n)}${t.counts === "work" ? " عمل" : ""}.` : ""}${t.from_balance && B && !B.needs_opening ? ` الرصيد ${nday(+B.balance)}.` : ""}`; };
  f.addEventListener("input", show); show();
}
const TIME_ACT = {
  "att-mode": b => { ui.att.mode = b.dataset.k; render(); },
  "att-go": b => { const d = addD(ui.att.day, +b.dataset.n); if (d <= TODAY) { ui.att.day = d; render(); } },
  "att-edit": b => { const e = D.E[b.dataset.id], d = b.dataset.day, a = D.att[e.id + d], self = e.attendance_by === "self";
    form(`تصحيح حضور ${esc(e.full_name_ar)}`, `<p>${dname(d)}</p><div class="f">${sel("s", "الحالة", { present: "حضر", ...(self ? {} : { late: "حضر متأخراً" }), absent: "غاب", none: "بلا تسجيل" }, a?.status === "late" && self ? "present" : a?.status || "present")}${self ? inp("i", "الحضور", hhmm(a?.check_in), 'type="time"', "يُحسب التأخير منه") + inp("o", "الانصراف", hhmm(a?.check_out), 'type="time"') : ""}${inp("n", "سبب التصحيح", "", 'required data-w maxlength="300"', "يبقى في السجل")}</div>`, "حفظ", async v => { const came = ["present", "late"].includes(v.s); if (self && came && !v.i) throw new Error("اكتب ساعة الحضور."); await rpc("hr_set_attendance", { p_employee: e.id, p_day: d, p_status: v.s, p_in: came ? v.i ?? null : null, p_out: came ? v.o ?? null : null, p_note: v.n }); return "حُفظ التصحيح."; }); },
  clock: b => run(b, () => rpc("hr_clock", { p_kind: b.dataset.k }), b.dataset.k === "in" ? "سُجّل حضورك." : "سُجّل انصرافك."),
  "fix-new": () => { const self = D.E[me.employee_id].attendance_by === "self"; form("طلب تصحيح حضور", `<div class="f">${inp("d", "اليوم", TODAY, `type="date" required max="${TODAY}" min="${addD(TODAY, -31)}"`)}${self ? inp("i", "ساعة الحضور", "", 'type="time" required') + inp("o", "ساعة الانصراف", "", 'type="time"') : ""}${inp("r", "السبب", "", 'required data-w maxlength="300"')}</div>`, "إرسال", async v => { await rpc("hr_request_fix", { p_day: v.d, p_in: v.i ?? null, p_out: v.o ?? null, p_reason: v.r }); return "أُرسل طلبك."; }); },
  "fix-ok": b => run(b, () => rpc("hr_decide_fix", { p_id: b.dataset.id, p_ok: true }), "اعتُمد التصحيح."),
  "fix-no": b => form("رفض التصحيح", `<div class="f">${inp("n", "السبب", "", "required data-w", "يظهر للموظف")}</div>`, "رفض", async v => { await rpc("hr_decide_fix", { p_id: b.dataset.id, p_ok: false, p_note: v.n }); return "رُفض الطلب."; }),
  "leave-new": b => fLeave(b.dataset.id),
  "leave-ok": b => run(b, () => rpc("hr_decide_leave", { p_id: b.dataset.id, p_ok: true }), "اعتُمدت الإجازة."),
  "leave-no": b => form("رفض الإجازة", `<div class="f">${inp("n", "السبب", "", "required data-w", "يظهر للموظف")}</div>`, "رفض", async v => { await rpc("hr_decide_leave", { p_id: b.dataset.id, p_ok: false, p_note: v.n }); return "رُفض الطلب."; }),
  "leave-cancel": b => { const l = D.leaves.find(x => x.id === b.dataset.id), own = l.employee_id === me.employee_id; form("إلغاء الإجازة", `<p>${esc(D.LT[l.type_id].name)} من ${fdate(l.start_day)} إلى ${fdate(l.end_day)}. تبقى في السجل ملغاة.</p><div class="f">${inp("n", "السبب", "", `${own ? "" : "required "}data-w`)}</div>`, "تأكيد الإلغاء", async v => { await rpc("hr_cancel_leave", { p_id: l.id, p_note: v.n }); return "أُلغيت الإجازة."; }); },
  "open-edit": b => { const e = D.E[b.dataset.id], o = D.OP[e.id]; form(`رصيد ${esc(e.full_name_ar)}`, `<p>كم بقي له من الإجازة السنوية في هذا التاريخ، بأيام العمل؟ يُضاف إليه ما يستحقه بعده.</p><div class="f">${inp("n", "الأيام المتبقية", o ? +o.days : "", 'required inputmode="decimal" pattern="-?[0-9٠-٩]+([.٫][0-9٠-٩]{1,2})?" dir="ltr"')}${inp("d", "في تاريخ", o?.as_of || TODAY, `type="date" required max="${TODAY}"`)}</div>`, "حفظ", async v => { await rpc("hr_set_opening", { p_employee: e.id, p_as_of: v.d, p_days: +v.n.replace("٫", ".") }); return "حُفظ الرصيد."; }); },
  "hol-new": () => form("إضافة عطلة رسمية", `<div class="f">${inp("name", "المناسبة", "", "required")}${inp("a", "من", "", 'type="date" required')}${inp("b", "إلى", "", 'type="date"', "اتركه فارغاً ليوم واحد")}</div>`, "إضافة", async v => { const L = range(v.a, v.b || v.a); if (!L.length || L.length > 15) throw new Error("راجع التاريخين."); ok(await sb.from("hr_holidays").upsert(L.map(day => ({ day, name: v.name, active: true })), { onConflict: "day" })); return "أُضيفت العطلة."; }),
  "hol-off": b => run(b, async () => ok(await sb.from("hr_holidays").update({ active: false }).eq("day", b.dataset.day)), "أُزيلت العطلة."),
  "att-csv": () => { const u = ui.att, x = t => t.replace(/<[^>]+>/g, ""); if (u.mode === "day") csv(`الحضور-${u.day}`, ["الرقم", "الموظف", "الحالة", "الحضور", "الانصراف", "دقائق التأخير", "التسجيل"], staffOn(u.day).map(e => { const s = dayState(e, u.day), a = s?.a; return [no(e), e.full_name_ar, s ? DS[s.k][0] : "", hhmm(a?.check_in), hhmm(a?.check_out), a?.late_minutes || "", srcText(a)]; }));
    else csv(`الحضور-${u.month}`, ["الرقم", "الموظف", "حضر", "منها متأخراً", "دقائق التأخير", "غاب", "إجازة", "بلا تسجيل", "الساعات"], monthStaff(u.month).map(e => [e, monthSum(e, u.month), e.attendance_by === "self"]).map(([e, s, self]) => [no(e), e.full_name_ar, s.came, s.late, self ? s.lateMin : "", s.absent, s.leave, s.none, self ? x(hours(s.min)) : ""])); },
  "att-print": () => { const u = ui.att; if (u.mode === "day") { const S = staffOn(u.day).map(e => [e, dayState(e, u.day)]), n = k => S.filter(([, s]) => s?.k === k).length; printDoc("كشف الحضور اليومي", LebasReport.table(["الموظف", "المسمى", "الحالة", "الحضور", "الانصراف", "التسجيل"], S.map(([e, s]) => [esc(e.full_name_ar), esc(title(e)), s ? DS[s.k][0] + (s.a?.late_minutes ? ` ${s.a.late_minutes} د` : "") : "", clock(s?.a?.check_in), clock(s?.a?.check_out), esc(srcText(s?.a))])), { meta: [["اليوم", `${dname(u.day)} ${u.day.slice(0, 4)}`]], kpis: [["حضروا", n("present") + n("late"), n("late") ? `منهم ${n("late")} متأخر` : ""], ["غائب", n("absent")], ["في إجازة", n("leave")], ["لم يُسجّل", n("none") + n("wait")]] }); return; }
    const S = monthStaff(u.month).map(e => [e, monthSum(e, u.month)]), t = k => S.reduce((a, [, s]) => a + s[k], 0);
    printDoc("كشف الحضور الشهري", LebasReport.table(["الموظف", "المسمى", "حضر", "متأخراً", "دقائق التأخير", "غاب", "إجازة", "بلا تسجيل", "الساعات"], S.map(([e, s]) => [esc(e.full_name_ar), esc(title(e)), s.came, s.late, e.attendance_by === "self" ? s.lateMin : "", s.absent, s.leave, s.none, e.attendance_by === "self" ? hours(s.min) : ""]), ["الإجمالي", "", t("came"), t("late"), t("lateMin"), t("absent"), t("leave"), t("none"), hours(t("min"))]), { meta: [["الشهر", mname(u.month)], ["الدوام", `${wclock(D.rules.start)} إلى ${wclock(D.rules.end)}`]], sub: "للمراجعة. لا يترتب عليه خصم تلقائي" }); },
  "emp-att-print": b => { const e = D.E[b.dataset.id], m = ui.att.month, s = monthSum(e, m); printDoc("كشف حضور موظف", LebasReport.table(["اليوم", "الحالة", "الحضور", "الانصراف", "التسجيل"], range(m + "-01", monthEnd(m)).filter(d => d <= TODAY).map(d => [d, dayState(e, d)]).filter(x => x[1]).map(([d, x]) => [dname(d), x.k === "off" ? esc(isOff(d)) : DS[x.k][0] + (x.a?.late_minutes ? ` ${x.a.late_minutes} د` : ""), clock(x.a?.check_in), clock(x.a?.check_out), esc(srcText(x.a))])), { meta: [["الموظف", e.full_name_ar], ["الرقم الوظيفي", no(e)], ["الشهر", mname(m)]], kpis: [["حضر", s.came, s.late ? `منها ${s.late} متأخراً` : ""], ["غاب", s.absent], ["إجازة", s.leave], ["بلا تسجيل", s.none]] }); },
  "leave-print": () => { const L = D.leaves.filter(l => ["approved", "pending"].includes(l.status) && l.end_day >= TODAY); printDoc("كشف الإجازات والأرصدة", `<h2>الحالية والقادمة</h2>${LebasReport.table(["الموظف", "النوع", "من", "إلى", "المدة", "الحالة"], L.map(l => [esc(D.E[l.employee_id].full_name_ar), esc(D.LT[l.type_id].name), fdate(l.start_day), fdate(l.end_day), nday(ldays(l)), LSTAT[l.status][0]]))}<h2>أرصدة الإجازة السنوية بأيام العمل</h2>${LebasReport.table(["الموظف", "الافتتاحي", "استُحق بعده", "أُخذ", "الرصيد"], live().map(e => { const b = D.BAL[e.id] || {}; return [esc(e.full_name_ar), ...(b.needs_opening ? ["لم يُدخل", "", "", "غير محسوب"] : [+b.opening, +b.accrued, b.used, `<b>${b.balance == null ? "" : +b.balance}</b>`])]; }))}`); }
};
document.addEventListener("change", ev => { const p = ev.target.closest("[data-pick]"); if (!p) return; const k = p.dataset.pick, v = p.value; if (!v || v > (k === "day" ? TODAY : TODAY.slice(0, 7))) { p.value = ui.att[k]; return; } ui.att[k] = v; loadMonth(v.slice(0, 7)).then(render, () => { toast("تعذّر تحميل الشهر. تحقق من الإنترنت ثم أعد المحاولة."); render(); }); });
