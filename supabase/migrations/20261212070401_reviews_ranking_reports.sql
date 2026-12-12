-- CREVA: reviews (only the client of a completed booking, one per booking),
-- public ranking numbers, and "report" for both sides.

create table if not exists public.reviews (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null unique references public.bookings(id) on delete cascade,
  pro_id uuid not null references public.pros(id) on delete cascade,
  client_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  rating smallint not null check (rating between 1 and 5),
  comment text check (char_length(comment) <= 500),
  created_at timestamptz not null default now()
);
alter table public.reviews enable row level security;
-- client_id / booking_id stay private: column-level grants only
revoke all on public.reviews from anon, authenticated;
grant select (id, pro_id, rating, comment, created_at) on public.reviews to anon, authenticated;
grant insert (booking_id, pro_id, rating, comment) on public.reviews to authenticated;
grant delete on public.reviews to authenticated;
create policy reviews_read on public.reviews for select to anon, authenticated using (true);
create policy reviews_insert on public.reviews for insert to authenticated
  with check (
    client_id = auth.uid()
    and exists (select 1 from public.bookings b join public.pros p on p.id = b.pro_id
                where b.id = reviews.booking_id and b.client_id = auth.uid()
                  and b.status = 'completed' and b.pro_id = reviews.pro_id
                  and p.user_id is distinct from auth.uid())
  );
create policy reviews_admin_delete on public.reviews for delete to authenticated using (public.is_admin());

create or replace function public.text_guard()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare bad boolean := false; r text := current_setting('role', true);
begin
  -- admins and server-side jobs are exempt; users and anonymous visitors are checked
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
  end if;
  if bad then
    raise exception 'النص يحتوي على ألفاظ غير مسموحة. يرجى تعديل الكتابة';
  end if;
  return new;
end $$;
create trigger a_text_guard_t before insert or update on public.reviews
  for each row execute function public.text_guard();
create trigger c_contact_guard_t before insert or update on public.reviews
  for each row execute function public.contact_guard();

create or replace function public.pro_stats()
returns table(pro_id uuid, completed integer, rating numeric, reviews integer)
language sql stable security definer set search_path to 'public' as $$
  select p.id,
    (select count(*)::int from public.bookings b where b.pro_id = p.id and b.status = 'completed'),
    (select round(avg(r.rating), 1) from public.reviews r where r.pro_id = p.id),
    (select count(*)::int from public.reviews r where r.pro_id = p.id)
  from public.pros p
  where p.approved
$$;
revoke all on function public.pro_stats() from public;
grant execute on function public.pro_stats() to anon, authenticated;

create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references auth.users(id) on delete cascade,
  reporter_role text not null check (reporter_role in ('client','pro')),
  booking_id uuid references public.bookings(id) on delete set null,
  pro_id uuid references public.pros(id) on delete set null,
  reason text not null check (char_length(reason) between 5 and 1000),
  status text not null default 'open' check (status in ('open','done')),
  created_at timestamptz not null default now()
);
alter table public.reports enable row level security;
create policy reports_admin_read on public.reports for select to authenticated using (public.is_admin());
create policy reports_admin_update on public.reports for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy reports_admin_delete on public.reports for delete to authenticated using (public.is_admin());

create or replace function public.file_report(p_booking uuid, p_pro uuid, p_reason text)
returns void language plpgsql security definer set search_path to 'public' as $$
declare uid uuid := auth.uid(); v_pro uuid; v_role text;
begin
  if uid is null then raise exception 'login required'; end if;
  if (select count(*) from public.reports where reporter_id = uid and created_at > now() - interval '1 day') >= 10 then
    raise exception 'too many reports, try later';
  end if;
  if p_booking is not null then
    select b.pro_id, case when b.client_id = uid then 'client' when p.user_id = uid then 'pro' end
      into v_pro, v_role
      from public.bookings b join public.pros p on p.id = b.pro_id where b.id = p_booking;
  else
    select id, 'client' into v_pro, v_role from public.pros where id = p_pro and approved;
  end if;
  if v_role is null then raise exception 'not allowed'; end if;
  insert into public.reports(reporter_id, reporter_role, booking_id, pro_id, reason)
  values (uid, v_role, p_booking, v_pro, btrim(p_reason));
end $$;
revoke all on function public.file_report(uuid, uuid, text) from public, anon;
grant execute on function public.file_report(uuid, uuid, text) to authenticated;
