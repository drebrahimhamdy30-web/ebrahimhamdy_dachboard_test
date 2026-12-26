/* ═══════════════════════════════════════════════════════════════════
   فحص توفر فارما أوفرسيز — الكود اللي بيشتغل جوّه صفحة «Order Now» (الطلب السريع)
   ═══════════════════════════════════════════════════════════════════
   عامل الفحص (avail_agent.js) بيحطّه في الصفحة ويستخدمه بالترتيب:
     __pharma.state()          ← مسجّل دخول؟ وعدد أصناف السلة
     __pharma.importCsv(rows)  ← رفع دفعة (كود 18 رقم + كمية) من «Import Products»
     __pharma.cartIds()        ← أكواد اللي دخل السلة فعلًا (اللي مادخلش = مش متوفر بالكمية دي)
     __pharma.clearCart()      ← «Reset» ثم «Clear Cart» (السلة كانت فاضية قبل الفحص)
     __pharma.closeDialogs()   ← قفل أي نافذة فاضلة مفتوحة (قبل إعادة المحاولة)
   ده نفس اللي اتجرّب يدوي 2026-12-03 (رفع 926 صنف لطلبية المعمورة).
   ═══════════════════════════════════════════════════════════════════ */
'use strict';
const PHARMA_PAGE_LIB = String.raw`
window.__pharma = (() => {
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const btn = (re, root = document) => [...root.querySelectorAll('button')].find((b) => re.test((b.innerText || '').trim()));
  // نافذة الاستيراد عند فارما عنصر خاص بيهم (pharma-import-entries-dialog) — مش .modal-content
  const dialogs = () => [...document.querySelectorAll('pharma-import-entries-dialog, .cx-import-entries-dialog, cx-import-entries-dialog, .modal-content, [role=dialog]')];
  const entryInputs = () => [...document.querySelectorAll('main input[aria-label=Quantity]')];
  const idOf = (inp) => {
    let p = inp;
    for (let k = 0; k < 10 && p && !/ID 0{6}/.test(p.innerText || ''); k++) p = p.parentElement;
    const m = (p?.innerText || '').match(/ID 0*(\d+)/);
    return m ? m[1] : null;
  };
  return {
    /** مسجّل دخول = صفحة الطلب السريع فيها زرار الاستيراد (من غير دخول بتتحوّل لصفحة الدخول) */
    async state() {
      for (let i = 0; i < 20; i++) {
        if (/\/login/.test(location.pathname) || document.querySelector('input[type=password]')) return { loggedIn: false, entries: 0, url: location.href };
        if (document.querySelector('button.cx-import-btn')) return { loggedIn: true, entries: entryInputs().length, url: location.href };
        await sleep(500);
      }
      return { loggedIn: false, entries: entryInputs().length, url: location.href };
    },
    cartIds() {
      return entryInputs().map((i) => ({ id: idOf(i), q: Number(i.value) || 0 })).filter((x) => x.id);
    },
    /** رفع دفعة: rows = [{ code: '000…28906', qty }] — بيستنى لحد ما الموقع يخلص المعالجة */
    async importCsv(rows) {
      const imp = document.querySelector('button.cx-import-btn');
      if (!imp) throw new Error('زرار Import Products مش موجود (الصفحة اتغيّرت أو الدخول انتهى)');
      imp.click();
      // الموقع ساعات بيتأخر في فتح النافذة (فحص 26/12 وقع بعد 977 صنف ونجح لما اتعاد) — 20 ثانية بدل 6
      let inp = null;
      for (let i = 0; i < 60 && !inp; i++) {
        await sleep(333);
        inp = document.querySelector('input[type=file]');
      }
      if (!inp) throw new Error('خانة رفع الملف مش موجودة');
      const csv = 'Sku,Quantity\n' + rows.map((r) => String(r.code).padStart(18, '0') + ',' + Math.max(1, Math.floor(r.qty))).join('\n') + '\n';
      const dt = new DataTransfer();
      dt.items.add(new File([csv], 'hr_check.csv', { type: 'text/csv' }));
      inp.files = dt.files;
      inp.dispatchEvent(new Event('change', { bubbles: true }));
      await sleep(800);
      const up = btn(/^Upload$/);
      if (!up) throw new Error('زرار Upload مش موجود');
      up.click();
      const t0 = Date.now();
      let txt = '';
      // خلص = النافذة كتبت النتيجة («has been loaded» / «were not imported» / «imported successfully») ومفيش «being processed»
      const importText = () => dialogs().map((d) => d.innerText).filter((t) => /Import Products|being processed|has been loaded|not imported|imported successfully/.test(t)).join('\n');
      let gone = 0;
      while (Date.now() - t0 < 300000) {
        await sleep(1000);
        txt = importText();
        if (/has been loaded|not imported|imported successfully/.test(txt) && !/being processed/.test(txt)) break;
        // النافذة اختفت خالص 3 ثواني ورا بعض = خلصت واتقفلت لوحدها
        gone = txt ? 0 : gone + 1;
        if (gone >= 3) break;
      }
      // قفل النافذة والتأكد إنها اتقفلت (عشان الدفعة اللي بعدها تفتح نافذة جديدة)
      for (let i = 0; i < 10 && importText(); i++) {
        dialogs().flatMap((d) => [...d.querySelectorAll('button')]).find((b) => /^Close$/.test(b.innerText.trim()))?.click();
        await sleep(700);
      }
      await sleep(800);
      // «X out of Y products have been imported» — X = اللي دخل السلة (القايمة بتترسم بعد النافذة ما تتقفل)
      const m = txt.match(/(\d+) out of (\d+)/);
      const imported = m ? Number(m[1]) : /has been loaded/.test(txt) && !/not imported/.test(txt) ? rows.length : 0;
      return { secs: Math.round((Date.now() - t0) / 1000), imported, summary: m ? m[0] : '' };
    },
    /** استنى لحد ما السلة تعرض n صنف على الأقل وتثبت (أقصى 20 ثانية) */
    async waitEntries(n) {
      let last = -1, same = 0;
      for (let i = 0; i < 40; i++) {
        const c = entryInputs().length;
        if (c >= n && c === last && ++same >= 2) return c;
        if (c !== last) same = 0;
        last = c;
        await sleep(500);
      }
      return entryInputs().length;
    },
    /** قفل أي نافذة مفتوحة (Close / ✕ / Escape) — قبل إعادة محاولة الرفع */
    async closeDialogs() {
      for (let i = 0; i < 6 && dialogs().length; i++) {
        const b = dialogs().flatMap((d) => [...d.querySelectorAll('button')])
          .find((x) => /^(Close|Cancel|×|✕)$/.test((x.innerText || '').trim()) || /close/i.test(x.getAttribute('aria-label') || ''));
        if (b) b.click(); else document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }));
        await sleep(600);
      }
      return dialogs().length;
    },
    async clearCart() {
      if (!entryInputs().length) return 0;
      const reset = btn(/^Reset$/);
      if (!reset) throw new Error('زرار Reset مش موجود');
      reset.click();
      await sleep(1000);
      const ok = dialogs().flatMap((d) => [...d.querySelectorAll('button')]).filter((b) => /^Clear Cart$/.test(b.innerText.trim())).pop();
      if (!ok) throw new Error('تأكيد Clear Cart ماظهرش');
      ok.click();
      for (let i = 0; i < 30; i++) {
        await sleep(700);
        if (!entryInputs().length) return 1;
      }
      throw new Error('السلة مااتفضتش');
    },
  };
})();
true`;

module.exports = { PHARMA_PAGE_LIB };
