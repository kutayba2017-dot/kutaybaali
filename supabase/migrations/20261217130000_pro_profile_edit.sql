-- Pro profile editing: bio, avatar and cover (images are reviewed by the admin before they show).
-- Additive only: new nullable columns, two new buckets, one function. Nothing is deleted.

alter table public.pros
  add column if not exists bio text,
  add column if not exists avatar_path text,
  add column if not exists cover_path text,
  add column if not exists avatar_pending text,
  add column if not exists cover_pending text;

do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'pros_bio_len') then
    alter table public.pros add constraint pros_bio_len check (bio is null or char_length(bio) <= 600);
  end if;
end $$;

-- public bucket (approved images) and private bucket (waiting for review)
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values
  ('pro-media', 'pro-media', true, 2097152, '{image/jpeg,image/png,image/webp}'),
  ('pro-media-pending', 'pro-media-pending', false, 2097152, '{image/jpeg,image/png,image/webp}')
on conflict (id) do nothing;

drop policy if exists pm_upload on storage.objects;
create policy pm_upload on storage.objects for insert to authenticated
  with check (
    bucket_id = 'pro-media-pending'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and exists (select 1 from public.pros where user_id = auth.uid())
    and (select count(*) from storage.objects o
         where o.bucket_id = 'pro-media-pending' and o.name like (select auth.uid())::text || '/%') < 6
  );

drop policy if exists pm_read_own on storage.objects;
create policy pm_read_own on storage.objects for select to authenticated
  using (bucket_id in ('pro-media-pending', 'pro-media')
         and ((storage.foldername(name))[1] = (select auth.uid())::text or public.is_admin()));

drop policy if exists pm_delete_own on storage.objects;
create policy pm_delete_own on storage.objects for delete to authenticated
  using (bucket_id in ('pro-media-pending', 'pro-media')
         and ((storage.foldername(name))[1] = (select auth.uid())::text or public.is_admin()));

drop policy if exists pm_admin_move on storage.objects;
create policy pm_admin_move on storage.objects for update to authenticated
  using (bucket_id in ('pro-media-pending', 'pro-media') and public.is_admin())
  with check (bucket_id in ('pro-media-pending', 'pro-media') and public.is_admin());

-- The owner edits her/his own profile only through this function.
-- Text goes through the same word filter and contact masking used everywhere else.
create or replace function public.update_my_pro(
  p_name text, p_category text, p_spec text, p_gov text,
  p_years int, p_price int, p_bio text,
  p_avatar_pending text default null, p_cover_pending text default null
) returns void
language plpgsql security definer set search_path = public, storage as $$
declare uid uuid := auth.uid(); pid uuid;
begin
  if uid is null then raise exception 'سجّل الدخول أولاً'; end if;
  select id into pid from public.pros where user_id = uid;
  if pid is null then raise exception 'لا يوجد ملف محترف لهذا الحساب'; end if;

  p_name := btrim(coalesce(p_name, '')); p_spec := nullif(btrim(coalesce(p_spec, '')), '');
  p_bio := nullif(btrim(coalesce(p_bio, '')), '');
  if char_length(p_name) < 2 or char_length(p_name) > 120 then raise exception 'الاسم من حرفين إلى 120 حرفاً'; end if;
  if char_length(coalesce(p_spec, '')) > 120 then raise exception 'الوصف المختصر طويل'; end if;
  if char_length(coalesce(p_bio, '')) > 600 then raise exception 'النبذة يجب ألا تتجاوز 600 حرف'; end if;
  if p_years < 0 or p_years > 50 or p_price < 0 or p_price > 100000000 then raise exception 'قيمة غير صالحة'; end if;
  if public.has_bad_words(p_name) or public.has_bad_words(p_spec) or public.has_bad_words(p_bio) then
    raise exception 'النص يحتوي على كلمات غير مسموحة';
  end if;

  if p_avatar_pending is not null and (split_part(p_avatar_pending, '/', 1) <> uid::text
     or not exists (select 1 from storage.objects where bucket_id = 'pro-media-pending' and name = p_avatar_pending)) then
    raise exception 'الصورة الشخصية غير صالحة';
  end if;
  if p_cover_pending is not null and (split_part(p_cover_pending, '/', 1) <> uid::text
     or not exists (select 1 from storage.objects where bucket_id = 'pro-media-pending' and name = p_cover_pending)) then
    raise exception 'صورة الغلاف غير صالحة';
  end if;

  update public.pros set
    name = p_name,
    category = p_category,
    spec = public.clean_field(p_spec, 'pros', 'spec'),
    gov = p_gov,
    years = p_years,
    price = p_price,
    bio = public.clean_field(p_bio, 'pros', 'bio'),
    avatar_pending = coalesce(p_avatar_pending, avatar_pending),
    cover_pending = coalesce(p_cover_pending, cover_pending)
  where id = pid;
end $$;

revoke all on function public.update_my_pro(text, text, text, text, int, int, text, text, text) from public, anon;
grant execute on function public.update_my_pro(text, text, text, text, int, int, text, text, text) to authenticated;
