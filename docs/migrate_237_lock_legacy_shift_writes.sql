-- migrate_237: قفل الكتابة من شاشة «الشيفت الحالي» القديمة بعد نقلها لـHR (2026-11-29)
--
-- الليه: الصفحة اتقفلت في الكود (5c3fe25)، بس أي تبويب مفتوح في فرع من قبل التحديث لسه شايل
-- الجافاسكربت القديم وهيفضل يرفع صور ويعمل «تم» ويطلب صرف على سوبابيز — والبيانات دي ماتوصلش HR.
-- القفل هنا في القاعدة فبيمسك أي نسخة قديمة مهما كانت مفتوحة من إمتى.
-- اتأكد قبلها: مفيش صفحة شغالة في فاليكس بتنادي الدوال دي (grep على الريبو)، والصرف الآلي بيقرا من الطابور بس.
-- الرجوع: drop trigger … + grant execute … to authenticated (آخر الملف).

-- 1) الدوال اللي الشاشة القديمة بتكتب بيها
revoke execute on function public.review_shift_txn(text,bigint,numeric,text,text,text) from authenticated, anon, public;
revoke execute on function public.confirm_card_review(text,bigint,text) from authenticated, anon, public;
revoke execute on function public.set_card_channel(text,bigint,text) from authenticated, anon, public;
revoke execute on function public.enqueue_wallet_disbursement(text,bigint,text,numeric) from authenticated, anon, public;
revoke execute on function public.wallet_review_set(text,bigint,text,bigint,text,text,text) from authenticated, anon, public;

-- 2) حارس على الجداول نفسها (لو في كتابة مباشرة من غير الدوال)
create or replace function public.guard_moved_to_hr() returns trigger
language plpgsql as $$
begin
  -- (متداخلة عمدًا: plpgsql بيقيّم new.kind حتى لو الشرط الأول كاذب → خطأ «no field kind» على الجداول التانية)
  if tg_table_name = 'txn_receipts' then
    if to_jsonb(new)->>'kind' is distinct from 'card' then
      return new;
    end if;
  end if;
  raise exception 'شاشة الشيفت الحالي اتنقلت لنظام HR (إغلاق الشيفت). اعمل تحديث للصفحة وكمّل من hr.ebrahimhamdy.com/sales/shift-close'
    using errcode = 'P0001';
end $$;

drop trigger if exists trg_guard_moved_to_hr on public.shift_txn_reviews;
create trigger trg_guard_moved_to_hr before insert or update on public.shift_txn_reviews
  for each row execute function public.guard_moved_to_hr();

drop trigger if exists trg_guard_moved_to_hr on public.txn_receipts;
create trigger trg_guard_moved_to_hr before insert or update on public.txn_receipts
  for each row execute function public.guard_moved_to_hr();

drop trigger if exists trg_guard_moved_to_hr on public.wallet_disbursement_queue;
create trigger trg_guard_moved_to_hr before insert on public.wallet_disbursement_queue
  for each row execute function public.guard_moved_to_hr();

-- الرجوع (لو احتجنا):
-- drop trigger trg_guard_moved_to_hr on public.shift_txn_reviews;
-- drop trigger trg_guard_moved_to_hr on public.txn_receipts;
-- drop trigger trg_guard_moved_to_hr on public.wallet_disbursement_queue;
-- grant execute on function public.review_shift_txn(text,bigint,numeric,text,text,text) to authenticated; -- وهكذا للباقي
