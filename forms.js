// نماذج الشركة: يختار المدير النموذج ثم اسم الموظف، فيُطبع معبّأً بما هو مسجل في ملفه. وما لم يُسجل يبقى فارغاً ليُكتب باليد.
// لا تُملأ المبالغ ولا القرارات ولا التوقيعات آلياً. نصوص النماذج في forms-data.js، وتُحمّل عند فتح القسم فقط.
const FORM_GROUPS = [['موظف جديد', '20 21 33'], ['طلبات الموظف', '22 23 29 35'], ['الدوام والراتب والتقييم', '24 27 28'], ['العهد والمركبات', '01 02 03 04 05 06 07'], ['المخالفات والبلاغات', '25 26 34 36'], ['نهاية الخدمة', '30 31 32']];
const FORM_WHO = [['اسم الموظف', 'name'], ['الوظيفة', 'job'], ['الجنسية', 'nat'], ['الرقم المدني', 'civil'], ['رقم الهاتف', 'phone'], ['رقم الملف الوظيفي', 'no']];
// خانات كل نموذج التي تُملأ، بنص عنوانها كما هو في النموذج
const FORM_MORE = {
  '04': [['تاريخ التسليم', 'date']], '05': [['تاريخ التسوية', 'date']], '01': [['انتهاء الدفتر', 'reg']], '06': [['اسم السائق', 'name'], ['رقم اللوحة', 'plate']], '07': [['اسم السائق', 'name'], ['الهاتف', 'phone'], ['رقم اللوحة', 'plate'], ['رقم الرخصة وانتهاؤها', 'lic']],
  '20': [['الاسم كما في البطاقة', 'name'], ['الهاتف', 'phone'], ['البريد الإلكتروني', 'email'], ['عنوان السكن', 'address'], ['جهة اتصال للطوارئ', 'sos'], ['هاتفها وصلتها', 'sosPhone'], ['المدير المباشر', 'boss'], ['تاريخ المباشرة الأولى', 'start']],
  '21': [['تاريخ المباشرة', 'start'], ['المدير المباشر', 'boss'], ['مكان العمل', 'branch']], '22': [['تاريخ الطلب', 'date']], '23': [['تاريخ الطلب', 'date']], '24': [['تاريخ الأمر', 'date']],
  '29': [['تاريخ المباشرة', 'start']], '30': [['آخر يوم عمل', 'end']], '31': [['تاريخ المباشرة الأولى', 'start'], ['آخر يوم عمل', 'end']], '32': [['الاسم', 'name'], ['التاريخ', 'date']], '36': [['اسم من وجدها', 'name']],
};
const FORM_NAMES = { job: 'الوظيفة', nat: 'الجنسية', civil: 'الرقم المدني', phone: 'الهاتف', email: 'البريد الإلكتروني', address: 'العنوان', sos: 'جهة الطوارئ', sosPhone: 'هاتف الطوارئ', boss: 'المدير المباشر', start: 'تاريخ المباشرة', branch: 'مكان العمل', end: 'آخر يوم عمل', contract: 'نوع العقد' };
const FORM_ASSETS = { '01': ['vehicle'], '02': null, '03': ['phone', 'sim', 'scale', 'computer', 'key', 'card', 'other'] };
const FORM_CSS = `@media print {
  #lebas-report .lf { font: 500 9.5pt/1.55 Cairo, Tahoma, sans-serif; color: #2F2F33; }
  #lebas-report .lf-top { display: grid; grid-template-columns: 34mm 1fr 34mm; align-items: center; padding-bottom: 2mm; border-bottom: 2.25pt solid #7DC242; text-align: center; } #lebas-report .lf-top img { width: 24mm; height: auto; justify-self: start; }
  #lebas-report .lf-top b { display: block; font-size: 12.5pt; color: #45454D; } #lebas-report .lf-top i { font-style: normal; font-weight: 700; color: #4A7F1E; font-size: 10.5pt; } #lebas-report .lf-top bdi { text-align: left; font-weight: 700; color: #45454D; }
  #lebas-report .lf h1 { margin: 2.5mm 0; padding: 1.2mm; background: #4E4E57; color: #fff; text-align: center; font-size: 14.5pt; }
  #lebas-report .lf h2 { margin: 2.5mm 0 1.2mm !important; font-size: 11pt !important; color: #45454D; } #lebas-report .lf p { margin: 0 0 1mm; white-space: pre-wrap; } #lebas-report .lf p.s { text-align: center; margin-bottom: 2mm; }
  #lebas-report .lf table { table-layout: fixed; margin: 0 0 2mm; font-size: 9pt; } #lebas-report .lf.lf.lf td { border: .5pt solid #B9BEB2; background: #fff; padding: .6mm 1.8mm; vertical-align: middle; white-space: pre-wrap; line-height: 1.5; overflow-wrap: anywhere; }
  #lebas-report .lf.lf.lf td.l { background: #F1F7EA; font-weight: 700; color: #45454D; } #lebas-report .lf.lf.lf td.d { background: #4E4E57; color: #fff; font-weight: 700; } #lebas-report .lf.lf.lf td.n { background: #F7FAF2; border: 1pt solid #7DC242; font-size: 8.5pt; } #lebas-report .lf.lf.lf td.w { background: #FDF5EC; border: 1pt solid #C77B28; font-size: 8.5pt; }
  #lebas-report .lf.lf.lf td.c { text-align: center; } #lebas-report .lf.lf.lf td.t { vertical-align: top; } #lebas-report .lf.lf.lf td.g { line-height: 7mm; } #lebas-report .lf.lf.lf td.v { font-weight: 700; } #lebas-report .lf table.k { break-inside: avoid; }
}`;
let formView = 'docs', formLoad = null;
const formCode = f => f.code.slice(-2), formBox = (t, on) => t.replace(`☐ ${on}`, `☑ ${on}`);
const formData = () => formLoad ??= new Promise((ok, no) => { const s = document.createElement('script'); s.src = 'forms-data.js'; s.onload = () => ok(window.LEBAS_FORMS); s.onerror = () => { formLoad = null; s.remove(); no(new Error('forms')); }; document.head.append(s); });

function formsTab(el) { // يُستدعى بعد كل رسم لقسم التراخيص
  el.insertAdjacentHTML('afterbegin', `<div class="fm-nav" role="group" aria-label="أقسام الشؤون الإدارية"><button data-fv="docs">📄 التراخيص والوثائق</button><button data-fv="forms">📝 نماذج الشركة</button></div>`);
  el.insertAdjacentHTML('beforeend', '<div id="forms"></div>');
  const show = v => { formView = v; el.querySelectorAll('[data-fv]').forEach(b => b.setAttribute('aria-pressed', b.dataset.fv === v)); document.getElementById('lic').hidden = v !== 'docs'; const f = document.getElementById('forms'); f.hidden = v !== 'forms'; if (v === 'forms' && !f.innerHTML) formsDraw(f); };
  el.querySelectorAll('[data-fv]').forEach(b => b.onclick = () => show(b.dataset.fv)); show(formView);
}
async function formsDraw(box) {
  box.innerHTML = '<section class="card"><div class="loading">جارِ تحميل النماذج...</div></section>'; let F;
  try { F = await formData(); } catch { box.innerHTML = '<section class="card"><div class="empty">⚠️ تعذّر تحميل النماذج.<br><button class="btn ghost" style="margin-top:12px;">إعادة المحاولة</button></div></section>'; box.querySelector('button').onclick = () => formsDraw(box); return; }
  const by = Object.fromEntries(F.map(f => [formCode(f), f]));
  box.innerHTML = `<section class="card"><p class="hint-inline" style="margin:0; font-size:14px;">اضغط النموذج، ثم اختر اسم الموظف، ثم اطبع.</p>${FORM_GROUPS.map(([g, c]) => `<h3 class="fm-h">${g}</h3><div class="fm-l">${c.split(' ').map(k => `<button data-fm="${k}">${esc(by[k].title)}</button>`).join('')}</div>`).join('')}</section>`;
  box.querySelectorAll('[data-fm]').forEach(b => b.onclick = () => formOpen(by[b.dataset.fm]));
}
// ملف موظف واحد، يُقرأ عند اختياره ولا يُحفظ بعد إغلاق النافذة
async function formEmployee(id) {
  const q = (t, c = '*', k = 'employee_id') => sb.from(t).select(c).eq(k, id), R = await Promise.all([q('employees', '*', 'id').single(), q('employee_private').maybeSingle(), q('employment_terms').order('start_date'), q('employee_documents', 'type_id,number,expiry_date,status,file_path').eq('status', 'current'), sb.from('document_types').select('id,name'), q('asset_assignments', 'asset_id,condition_out,returned_on').is('returned_on', null), sb.from('hr_job_titles').select('id,name')]);
  const bad = R.find(x => x.error); if (bad) throw bad.error;
  const [e, p, terms, docs, types, asg, jobs] = R.map(x => x.data), ids = asg.map(a => a.asset_id), as = ids.length ? await sb.from('hr_assets').select('id,name,serial,category').in('id', ids) : { data: [] }; if (as.error) throw as.error;
  // ما ينقص الملف يُؤخذ من الوثائق: رقم البطاقة المدنية، والرخصة، ودفتر المركبة التي بحوزته
  const doc = n => docs.find(d => types.find(t => t.id === d.type_id)?.name === n), idCard = doc('البطاقة المدنية'), card = idCard?.number, lic = doc('رخصة القيادة'), cars = as.data.filter(a => a.category === 'vehicle' && a.serial), car = cars.length === 1 ? cars[0] : null; let reg = null;
  if (car) { const c = await sb.from('company_documents').select('id,name').like('name', `دفتر%${car.serial}%`), f = c.data?.length === 1 ? await sb.from('company_document_files').select('expiry_date').eq('document_id', c.data[0].id).eq('status', 'current').maybeSingle() : {}; reg = f.data?.expiry_date; }
  const today = todayStr(), term = terms.filter(t => t.start_date <= today).pop();
  return { id, hasPrivate: !!p, cardFile: idCard?.file_path, name: e.full_name_ar, job: jobs.find(j => j.id === e.job_title_id)?.name, nat: p?.nationality, civil: p?.civil_id || (/^\d{12}$/.test(card || '') ? card : null), plate: car?.serial, reg: licDate(reg), lic: lic ? [lic.number, lic.expiry_date && `تنتهي ${licDate(lic.expiry_date)}`].filter(Boolean).join('، ') : null, phone: e.phone, no: String(e.employee_no).padStart(4, '0'), email: p?.email, address: p?.address, sos: p?.emergency_name, sosPhone: p?.emergency_phone, boss: licWho(e.manager_id), start: licDate(e.start_date || e.hire_date), end: licDate(e.ended_on), branch: e.branch, contract: term?.contract_type,
    docs: docs.map(d => ({ name: types.find(t => t.id === d.type_id)?.name, exp: licDate(d.expiry_date) })), assets: asg.map(a => ({ ...as.data.find(x => x.id === a.asset_id), cond: a.condition_out })) };
}
const formFields = k => [...FORM_WHO, ...(FORM_MORE[k] || [])];
// يعيد نسخة من النموذج معبّأة، والنص الأصلي لا يتغير. الخانة المعبأة يُضاف إلى صنفها v
function formFill(f, d) {
  const k = formCode(f), B = structuredClone(f.body), rows = B.filter(b => b[0] === 't').flatMap(b => b[2].map(r => r[1])); if (!d) return B;
  const set = (c, v) => { if (v) { c[1] = String(v); c[0] += ' v'; } }, done = new Set();
  for (const [label, key] of formFields(k)) for (const r of rows) { const i = r.findIndex((c, n) => c[1] === label && r[n + 1]?.[1] === ''); if (i >= 0 && !done.has(label)) { done.add(label); set(r[i + 1], d[key]); } }
  const lines = head => { const t = B.find(b => b[0] === 't' && b[2][0][1].some(c => c[1] === head)); return t ? t[2].slice(1).map(r => r[1]) : []; };
  if (k === '20' || k === '29') { const c = rows.flat().find(c => c[1].startsWith('☐ محدد')), on = { open: 'غير محدد', fixed: 'محدد' }[d.contract]; if (c && on) c[1] = formBox(c[1], on); }
  if (k === '20') for (const [row, need, exp] of [['إذن العمل *', ['إذن العمل'], 1], ['عقد العمل الموقّع *', ['عقد العمل']], ['البطاقة المدنية *', ['البطاقة المدنية'], 1], ['جواز السفر والإقامة (صورة)', ['جواز السفر', 'الإقامة']], ['رخصة القيادة (للسائقين)', ['رخصة القيادة'], 1]]) {
    const r = rows.find(r => r[0][1] === row), has = need.map(n => d.docs.find(x => x.name === n)); if (r && has.every(Boolean)) { r[1][1] = '☑'; if (exp) set(r[2], has[0].exp); } }
  if (k === '24' && d.name) set(lines('اسم الموظف')[0][1], d.name);
  if (k === '32' && d.start && d.end) { const c = rows.find(r => r[0][1] === 'مدة الخدمة')[1]; c[1] = ''; set(c, `من ${d.start} إلى ${d.end}`); }
  if (k in FORM_ASSETS) { const own = d.assets.filter(a => !FORM_ASSETS[k] || FORM_ASSETS[k].includes(a.category));
    if (k === '01' && own.length === 1) { set(rows.find(r => r[0][1] === 'النوع والموديل')[1], own[0].name); set(rows.find(r => r[2]?.[1] === 'رقم اللوحة')[3], own[0].serial); }
    if (k === '02') lines('البند ووصفه').forEach((r, i) => { if (own[i]) { set(r[1], own[i].name); set(r[2], own[i].serial); } });
    if (k === '03') lines('العدد').forEach((r, i) => { if (own[i]) { set(r[1], own[i].name); set(r[3], own[i].serial); set(r[5], own[i].cond); } }); }
  return B;
}
function formHtml(f, B) {
  const cell = (h, [c, t, span]) => `<td class="${c.split(' ').map(x => x.length > 1 ? [...x].join(' ') : x).join(' ')}${h > 14 ? ' t' : ''}${t.startsWith('الاسم:\n') ? ' g' : ''}"${span ? ` colspan="${span}"` : ''}><bdi>${esc(t)}</bdi></td>`;
  return `<style>@media print { @page { @bottom-right { content: "لباس الكويت"; } } }</style><div class="lf"><div class="lf-top"><span data-logo></span><div><b>شركة زيرو وست لتجارة الجملة والتجزئة ذ.م.م</b><i>تعمل تحت علامة «لباس»</i></div><bdi dir="ltr">${esc(f.code)}</bdi></div><h1>${esc(f.title)}</h1>${B.map(b => b[0] === 'h' ? `<h2>${esc(b[1])}</h2>` : b[0] !== 't' ? `<p class="${b[0]}">${esc(b[1])}</p>`
    : `<table${b[2].length < 6 ? ' class="k"' : ''}><colgroup>${b[1].map(w => `<col style="width:${w}%">`).join('')}</colgroup><tbody>${b[2].map(([h, r]) => `<tr style="height:${h}mm">${r.map(c => cell(h, c)).join('')}</tr>`).join('')}</tbody></table>`).join('')}</div>`;
}
function formOpen(f) {
  const k = formCode(f), dated = (FORM_MORE[k] || []).find(x => x[1] === 'date'), opt = e => `<option value="${e.id}">${esc(e.full_name_ar)}</option>`, on = LIC.staff.filter(e => e.status !== 'ended'), off = LIC.staff.filter(e => e.status === 'ended');
  const m = openModal(f.title, `<form><div class="add-f"><div class="wide"><label for="fm-e">اسم الموظف</label><select id="fm-e" name="who" required><option value="">اختر الموظف</option>${on.map(opt).join('')}${off.length ? `<optgroup label="انتهت خدمتهم">${off.map(opt).join('')}</optgroup>` : ''}<option value="blank">بدون اسم، نموذج فارغ يُكتب باليد</option></select></div>
    ${dated ? `<div class="wide" id="fm-dw"><label for="fm-d">${esc(dated[0])}</label><input id="fm-d" name="date" type="date" value="${todayStr()}" /></div>` : ''}</div><p class="hint-inline" id="fm-n" role="status" style="margin:12px 0 0;"></p><div id="fm-c" hidden style="margin:12px 0 0;"><canvas style="display:block;width:100%;max-height:300px;object-fit:contain;border-radius:10px;margin-bottom:10px;" role="img" aria-label="البطاقة المدنية"></canvas><label for="fm-civ">الرقم المدني</label><input id="fm-civ" inputmode="numeric" autocomplete="off" dir="ltr" maxlength="12" /><p class="hint-inline" role="status" style="margin:6px 0 0;"></p></div><p class="m-err" role="alert"></p><div class="modal-actions"><button class="btn" type="submit" style="flex:1;">🖨 طباعة</button><button class="btn ghost" type="button" data-close style="flex:1;">إغلاق</button></div></form>`);
  const form = m.el.querySelector('form'), note = form.querySelector('#fm-n'), err = form.querySelector('.m-err'), go = form.querySelector('[type=submit]'); let seq = 0, data = null;
  // الرقم المدني الناقص يُقرأ هنا من بطاقته المحفوظة، على الجهاز وحده، ولا يُحفظ إلا بضغطة من يراجعه
  const box = form.querySelector('#fm-c'), civ = box.querySelector('input'), say = box.querySelector('p'), num = () => civ.value.trim().replace(/[٠-٩]/g, x => '٠١٢٣٤٥٦٧٨٩'.indexOf(x)), label = () => { go.textContent = !box.hidden && num() ? 'الرقم صحيح، احفظه واطبع' : '🖨 طباعة'; }; civ.oninput = label;
  const readCard = async (d, s) => { box.hidden = false; const cv = box.querySelector('canvas'); cv.hidden = true; say.textContent = 'جارِ قراءة الرقم من البطاقة على جهازك...';
    try { const { data: u, error } = await sb.storage.from('hr-files').createSignedUrl(d.cardFile, 600); if (error) throw error; if (s !== seq) return;
      try { const r = await fetch(u.signedUrl), im = await cardImage(await r.blob()); if (s !== seq) return; cv.width = im.width; cv.height = im.height; cv.getContext('2d').drawImage(im, 0, 0); cv.hidden = false; } catch (x) { console.warn(x); }
      const { n, sure } = await readCivil(u.signedUrl); if (s !== seq) return; if (n && !civ.value) civ.value = n;
      say.textContent = !n ? 'لم يتضح الرقم في الصورة. اكتبه من البطاقة، أو اترك الخانة فارغة.' : sure ? 'قُرئ الرقم من البطاقة. طابقه معها ثم اضغط الزر، فيُحفظ في ملفه ويظهر في كل النماذج.' : 'القراءة غير مؤكدة. راجع الرقم رقماً رقماً قبل الحفظ.'; }
    catch (x) { if (s !== seq) return; say.textContent = /[ء-ي]/.test(x?.message) ? x.message : 'تعذّرت قراءة البطاقة. اكتب الرقم، أو اترك الخانة فارغة.'; } label(); };
  form.elements.who.onchange = async () => { const id = form.elements.who.value, s = ++seq; data = null; box.hidden = true; civ.value = ''; label(); note.textContent = ''; err.textContent = ''; go.disabled = false; if (dated) form.querySelector('#fm-dw').hidden = id === 'blank'; if (!id || id === 'blank') return;
    go.disabled = true; note.textContent = 'جارِ قراءة ملف الموظف...';
    try { const d = await formEmployee(id); if (s !== seq) return; data = d; } catch (x) { if (s !== seq) return; console.error(x); note.textContent = ''; err.textContent = 'تعذّر قراءة ملف الموظف. اختره مرة أخرى.'; form.elements.who.value = ''; go.disabled = false; return; }
    const has = l => f.body.some(b => b[0] === 't' && b[2].some(r => r[1].some((c, i) => c[1] === l && r[1][i + 1]?.[1] === ''))), fromCard = !data.civil && data.cardFile && has('الرقم المدني'), miss = [...new Set(formFields(k).filter(([l, q]) => q in FORM_NAMES && has(l) && !data[q] && !(q === 'civil' && fromCard)).map(x => FORM_NAMES[x[1]]))]; if ((k === '20' || k === '29') && !data.contract) miss.push(FORM_NAMES.contract); if (k === '32' && !(data.start && data.end)) miss.push('مدة الخدمة');
    note.innerHTML = miss.length ? `تستطيع الطباعة الآن، وتبقى هذه الخانات فارغة لتُكتب باليد: <b>${miss.join('، ')}</b>. <a href="hr.html#/data/${id}">اكتبها مرة واحدة وبطاقته أمامك</a>، فتظهر في كل النماذج.` : fromCard ? '' : 'بيانات الموظف المطلوبة لهذا النموذج مكتملة.'; go.disabled = false; if (fromCard) readCard(data, s); };
  form.onsubmit = async e => { e.preventDefault(); const blank = form.elements.who.value === 'blank'; if (!blank && !data) return; err.textContent = ''; const n = blank || box.hidden ? '' : num(); if (n && !/^\d{12}$/.test(n)) { err.textContent = 'الرقم المدني 12 رقماً.'; return civ.focus(); } go.disabled = true;
    if (n) { const d = data, { error } = await (d.hasPrivate ? sb.from('employee_private').update({ civil_id: n }).eq('employee_id', d.id) : sb.from('employee_private').insert({ employee_id: d.id, civil_id: n }));
      if (error) { go.disabled = false; err.textContent = /employee_private_civil_id/.test(error.message) ? 'هذا الرقم المدني مسجل لموظف آخر. راجع البطاقة.' : 'لم يُحفظ الرقم. أعد المحاولة.'; return; } if (data !== d) { go.disabled = false; return; } d.civil = n; d.hasPrivate = true; box.hidden = true; label(); toast('حُفظ الرقم المدني في ملف الموظف.'); }
    if (!document.getElementById('lf-css')) document.head.append(Object.assign(document.createElement('style'), { id: 'lf-css', textContent: FORM_CSS }));
    try { await LebasReport.print({ title: blank ? f.title : `${f.title} - ${data.name}`, page: formHtml(f, formFill(f, blank ? null : { ...data, date: licDate(form.elements.date?.value) })) }); } finally { go.disabled = false; } };
}
