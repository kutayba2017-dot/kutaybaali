-- CREVA: ready-made packages, admin-priced custom requests, job board and events.
-- A client can no longer type their own fee: a booking comes from a package or a quote.
-- APPLY WHEN THE PULL REQUEST IS MERGED (the old site's booking form stops working then).

create or replace function public.valid_iq_phone(t text)
returns boolean language sql immutable set search_path to 'public' as $$
  select regexp_replace(translate(coalesce(t,''), '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789'), '[[:space:]()\-]', '', 'g')
         ~ '^(\+964|00964|964|0)?7[3-9][0-9]{8}$'
$$;

create table public.packages (
  id uuid primary key default gen_random_uuid(),
  pro_id uuid not null references public.pros(id) on delete cascade,
  title text not null check (char_length(title) between 2 and 80),
  includes text not null check (char_length(includes) between 5 and 800),
  price integer not null check (price between 50000 and 2000000000),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.quotes (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  pro_id uuid not null references public.pros(id) on delete cascade,
  gov text not null check (char_length(gov) <= 50),
  date date not null,
  details text not null check (char_length(details) between 10 and 1500),
  client_contact text not null check (char_length(client_contact) <= 30),
  client_instagram text check (client_instagram is null or client_instagram ~ '^[A-Za-z0-9._]{1,30}$'),
  status text not null default 'requested' check (status in ('requested','quoted','accepted','declined')),
  price integer check (price is null or price between 50000 and 2000000000),
  admin_note text check (char_length(admin_note) <= 500),
  booking_id uuid references public.bookings(id) on delete set null,
  created_at timestamptz not null default now(),
  quoted_at timestamptz
);

alter table public.bookings add column package_id uuid references public.packages(id) on delete set null;
alter table public.bookings add column quote_id uuid references public.quotes(id) on delete set null;

create table public.jobs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  company text not null check (char_length(company) between 2 and 80),
  title text not null check (char_length(title) between 5 and 100),
  category text check (char_length(category) <= 60),
  gov text check (char_length(gov) <= 50),
  description text not null check (char_length(description) between 20 and 2000),
  status text not null default 'pending' check (status in ('pending','approved','closed')),
  created_at timestamptz not null default now()
);

create table public.applications (
  id uuid primary key default gen_random_uuid(),
  job_id uuid not null references public.jobs(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  message text not null check (char_length(message) between 10 and 1000),
  contact text not null check (char_length(contact) <= 30),
  status text not null default 'new' check (status in ('new','done')),
  created_at timestamptz not null default now(),
  unique (job_id, user_id)
);

create table public.events (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 3 and 100),
  gov text check (char_length(gov) <= 50),
  place text check (char_length(place) <= 120),
  starts_at date not null,
  description text check (char_length(description) <= 1500),
  created_at timestamptz not null default now()
);

alter table public.packages enable row level security;
alter table public.quotes enable row level security;
alter table public.jobs enable row level security;
alter table public.applications enable row level security;
alter table public.events enable row level security;

-- packages: public sees active ones of approved pros; the pro and admins manage them
create policy packages_read on public.packages for select to anon, authenticated using (
  (active and exists (select 1 from public.pros p where p.id = packages.pro_id and p.approved))
  or exists (select 1 from public.pros p where p.id = packages.pro_id and p.user_id = auth.uid())
  or public.is_admin());
create policy packages_write on public.packages for all to authenticated
  using (public.is_admin() or exists (select 1 from public.pros p where p.id = packages.pro_id and p.user_id = auth.uid()))
  with check (public.is_admin() or exists (select 1 from public.pros p where p.id = packages.pro_id and p.user_id = auth.uid()));

-- quotes: only the client and admins
create policy quotes_read on public.quotes for select to authenticated using (client_id = auth.uid() or public.is_admin());
create policy quotes_insert on public.quotes for insert to authenticated with check (
  client_id = auth.uid() and status = 'requested' and price is null and booking_id is null
  and exists (select 1 from public.pros p where p.id = quotes.pro_id and p.approved));
create policy quotes_admin_update on public.quotes for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy quotes_delete on public.quotes for delete to authenticated using (
  public.is_admin() or (client_id = auth.uid() and status <> 'accepted'));

create policy jobs_read on public.jobs for select to anon, authenticated using (status = 'approved' or user_id = auth.uid() or public.is_admin());
create policy jobs_insert on public.jobs for insert to authenticated with check (user_id = auth.uid() and status = 'pending');
create policy jobs_admin_update on public.jobs for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy jobs_delete on public.jobs for delete to authenticated using (user_id = auth.uid() or public.is_admin());

-- applications go to the CREVA team only: the job poster never sees the applicant's number
create policy applications_read on public.applications for select to authenticated using (user_id = auth.uid() or public.is_admin());
create policy applications_insert on public.applications for insert to authenticated with check (
  user_id = auth.uid() and status = 'new'
  and exists (select 1 from public.jobs j where j.id = applications.job_id and j.status = 'approved' and j.user_id <> auth.uid()));
create policy applications_admin_update on public.applications for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy applications_delete on public.applications for delete to authenticated using (user_id = auth.uid() or public.is_admin());

create policy events_read on public.events for select to anon, authenticated using (true);
create policy events_admin on public.events for all to authenticated using (public.is_admin()) with check (public.is_admin());

create or replace function public.is_end_user()
returns boolean language sql stable set search_path to 'public' as $$
  select coalesce(current_setting('role', true), 'none') not in ('none','postgres','service_role','supabase_admin')
$$;

create or replace function public.packages_limit()
returns trigger language plpgsql set search_path to 'public' as $$
begin
  if (select count(*) from public.packages where pro_id = new.pro_id) >= 6 then raise exception 'packages limit'; end if;
  return new;
end $$;
create trigger packages_limit_t before insert on public.packages for each row execute function public.packages_limit();

create or replace function public.intake_guard()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if tg_table_name = 'quotes' and tg_op = 'UPDATE' then
    if new.status = 'quoted' then
      if new.price is null then raise exception 'السعر مطلوب'; end if;
      if old.status is distinct from 'quoted' or new.price is distinct from old.price then new.quoted_at := now(); end if;
    end if;
    return new;
  end if;
  if not public.is_end_user() or public.is_admin() then return new; end if;
  if tg_table_name = 'quotes' then
    if new.date < current_date then raise exception 'التاريخ قديم'; end if;
    if not public.valid_iq_phone(new.client_contact) then raise exception 'رقم الهاتف غير صحيح'; end if;
    if (select count(*) from public.quotes where client_id = new.client_id and status in ('requested','quoted')) >= 5 then
      raise exception 'too many open requests';
    end if;
    new.admin_note := null; new.quoted_at := null;
  elsif tg_table_name = 'jobs' then
    if (select count(*) from public.jobs where user_id = new.user_id and status = 'pending') >= 5 then
      raise exception 'too many pending jobs';
    end if;
  elsif tg_table_name = 'applications' then
    if not public.valid_iq_phone(new.contact) then raise exception 'رقم الهاتف غير صحيح'; end if;
    if (select count(*) from public.applications where user_id = new.user_id and created_at > now() - interval '1 day') >= 20 then
      raise exception 'too many applications';
    end if;
  end if;
  return new;
end $$;
create trigger b_intake_guard_t before insert or update on public.quotes for each row execute function public.intake_guard();
create trigger b_intake_guard_t before insert on public.jobs for each row execute function public.intake_guard();
create trigger b_intake_guard_t before insert on public.applications for each row execute function public.intake_guard();

-- where a booking's price comes from: a package or an accepted quote, never the client
create or replace function public.booking_source()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare k record; q record; enduser boolean := public.is_end_user() and not public.is_admin();
begin
  if new.package_id is not null then
    select pk.pro_id, pk.price into k from public.packages pk join public.pros p on p.id = pk.pro_id
      where pk.id = new.package_id and pk.active and p.approved;
    if not found then raise exception 'الباقة غير متوفرة'; end if;
    new.pro_id := k.pro_id; new.fee := k.price; new.quote_id := null;
    if enduser then
      if new.date is null or new.date < current_date then raise exception 'اختر تاريخاً صحيحاً'; end if;
      if char_length(btrim(coalesce(new.details,''))) < 10 then raise exception 'اكتب تفاصيل المشروع'; end if;
      if not public.valid_iq_phone(new.client_contact) then raise exception 'رقم الهاتف غير صحيح'; end if;
    end if;
  elsif new.quote_id is not null then
    select * into q from public.quotes where id = new.quote_id and client_id = new.client_id and status = 'quoted' for update;
    if not found then raise exception 'عرض السعر غير متوفر'; end if;
    new.pro_id := q.pro_id; new.fee := q.price; new.gov := q.gov; new.date := q.date;
    new.details := q.details; new.client_contact := q.client_contact; new.client_instagram := q.client_instagram;
  elsif enduser then
    raise exception 'اختر باقة أو اطلب عرض سعر';
  end if;
  return new;
end $$;
create trigger a_booking_source_t before insert on public.bookings for each row execute function public.booking_source();

create or replace function public.booking_quote_accept()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if new.quote_id is not null then
    update public.quotes set status = 'accepted', booking_id = new.id where id = new.quote_id;
  end if;
  return new;
end $$;
create trigger booking_quote_accept_t after insert on public.bookings for each row execute function public.booking_quote_accept();

-- cancelling an unpaid booking lets the client accept the same price offer again
create or replace function public.booking_quote_release()
returns trigger language plpgsql security definer set search_path to 'public' as $$
begin
  if old.quote_id is not null and old.status = 'pending' then
    update public.quotes set status = 'quoted', booking_id = null where id = old.quote_id;
  end if;
  return old;
end $$;
create trigger booking_quote_release_t after delete on public.bookings for each row execute function public.booking_quote_release();
revoke all on function public.booking_quote_release() from public, anon, authenticated;

-- the "not below the professional's starting price" rule only applies to free-form fees
create or replace function public.booking_check()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare pr int;
begin
  if new.package_id is not null or new.quote_id is not null then return new; end if;
  select price into pr from public.pros where id = new.pro_id;
  if coalesce(pr, 0) > 0 and new.fee < pr then raise exception 'fee below listed price'; end if;
  return new;
end $$;

-- the contact filter and the bad-words filter cover the new public text fields
create or replace function public.contact_guard()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare r text := current_setting('role', true);
begin
  if coalesce(r, 'none') in ('none','postgres','service_role','supabase_admin') or public.is_admin() then
    return new;
  end if;
  if tg_table_name = 'pros' then
    new.name     := public.clean_field(new.name, 'pros', 'name');
    new.spec     := public.clean_field(new.spec, 'pros', 'spec');
    new.category := public.clean_field(new.category, 'pros', 'category');
    new.gov      := public.clean_field(new.gov, 'pros', 'gov');
  elsif tg_table_name = 'works' then
    new.title    := public.clean_field(new.title, 'works', 'title');
  elsif tg_table_name = 'bookings' then
    new.project  := public.clean_field(new.project, 'bookings', 'project');
    new.gov      := public.clean_field(new.gov, 'bookings', 'gov');
    new.details  := public.clean_field(new.details, 'bookings', 'details');
  elsif tg_table_name = 'reviews' then
    new.comment  := public.clean_field(new.comment, 'reviews', 'comment');
  elsif tg_table_name = 'packages' then
    new.title    := public.clean_field(new.title, 'packages', 'title');
    new.includes := public.clean_field(new.includes, 'packages', 'includes');
  elsif tg_table_name = 'quotes' then
    new.gov      := public.clean_field(new.gov, 'quotes', 'gov');
    new.details  := public.clean_field(new.details, 'quotes', 'details');
  elsif tg_table_name = 'jobs' then
    new.company     := public.clean_field(new.company, 'jobs', 'company');
    new.title       := public.clean_field(new.title, 'jobs', 'title');
    new.category    := public.clean_field(new.category, 'jobs', 'category');
    new.gov         := public.clean_field(new.gov, 'jobs', 'gov');
    new.description := public.clean_field(new.description, 'jobs', 'description');
  end if;
  return new;
end $$;
create trigger c_contact_guard_t before insert or update on public.packages for each row execute function public.contact_guard();
create trigger c_contact_guard_t before insert or update on public.quotes for each row execute function public.contact_guard();
create trigger c_contact_guard_t before insert or update on public.jobs for each row execute function public.contact_guard();

create or replace function public.text_guard()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare bad boolean := false; r text := current_setting('role', true);
begin
  if coalesce(r, 'none') in ('none','postgres','service_role','supabase_admin') or public.is_admin() then
    return new;
  end if;
  if tg_table_name = 'pros' then
    bad := public.has_bad_words(new.name) or public.has_bad_words(new.spec);
  elsif tg_table_name = 'works' then
    bad := public.has_bad_words(new.title);
  elsif tg_table_name = 'requests' then
    bad := public.has_bad_words(new.details) or public.has_bad_words(new.budget);
  elsif tg_table_name = 'bookings' then
    bad := public.has_bad_words(new.details) or public.has_bad_words(new.project);
  elsif tg_table_name = 'reviews' then
    bad := public.has_bad_words(new.comment);
  elsif tg_table_name = 'packages' then
    bad := public.has_bad_words(new.title) or public.has_bad_words(new.includes);
  elsif tg_table_name = 'quotes' then
    bad := public.has_bad_words(new.details);
  elsif tg_table_name = 'jobs' then
    bad := public.has_bad_words(new.company) or public.has_bad_words(new.title) or public.has_bad_words(new.description);
  elsif tg_table_name = 'applications' then
    bad := public.has_bad_words(new.message);
  end if;
  if bad then
    raise exception 'النص يحتوي على ألفاظ غير مسموحة. يرجى تعديل الكتابة';
  end if;
  return new;
end $$;
create trigger a_text_guard_t before insert or update on public.packages for each row execute function public.text_guard();
create trigger a_text_guard_t before insert or update on public.quotes for each row execute function public.text_guard();
create trigger a_text_guard_t before insert or update on public.jobs for each row execute function public.text_guard();
create trigger a_text_guard_t before insert or update on public.applications for each row execute function public.text_guard();

-- phone notifications for the new events (handled by the "push" edge function)
create or replace function public.notify_more()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare ev text; sec text;
begin
  begin
    if tg_table_name = 'quotes' then
      ev := case when tg_op = 'INSERT' then 'new_quote'
                 when new.status = 'quoted' and old.status is distinct from 'quoted' then 'quoted' end;
    elsif tg_table_name = 'jobs' then ev := 'new_job';
    elsif tg_table_name = 'applications' then ev := 'new_application';
    end if;
    if ev is null then return new; end if;
    select value into sec from public.internal_config where key = 'hook_secret';
    perform net.http_post(
      url := 'https://czriikqhgkbsvixoibba.supabase.co/functions/v1/push',
      headers := jsonb_build_object('Content-Type','application/json','x-hook-secret', sec),
      body := jsonb_build_object('event', ev, 'data', jsonb_build_object('id', new.id)),
      timeout_milliseconds := 5000);
  exception when others then null;
  end;
  return new;
end $$;
create trigger notify_quote_t after insert or update of status on public.quotes for each row execute function public.notify_more();
create trigger notify_job_t after insert on public.jobs for each row execute function public.notify_more();
create trigger notify_application_t after insert on public.applications for each row execute function public.notify_more();

revoke all on function public.intake_guard(), public.booking_source(), public.booking_quote_accept(), public.notify_more()
  from public, anon, authenticated;
