-- CREVA: the professional accepts or declines a booking before the client pays the deposit.
-- Applied together with the merge that added the accept / decline buttons.

alter table public.bookings add column pro_response text not null default 'pending'
  check (pro_response in ('pending','accepted','declined'));
alter table public.bookings add column pro_responded_at timestamptz;

-- bookings that already exist keep behaving as before
update public.bookings set pro_response = 'accepted';

create or replace function public.booking_response_guard()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if tg_op = 'INSERT' then
    new.pro_response := 'pending'; new.pro_responded_at := null;
  elsif new.status = 'paid' and old.status is distinct from 'paid' and new.pro_response = 'pending' then
    -- the admin confirmed the deposit, so the professional's agreement was obtained
    new.pro_response := 'accepted'; new.pro_responded_at := now();
  elsif new.status = 'pending' and old.status = 'cancelled' then
    new.pro_response := 'pending'; new.pro_responded_at := null;
  end if;
  return new;
end $$;
create trigger d_booking_response_t before insert or update on public.bookings
  for each row execute function public.booking_response_guard();

-- only the booked professional (or an admin on their behalf) can answer, once, before payment
create or replace function public.respond_booking(p_booking uuid, p_accept boolean)
returns void language plpgsql security definer set search_path to 'public' as $$
begin
  if auth.uid() is null then raise exception 'not allowed'; end if;
  update public.bookings b
     set pro_response = case when p_accept then 'accepted' else 'declined' end,
         pro_responded_at = now(),
         status = case when p_accept then b.status else 'cancelled' end
   where b.id = p_booking and b.status = 'pending' and b.pro_response = 'pending'
     and (public.is_admin() or exists (select 1 from public.pros p where p.id = b.pro_id and p.user_id = auth.uid()));
  if not found then raise exception 'not allowed'; end if;
end $$;
revoke all on function public.respond_booking(uuid, boolean) from public, anon;
grant execute on function public.respond_booking(uuid, boolean) to authenticated;
revoke all on function public.booking_response_guard() from public, anon, authenticated;

drop function public.my_bookings();
create function public.my_bookings()
returns table(id uuid, role text, project text, gov text, date date, fee integer, deposit integer, details text,
  status text, created_at timestamptz, other_name text, contact text, contact_ig text, pro_id uuid, reviewed boolean, pro_response text)
language sql stable security definer set search_path to 'public' as $$
  select b.id,
    case when b.client_id = auth.uid() then 'client' else 'pro' end,
    b.project, b.gov, b.date, b.fee, b.deposit,
    case when b.client_id = auth.uid() or b.status in ('paid','completed') then b.details end,
    b.status, b.created_at,
    case when b.client_id = auth.uid() then p.name else 'الزبون' end,
    case when b.status in ('paid','completed') then (case when b.client_id = auth.uid() then c.whatsapp else b.client_contact end) end,
    case when b.status in ('paid','completed') then (case when b.client_id = auth.uid() then c.instagram else b.client_instagram end) end,
    b.pro_id,
    exists (select 1 from public.reviews r where r.booking_id = b.id),
    b.pro_response
  from public.bookings b
  join public.pros p on p.id = b.pro_id
  left join public.pro_contacts c on c.pro_id = p.id
  where b.client_id = auth.uid() or p.user_id = auth.uid()
  order by b.created_at desc
  limit 100
$$;
revoke all on function public.my_bookings() from public, anon;
grant execute on function public.my_bookings() to authenticated;

create or replace function public.notify_response()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare sec text;
begin
  begin
    if new.pro_response is distinct from old.pro_response and new.pro_response <> 'pending' then
      select value into sec from public.internal_config where key = 'hook_secret';
      perform net.http_post(
        url := 'https://czriikqhgkbsvixoibba.supabase.co/functions/v1/push',
        headers := jsonb_build_object('Content-Type','application/json','x-hook-secret', sec),
        body := jsonb_build_object('event', 'booking_' || new.pro_response, 'data', jsonb_build_object('booking_id', new.id)),
        timeout_milliseconds := 5000);
    end if;
  exception when others then null;
  end;
  return new;
end $$;
create trigger notify_response_t after update of pro_response on public.bookings
  for each row execute function public.notify_response();
revoke all on function public.notify_response() from public, anon, authenticated;
