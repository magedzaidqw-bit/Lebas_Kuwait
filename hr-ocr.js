// قراءة الرقم المدني من صورة البطاقة، على جهاز المستخدم وحده. لا تُرسل الصورة ولا الرقم إلى أي جهة، ولا يُحفظ شيء حتى يضغط المستخدم «حفظ».
const OCR = "assets/ocr/";
let ocrWorker = null;
const civilForm = n => /^[23]\d\d(0[1-9]|1[0-2])(0[1-9]|[12]\d|3[01])\d{5}$/.test(n);
const civilSum = n => { const s = [2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2].reduce((a, w, i) => a + w * +n[i], 0); return 11 - s % 11 === +n[11]; };
function civilFind(text) { // السطر الواحد قد يأتي مقطعاً بمسافات
  const C = new Set(); for (const l of String(text).split("\n")) for (const run of l.replace(/(\d)[ .,'-]+(?=\d)/g, "$1").match(/\d{12,}/g) || []) for (let i = 0; i + 12 <= run.length; i++) { const n = run.slice(i, i + 12); if (civilForm(n)) C.add(n); }
  return [...C];
}
async function ocrReady() {
  if (!window.Tesseract) await new Promise((ok, no) => { const s = document.createElement("script"); s.src = OCR + "tesseract.min.js"; s.onload = ok; s.onerror = () => { s.remove(); no(new Error("تعذر تحميل قارئ البطاقات. تحقق من الاتصال ثم أعد المحاولة.")); }; document.head.append(s); });
  const at = f => new URL(OCR + f, location.href).href;
  return ocrWorker ??= Tesseract.createWorker("eng", 1, { workerPath: at("worker.min.js"), corePath: at("tesseract-core-simd-lstm.wasm.js"), langPath: at("").replace(/\/$/, ""), workerBlobURL: false, cacheMethod: "none", errorHandler: () => {} }).catch(e => { ocrWorker = null; console.error(e); throw new Error("تعذر تشغيل قارئ البطاقات على هذا الجهاز. اكتب الرقم من البطاقة."); });
}
async function cardImage(blob) { // ملف PDF الممسوح بالهاتف يحوي صورة JPEG كاملة، فتُؤخذ أكبرها
  const b = new Uint8Array(await blob.arrayBuffer()); if (!(b[0] === 37 && b[1] === 80 && b[2] === 68 && b[3] === 70)) return createImageBitmap(blob);
  const s = new TextDecoder("latin1").decode(b), J = []; for (const m of s.matchAll(/stream\r?\n(?=\xff\xd8\xff)/g)) { const a = m.index + m[0].length, z = s.indexOf("endstream", a); if (z > a) J.push(b.slice(a, z)); }
  J.sort((x, y) => y.length - x.length); for (const j of J) try { return await createImageBitmap(new Blob([j], { type: "image/jpeg" })); } catch { /* التالية */ }
  throw new Error("لا أستطيع القراءة من ملف PDF هذا. اكتب الرقم من البطاقة، أو ارفعها صورة.");
}
async function readCivil(url) {
  const r = await fetch(url); if (!r.ok) throw new Error("تعذر فتح صورة البطاقة. أعد تحميل الصفحة.");
  const im = await cardImage(await r.blob()), w = await ocrReady(), weak = new Set();
  for (const long of [1800, 2600]) for (const turn of long === 1800 ? [0, 90, 270, 180] : [0]) {
    const k = Math.min(3, long / Math.max(im.width, im.height)), W = im.width * k, H = im.height * k, c = document.createElement("canvas"), side = turn % 180 !== 0; c.width = side ? H : W; c.height = side ? W : H;
    const x = c.getContext("2d"); x.filter = "grayscale(1) contrast(1.25)"; x.translate(c.width / 2, c.height / 2); x.rotate(turn * Math.PI / 180); x.drawImage(im, -W / 2, -H / 2, W, H);
    await w.setParameters({ tessedit_pageseg_mode: "11" }); const F = civilFind((await w.recognize(c)).data.text), good = F.filter(civilSum);
    if (good.length === 1) return { n: good[0], sure: true }; if (good.length > 1) return { n: "", sure: false }; F.forEach(n => weak.add(n));
  }
  return { n: weak.size === 1 ? [...weak][0] : "", sure: false };
}
