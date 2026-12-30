// الشؤون الإدارية والتراخيص: رخص الشركة واعتماداتها ومواعيد تجديدها. للمدير وحده، والصلاحية تفرضها قاعدة البيانات.
"use strict";
const licDate = d => d ? fmtDay(d, { day: 'numeric', month: 'long', year: 'numeric' }) : '';
const licDays = n => n === 1 ? 'يوم واحد' : n === 2 ? 'يومان' : n <= 10 ? `${n} أيام` : `${n} يوماً`;
const licLeft = n => n < 0 ? `انتهت منذ ${n === -2 ? 'يومين' : licDays(-n)}` : n === 0 ? 'تنتهي اليوم' : `باقٍ ${licDays(n)}`;
const LIC_KIND = { 'image/jpeg': ['jpg', [0xff, 0xd8, 0xff]], 'image/png': ['png', [0x89, 0x50, 0x4e, 0x47]], 'image/webp': ['webp', [0x52, 0x49, 0x46, 0x46]], 'application/pdf': ['pdf', [0x25, 0x50, 0x44, 0x46]] };
let licSeq = 0, LIC = null;
const licErr = e => e?.code === '23505' ? 'هذا الاسم مسجّل من قبل.' : /[ء-ي]/.test(e?.message || '') ? e.message : 'تعذّر الحفظ. أعد المحاولة.';

function licState(f) {
  if (!f) return { n: 1e9, c: '', t: 'لم تُرفع' };
  if (!f.expiry_date) return { n: 1e8, c: 'ok', t: 'بلا تاريخ انتهاء' };
  const n = Math.round((Date.parse(f.expiry_date) - Date.parse(todayStr())) / 864e5);
  return { n, c: n <= Math.min(...LIC.days) ? 'r' : n <= Math.max(...LIC.days) ? 'y' : 'ok', t: n <= Math.max(...LIC.days) ? licLeft(n) : 'سارية' };
}
const licRows = () => LIC.docs.filter(d => d.active).map(d => { const f = LIC.files.find(x => x.document_id === d.id && x.status === 'current'); return { d, f, v: licState(f) }; }).sort((a, b) => a.v.n - b.v.n || a.d.sort - b.d.sort);
const licWho = id => LIC.staff.find(e => e.id === id)?.full_name_ar || '';

async function renderLicenses(el) {
  const seq = ++licSeq; if (!document.getElementById('lic')) el.innerHTML = '<div class="card"><div class="loading">جارِ تحميل التراخيص...</div></div>';
  const R = await Promise.all([sb.from('company_documents').select('*').order('sort').order('name'), sb.from('company_document_files').select('*').order('created_at', { ascending: false }), sb.from('employees').select('id,full_name_ar,status').order('employee_no'), sb.from('hr_settings').select('value').eq('key', 'company_doc_alert_days').maybeSingle()]);
  if (seq !== licSeq || !el.isConnected || state.tab !== 'licenses') return;
  const bad = R.find(x => x.error); if (bad) { console.error(bad.error); el.innerHTML = '<div class="card"><div class="empty">⚠️ تعذّر تحميل التراخيص.<br><button class="btn ghost" id="lic-retry" style="margin-top:12px;">إعادة المحاولة</button></div></div>'; document.getElementById('lic-retry').onclick = () => renderLicenses(el); return; }
  LIC = { docs: R[0].data, files: R[1].data, staff: R[2].data, days: String(R[3].data?.value || '60,30').split(',').map(Number).filter(n => n > 0).sort((a, b) => b - a) };
  const rows = licRows(), n = k => rows.filter(k).length, old = LIC.files.filter(f => f.status === 'superseded'), off = LIC.docs.filter(d => !d.active), name = id => LIC.docs.find(d => d.id === id)?.name;
  el.innerHTML = `<div id="lic"><section class="card"><div class="bot-head"><h2>📄 الشؤون الإدارية والتراخيص</h2><button class="btn ghost" id="lic-print" style="padding:9px 14px; font-size:13px;">🖨 طباعة</button><button class="btn" id="lic-new" style="padding:9px 14px; font-size:13px;">+ إضافة وثيقة</button></div>
    <div class="stat-row"><div class="stat"><div class="label">سارية</div><div class="value">${n(x => x.f && x.v.c === 'ok')}</div></div><div class="stat"><div class="label">تنتهي قريباً</div><div class="value">${n(x => x.f && x.v.c !== 'ok' && x.v.n >= 0)}</div></div><div class="stat"><div class="label">منتهية</div><div class="value">${n(x => x.v.n < 0)}</div></div><div class="stat"><div class="label">لم تُرفع</div><div class="value">${n(x => !x.f)}</div></div></div>
    <p class="hint-inline" style="margin:0 0 12px;">يبدأ التنبيه قبل الانتهاء بـ${licDays(LIC.days[0])}، ويشتد في آخر ${licDays(LIC.days[LIC.days.length - 1])}، ويبقى في بوابة المدير حتى تُرفع النسخة المجددة. <button class="lic-link" id="lic-days">تغيير المدة</button></p>
    ${rows.length ? `<table class="cc-table"><thead><tr><th>الوثيقة</th><th>الرقم</th><th>تنتهي في</th><th>الحالة</th><th>مسؤول التجديد</th><th><span class="sr">إجراءات</span></th></tr></thead><tbody>${rows.map(({ d, f, v }) => `<tr>
      <td data-l="الوثيقة"><span><b>${esc(d.name)}</b>${f?.notes ? `<small>${esc(f.notes)}</small>` : ''}</span></td><td data-l="الرقم"><bdi>${esc(f?.number || '—')}</bdi></td><td data-l="تنتهي في">${licDate(f?.expiry_date) || '—'}</td>
      <td data-l="الحالة"><span class="badge lic-${v.c || 'none'}">${v.t}</span></td><td data-l="مسؤول التجديد">${esc(licWho(d.responsible_id)) || 'لم يُحدد'}</td>
      <td class="acts">${f?.file_path ? `<button class="btn ghost" data-lf="${f.id}">فتح</button> ` : ''}<button class="btn ${f ? 'ghost' : ''}" data-lu="${d.id}">${f ? 'تجديد' : 'رفع'}</button> <button class="btn ghost" data-le="${d.id}">تعديل</button></td></tr>`).join('')}</tbody></table>` : '<div class="empty">لا وثائق بعد.</div>'}</section>
    ${old.length ? `<details class="card ad"><summary><b>النسخ السابقة</b><span>${old.length}</span></summary>${old.map(f => `<div class="ad-row"><div class="ad-name"><b>${esc(name(f.document_id))}</b><small>${f.expiry_date ? `كانت تنتهي في ${licDate(f.expiry_date)}` : 'بلا تاريخ انتهاء'}</small></div><div class="ad-marks">${f.file_path ? `<button class="btn ghost" data-lf="${f.id}">فتح</button>` : ''}</div></div>`).join('')}</details>` : ''}
    ${off.length ? `<details class="card ad"><summary><b>وثائق موقوفة</b><span>${off.length}</span></summary>${off.map(d => `<div class="ad-row"><div class="ad-name"><b>${esc(d.name)}</b></div><div class="ad-marks"><button class="btn ghost" data-lon="${d.id}">إعادة</button></div></div>`).join('')}</details>` : ''}</div>`;
  formsTab(el);
  const doc = id => LIC.docs.find(d => d.id === id), again = () => renderLicenses(el);
  document.getElementById('lic-new').onclick = () => licEdit(null, again); document.getElementById('lic-print').onclick = licPrint; document.getElementById('lic-days').onclick = () => licDaysModal(again);
  el.querySelectorAll('[data-lu]').forEach(b => b.onclick = () => licUpload(doc(b.dataset.lu), again)); el.querySelectorAll('[data-le]').forEach(b => b.onclick = () => licEdit(doc(b.dataset.le), again));
  el.querySelectorAll('[data-lf]').forEach(b => b.onclick = () => licOpen(LIC.files.find(f => f.id === b.dataset.lf).file_path));
  el.querySelectorAll('[data-lon]').forEach(b => b.onclick = async () => { b.disabled = true; const { error } = await sb.from('company_documents').update({ active: true }).eq('id', b.dataset.lon); if (error) alert(licErr(error)); again(); });
}
async function licOpen(path) {
  const w = window.open('', '_blank'), { data, error } = await sb.storage.from('company-files').createSignedUrl(path, 60);
  if (error) { w?.close(); alert('تعذّر فتح الملف.'); return; } if (w) { w.opener = null; w.location = data.signedUrl; } else location.href = data.signedUrl;
}
async function licSend(file) {
  if (file.size > 10485760) throw new Error('الملف أكبر من 10 ميغابايت.');
  const b = new Uint8Array(await file.slice(0, 4).arrayBuffer()), type = Object.keys(LIC_KIND).find(k => LIC_KIND[k][1].every((x, i) => b[i] === x)); if (!type) throw new Error('اختر صورة أو ملف PDF.');
  const path = `${crypto.randomUUID()}.${LIC_KIND[type][0]}`, { error } = await sb.storage.from('company-files').upload(path, file, { contentType: type }); if (error) throw error; return path;
}
function licForm(title, body, save, again) {
  const m = openModal(title, `<form><div class="add-f">${body}</div><p class="m-err" role="alert"></p><div class="modal-actions"><button class="btn" type="submit" style="flex:1;">حفظ</button><button class="btn ghost" type="button" data-close style="flex:1;">إغلاق</button></div></form>`), f = m.el.querySelector('form');
  f.onsubmit = async e => { e.preventDefault(); const b = f.querySelector('[type=submit]'), err = f.querySelector('.m-err'); err.textContent = ''; b.disabled = true; try { await save(k => (f.elements[k]?.value || '').trim() || null, f); m.close(); again(); } catch (x) { if (licErr(x).startsWith('تعذّر')) console.error(x); err.textContent = licErr(x); b.disabled = false; } };
}
function licUpload(d, again) {
  const renew = LIC.files.some(f => f.document_id === d.id && f.status === 'current');
  licForm(`${renew ? 'تجديد' : 'رفع'} ${d.name}`, `<div><label for="lc-n">الرقم</label><input id="lc-n" name="number" dir="ltr" maxlength="60" autocomplete="off" /></div><div><label for="lc-i">تاريخ الإصدار</label><input id="lc-i" name="issue" type="date" /></div>
    <div class="wide"><label for="lc-e">تاريخ الانتهاء${d.has_expiry ? '' : ' (إن وُجد)'}</label><input id="lc-e" name="expiry" type="date" ${d.has_expiry ? 'required' : ''} /></div><div class="wide"><label for="lc-f">الملف، صورة أو PDF حتى 10 ميغابايت</label><input id="lc-f" name="file" type="file" accept="image/jpeg,image/png,image/webp,application/pdf" /></div>
    <div class="wide"><label for="lc-o">ملاحظة</label><input id="lc-o" name="notes" maxlength="300" placeholder="اختيارية" /></div>`, async (v, f) => {
    if (v('issue') && v('expiry') && v('expiry') < v('issue')) throw new Error('تاريخ الانتهاء يسبق تاريخ الإصدار.');
    const file = f.elements.file.files[0], path = file ? await licSend(file) : null, { error } = await sb.from('company_document_files').insert({ document_id: d.id, number: v('number'), issue_date: v('issue'), expiry_date: v('expiry'), notes: v('notes'), file_path: path }); if (error) throw error;
  }, again);
}
function licEdit(d, again) {
  licForm(d ? `تعديل ${d.name}` : 'إضافة وثيقة', `<div class="wide"><label for="lc-m">اسم الوثيقة</label><input id="lc-m" name="name" maxlength="80" required value="${esc(d?.name || '')}" placeholder="مثل: عقد إيجار المقر" /></div>
    <div><label for="lc-x">لها تاريخ انتهاء</label><select id="lc-x" name="exp"><option value="1">نعم</option><option value="0" ${d && !d.has_expiry ? 'selected' : ''}>لا</option></select></div>
    <div><label for="lc-r">مسؤول التجديد</label><select id="lc-r" name="who"><option value="">لم يُحدد</option>${LIC.staff.filter(e => e.status !== 'ended' || e.id === d?.responsible_id).map(e => `<option value="${e.id}" ${e.id === d?.responsible_id ? 'selected' : ''}>${esc(e.full_name_ar)}</option>`).join('')}</select></div>
    ${d ? '<div class="wide"><label class="ld-open"><input type="checkbox" name="off" style="width:auto;" /> إيقاف هذه الوثيقة. تبقى نسخها محفوظة، ولا تنبيه لها.</label></div>' : ''}`, async (v, f) => {
    const row = { name: v('name'), has_expiry: v('exp') === '1', responsible_id: v('who'), ...(f.elements.off?.checked && { active: false }) }; if (!row.name) throw new Error('اكتب اسم الوثيقة.');
    const { error } = await (d ? sb.from('company_documents').update(row).eq('id', d.id) : sb.from('company_documents').insert(row)); if (error) throw error;
  }, again);
}
function licDaysModal(again) {
  licForm('مدة التنبيه قبل الانتهاء', `<div><label for="lc-a">التنبيه الأول (يوم)</label><input id="lc-a" name="a" type="number" min="30" max="365" required value="${LIC.days[0]}" /></div><div><label for="lc-b">التنبيه الثاني (يوم)</label><input id="lc-b" name="b" type="number" min="1" max="365" required value="${LIC.days[LIC.days.length - 1]}" /></div>`, async v => {
    const a = +v('a'), b = +v('b'); if (!(a >= 30)) throw new Error('التنبيه الأول قبل شهر على الأقل.'); if (!(b >= 1 && b < a)) throw new Error('التنبيه الثاني أقصر من الأول.');
    const { error } = await sb.from('hr_settings').update({ value: `${a},${b}` }).eq('key', 'company_doc_alert_days'); if (error) throw error;
  }, again);
}
function licPrint() {
  const R = licRows(), n = k => R.filter(k).length;
  LebasReport.print({ title: 'سجل تراخيص الشركة', sub: 'الشؤون الإدارية والتراخيص', by: printedBy(), kpis: [['سارية', n(x => x.f && x.v.c === 'ok')], ['تنتهي قريباً', n(x => x.f && x.v.c !== 'ok' && x.v.n >= 0)], ['منتهية', n(x => x.v.n < 0)], ['لم تُرفع', n(x => !x.f)]],
    body: LebasReport.table(['الوثيقة', 'الرقم', 'صدرت في', 'تنتهي في', 'الحالة', 'مسؤول التجديد'], R.map(({ d, f, v }) => [`<b>${esc(d.name)}</b>`, `<span class="n">${esc(f?.number || '')}</span>`, licDate(f?.issue_date), licDate(f?.expiry_date), v.t, esc(licWho(d.responsible_id))])) });
}
