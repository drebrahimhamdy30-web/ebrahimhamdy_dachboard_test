#!/usr/bin/env node
/* ═══════════════════════════════════════════════════════════════════
   عامل فحص التوفر — جهاز الماستر (قرار المالك 2026-12-03)
   ═══════════════════════════════════════════════════════════════════
   في HR («طلبية الأدوية») أول ضغطة على ابن سينا/فارما = طلب فحص توفر لأصنافه.
   العامل ده بياخد الطلب من HR، يفحص كل فرع **بحسابه** عند ابن سينا
   (نفس نداء البوابة check-items-list-availability — 200 صنف في النداء)،
   ويرجّع لكل (فرع، صنف): متوفر ولا لأ + أقصى كمية. مفيش سلة بتتلمس.

   ⚠️ لازم يشتغل من جهاز على خط مصري (Cloudflare بتاعتهم بتحجب السيرفرات).

   الإعدادات في ibnsina.local.json (مستثنى من git) — جنب العامل، وإلا C:/phalix/tools/ibnsina.local.json
   (نفس ملف مهام ابن سينا على الماستر)، أو المسار في AVAIL_IBNSINA_CONFIG:
     "accounts":      { "<اسم الحساب>": { "user": "<كود الصيدلية>", "pass": "<كلمة السر>" } }
     "availBranches": { "<رقم الفرع في HR>": "<اسم الحساب>" }   ← اختياري (الافتراضي تحت)
     "hrUrl", "hrSyncKey"                                        ← نفس سكربتات ابن سينا
   للتجربة: AVAIL_HR_URL / AVAIL_HR_KEY بيغيّروا عنوان HR والمفتاح.

   فارما أوفرسيز: من كروم الماستر — راجع avail_pharma.js (بروفايل لكل حساب).

   التشغيل:
     node tools/avail_agent.js                ← شغّال على طول (نبضة + طلبات كل 5 ثواني)
     node tools/avail_agent.js --once         ← طلب واحد لو موجود ويخرج (تجربة)
     node tools/avail_agent.js --pharma-login ← يفتح كروم حسابات فارما عشان تسجّل الدخول (مرة)
     node tools/avail_agent.js --no-pharma    ← ابن سينا بس
   ═══════════════════════════════════════════════════════════════════ */

'use strict';
const fs = require('fs');
const path = require('path');
const pharma = require('./avail_pharma');

// ملف ابن سينا: جنب العامل، وإلا ملف مهام ابن سينا على الماستر (C:\phalix\tools) — كلمات السر في مكان واحد
const CFG_FILE = [
  process.env.AVAIL_IBNSINA_CONFIG,
  path.join(__dirname, 'ibnsina.local.json'),
  'C:\\phalix\\tools\\ibnsina.local.json',
].find((f) => f && fs.existsSync(f));
if (!CFG_FILE) {
  console.error('ملف ibnsina.local.json مش موجود (جنب العامل ولا في C:\\phalix\\tools)');
  process.exit(1);
}
const CFG = JSON.parse(fs.readFileSync(CFG_FILE, 'utf8'));
const HR_URL = String(process.env.AVAIL_HR_URL || CFG.hrUrl || '').replace(/\/+$/, '');
const HR_KEY = String(process.env.AVAIL_HR_KEY || CFG.hrSyncKey || '');
const API = 'https://portalgateway.ibnsina-pharma.com/api';
const CHUNK = 200;
const POLL_MS = 5000;
const TOKEN_TTL_MS = 20 * 60 * 1000;
const ONCE = process.argv.includes('--once');
const BROWSER = {
  'Accept': 'application/json, text/plain, */*',
  'Accept-Language': 'ar',
  'Origin': 'https://customerportal.ibnsina-pharma.com',
  'Referer': 'https://customerportal.ibnsina-pharma.com/',
  'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Safari/537.36'
};
// فرع HR ← حساب ابن سينا (الرئيسي = المعمورة). الفرع اللي مالوش حساب بيتربط بحساب فرع تاني من الإعدادات.
const BRANCH_ACCOUNT = Object.assign(
  { '1': 'المعمورة', '2': 'سان ستيفانو', '10': 'سيدى بشر', '11': 'السيوف' },
  CFG.availBranches || {},
  // للتجربة بس: AVAIL_BRANCHES='{"10":"المعمورة"}'
  process.env.AVAIL_BRANCHES ? JSON.parse(process.env.AVAIL_BRANCHES) : {}
);

const sleep = ms => new Promise(r => setTimeout(r, ms));
const stamp = () => new Date().toLocaleTimeString('en-GB', { timeZone: 'Africa/Cairo' });
const log = (...a) => console.log(stamp(), ...a);

if (!HR_URL || !HR_KEY || HR_KEY.startsWith('<')) {
  console.error('hrUrl / hrSyncKey ناقصين في ibnsina.local.json');
  process.exit(1);
}

async function hr(fn, body) {
  const r = await fetch(`${HR_URL}/api/web/integrations/availability/rpc/${fn}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(Object.assign({}, body, { p_key: HR_KEY })),
    signal: AbortSignal.timeout(60000)
  });
  const t = await r.text();
  if (!r.ok) throw new Error(`HR ${fn} → HTTP ${r.status}: ${t.slice(0, 200)}`);
  try { return JSON.parse(t); } catch { return t; }
}

// ── دخول ابن سينا (التوكن بيتخزن 20 دقيقة لكل حساب)
const tokens = new Map();
async function login(name) {
  const acc = (CFG.accounts || {})[name];
  if (!acc || !acc.user || !acc.pass) throw Object.assign(new Error(`حساب ابن سينا «${name}» مش متسجل في ملف الجهاز`), { login: true });
  const c = tokens.get(name);
  if (c && Date.now() - c.at < TOKEN_TTL_MS) return c;
  const r = await fetch(`${API}/Identity/v1.0/portal/Identity/Login`, {
    method: 'POST', headers: { ...BROWSER, 'Content-Type': 'application/json' },
    body: JSON.stringify({ username: acc.user, password: acc.pass })
  });
  const txt = await r.text();
  let j = null; try { j = JSON.parse(txt); } catch { /* HTML = حجب */ }
  if (!j) throw new Error('ابن سينا رجّعت صفحة مش JSON — غالبًا Cloudflare حاجبة الجهاز');
  if (!j?.data?.token) {
    const why = String(j.errorMessage || j.errorList?.[0] || r.status);
    throw Object.assign(new Error(`فشل الدخول لحساب ابن سينا «${name}»: ${/password/i.test(why) ? 'كلمة السر غلط' : why}`), { login: true });
  }
  const t = {
    at: Date.now(), user: acc.user,
    headers: { ...BROWSER, Authorization: 'Bearer ' + j.data.token, 'Content-Type': 'application/json', inputUsername: acc.user, orderType: '1', checkPromotions: 'false' }
  };
  tokens.set(name, t);
  return t;
}

/** فحص قايمة أكواد بحساب: كود ← { available, maxQty } (نفس قاعدة سكربت التوفر الساعي) */
async function checkCodes(name, codes) {
  const out = new Map();
  for (let i = 0; i < codes.length; i += CHUNK) {
    const part = codes.slice(i, i + CHUNK);
    let rows = null;
    for (let a = 0; a < 3 && !rows; a++) {
      const t = await login(name);
      try {
        const r = await fetch(`${API}/OnlineOrderAvailability/v1.0/portal/check-items-list-availability`, {
          method: 'POST', headers: t.headers,
          body: JSON.stringify(part.map(c => ({ itemCode: Number(c), quantity: 1, freeQuantity: 0, customerCode: t.user })))
        });
        if (r.status === 401) tokens.delete(name);
        else if (r.ok) rows = (await r.json())?.data || [];
      } catch { /* نعيد */ }
      if (!rows) await sleep(2000);
    }
    if (!rows) throw new Error(`تعذّر الوصول لابن سينا بحساب «${name}»`);
    for (const x of rows) {
      // «متاح» عندهم مش كفاية: max <= 0 = مش قابل للطلب، إلا لو فيه رصيد فرع تاني (ROT)
      const max = Number(x.max) || 0, rotMax = Number(x.rotMaxQty) || 0;
      const usable = x.rot ? Math.max(max, rotMax) : max;
      out.set(String(Number(x.itemCode)), { available: Number(x.availableTypeId) !== 1 && usable > 0, maxQty: usable });
    }
  }
  return out;
}

async function runJob(job) {
  const lines = Array.isArray(job.lines) ? job.lines : [];
  log(`طلب فحص #${job.id}: ${lines.length} صنف`);
  // السطور حسب الحساب
  const byAcc = new Map();
  for (const l of lines) {
    const name = BRANCH_ACCOUNT[String(l.branchesId)];
    const k = name || `?${l.branchesId}`;
    if (!byAcc.has(k)) byAcc.set(k, []);
    byAcc.get(k).push(l);
  }
  const problems = [];
  let loginProblem = false;
  for (const [name, part] of byAcc) {
    if (name.startsWith('?')) { problems.push(`فرع رقم ${name.slice(1)} مالوش حساب ابن سينا في ملف الجهاز`); continue; }
    try {
      const codes = [...new Set(part.map(l => String(Number(l.supplierCode))))];
      const res = await checkCodes(name, codes);
      const results = part.map(l => {
        const r = res.get(String(Number(l.supplierCode)));
        return {
          branchesId: l.branchesId, itemCode: l.itemCode,
          available: !!r && r.available, maxQty: r ? r.maxQty : 0,
          reason: r ? (r.available ? null : 'not_available') : 'not_found'
        };
      });
      await hr('result', { id: job.id, results, status: 'running' });
      log(`  ✓ ${name}: ${results.length} صنف — متوفر ${results.filter(r => r.available).length}`);
    } catch (e) {
      if (e.login) loginProblem = true;
      problems.push(e.message);
      log(`  ⚠️ ${name}: ${e.message}`);
    }
  }
  const status = !problems.length ? 'done' : loginProblem ? 'needs_login' : 'failed';
  await hr('result', { id: job.id, results: [], status, message: problems.join(' — ').slice(0, 480) || null });
  log(`  ← ${status}${problems.length ? ': ' + problems.join(' — ') : ''}`);
}

(async () => {
  // تسجيل دخول فارما: يفتح كروم لكل حساب والمالك يدخل بإيده (مرة واحدة)
  if (process.argv.includes('--pharma-login')) {
    if (!pharma.enabled()) { console.error('كروم مش موجود — حدّد مساره في avail.local.json ("chrome")'); process.exit(1); }
    await pharma.openForLogin(log);
    return;
  }
  const withPharma = pharma.enabled() && !process.argv.includes('--no-pharma');
  log(`عامل فحص التوفر (ابن سينا${withPharma ? ' + فارما' : ''}) ← ${HR_URL} — الإعدادات: ${CFG_FILE}`);
  const accounts = Object.entries(CFG.accounts || {}).filter(([, v]) => v && v.user && v.pass).map(([k]) => k);
  const host = require('os').hostname();
  for (;;) {
    let worked = false;
    try {
      await hr('ping', { provider: 'ibnsina', info: { accounts, host } });
      const job = await hr('next', { provider: 'ibnsina' });
      if (job && job.id) { await runJob(job); worked = true; }
    } catch (e) {
      log('⚠️ ابن سينا:', e.message);
      if (ONCE) process.exit(1);
    }
    if (withPharma) {
      try {
        await hr('ping', { provider: 'pharma', info: { accounts: pharma.pharmaAccounts(), host } });
        const job = await hr('next', { provider: 'pharma' });
        if (job && job.id) { await pharma.runPharmaJob(job, hr, log); worked = true; }
      } catch (e) {
        log('⚠️ فارما:', e.message);
        if (ONCE) process.exit(1);
      }
    }
    if (ONCE) { if (!worked) log('مفيش طلبات فحص.'); break; }
    await sleep(POLL_MS);
  }
})();
