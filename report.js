// تقارير لباس المطبوعة: شكل واحد لكل الأقسام (index.html وhr.html).
// LebasReport.print({ title, sub, by, meta: [[العنوان، القيمة]], kpis: [[العنوان، القيمة، ملاحظة]], body: HTML آمن, internal: true })
// page: صفحة كاملة بترويستها (نماذج الشركة)، HTML آمن، وموضع الشعار فيها [data-logo]
const LebasReport = (() => {
  const e = s => String(s ?? "").replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
  // الإشارة تبقى يسار الرقم: ‎-50.000 لا 50.000-
  const signed = h => h.replace(/(^|[>\s(])([+-]\d[\d.,]*%?)(?=[\s<)]|$)/g, "$1\u2066$2\u2069");
  const now = () => new Intl.DateTimeFormat("ar-KW-u-nu-latn", { timeZone: "Asia/Kuwait", day: "numeric", month: "long", year: "numeric", hour: "numeric", minute: "2-digit" }).format(new Date());
  // الأخضر والرمادي من شعار لباس وكتابه الرسمي
  const CSS = `
  #lebas-report { display: none; }
  @media print {
    @page { size: A4; margin: 12mm 12mm 17mm;
      @bottom-right { content: "لباس الكويت، شركة زيرو ويست"; font: 600 8.5pt Cairo, Tahoma, sans-serif; color: #58595B; }
      @bottom-left { content: "صفحة " counter(page) " من " counter(pages); font: 600 8.5pt Cairo, Tahoma, sans-serif; color: #58595B; } }
    html, body { width: auto !important; min-height: 0 !important; margin: 0 !important; background: #fff !important; overflow: visible !important; }
    body.lr-on > *:not(#lebas-report) { display: none !important; }
    body.lr-on > #lebas-report { display: block; }
    #lebas-report, #lebas-report * { box-sizing: border-box; -webkit-print-color-adjust: exact; print-color-adjust: exact; }
    #lebas-report { direction: rtl; color: #2F2F33; font: 500 10pt/1.6 Cairo, Tahoma, sans-serif; }
    #lebas-report .lr-top { display: flex; align-items: center; gap: 18px; padding-bottom: 12px; }
    #lebas-report .lr-top img { width: 92px; height: auto; }
    #lebas-report .lr-top > div { flex: 1; border-inline-start: 1px solid #D5D8D0; padding-inline-start: 18px; }
    #lebas-report h1 { margin: 0; font-size: 19pt; line-height: 1.35; font-weight: 800; color: #4A4A52; }
    #lebas-report .lr-top p { margin: 2px 0 0; font-size: 10.5pt; color: #58595B; }
    #lebas-report .lr-line { height: 5px; border-radius: 3px; background: linear-gradient(to left, #4A4A52 0 92px, #7DC242 92px); }
    #lebas-report .lr-meta { display: flex; flex-wrap: wrap; gap: 3px 26px; margin: 10px 0 16px; padding: 8px 14px; background: #EFF7E6; border-radius: 6px; font-size: 9.5pt; }
    #lebas-report .lr-meta b { color: #4A4A52; }
    #lebas-report .lr-kpis { display: grid; grid-auto-flow: column; grid-auto-columns: 1fr; gap: 10px; margin-bottom: 18px; }
    #lebas-report .lr-kpis div { border: 1px solid #D9E3CF; border-top: 4px solid #7DC242; border-radius: 6px; padding: 8px 12px; break-inside: avoid; }
    #lebas-report .lr-kpis span { display: block; font-size: 8.5pt; color: #58595B; font-weight: 700; }
    #lebas-report .lr-kpis b { display: block; font-size: 16pt; line-height: 1.5; font-weight: 800; color: #3B7A17; }
    #lebas-report .lr-kpis small { display: block; font-size: 8pt; line-height: 1.5; color: #58595B; }
    #lebas-report h2, #lebas-report h3 { display: block; margin: 18px 0 8px !important; padding: 0 10px 0 0; border-right: 5px solid #7DC242; font-size: 12pt !important; line-height: 1.5; font-weight: 800; color: #4A4A52; break-after: avoid; }
    #lebas-report table { width: 100%; border-collapse: collapse; font-size: 9pt; margin: 0 0 6px; border: 0; }
    #lebas-report thead { display: table-header-group; } #lebas-report tfoot { display: table-row-group; }
    #lebas-report tr { break-inside: avoid; }
    #lebas-report th, #lebas-report td { padding: 5px 8px; text-align: right; border: 0; border-bottom: 1px solid #DDE2D6; vertical-align: top; }
    #lebas-report thead th { background: #4A4A52; color: #fff; font-weight: 700; border: 0; }
    #lebas-report tbody tr:nth-child(even) td { background: #F7FAF3; }
    #lebas-report tbody th { background: #EFF7E6; color: #4A4A52; font-weight: 700; width: 17%; }
    #lebas-report tfoot td { background: #EFF7E6 !important; border-top: 2px solid #7DC242; font-weight: 800; }
    #lebas-report .n { direction: ltr; unicode-bidi: isolate; white-space: nowrap; }
    #lebas-report a { color: #3F6B2C; font-weight: 700; }
    #lebas-report .w { white-space: nowrap; unicode-bidi: isolate; display: inline-block; } #lebas-report .tm { margin-inline-start: 5px; color: #58595B; }
    #lebas-report .lr-two { display: grid; grid-template-columns: 1fr 1fr; gap: 16px; align-items: start; }
    #lebas-report .lr-bar { display: grid; grid-template-columns: 110px 1fr 90px; gap: 10px; align-items: center; font-size: 9.5pt; padding: 2.5px 0; break-inside: avoid; }
    #lebas-report .lr-bar i { display: block; height: 11px; background: #7DC242; border-radius: 3px 0 0 3px; }
    #lebas-report .lr-note { margin: 0 0 14px; padding: 8px 14px; border-right: 5px solid #4A4A52; background: #F4F4F5; font-weight: 700; }
    #lebas-report .lr-empty { padding: 16px; text-align: center; color: #58595B; border: 1px dashed #B9C4AC; border-radius: 6px; }
    #lebas-report dl { display: grid; grid-template-columns: 1fr 1fr; gap: 0 22px; margin: 0; }
    #lebas-report dl > div { display: flex; justify-content: space-between; gap: 12px; border-bottom: 1px solid #DDE2D6; padding: 5px 2px; margin: 0; break-inside: avoid; }
    #lebas-report dt { color: #58595B; font-size: 9pt; } #lebas-report dd { margin: 0; font-weight: 700; } #lebas-report dd.no { font-weight: 500; color: #8A8B8D; }
    #lebas-report .sig { display: grid; grid-template-columns: 1fr 1fr; gap: 60px; margin-top: 60px; break-inside: avoid; } #lebas-report .sig div { border-top: 1px solid #4A4A52; padding-top: 6px; text-align: center; font-weight: 700; }
    #lebas-report .lr-internal { margin-top: 16px; padding-top: 8px; border-top: 1px dashed #7DC242; font-size: 8.5pt; color: #58595B; break-inside: avoid; }
    #lebas-report .lr-lead { margin: 0 0 12px; font-size: 12.5pt; font-weight: 800; color: #2F2F33; }
    #lebas-report .lr-cards { display: grid; grid-template-columns: repeat(4, 1fr); gap: 10px; }
    #lebas-report .lr-cards div { border-radius: 9px; padding: 9px 14px 8px; color: #fff; break-inside: avoid; }
    #lebas-report .lr-cards span, #lebas-report .lr-cards small { display: block; font-size: 9.5pt; font-weight: 700; } #lebas-report .lr-cards small { font-size: 8.5pt; }
    #lebas-report .lr-cards b { display: block; font-size: 30pt; line-height: 1.25; font-weight: 800; }
    #lebas-report .lr-sum h2 { margin: 13px 0 7px !important; }
    #lebas-report .lr-duo { display: grid; grid-template-columns: 1fr 1fr; gap: 26px; align-items: start; break-inside: avoid; }
    #lebas-report .lr-donut { display: grid; grid-template-columns: 138px 1fr; gap: 12px; align-items: center; }
    #lebas-report .lr-leg div { display: grid; grid-template-columns: 12px 1fr auto 32px; gap: 6px; align-items: center; padding: 3px 0; font-size: 9.5pt; } #lebas-report .lr-leg span { white-space: nowrap; font-size: 9pt; } #lebas-report .lr-leg i { width: 12px; height: 12px; border-radius: 3px; } #lebas-report .lr-leg small { color: #58595B; }
    #lebas-report .lr-ag { display: grid; grid-template-columns: 1fr auto; gap: 1px 8px; margin-bottom: 7px; font-size: 9.5pt; } #lebas-report .lr-ag span { font-weight: 700; }
    #lebas-report .lr-stack { grid-column: 1 / -1; display: flex; gap: 2px; height: 17px; border-radius: 4px; overflow: hidden; } #lebas-report .lr-stack i { display: flex; align-items: center; justify-content: center; font: 800 8.5pt/1 Cairo, Tahoma, sans-serif; color: #fff; min-width: 3px; }
    #lebas-report .lr-duo .lr-bar { grid-template-columns: 118px 1fr 62px; gap: 8px; font-size: 9pt; }
    #lebas-report .lr-foot { margin: 12px 0 0; padding-top: 7px; border-top: 1px dashed #7DC242; font-size: 8.5pt; color: #58595B; }
    #lebas-report svg { display: block; width: 100%; height: auto; break-inside: avoid; }
  }`;
  // الشعار يُحمَّل مرة واحدة خارج التقرير، فلا تُفتح نافذة الطباعة قبله ولا تتعطل إن تأخر
  let logo;
  const loadLogo = () => logo ??= new Promise(r => { const i = new Image(); i.alt = "لباس"; i.onload = () => r(i); i.onerror = () => { logo = null; r(null); }; i.src = "assets/lebas-logo.jpg"; });
  const within = (p, ms) => Promise.race([p, new Promise(r => setTimeout(r, ms))]);
  function host() {
    let h = document.getElementById("lebas-report");
    if (!h) {
      document.head.append(Object.assign(document.createElement("style"), { textContent: CSS }));
      h = Object.assign(document.createElement("div"), { id: "lebas-report" }); document.body.append(h);
    }
    return h;
  }
  async function print({ title, sub, by, meta = [], kpis = [], body = "", internal = true, page }) {
    const h = host(), [img] = await Promise.all([within(loadLogo(), 4000), within(document.fonts?.ready, 3000)]);
    h.innerHTML = page || `<div class="lr-top"><div><h1>${e(title)}</h1>${sub ? `<p>${e(sub)}</p>` : ""}</div></div><div class="lr-line"></div>
      <div class="lr-meta">${[["تاريخ الطباعة", now()], ...(by ? [["طبعه", by]] : []), ...meta].map(([k, v]) => `<span>${e(k)}: <b>${e(v)}</b></span>`).join("")}</div>
      ${kpis.length ? `<div class="lr-kpis">${kpis.map(([k, v, s]) => `<div><span>${e(k)}</span><b>${signed(e(v))}</b>${s ? `<small>${e(s)}</small>` : ""}</div>`).join("")}</div>` : ""}${signed(body)}
      ${internal ? `<div class="lr-internal">للاستخدام الداخلي في الشركة. يحتوي هذا التقرير على بيانات خاصة، فلا يُنشر ولا يُشارك خارجها.</div>` : ""}`;
    if (img) (h.querySelector("[data-logo]") || h.querySelector(".lr-top")).prepend(img);
    const old = document.title; document.title = `لباس - ${title}`; document.body.classList.add("lr-on");
    // تعود الصفحة إلى طباعتها المعتادة عند أول لمسة، لا عند afterprint: الهاتف يطلقه قبل أن يلتقط الصفحة
    const back = () => { document.title = old; document.body.classList.remove("lr-on"); ["pointerdown", "keydown"].forEach(t => removeEventListener(t, back, true)); };
    ["pointerdown", "keydown"].forEach(t => addEventListener(t, back, true));
    window.print();
  }
  const table = (heads, rows, foot) => rows.length ? `<table><thead><tr>${heads.map(x => `<th>${e(x)}</th>`).join("")}</tr></thead><tbody>${rows.map(r => `<tr>${r.map(c => `<td>${c}</td>`).join("")}</tr>`).join("")}</tbody>${foot ? `<tfoot><tr>${foot.map(c => `<td>${c}</td>`).join("")}</tr></tfoot>` : ""}</table>` : `<div class="lr-empty">لا توجد بيانات في هذا القسم.</div>`;
  const bars = rows => { const mx = Math.max(1, ...rows.map(r => r[1])); return rows.map(([k, v, t]) => `<div class="lr-bar"><span>${e(k)}</span><div><i style="width:${v / mx * 100}%"></i></div><b>${e(t ?? v)}</b></div>`).join("") || `<div class="lr-empty">لا توجد بيانات في هذا القسم.</div>`; };
  return { print, table, bars, clear: () => { const h = document.getElementById("lebas-report"); if (h) h.innerHTML = ""; } };
})();
