-- ═══════════════════════════════════════════════════════════════════════════
-- migrate_242 — قفل شاشات الجرد في فاليكس خلاص (قرار المالك 2026-12-08) — اتطبّق على السحابة
-- ═══════════════════════════════════════════════════════════════════════════
-- الجرد بقى في HR بالكامل (migrate_241 قفل الكتابة، والتاريخ والطلبات اتنقلوا). هنا الشاشات نفسها:
-- - الجرد وإعدادات الجرد بيختفوا من القايمة لكل الأدوار (والأدمن) — الصفحتين نفسهم بيحوّلوا على HR من الكود.
-- - تبويب «تقارير الجرد» ممنوع لكل الأدوار — وللأدمن مخفي من الكود (الأدمن بيتخطّى صلاحيات التبويبات).
-- الرجوع: is_active = true + حذف صفوف tab_permissions دي.
UPDATE public.app_pages SET is_active = false WHERE key IN ('inventory', 'jard_settings');
INSERT INTO public.tab_permissions (role, page_key, tab_key, allowed, updated_at, updated_by)
SELECT r, 'reports', 'jard', false, now(), 'migrate_242'
  FROM unnest(array['admin','manager','supervisor','accountant','cashier','employee','inventory','pharmacist','reviewer']) r
ON CONFLICT (role, page_key, tab_key) DO UPDATE SET allowed = false, updated_at = now(), updated_by = 'migrate_242';
