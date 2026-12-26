/* ═══════════════════════════════════════════════════════════════════
   فحص توفر فارما أوفرسيز من متصفح الماستر (قرار المالك 2026-12-03)
   ═══════════════════════════════════════════════════════════════════
   فارما مابتسمحش بالإضافة للسلة من الـAPI، والتوفر الحقيقي بيبان بس من
   موقع الويب. فلكل حساب كروم ببروفايل منفصل (مفتوح على طول ومسجّل دخول
   بإيد المالك مرة) — العامل بيتحكّم فيه عبر DevTools (من غير أي مكتبات):
     1) السلة لازم تكون فاضية (الفحص مابيلمسش طلب شغال).
     2) دفعات 50: رفع ملف «Import Products» ← اللي دخل السلة = متوفر بالكمية
        ← «Reset/Clear Cart».
     3) اللي اترفض: محاولة بكمية 1 (فيه توفر ولا لأ)، واللي قِبِل 1 محاولة
        بنص الكمية — أقصى كمية = أكبر كمية اتقبلت (أقل تقدير).
   الحساب المشترك لأكتر من فرع: الكمية بتتجمع ويتقسم المتاح بالنسبة.

   الإعدادات (اختياري) في avail.local.json جنب الملف:
     { "chrome": "<مسار chrome.exe>", "profilesDir": "<فولدر البروفايلات>",
       "pharma": { "<اسم الحساب>": { "branches": [1], "port": 9301 }, ... } }
   ═══════════════════════════════════════════════════════════════════ */
'use strict';
const fs = require('fs');
const path = require('path');
const { spawn } = require('child_process');
const { PHARMA_PAGE_LIB } = require('./avail_pharma_page');

const QUICK_ORDER = 'https://shop.pharmaemarket.com/pharma/en/EGP/my-account/quick-order';
const BATCH = 50;
/** محاولات الدفعة لما خانة/زرار الرفع مايظهرش (بعد كل فشل: قفل النوافذ + إعادة تحميل الصفحة) */
const BATCH_TRIES = 3;
/** دفعتين ورا بعض اتخطّوا = الموقع واقع — نوقف بدل ما نلف على الباقي */
const MAX_SKIPPED_IN_ROW = 2;
/** صور الشاشة عند الفشل — آخر 10 بس */
const SHOTS_DIR = fs.existsSync('C:\\phalix') ? 'C:\\phalix\\logs\\pharma' : path.join(__dirname, 'logs', 'pharma');
/** أخطاء الواجهة اللي بتتحل بإعادة التحميل (مش دخول ولا سلة) */
const RETRYABLE = /خانة رفع الملف|زرار Upload|زرار Import Products|كروم ماردش|تأكيد Clear Cart|خطأ في صفحة فارما/;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const dbg = (...a) => { if (process.env.AVAIL_DEBUG) console.log('   ·', new Date().toLocaleTimeString('en-GB'), ...a); };

function loadCfg() {
  const f = path.join(__dirname, 'avail.local.json');
  const c = fs.existsSync(f) ? JSON.parse(fs.readFileSync(f, 'utf8')) : {};
  return {
    chrome: c.chrome || 'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
    profilesDir: c.profilesDir || path.join(process.env.LOCALAPPDATA || __dirname, 'PhalixAvail'),
    // المعمورة حساب لوحده، والتلات فروع التانية على حساب واحد (قرار المالك)
    accounts: c.pharma || {
      'المعمورة': { branches: [1], port: 9301 },
      'مشترك': { branches: [2, 10, 11], port: 9302 },
    },
  };
}
const CFG = loadCfg();
const accountOfBranch = (b) => Object.entries(CFG.accounts).find(([, a]) => (a.branches || []).map(Number).includes(Number(b)))?.[0] || null;
const enabled = () => fs.existsSync(CFG.chrome);

// ── كروم بالبروفايل (لو مش شغّال على البورت بيتفتح على صفحة الطلب السريع)
async function devtoolsUp(port) {
  try { return (await fetch(`http://127.0.0.1:${port}/json/version`, { signal: AbortSignal.timeout(3000) })).ok; } catch { return false; }
}
async function ensureChrome(name) {
  const a = CFG.accounts[name];
  if (await devtoolsUp(a.port)) return;
  const dir = path.join(CFG.profilesDir, 'pharma-' + String(a.port));
  fs.mkdirSync(dir, { recursive: true });
  // الشباك بيبقى ورا شبابيك تانية: من غير الفلاجات دي كروم بيبطّأ الصفحة (الرفع بياخد دقايق بدل ثواني)
  spawn(CFG.chrome, [`--remote-debugging-port=${a.port}`, `--user-data-dir=${dir}`, '--no-first-run', '--no-default-browser-check',
    '--disable-background-timer-throttling', '--disable-backgrounding-occluded-windows', '--disable-renderer-backgrounding', QUICK_ORDER],
    { detached: true, stdio: 'ignore' }).unref();
  for (let i = 0; i < 30 && !(await devtoolsUp(a.port)); i++) await sleep(1000);
  if (!(await devtoolsUp(a.port))) throw new Error(`كروم حساب فارما «${name}» مافتحش`);
}

// ── DevTools: صفحة فارما (أو صفحة جديدة) + تشغيل كود جوّاها
async function page(name) {
  const { port } = CFG.accounts[name];
  dbg('ensureChrome', name, port);
  await ensureChrome(name);
  dbg('chrome up');
  const list = await (await fetch(`http://127.0.0.1:${port}/json`)).json();
  let t = list.find((x) => x.type === 'page' && /pharmaemarket/.test(x.url)) || list.find((x) => x.type === 'page');
  if (!t) t = await (await fetch(`http://127.0.0.1:${port}/json/new?${encodeURIComponent(QUICK_ORDER)}`, { method: 'PUT' })).json();
  if (typeof WebSocket === 'undefined') throw new Error('Node قديم (محتاج 22 أو أحدث عشان WebSocket)');
  dbg('target', t.type, t.url);
  const ws = new WebSocket(t.webSocketDebuggerUrl);
  await new Promise((res, rej) => { ws.onopen = res; ws.onerror = () => rej(new Error('تعذّر الاتصال بكروم')); });
  let seq = 0;
  const pending = new Map();
  ws.onmessage = (e) => { const m = JSON.parse(e.data); if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); } };
  // الشباك اتقفل في النص = خطأ واضح بدل ما العامل يفضل مستني
  ws.onclose = () => { for (const [id, res] of pending) { pending.delete(id); res({ result: { exceptionDetails: { exception: { description: 'شباك كروم فارما اتقفل أثناء الفحص' } } } }); } };
  const send = (method, params = {}, ms = 360000) => new Promise((res, rej) => {
    const id = ++seq;
    pending.set(id, res);
    ws.send(JSON.stringify({ id, method, params }));
    setTimeout(() => { if (pending.has(id)) { pending.delete(id); rej(new Error('كروم ماردش: ' + method)); } }, ms);
  });
  const evaluate = async (expr) => {
    const r = await send('Runtime.evaluate', { expression: expr, awaitPromise: true, returnByValue: true });
    if (r.result?.exceptionDetails) throw new Error(r.result.exceptionDetails.exception?.description?.split('\n')[0] || 'خطأ في صفحة فارما');
    return r.result?.result?.value;
  };
  const open = async () => {
    dbg('open');
    // الصفحة «في الواجهة» حتى لو الشباك ورا (احتياطي مع الفلاجات)
    await send('Emulation.setFocusEmulationEnabled', { enabled: true }).catch(() => null);
    await send('Page.navigate', { url: QUICK_ORDER });
    await sleep(6000);
    await evaluate(PHARMA_PAGE_LIB);
    const st = await evaluate('__pharma.state()');
    dbg('state', JSON.stringify(st));
    return st;
  };
  /** صورة الشاشة وقت الفشل (عشان لو فارما غيّرت الموقع نعرف من أول مرة) */
  const screenshot = async (tag) => {
    try {
      const r = await send('Page.captureScreenshot', { format: 'png' }, 20000);
      if (!r.result?.data) return null;
      fs.mkdirSync(SHOTS_DIR, { recursive: true });
      const file = path.join(SHOTS_DIR, `${new Date().toISOString().replace(/[:.]/g, '-')}-${tag}.png`);
      fs.writeFileSync(file, Buffer.from(r.result.data, 'base64'));
      const old = fs.readdirSync(SHOTS_DIR).filter((f) => f.endsWith('.png')).sort();
      for (const f of old.slice(0, Math.max(0, old.length - 10))) fs.unlinkSync(path.join(SHOTS_DIR, f));
      return file;
    } catch { return null; }
  };
  return { evaluate, open, screenshot, close: () => { try { ws.close(); } catch { /* */ } } };
}

/**
 * دفعة بمحاولات: لو خانة/زرار الرفع ماظهرش (الموقع اتأخر أو نافذة فاضلة مفتوحة) ← قفل النوافذ + إعادة تحميل صفحة الطلب
 * السريع + التأكد من الدخول والسلة ← محاولة تانية (لحد BATCH_TRIES). اللي يفضل فاشل بيترمي لـcheckAccount يتخطّى الدفعة.
 */
async function tryBatch(p, rows) {
  if (!rows.length) return new Set();
  let lastErr = null;
  for (let t = 1; t <= BATCH_TRIES; t++) {
    try {
      return await tryBatchOnce(p, rows);
    } catch (e) {
      lastErr = e;
      if (!RETRYABLE.test(e.message || '')) throw e;
      const shot = await p.screenshot(`try${t}`);
      dbg('retry', t, e.message, shot || '');
      if (t === BATCH_TRIES) break;
      await p.evaluate('__pharma.closeDialogs()').catch(() => null);
      const st = await p.open();
      if (!st?.loggedIn) throw Object.assign(new Error('دخول فارما انتهى أثناء الفحص'), { login: true });
      // السلة كانت فاضية قبل الفحص — أي حاجة فيها دلوقتي من المحاولة اللي وقعت
      if (st.entries > 0) await p.evaluate('__pharma.clearCart()');
    }
  }
  throw Object.assign(lastErr, { skip: true });
}

/** دفعة: رفع ← اللي دخل السلة ← تفضية — بيرجّع Set بالأكواد اللي اتقبلت */
async function tryBatchOnce(p, rows) {
  dbg('import', rows.length);
  const r = await p.evaluate(`__pharma.importCsv(${JSON.stringify(rows)})`);
  // القايمة بتترسم بعد ما النافذة تتقفل — نستنى لحد ما اللي اتقبل يظهر قبل القراية والتفضية
  const shown = r?.imported ? await p.evaluate(`__pharma.waitEntries(${Number(r.imported)})`) : 0;
  dbg('imported', JSON.stringify(r), 'shown', shown);
  const ids = await p.evaluate('__pharma.cartIds()');
  await p.evaluate('__pharma.clearCart()');
  const left = await p.evaluate('__pharma.cartIds().length');
  if (left) throw new Error(`سلة فارما مااتفضتش (${left} صنف) — الفحص وقف عشان مايلخبطش`);
  return new Set((ids || []).map((x) => String(Number(x.id))));
}

/** فحص أكواد حساب: كود ← أقصى كمية مقبولة (0 = مش متوفر) */
async function checkAccount(name, items, onProgress) {
  const p = await page(name);
  try {
    const st = await p.open();
    if (!st?.loggedIn) throw Object.assign(new Error(`حساب فارما «${name}» محتاج تسجيل دخول على جهاز الماستر`), { login: true });
    if (st.entries > 0) throw new Error(`سلة فارما «${name}» فيها ${st.entries} صنف — فضّيها الأول (الفحص مابيلمسش طلب شغال)`);
    const max = new Map();
    // الدفعة اللي فضلت فاشلة بعد المحاولات بتتخطّى (أصنافها بتفضل «مااتفحصتش» في HR) والفحص بيكمّل — بدل ما يقع كله
    let skipped = 0;
    let inRow = 0;
    let lastErr = '';
    for (let i = 0; i < items.length; i += BATCH) {
      const part = items.slice(i, i + BATCH);
      try {
        const ok = await tryBatch(p, part.map((x) => ({ code: x.code, qty: x.qty })));
        const rejected = part.filter((x) => !ok.has(x.code));
        const got = new Map();
        for (const x of part) if (ok.has(x.code)) got.set(x.code, x.qty);
        // المرفوض: فيه أي توفر؟ (كمية 1)
        const one = await tryBatch(p, rejected.map((x) => ({ code: x.code, qty: 1 })));
        const some = rejected.filter((x) => one.has(x.code));
        for (const x of rejected) got.set(x.code, one.has(x.code) ? 1 : 0);
        // وفيه نص الكمية؟
        const halfRows = some.filter((x) => x.qty > 2).map((x) => ({ code: x.code, qty: Math.ceil(x.qty / 2) }));
        const half = await tryBatch(p, halfRows);
        for (const r of halfRows) if (half.has(r.code)) got.set(r.code, r.qty);
        for (const [c, q] of got) max.set(c, q);
        inRow = 0;
        if (onProgress) await onProgress(part.map((x) => x.code), max);
      } catch (e) {
        if (!e.skip) throw e;
        skipped += part.length;
        lastErr = e.message;
        // قبل الدفعة اللي بعدها: السلة لازم ترجع فاضية (وإلا القراية الجاية تتلخبط بأصناف المحاولة اللي وقعت)
        await p.evaluate('__pharma.closeDialogs()').catch(() => null);
        const st = await p.open();
        if (!st?.loggedIn) throw Object.assign(new Error('دخول فارما انتهى أثناء الفحص'), { login: true });
        if (st.entries > 0) await p.evaluate('__pharma.clearCart()');
        if (await p.evaluate('__pharma.cartIds().length')) throw new Error('سلة فارما مااتفضتش بعد دفعة فاشلة — الفحص وقف عشان مايلخبطش');
        if (++inRow >= MAX_SKIPPED_IN_ROW) {
          throw new Error(`موقع فارما مابيستجبش (${e.message}) — اتفحص ${max.size} صنف، والباقي هيتفحص لما تضغط تاني`);
        }
      }
    }
    if (skipped) throw new Error(`اتفحص ${max.size} صنف، و${skipped} صنف مااتفحصوش لأن موقع فارما مارد (${lastErr}) — اضغط تاني لفحص الباقي`);
    return max;
  } finally {
    p.close();
  }
}

/** طلب فحص من HR: السطور حسب الحساب ← نتيجة لكل (فرع، صنف) */
async function runPharmaJob(job, hr, log) {
  const lines = Array.isArray(job.lines) ? job.lines : [];
  log(`فارما — طلب فحص #${job.id}: ${lines.length} صنف`);
  const byAcc = new Map();
  for (const l of lines) {
    const k = accountOfBranch(l.branchesId) || `?${l.branchesId}`;
    if (!byAcc.has(k)) byAcc.set(k, []);
    byAcc.get(k).push(l);
  }
  const problems = [];
  let loginProblem = false;
  for (const [name, part] of byAcc) {
    if (name.startsWith('?')) { problems.push(`فرع رقم ${name.slice(1)} مالوش حساب فارما في إعدادات الجهاز`); continue; }
    // الحساب المشترك: نفس الكود لأكتر من فرع = كمية واحدة مجمّعة
    const total = new Map();
    for (const l of part) {
      const c = String(Number(l.supplierCode));
      total.set(c, (total.get(c) || 0) + Math.max(1, Math.ceil(Number(l.qty) || 1)));
    }
    const items = [...total].map(([code, qty]) => ({ code, qty }));
    const toResults = (codes, max) => part.filter((l) => codes.includes(String(Number(l.supplierCode)))).map((l) => {
      const c = String(Number(l.supplierCode));
      const m = max.get(c) ?? 0;
      const share = total.get(c) ? Math.floor((m * Math.ceil(Number(l.qty) || 1)) / total.get(c)) : 0;
      return { branchesId: l.branchesId, itemCode: l.itemCode, available: m > 0 && share > 0, maxQty: m > 0 ? Math.max(share, 0) : 0, reason: m > 0 ? null : 'not_available' };
    });
    try {
      await checkAccount(name, items, async (codes, max) => {
        await hr('result', { id: job.id, results: toResults(codes, max), status: 'running' });
      });
      log(`  ✓ فارما «${name}»: ${items.length} صنف`);
    } catch (e) {
      if (e.login) loginProblem = true;
      problems.push(e.message);
      log(`  ⚠️ فارما «${name}»: ${e.message}`);
    }
  }
  const status = !problems.length ? 'done' : loginProblem ? 'needs_login' : 'failed';
  await hr('result', { id: job.id, results: [], status, message: problems.join(' — ').slice(0, 480) || null });
  log(`  ← ${status}${problems.length ? ': ' + problems.join(' — ') : ''}`);
}

/** فتح كروم لكل حساب عشان المالك يسجّل دخول (مرة واحدة — البروفايل بيفتكر) */
async function openForLogin(log) {
  for (const name of Object.keys(CFG.accounts)) {
    await ensureChrome(name);
    log(`كروم حساب فارما «${name}» مفتوح (بورت ${CFG.accounts[name].port}) — سجّل الدخول فيه بحساب الفرع.`);
  }
}

module.exports = { runPharmaJob, openForLogin, enabled, pharmaAccounts: () => Object.keys(CFG.accounts) };
