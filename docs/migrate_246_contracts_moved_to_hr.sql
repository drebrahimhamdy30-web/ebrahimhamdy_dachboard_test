-- ═══════════════════════════════════════════════════════════════════════════
-- migrate_246 — قفل التعاقدات في فاليكس: انتقلت لنظام HR (قرار المالك 2026-12-23)
-- ═══════════════════════════════════════════════════════════════════════════
-- ليه: فواتير التعاقد ومرتجعاتها والمطالبات و«لنا فاتورة» ومديونيات العملاء بقت في HR (hr.ebrahimhamdy.com ← المبيعات
-- ← التعاقدات والتحصيل). البيانات القديمة اتنقلت كلها بسكربت النقل (hr_export — migrate_245). فاليكس يبطّل يكتب عشان
-- مايبقاش فيه مصدرين.
-- ⚠️ يتشغّل بعد النقل الفعلي على البرودكشن (import-legacy-contracts --apply) على طول — مش قبله.
-- الكتابة بس اتقفلت — كل البيانات القديمة فاضلة زي ما هي، والمزامنة الليلية (n8n — postgres) مش متأثرة.
--
-- 1) الشاشات: سحب الإضافة والتعديل والحذف على جداول التعاقد من authenticated (الشاشات كانت بتكتب مباشرة).
-- 2) الدوال اللي بتكتب (SECURITY DEFINER — سحب صلاحيات الجداول مابيوقفهاش): سحب التنفيذ من authenticated.
-- 3) الشاشات الخمسة بيختفوا من القايمة لكل الأدوار، والصفحات نفسها بتحوّل على HR من الكود، وخانة «لنا فاتورة تعاقد»
--    في «طلب جديد» اتشالت.
-- الرجوع تحت.
BEGIN;

REVOKE INSERT, UPDATE, DELETE ON public.contract_invoices, public.contract_return_matches, public.claims, public.contracts FROM authenticated;

REVOKE EXECUTE ON FUNCTION public.merge_contract_invoices(bigint, bigint, text),
                          public.unmerge_contract_invoice(bigint, text),
                          public.match_contract_return(text, text, date, bigint, numeric, text),
                          public.unmatch_contract_return(text, text, date) FROM authenticated, PUBLIC;

UPDATE public.app_pages SET is_active = false
 WHERE key IN ('sales_contracts', 'contracts', 'contracts_stats', 'claims', 'customer_credits');

COMMIT;

-- تأكيد: لازم ترجع 0 صلاحية كتابة و0 دالة و0 شاشة ظاهرة
SELECT (SELECT count(*) FROM information_schema.role_table_grants
         WHERE grantee = 'authenticated' AND table_schema = 'public'
           AND table_name IN ('contract_invoices', 'contract_return_matches', 'claims', 'contracts')
           AND privilege_type IN ('INSERT', 'UPDATE', 'DELETE')) AS write_grants,
       (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
         WHERE n.nspname = 'public' AND p.proname IN ('merge_contract_invoices', 'unmerge_contract_invoice', 'match_contract_return', 'unmatch_contract_return')
           AND has_function_privilege('authenticated', p.oid, 'EXECUTE')) AS callable_fns,
       (SELECT count(*) FROM public.app_pages
         WHERE key IN ('sales_contracts', 'contracts', 'contracts_stats', 'claims', 'customer_credits') AND is_active) AS active_pages;

-- ═══ الرجوع (لو احتجنا نفتح التعاقدات في فاليكس تاني) ═══
-- BEGIN;
-- GRANT INSERT, UPDATE, DELETE ON public.contract_invoices, public.contract_return_matches, public.claims, public.contracts TO authenticated;
-- GRANT EXECUTE ON FUNCTION public.merge_contract_invoices(bigint, bigint, text), public.unmerge_contract_invoice(bigint, text),
--   public.match_contract_return(text, text, date, bigint, numeric, text), public.unmatch_contract_return(text, text, date) TO authenticated;
-- UPDATE public.app_pages SET is_active = true WHERE key IN ('sales_contracts', 'contracts', 'contracts_stats', 'claims', 'customer_credits');
-- COMMIT;
