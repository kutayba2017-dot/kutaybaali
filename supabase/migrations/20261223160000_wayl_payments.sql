-- CREVA: electronic payment of the booking deposit through Wayl (thewayl.com).
-- Only the "wayl" edge function (service role) writes here. Additive: nothing existing changes.

create table public.payments (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid references public.bookings(id) on delete set null,
  user_id uuid not null,
  reference_id text not null unique,
  env text not null check (env in ('test','live')),
  amount integer not null check (amount >= 1000),
  webhook_secret text not null,
  url text,
  status text not null default 'Created',
  needs_review boolean not null default false,
  created_at timestamptz not null default now(),
  paid_at timestamptz
);
create index payments_booking_idx on public.payments(booking_id);

alter table public.payments enable row level security;
revoke all on public.payments from anon, authenticated;
-- admins see payments (never the webhook secret), e.g. money received for a cancelled booking
grant select (id, booking_id, reference_id, env, amount, status, needs_review, created_at, paid_at)
  on public.payments to authenticated;
create policy pay_admin_read on public.payments for select to authenticated using (public.is_admin());

-- off = button hidden | test = admins only, sandbox money | live = all customers
insert into public.settings(key, value) values ('wayl_mode', 'off') on conflict (key) do nothing;
