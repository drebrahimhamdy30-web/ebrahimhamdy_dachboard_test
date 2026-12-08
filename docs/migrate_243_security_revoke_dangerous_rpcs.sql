/* ════════════════════════════════════════════════════════════════
   أمن: سحب صلاحية التنفيذ عن دالتين خطيرتين من authenticated/anon
   (2026-12-09 — بناءً على تقرير اختبار اختراق للمنظومة)
   ----------------------------------------------------------------
   التقرير أثبت إن أي مستخدم مسجّل دخول (حتى طيار) يقدر ينفّذ:

   1. vault_secret(p_name) — SECURITY DEFINER — بترجّع أسرار vault
      (backup_trigger_token · eplus_sync_key · hr_export_key ·
       driver_app_secret · apk_publish_secret · ibnsina_sync_key ·
       pharma_sync_key · gateway_anon_key · perf_functions_secret).
      تسريب أي واحد منهم = اختراق النظام المرتبط بيه.

   2. restore_table_from_json(p_table, p_rows, p_mode) — SECURITY
      DEFINER — write primitive على أي جدول في public.

   ── ليه REVOKE آمن (مش هيكسر أي شاشة) ───────────────────────────
   • مفيش ولا نداء للدالتين من أي شاشة (فُحص الريبو كله: صفر).
   • اللي بيحتاج الأسرار فعلًا = الـEdge Functions، وهي بتشتغل بـ
     **service_role** — وREVOKE from authenticated **مابيلمسش**
     service_role ولا postgres (الصلاحيتين الباقيتين).
   • الدالتين SECURITY DEFINER، فالمنفّذ الشرعي (service_role) هيفضل
     يشتغل بنفس صلاحيات المالك زي ما هو.

   ⚠️ reset_password_with_code **مش في الملف ده عمدًا** — دي لازم
      تفضل متاحة بلا تسجيل دخول (نسيان كلمة السر للطيارين في
      delivery/auth.html)، وإصلاحها تشديد التحقق مش قفل الوصول.

   يتطبّق على السحابة (rxtjoqulmgkkcohmgzgi) — البرودكشن الوحيد.
   ════════════════════════════════════════════════════════════════ */

revoke execute on function public.vault_secret(text) from authenticated, anon, public;
revoke execute on function public.restore_table_from_json(text, jsonb, text) from authenticated, anon, public;

notify pgrst, 'reload schema';
