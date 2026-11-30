-- migrate_239: قفل الكتابة على الطلبات (task) في فاليكس بعد نقل نظام الطلبات لـHR (قرار المالك 2026-11-30)
--
-- الليه: شاشات الطلبات (إضافة طلب، التحويلات، سجل المشتريات، خدمة العملاء، متابعة النواقص، الإشعارات) والطلبيات
-- (الأدوية، الكوزمو، الحد الأدنى، إدارة المخزون) اتقفلت في الكود، بس أي تبويب مفتوح في فرع من قبل التحديث لسه شايل
-- الجافاسكربت القديم وهيفضل يسجّل طلبات ويرد عليها في task — والطلبات دي ماتوصلش HR. فاليكس مالوش «تحديث إجباري»
-- للجلسات المفتوحة، فالقفل هنا في القاعدة بيمسك أي نسخة قديمة مهما كانت مفتوحة من إمتى (زي migrate_237 للشيفت).
-- اتأكد قبلها (2026-11-30): مفيش دالة في القاعدة بتكتب في task، ووركفلوهات n8n بتاعة task كلها متوقفة — الكتابة كلها
-- من الصفحات. القراية مابتتأثرش (تصدير HR بيقرا بـhr_export).
-- الرجوع: آخر الملف.

create or replace function public.guard_requests_moved_to_hr() returns trigger
language plpgsql as $$
begin
  raise exception 'نظام الطلبات اتنقل لنظام HR (الطلبات والتحويلات وخدمة العملاء والإشعارات). اعمل تحديث للصفحة وكمّل من hr.ebrahimhamdy.com'
    using errcode = 'P0001';
end $$;

drop trigger if exists trg_guard_requests_moved_to_hr on public.task;
create trigger trg_guard_requests_moved_to_hr before insert or update or delete on public.task
  for each row execute function public.guard_requests_moved_to_hr();

-- الرجوع (لو احتجنا):
-- drop trigger trg_guard_requests_moved_to_hr on public.task;
