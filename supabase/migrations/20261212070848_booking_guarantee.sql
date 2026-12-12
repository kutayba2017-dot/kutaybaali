-- CREVA: two new booking states (completed, refunded = the guarantee), and the pro no
-- longer receives the client's free-text details before the deposit is paid.
-- Existing bookings keep their state.

alter table public.bookings drop constraint bookings_status_check;
alter table public.bookings add constraint bookings_status_check
  check (status in ('pending','paid','completed','refunded','cancelled'));
alter table public.bookings add column if not exists completed_at timestamptz;
alter table public.bookings add column if not exists refunded_at timestamptz;

create or replace function public.booking_paid_at()
returns trigger language plpgsql set search_path to 'public' as $$
begin
  if new.status in ('completed','refunded') and old.status not in ('paid','completed','refunded') then
    raise exception 'يجب تأكيد العربون أولاً';
  end if;
  if new.status = 'paid' and old.status is distinct from 'paid' then
    new.paid_at := case when old.status in ('completed','refunded') then coalesce(old.paid_at, now()) else now() end;
  elsif new.status not in ('paid','completed','refunded') then
    new.paid_at := null;
  end if;
  new.completed_at := case when new.status = 'completed' then coalesce(old.completed_at, now()) end;
  new.refunded_at  := case when new.status = 'refunded'  then coalesce(old.refunded_at, now()) end;
  return new;
end $$;

-- "deposit confirmed" notification only on the first confirmation
drop trigger notify_booking_paid_t on public.bookings;
create trigger notify_booking_paid_t after update of status on public.bookings
  for each row when (old.status not in ('paid','completed','refunded'))
  execute function public.notify_event();

drop function public.my_bookings();
create function public.my_bookings()
returns table(id uuid, role text, project text, gov text, date date, fee integer, deposit integer,
              details text, status text, created_at timestamptz, other_name text, contact text,
              contact_ig text, pro_id uuid, reviewed boolean)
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
    exists (select 1 from public.reviews r where r.booking_id = b.id)
  from public.bookings b
  join public.pros p on p.id = b.pro_id
  left join public.pro_contacts c on c.pro_id = p.id
  where b.client_id = auth.uid() or p.user_id = auth.uid()
  order by b.created_at desc
  limit 100
$$;
revoke all on function public.my_bookings() from public, anon;
grant execute on function public.my_bookings() to authenticated;
