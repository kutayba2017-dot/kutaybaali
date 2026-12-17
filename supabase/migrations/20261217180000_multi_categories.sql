-- Several specialties per professional. Additive only: nothing is deleted or renamed.
-- `category` stays the main specialty (so filters, stats and the admin keep working);
-- `extra_categories` holds the additional ones.

alter table public.pros
  add column if not exists extra_categories text[] not null default '{}';

-- Keep the extra list clean on every write: only real categories, no duplicates,
-- never the main one, at most 15.
create or replace function public.pros_extra_cats_guard() returns trigger
language plpgsql set search_path = public as $$
begin
  new.extra_categories := coalesce((
    select array_agg(c order by o) from (
      select distinct on (c) c, o
      from unnest(coalesce(new.extra_categories, '{}')) with ordinality as t(c, o)
      where c <> new.category and exists (select 1 from public.categories k where k.name = c)
      order by c, o
    ) s
  ), '{}');
  if cardinality(new.extra_categories) > 15 then
    new.extra_categories := new.extra_categories[1:15];
  end if;
  return new;
end $$;

drop trigger if exists d_extra_cats_t on public.pros;
create trigger d_extra_cats_t before insert or update of category, extra_categories on public.pros
  for each row execute function public.pros_extra_cats_guard();

-- Profile edit with several specialties. The old update_my_pro stays for pages still open in a browser.
create or replace function public.update_my_pro(
  p_name text, p_category text, p_extra_categories text[], p_spec text, p_gov text,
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
    extra_categories = coalesce(p_extra_categories, '{}'),
    spec = public.clean_field(p_spec, 'pros', 'spec'),
    gov = p_gov,
    years = p_years,
    price = p_price,
    bio = public.clean_field(p_bio, 'pros', 'bio'),
    avatar_pending = coalesce(p_avatar_pending, avatar_pending),
    cover_pending = coalesce(p_cover_pending, cover_pending)
  where id = pid;
end $$;

revoke all on function public.update_my_pro(text, text, text[], text, text, int, int, text, text, text) from public, anon;
grant execute on function public.update_my_pro(text, text, text[], text, text, int, int, text, text, text) to authenticated;
