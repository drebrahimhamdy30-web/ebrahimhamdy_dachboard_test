-- ═══════════════════════════════════════════════════════════════════════════
-- migrate_244 — قفل حسابات الموردين في فاليكس: انتقلت لنظام HR (قرار المالك 2026-12-11) — اتطبّق على السحابة
-- ═══════════════════════════════════════════════════════════════════════════
-- ليه: حسابات الموردين بقت في HR (hr.ebrahimhamdy.com ← المشتريات ← حسابات الموردين): الأرصدة والمراجعة والملاحظات
-- وتقفيل المطالبات. المطالبات القديمة (312) وفروق الأرصدة (31) والملاحظات (156) اتنقلوا. آخر مطالبة اتقفلت هنا
-- 2026-12-10 قبل النقل، ومفيش بعدها. فاليكس يبطّل يكتب عشان مايبقاش فيه مصدرين.
-- الكتابة بس اتقفلت — كل البيانات القديمة فاضلة زي ما هي. hr_export (migrate_240) زي ما هي.
--
-- 1) تقفيل المطالبة وإلغاؤه: الدالتين اتنقلوا باسم *_before_hr بصلاحياتهم، ومكانهم دوال بنفس التوقيع بترمي
--    «حسابات الموردين انتقلت لنظام HR» (الشاشة بتعرض رسالة الخطأ).
-- 2) الملاحظات ومراجعات الحركة: سحب الإضافة والتعديل والحذف من authenticated.
-- 3) الشاشتين بيختفوا من القايمة لكل الأدوار، والصفحتين نفسهم بيحوّلوا على HR من الكود.
-- الرجوع تحت.
BEGIN;

ALTER FUNCTION public.close_supplier_claim(text, text, jsonb, jsonb, numeric, numeric, text, date, date, text, numeric) RENAME TO close_supplier_claim_before_hr;
ALTER FUNCTION public.reopen_supplier_claim(bigint) RENAME TO reopen_supplier_claim_before_hr;

CREATE FUNCTION public.close_supplier_claim(p_branch text, p_vendor text, p_inv jsonb, p_ret jsonb, p_local numeric, p_pct numeric,
                                            p_note text, p_from date, p_to date, p_mode text, p_val numeric)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  RAISE EXCEPTION 'حسابات الموردين انتقلت لنظام HR — قفّل المطالبة من hr.ebrahimhamdy.com ← المشتريات ← حسابات الموردين';
END $$;
CREATE FUNCTION public.reopen_supplier_claim(p_id bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
BEGIN
  RAISE EXCEPTION 'حسابات الموردين انتقلت لنظام HR — المطالبات بقت هناك';
END $$;

-- نفس صلاحيات الأصلية (authenticated)
REVOKE ALL ON FUNCTION public.close_supplier_claim(text, text, jsonb, jsonb, numeric, numeric, text, date, date, text, numeric),
                       public.reopen_supplier_claim(bigint) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.close_supplier_claim(text, text, jsonb, jsonb, numeric, numeric, text, date, date, text, numeric),
                          public.reopen_supplier_claim(bigint) TO authenticated;
-- القديمة (*_before_hr) مابقتش تتنادى من برّه — من غير كده أي مستخدم يقدر يقفّل مطالبة بالنداء المباشر (اتطبّقت كـmigrate_244b)
REVOKE EXECUTE ON FUNCTION public.close_supplier_claim_before_hr(text, text, jsonb, jsonb, numeric, numeric, text, date, date, text, numeric),
                          public.reopen_supplier_claim_before_hr(bigint) FROM authenticated, PUBLIC;

REVOKE INSERT, UPDATE, DELETE ON public.supplier_balance_notes, public.supplier_movement_reviews FROM authenticated;

UPDATE public.app_pages SET is_active = false WHERE key IN ('supplier_balances', 'supplier_claims');

COMMIT;

-- ═══ الرجوع (لو احتجنا نفتح حسابات الموردين في فاليكس تاني) ═══
-- BEGIN;
-- DROP FUNCTION public.close_supplier_claim(text, text, jsonb, jsonb, numeric, numeric, text, date, date, text, numeric);
-- DROP FUNCTION public.reopen_supplier_claim(bigint);
-- ALTER FUNCTION public.close_supplier_claim_before_hr(text, text, jsonb, jsonb, numeric, numeric, text, date, date, text, numeric) RENAME TO close_supplier_claim;
-- ALTER FUNCTION public.reopen_supplier_claim_before_hr(bigint) RENAME TO reopen_supplier_claim;
-- GRANT EXECUTE ON FUNCTION public.close_supplier_claim(text, text, jsonb, jsonb, numeric, numeric, text, date, date, text, numeric), public.reopen_supplier_claim(bigint) TO authenticated;
-- GRANT INSERT, UPDATE, DELETE ON public.supplier_balance_notes, public.supplier_movement_reviews TO authenticated;
-- UPDATE public.app_pages SET is_active = true WHERE key IN ('supplier_balances', 'supplier_claims');
-- COMMIT;
