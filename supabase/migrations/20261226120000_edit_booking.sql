-- CREVA: the client can edit a booking or a price request before the deposit is paid.
-- Additive only: two new functions. Nothing existing changes and no data is touched.
--
-- Bookings: while the booking is still "pending" (deposit not paid) and the professional has not declined.
--   Editable: governorate, date, project details, WhatsApp number, Instagram name.
--   Not editable: professional, package, price, deposit.
--   If the professional had already accepted and the date or governorate changes, the booking goes back to
--   "waiting for the professional", because what they agreed to has changed.
--   A payment link opened in the last hour blocks a date/governorate change (the site cancels the link first).
-- Price requests: only while still "requested" (no price set yet).
--
-- Text is still cleaned by the existing guards (contact details removed, bad words refused) because
-- they run on every update of the table.

create or replace function public.edit_my_booking(
  p_booking uuid, p_gov text, p_date date, p_details text, p_contact text, p_ig text)
returns void language plpgsql security definer set search_path to 'public' as $$
declare
  b public.bookings%rowtype;
  moved boolean;
begin
  if auth.uid() is null then raise exception 'not allowed'; end if;
  if p_date is null or p_date < current_date then raise exception 'التاريخ قديم'; end if;
  if not public.valid_iq_phone(p_contact) then raise exception 'رقم الهاتف غير صحيح'; end if;
  if char_length(trim(coalesce(p_details, ''))) < 10 or char_length(p_details) > 1500 then
    raise exception 'اكتب تفاصيل المشروع';
  end if;
  if char_length(coalesce(p_gov, '')) < 2 or char_length(p_gov) > 60 then raise exception 'المحافظة غير صحيحة'; end if;
  if char_length(coalesce(p_ig, '')) > 60 then raise exception 'اسم المستخدم غير صالح'; end if;

  select * into b from public.bookings where id = p_booking and client_id = auth.uid() for update;
  if not found or b.status <> 'pending' or b.pro_response = 'declined' then raise exception 'not allowed'; end if;

  moved := b.gov is distinct from p_gov or b.date is distinct from p_date;
  if moved and exists (
    select 1 from public.payments p
     where p.booking_id = b.id and p.paid_at is null
       and p.status not in ('Cancelled', 'Rejected', 'Returned', 'Failed')
       and p.created_at > now() - interval '60 minutes') then
    raise exception 'payment link open';
  end if;

  update public.bookings set
    gov = p_gov,
    date = p_date,
    details = trim(p_details),
    client_contact = translate(trim(p_contact), '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789'),
    client_instagram = nullif(trim(coalesce(p_ig, '')), ''),
    pro_response = case when moved and b.pro_response = 'accepted' then 'pending' else b.pro_response end,
    pro_responded_at = case when moved and b.pro_response = 'accepted' then null else b.pro_responded_at end
  where id = b.id;
end $$;

create or replace function public.edit_my_quote(
  p_quote uuid, p_gov text, p_date date, p_details text, p_contact text, p_ig text)
returns void language plpgsql security definer set search_path to 'public' as $$
begin
  if auth.uid() is null then raise exception 'not allowed'; end if;
  if p_date is null or p_date < current_date then raise exception 'التاريخ قديم'; end if;
  if not public.valid_iq_phone(p_contact) then raise exception 'رقم الهاتف غير صحيح'; end if;
  if char_length(trim(coalesce(p_details, ''))) < 10 or char_length(p_details) > 1500 then
    raise exception 'اكتب تفاصيل المشروع';
  end if;
  if char_length(coalesce(p_gov, '')) < 2 or char_length(p_gov) > 60 then raise exception 'المحافظة غير صحيحة'; end if;
  if char_length(coalesce(p_ig, '')) > 60 then raise exception 'اسم المستخدم غير صالح'; end if;

  update public.quotes set
    gov = p_gov,
    date = p_date,
    details = trim(p_details),
    client_contact = translate(trim(p_contact), '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789'),
    client_instagram = nullif(trim(coalesce(p_ig, '')), '')
  where id = p_quote and client_id = auth.uid() and status = 'requested' and booking_id is null;
  if not found then raise exception 'not allowed'; end if;
end $$;

revoke all on function public.edit_my_booking(uuid, text, date, text, text, text) from public, anon;
revoke all on function public.edit_my_quote(uuid, text, date, text, text, text) from public, anon;
grant execute on function public.edit_my_booking(uuid, text, date, text, text, text) to authenticated;
grant execute on function public.edit_my_quote(uuid, text, date, text, text, text) to authenticated;
