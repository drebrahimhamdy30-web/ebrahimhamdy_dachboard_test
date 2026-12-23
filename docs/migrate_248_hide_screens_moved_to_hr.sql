-- ═══════════════════════════════════════════════════════════════════════════
-- migrate_248 — إخفاء 8 شاشات من فاليكس ليها بديل في HR (قرار المالك 2026-12-23 — عدا «تتبع التحويلات»)
-- ═══════════════════════════════════════════════════════════════════════════
-- إغلاق الشيفت ← إغلاق الشيفت · معاملات المحافظ / مبيعات الماكينات / استيراد جدول الماكينات ← معاملات المحافظ والماكينات
-- متابعة البنك ← أرصدة نقاط البيع والخزن · حساب فرع السيوف ← حساب فرع · الفواتير المحذوفة ← فواتير البيع · العملاء ← العملاء
-- الشاشات بتختفي من القايمة لكل الأدوار، والصفحات نفسها بتحوّل على شاشتها في HR (من الكود). البيانات والمزامنات زي ما هي
-- (بتتقفل مع القفل النهائي). الرجوع تحت.
BEGIN;
UPDATE public.app_pages SET is_active = false
 WHERE key IN ('shift_close', 'sms', 'wallet', 'machine_import', 'bank_monitor', 'seyouf_finance', 'deleted_bills', 'customers');
COMMIT;

-- تأكيد: لازم 0
SELECT count(*) AS still_active FROM public.app_pages
 WHERE key IN ('shift_close', 'sms', 'wallet', 'machine_import', 'bank_monitor', 'seyouf_finance', 'deleted_bills', 'customers') AND is_active;

-- ═══ الرجوع ═══
-- UPDATE public.app_pages SET is_active = true
--  WHERE key IN ('shift_close', 'sms', 'wallet', 'machine_import', 'bank_monitor', 'seyouf_finance', 'deleted_bills', 'customers');
