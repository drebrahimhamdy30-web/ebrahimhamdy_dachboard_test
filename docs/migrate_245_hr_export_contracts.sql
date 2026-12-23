-- migrate_245 — تصدير التعاقدات لنظام HR (قراية بس)
-- ─────────────────────────────────────────────────────────────────────────────
-- قرار المالك 2026-12-23: التعاقدات (فواتير التعاقد وحالاتها، ربط المرتجعات، الدمج، المطالبات، «لنا فواتير لدى
-- العملاء»، ومديونيات العملاء) تتنقل لـHR كلها عشان قفل فاليكس. الإضافة على نفس دالة التصدير ومفتاحها الخاص
-- (migrate_234 → 240):
--   • contract_invoices  — فواتير التعاقد بالصفحات بالـid
--   • contract_returns   — ربط المرتجعات وحالاتها بالصفحات بالـid
--   • contract_merges    — سجل الدمج بالصفحات بالـid
--   • contract_claims    — المطالبات (جدول claims) — 13 صف
--   • contract_owed      — «لنا فواتير لدى العملاء» اللي لسه «لم تُدفع» بس
--   • customer_credits   — مديونيات العملاء قبل 2026 بس (HR عنده 2026 من بياناته) بالصفحات بالترتيب (p_after = offset)
-- مابتكتبش ولا بتمسح حاجة. التعديل بيترقّع على نص الدالة الحالية (زي migrate_240) والتشغيل التاني مابيعملش حاجة.

do $$
declare
  d text := pg_get_functiondef('public.hr_export(text,text,bigint,integer)'::regprocedure);
  add text := $b$
  elsif p_what = 'contract_invoices' then
    select coalesce(jsonb_agg(to_jsonb(c) order by c.id), '[]') into v_rows
      from (select id, bill_no, bill_date, cust_code, cust_name_ar, total_bill, employee_name, bill_state, branch, bill_type,
                   payment_type, claim_id, claim_date, merged_into, serial_no, reviewed_by, reviewed_at, review_notes, total_bill_net
              from contract_invoices where id > coalesce(p_after, 0) order by id limit least(v_limit, 1000)) c;
  elsif p_what = 'contract_returns' then
    select coalesce(jsonb_agg(to_jsonb(c) order by c.id), '[]') into v_rows
      from (select id, return_bill_no, return_branch, return_day, invoice_id, invoice_bill_no, invoice_prev_state, return_value,
                   matched_by, matched_at, status
              from contract_return_matches where id > coalesce(p_after, 0) order by id limit least(v_limit, 1000)) c;
  elsif p_what = 'contract_merges' then
    select coalesce(jsonb_agg(to_jsonb(c) order by c.id), '[]') into v_rows
      from (select id, parent_id, child_id, branch, added_value, merged_by, merged_at, is_legacy, undone_at, undone_by
              from contract_merge_log where id > coalesce(p_after, 0) order by id limit least(v_limit, 1000)) c;
  elsif p_what = 'contract_claims' then
    select coalesce(jsonb_agg(to_jsonb(c) order by c.id), '[]') into v_rows
      from (select id, claim_date, status, notes, created_by, created_at from claims) c;
  elsif p_what = 'contract_owed' then
    select coalesce(jsonb_agg(to_jsonb(c) order by c.id), '[]') into v_rows
      from (select id, branch, cust_code, customer_code, customer_name, total_amount, notes, created_at
              from contracts where status = 'unpaid') c;
  elsif p_what = 'customer_credits' then
    select coalesce(jsonb_agg(to_jsonb(c)), '[]') into v_rows
      from (select branch, bill_no, line_no, bill_date, cust_code, cust_name, cust_mobile, employee_name, value, returned_value, synced_at
              from customer_credits where bill_date < '2026-01-01'
             order by branch, bill_no, line_no offset coalesce(p_after, 0) limit least(v_limit, 1000)) c;$b$;
begin
  if position('p_what = ''contract_invoices''' in d) > 0 then
    raise notice 'migrate_245: موجودة قبل كده — مفيش تغيير';
    return;
  end if;
  if d !~ '\s+else\s+raise exception ''unknown: %'', p_what;' then
    raise exception 'migrate_245: نص الدالة اتغيّر — مالقيتش «else raise unknown»';
  end if;
  d := regexp_replace(d, '(\s+else\s+raise exception ''unknown: %'', p_what;)', add || '\1');
  execute d;
end $$;

-- تأكيد: لازم ترجع 'ok'
select case when position('p_what = ''customer_credits''' in pg_get_functiondef('public.hr_export(text,text,bigint,integer)'::regprocedure)) > 0
            then 'ok' else 'missing' end as migrate_245;
