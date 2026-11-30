-- migrate_240 — تصدير مطالبات الموردين وفروق الرصيد لنظام HR (قراية بس)
-- ─────────────────────────────────────────────────────────────────────────────
-- قرار المالك 2026-11-30: «حسابات الموردين» (تقفيل المطالبات + الأرصدة) تتنقل لـHR. المطالبات المقفولة لازم
-- تتنقل معاها، وإلا كل فواتير سبتمبر لحد النهارده هتبان «غير مسددة» (eplus مابيسجّلش السداد على الفاتورة).
-- الإضافة على نفس دالة التصدير ومفتاحها الخاص (migrate_234 → 238):
--   • p_what = 'claims'        — المطالبات بالصفحات بالـid (100 في الصفحة)، وكل مطالبة معاها فواتيرها
--                                 [فرع، pth_id] ومرتجعاتها [فرع، نوع، r1، r2، سبب]
--   • p_what = 'vendor_adjust' — فروق الرصيد (31 مورّد)
-- التعديل بيترقّع على نص الدالة الحالية (pg_get_functiondef + إضافة قبل «else raise unknown») عشان مانعيدش
-- كتابة الدالة كلها — والتشغيل التاني مابيعملش حاجة.

do $$
declare
  d text := pg_get_functiondef('public.hr_export(text,text,bigint,integer)'::regprocedure);
  add text := $b$
  elsif p_what = 'claims' then
    select coalesce(jsonb_agg(to_jsonb(c) order by c.id), '[]') into v_rows
      from (select sc.id, sc.branch, sc.ven_name_ar, sc.closed_at, sc.from_date, sc.to_date, sc.invoices_total, sc.returns_total,
                   sc.notarr_total, sc.local_value, sc.disc_pct, sc.disc_value, sc.net_paid, sc.note, sc.closed_by, sc.is_baseline,
                   coalesce(sc.disc_mode, 'local') as disc_mode,
                   (select coalesce(jsonb_agg(jsonb_build_array(ci.branch, ci.pth_id)), '[]')
                      from claim_invoices ci where ci.claim_id = sc.id) as invoices,
                   (select coalesce(jsonb_agg(jsonb_build_array(cr.branch, cr.ret_kind, cr.r1, cr.r2, cr.reason)), '[]')
                      from claim_returns cr where cr.claim_id = sc.id) as returns
              from supplier_claims sc
             where sc.id > coalesce(p_after, 0)
             order by sc.id limit least(v_limit, 100)) c;
  elsif p_what = 'vendor_adjust' then
    select coalesce(jsonb_agg(to_jsonb(a)), '[]') into v_rows
      from (select branch, ven_name_ar, ven_code, adjust, note, updated_at from vendor_balance_adjust) a;$b$;
begin
  if position('p_what = ''claims''' in d) > 0 then
    raise notice 'migrate_240: موجودة قبل كده — مفيش تغيير';
    return;
  end if;
  if d !~ '\s+else\s+raise exception ''unknown: %'', p_what;' then
    raise exception 'migrate_240: نص الدالة اتغيّر — مالقيتش «else raise unknown»';
  end if;
  d := regexp_replace(d, '(\s+else\s+raise exception ''unknown: %'', p_what;)', add || '\1');
  execute d;
end $$;

-- تأكيد: لازم ترجع 'ok'
select case when position('p_what = ''claims''' in pg_get_functiondef('public.hr_export(text,text,bigint,integer)'::regprocedure)) > 0
            then 'ok' else 'missing' end as migrate_240;
