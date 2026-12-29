-- CREVA ops monitor ("المراقب"): a background worker that follows the admin queue.
-- Only additive: two tables, two helper functions, one scheduled job. Nothing existing changes.

-- 1) settings of the monitor (admins only)
create table if not exists public.ops_config (
  key text primary key,
  value text not null default '',
  updated_at timestamptz not null default now()
);
alter table public.ops_config enable row level security;
drop policy if exists ops_config_admin on public.ops_config;
create policy ops_config_admin on public.ops_config for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

insert into public.ops_config(key, value) values
  ('ops_mode', 'suggest'),            -- off | suggest | auto (starts in suggest-only)
  ('since', now()::text),             -- only pros registered after this are auto-reviewed
  ('auto_approve_pros', 'on'),
  ('approve_daily_cap', '10'),
  ('auto_verify_pros', 'on'),
  ('verify_min_completed', '3'),
  ('verify_min_reviews', '2'),
  ('verify_min_rating', '4'),
  ('verify_min_days', '14'),
  ('pro_remind_hours', '6'),
  ('pro_escalate_hours', '24'),
  ('booking_expire_hours', '72'),
  ('pay_remind_hours', '48'),
  ('pay_escalate_hours', '72'),
  ('quote_alert_hours', '12'),
  ('digest_hour', '5'),               -- UTC hour (05 = 08:00 Baghdad)
  ('ai', 'on'),                       -- uses ANTHROPIC_API_KEY when it exists
  ('ai_daily_cap', '60'),
  ('cap_signups_day', '50'),          -- capacity alerts: signups in 24 h
  ('cap_pros_backlog', '15'),         -- pros waiting for a decision
  ('cap_db_mb', '350')                -- database size (free plan limit is 500 MB)
on conflict (key) do nothing;

-- 2) what the monitor did or noticed
create table if not exists public.ops_log (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  kind text not null,
  level text not null default 'info',          -- info | action | alert
  title text not null,
  detail text,
  target_type text,                            -- pro | booking | quote | report | payment | system
  target_id text,
  dedupe text unique,                          -- the same finding is never logged twice
  undo text,                                   -- e.g. unapprove:<id>, unverify:<id>, reopen:<id>
  apply text,                                  -- suggestion the admin can apply with one tap
  status text not null default 'done'          -- done | open | handled | undone
);
create index if not exists ops_log_at_idx on public.ops_log (at desc);
create index if not exists ops_log_open_idx on public.ops_log (status, level);
alter table public.ops_log enable row level security;
drop policy if exists ops_log_read on public.ops_log;
create policy ops_log_read on public.ops_log for select to authenticated using (public.is_admin());
drop policy if exists ops_log_update on public.ops_log;
create policy ops_log_update on public.ops_log for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- 3) helper functions for the background worker only (service role)
create or replace function public.ops_snapshot()
returns jsonb language sql security definer set search_path to 'public', 'auth' as $$
  select jsonb_build_object(
    'signups_1h',  (select count(*) from auth.users where created_at > now() - interval '1 hour'),
    'signups_24h', (select count(*) from auth.users where created_at > now() - interval '24 hours'),
    'users',       (select count(*) from auth.users),
    'pros',        (select count(*) from public.pros),
    'pros_pending',(select count(*) from public.pros where not approved),
    'new_pros_24h',(select count(*) from public.pros where created_at > now() - interval '24 hours'),
    'works_pending',(select count(*) from public.works where not approved),
    'bookings_24h',(select count(*) from public.bookings where created_at > now() - interval '24 hours'),
    'bookings_pending',(select count(*) from public.bookings where status = 'pending'),
    'paid_24h',    (select count(*) from public.bookings where paid_at > now() - interval '24 hours'),
    'deposit_24h', (select coalesce(sum(deposit), 0) from public.bookings where paid_at > now() - interval '24 hours'),
    'quotes_requested',(select count(*) from public.quotes where status = 'requested'),
    'reports_open',(select count(*) from public.reports where status = 'open'),
    'payments_review',(select count(*) from public.payments where needs_review),
    'attempts_24h',(select count(*) from public.contact_attempts where created_at > now() - interval '24 hours'),
    'db_mb',       (select round(pg_database_size(current_database()) / 1048576.0))
  );
$$;

create or replace function public.ops_email_confirmed(p_user uuid)
returns boolean language sql security definer set search_path to 'public', 'auth' as $$
  select coalesce((select email_confirmed_at is not null from auth.users where id = p_user), false);
$$;

revoke all on function public.ops_snapshot() from public, anon, authenticated;
revoke all on function public.ops_email_confirmed(uuid) from public, anon, authenticated;
grant execute on function public.ops_snapshot() to service_role;
grant execute on function public.ops_email_confirmed(uuid) to service_role;

-- 4) schedule: every 15 minutes (the function returns at once when ops_mode = off)
do $$
begin
  if exists (select 1 from cron.job where jobname = 'ops-tick') then
    perform cron.unschedule('ops-tick');
  end if;
  perform cron.schedule('ops-tick', '*/15 * * * *', $cron$
    select net.http_post(
      url := 'https://czriikqhgkbsvixoibba.supabase.co/functions/v1/ops',
      headers := jsonb_build_object('Content-Type','application/json','x-hook-secret',(select value from public.internal_config where key = 'hook_secret')),
      body := jsonb_build_object('action', 'tick'),
      timeout_milliseconds := 50000)
  $cron$);
end $$;
