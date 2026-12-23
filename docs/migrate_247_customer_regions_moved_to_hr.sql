-- ═══════════════════════════════════════════════════════════════════════════
-- migrate_247 — قفل «تعيين مناطق العملاء» في فاليكس: انتقلت لنظام HR (قرار المالك 2026-12-23)
-- ═══════════════════════════════════════════════════════════════════════════
-- ليه: الشاشة بقت في HR (العملاء ← تعيين مناطق العملاء)، والطابور بقى في HR، ومهمة الماستر Phalix_Region_Apply بقت
-- بتقرا من HR (setup_region_hr.ps1) ومهمة المزامنة اتوقفت. فاليكس يبطّل يستقبل تعيينات عشان مايبقاش فيه طابورين.
-- ⚠️ يتشغّل بعد ما طابور فاليكس يخلص (السطر الأول تحت لازم يرجع 0) وقبل/مع تشغيل setup_region_hr.ps1 على الماستر.
-- الكتابة بس اتقفلت — البيانات القديمة (911 تعيين اتكتب) فاضلة زي ما هي.
-- الرجوع تحت.

-- قبل القفل: لازم 0 (مفيش تعيين مستني في فاليكس)
SELECT count(*) AS pending_in_phalix FROM public.customer_region_queue WHERE status = 'pending';

BEGIN;
REVOKE INSERT, UPDATE, DELETE ON public.customer_region_queue, public.customer_address_lookups FROM authenticated;
UPDATE public.app_pages SET is_active = false WHERE key = 'customer_regions';
COMMIT;

-- تأكيد: لازم 0 و 0
SELECT (SELECT count(*) FROM information_schema.role_table_grants
         WHERE grantee = 'authenticated' AND table_schema = 'public'
           AND table_name IN ('customer_region_queue', 'customer_address_lookups') AND privilege_type IN ('INSERT', 'UPDATE', 'DELETE')) AS write_grants,
       (SELECT count(*) FROM public.app_pages WHERE key = 'customer_regions' AND is_active) AS active_pages;

-- ═══ الرجوع ═══
-- GRANT INSERT ON public.customer_region_queue, public.customer_address_lookups TO authenticated;
-- UPDATE public.app_pages SET is_active = true WHERE key = 'customer_regions';
