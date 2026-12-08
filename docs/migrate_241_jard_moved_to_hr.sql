-- ═══════════════════════════════════════════════════════════════════════════
-- migrate_241 — قفل الجرد في فاليكس: الجرد انتقل لنظام HR (قرار المالك 2026-12-08)
-- ═══════════════════════════════════════════════════════════════════════════
-- ليه: الجرد بقى في HR (hr.ebrahimhamdy.com ← إدارة المخزون ← الجرد) بطلبات الجرد والمراجعة والإحصاءات،
-- وتاريخ جرد فاليكس (jard_audit_log) وطلبات الجرد المفتوحة (jard_erp نوع erp) اتنقلوا لـHR.
-- الكتابة بس اتقفلت — كل بيانات الجرد القديمة فاضلة زي ما هي للقراءة.
--
-- الطريقة (سهلة الرجوع): كل دالة كتابة اتنقلت باسم *_before_hr بصلاحياتها، ومكانها دالة بنفس التوقيع
-- بترجّع رسالة «الجرد انتقل لنظام HR». الرجوع = migrate_241_rollback تحت.
BEGIN;

ALTER FUNCTION public.submit_jard_audit(jsonb) RENAME TO submit_jard_audit_before_hr;
ALTER FUNCTION public.insert_jard_erp(jsonb) RENAME TO insert_jard_erp_before_hr;
ALTER FUNCTION public.update_jard_erp(jsonb) RENAME TO update_jard_erp_before_hr;
ALTER FUNCTION public.resolve_jard_audit(bigint, text, boolean) RENAME TO resolve_jard_audit_before_hr;
ALTER FUNCTION public.resolve_jard_audit(bigint, text, boolean, numeric, numeric) RENAME TO resolve_jard_audit_before_hr;

CREATE FUNCTION public.submit_jard_audit(p jsonb) RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
  SELECT jsonb_build_object('success', false, 'error', 'الجرد انتقل لنظام HR — سجّل الجرد من hr.ebrahimhamdy.com ← إدارة المخزون ← الجرد');
$$;
CREATE FUNCTION public.insert_jard_erp(p jsonb) RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
  SELECT jsonb_build_object('success', false, 'error', 'طلب الجرد انتقل لنظام HR — من «إجراءات سريعة ← طلب جرد» في hr.ebrahimhamdy.com');
$$;
CREATE FUNCTION public.update_jard_erp(p jsonb) RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path TO 'public', 'pg_temp' AS $$
  SELECT jsonb_build_object('success', false, 'error', 'الجرد انتقل لنظام HR — سجّل الجرد من hr.ebrahimhamdy.com ← إدارة المخزون ← الجرد');
$$;
CREATE FUNCTION public.resolve_jard_audit(p_id bigint, p_by text, p_resolved boolean DEFAULT true) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  RAISE EXCEPTION 'الجرد انتقل لنظام HR — «اتسوّى» بيتعلّم هناك لوحده من تسويات eplus';
END $$;
CREATE FUNCTION public.resolve_jard_audit(p_id bigint, p_by text, p_resolved boolean DEFAULT true, p_review_qty numeric DEFAULT NULL, p_review_sys_qty numeric DEFAULT NULL) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
BEGIN
  RAISE EXCEPTION 'الجرد انتقل لنظام HR — «اتسوّى» بيتعلّم هناك لوحده من تسويات eplus';
END $$;

-- نفس صلاحيات الأصلية (authenticated + service_role)
REVOKE ALL ON FUNCTION public.submit_jard_audit(jsonb), public.insert_jard_erp(jsonb), public.update_jard_erp(jsonb),
                       public.resolve_jard_audit(bigint, text, boolean), public.resolve_jard_audit(bigint, text, boolean, numeric, numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.submit_jard_audit(jsonb), public.insert_jard_erp(jsonb), public.update_jard_erp(jsonb),
                          public.resolve_jard_audit(bigint, text, boolean), public.resolve_jard_audit(bigint, text, boolean, numeric, numeric)
                       TO authenticated, service_role;

COMMIT;

-- ═══ الرجوع (لو احتجنا نفتح الجرد في فاليكس تاني) ═══
-- BEGIN;
-- DROP FUNCTION public.submit_jard_audit(jsonb);
-- DROP FUNCTION public.insert_jard_erp(jsonb);
-- DROP FUNCTION public.update_jard_erp(jsonb);
-- DROP FUNCTION public.resolve_jard_audit(bigint, text, boolean);
-- DROP FUNCTION public.resolve_jard_audit(bigint, text, boolean, numeric, numeric);
-- ALTER FUNCTION public.submit_jard_audit_before_hr(jsonb) RENAME TO submit_jard_audit;
-- ALTER FUNCTION public.insert_jard_erp_before_hr(jsonb) RENAME TO insert_jard_erp;
-- ALTER FUNCTION public.update_jard_erp_before_hr(jsonb) RENAME TO update_jard_erp;
-- ALTER FUNCTION public.resolve_jard_audit_before_hr(bigint, text, boolean) RENAME TO resolve_jard_audit;
-- ALTER FUNCTION public.resolve_jard_audit_before_hr(bigint, text, boolean, numeric, numeric) RENAME TO resolve_jard_audit;
-- COMMIT;
