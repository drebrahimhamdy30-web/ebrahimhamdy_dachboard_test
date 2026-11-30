-- migrate_238 — تصدير الطلبات المفتوحة (شراء / تحويل / إشعار) لنظام HR (قراية بس)
-- ─────────────────────────────────────────────────────────────────────────────
-- قرار المالك 2026-11-30: نظام الطلبات كله يتنقل لـHR مرة واحدة (فورم «طلب جديد» + التحويلات + طلبات الشراء
-- + خدمة العملاء + نواقص العملاء + الإشعارات)، والطلبات المفتوحة تتنقل معاه عشان خدمة العملاء ونواقص العملاء
-- يكمّلوا من غير فجوة. نفس دالة التصدير ومفتاحها الخاص (migrate_234/235/236).
-- الإضافة: p_what = 'requests' (بالصفحات بالـid). الباقي زي النسخة الشغالة على السحابة حرفيًا.
-- بيرجّع الطلبات اللي لسه مفتوحة بس:
--   • أي طلب state = 'pending'
--   • طلب لعميل اترد عليه (ordered / unavailable / transferred) ولسه العميل مااتبلّغش: حالة العميل فاضية
--     أو «حاولنا التواصل» (أقل من 3 محاولات) — خدمة العملاء
--   • أي طلب «غير متوفر يحتاج متابعة» — نواقص العملاء
--   • إشعار لسه مااتعلّمش «تم»
-- (التركيبات مش مطلوبة — قرار المالك — والسكربت في HR بيتخطاها؛ فلترة الأعمار برضه في السكربت)
-- مع كل طلب: فرع الحساب الطالب واسمه من branch_users (نفس get_user_branch_map / get_user_name_map).

create or replace function public.hr_export(p_key text, p_what text, p_after bigint default 0, p_limit integer default 2000)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'public'
as $function$
declare
  v_limit int := greatest(1, least(coalesce(p_limit, 2000), 5000));
  v_rows jsonb;
begin
  if not public.is_hr_export_key(p_key) then
    raise exception 'forbidden' using errcode = '42501';
  end if;

  if p_what = 'stores' then
    select coalesce(jsonb_agg(to_jsonb(s) order by s.id), '[]') into v_rows
      from (select id, name, order_by, active, link_per_branch from stores) s;
  elsif p_what = 'mappings' then
    select coalesce(jsonb_agg(to_jsonb(m)), '[]') into v_rows
      from (select store, name_header, price_header, discount_header, updated_at from store_sheet_mappings) m;
  elsif p_what = 'items' then
    select coalesce(jsonb_agg(to_jsonb(i) order by i.id), '[]') into v_rows
      from (select id, item_name, store, code, discount_perc, price, notes, available, supplier_code, max_qty, updated_at
              from store_item_prices where id > coalesce(p_after, 0) order by id limit v_limit) i;
  elsif p_what = 'ibnsina_tax' then
    select coalesce(jsonb_agg(to_jsonb(t)), '[]') into v_rows
      from (select supplier_code, taxed, item_name, invoices_seen, updated_at from ibnsina_tax) t;
  elsif p_what = 'wallet_sms' then
    select coalesce(jsonb_agg(to_jsonb(w) order by w.id), '[]') into v_rows
      from (select id, branch, to_no, from_no, ammount, type, fees, balance, message, op_ref, "createdAt"
              from wallet_sms
             where id > coalesce(p_after, 0) and "createdAt" >= now() - interval '30 days'
             order by id limit v_limit) w;
  elsif p_what = 'paymob' then
    select coalesce(jsonb_agg(to_jsonb(w) order by w.id), '[]') into v_rows
      from (select id, terminal_id, machine_name, branch, order_id, type, ammount, fees, vat, netammount, "createdAt"
              from wallet
             where id > coalesce(p_after, 0) and "createdAt" >= now() - interval '30 days'
             order by id limit v_limit) w;
  elsif p_what = 'receipts' then
    select coalesce(jsonb_agg(to_jsonb(r) order by r.id), '[]') into v_rows
      from (select id, kind, branch, ref_id, path, mime, bytes, uploaded_by, uploaded_at
              from txn_receipts
             where kind = 'card' and id > coalesce(p_after, 0) and uploaded_at >= now() - interval '30 days'
             order by id limit v_limit) r;
  elsif p_what = 'txn_reviews' then
    select coalesce(jsonb_agg(to_jsonb(r)), '[]') into v_rows
      from (select branch, fh_id, paid, channel, reviewed_by, reviewed_at
              from shift_txn_reviews where reviewed_at >= now() - interval '30 days') r;
  elsif p_what = 'channel_overrides' then
    select coalesce(jsonb_agg(to_jsonb(o)), '[]') into v_rows
      from (select branch, fh_id, channel, by_user, set_at
              from card_channel_overrides where set_at >= now() - interval '30 days') o;
  elsif p_what = 'requests' then
    select coalesce(jsonb_agg(to_jsonb(q) order by q.id), '[]') into v_rows
      from (select t.id, t."user", t.type, t.branch, t.qty, t.state, t.company, t.cust_code, t.cust_name,
                   t.item_code, t.item_name, t.order_type, t.cust_state, t.note, t.created_at, t.updated_at,
                   t.target_branch, t.target_type, t.assigned_to, t.done, t.comment, t.contact_attempts,
                   ub.branch as user_branch, ub.full_name as user_name
              from task t
              left join lateral (
                select bu.branch, bu.full_name from branch_users bu
                 where t."user" is not null and t."user" <> '' and (bu.username = t."user" or bu.mobile = t."user")
                 order by bu.is_active desc, (bu.username = t."user") desc
                 limit 1
              ) ub on true
             where t.id > coalesce(p_after, 0)
               and (t.state = 'pending'
                    or (t.type in ('شراء', 'تحويل') and t.state in ('ordered', 'unavailable', 'transferred')
                        and ((coalesce(t.cust_code, '') <> '' or coalesce(t.cust_name, '') <> '')
                             and (coalesce(t.cust_state, '') = ''
                                  or (t.cust_state = 'حاولنا التواصل مع العميل' and coalesce(t.contact_attempts, 0) < 3))
                             or t.cust_state = 'غير متوفر يحتاج متابعة'))
                    or (t.type = 'إشعار' and coalesce(t.done, '') <> 'تم'))
             order by t.id limit v_limit) q;
  else
    raise exception 'unknown: %', p_what;
  end if;

  return jsonb_build_object('rows', v_rows, 'count', jsonb_array_length(v_rows));
end
$function$;

revoke all on function public.hr_export(text, text, bigint, integer) from public;
grant execute on function public.hr_export(text, text, bigint, integer) to anon, authenticated;
