-- CREVA: host videos on Supabase Storage. Uploads go to a private bucket; an admin
-- reviews them and moves them to the public bucket on approval.
-- Free plan limits: 50 MB per file; at most 3 videos per professional.

alter table public.works add column if not exists video_path text check (char_length(video_path) <= 200);
alter table public.works add column if not exists video_live boolean not null default false;
alter table public.works drop constraint works_check;
alter table public.works add constraint works_one_media
  check (num_nonnulls(image_path, video_url, video_path) = 1);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types) values
  ('videos-pending', 'videos-pending', false, 52428800, array['video/mp4','video/quicktime','video/webm']),
  ('videos',         'videos',         true,  52428800, array['video/mp4','video/quicktime','video/webm'])
on conflict (id) do nothing;

create or replace function public.can_upload_video()
returns boolean language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from public.pros where user_id = auth.uid())
     and (select count(*) from storage.objects
          where bucket_id in ('videos-pending','videos') and name like auth.uid()::text || '/%') < 3
$$;
revoke all on function public.can_upload_video() from public, anon;
grant execute on function public.can_upload_video() to authenticated;

create policy videos_upload on storage.objects for insert to authenticated
  with check (bucket_id = 'videos-pending'
              and (storage.foldername(name))[1] = auth.uid()::text
              and public.can_upload_video());
create policy videos_read_own on storage.objects for select to authenticated
  using (bucket_id in ('videos-pending','videos')
         and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));
create policy videos_delete_own on storage.objects for delete to authenticated
  using (bucket_id in ('videos-pending','videos')
         and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));
create policy videos_admin_move on storage.objects for update to authenticated
  using (bucket_id in ('videos-pending','videos') and public.is_admin())
  with check (bucket_id in ('videos-pending','videos') and public.is_admin());

create or replace function public.works_limit()
returns trigger language plpgsql set search_path to 'public' as $$
begin
  if (select count(*) from public.works where pro_id = new.pro_id) >= 30 then raise exception 'works limit'; end if;
  if new.video_path is not null
     and (select count(*) from public.works where pro_id = new.pro_id and video_path is not null) >= 3 then
    raise exception 'video limit';
  end if;
  return new;
end $$;

create or replace function public.works_scan_guard()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare r text := current_setting('role', true);
        svc boolean := coalesce(r, 'none') in ('none','postgres','service_role','supabase_admin');
begin
  if tg_op = 'INSERT' then
    if not svc then
      new.scan := case when new.image_path is null then 'ok' else 'pending' end;
      new.scan_note := null;
      new.video_live := false;
      if new.image_path is not null and split_part(new.image_path, '/', 1) <> new.user_id::text then
        raise exception 'مسار الصورة غير صالح';
      end if;
      if new.video_path is not null and new.video_path !~ ('^' || new.user_id::text || '/[0-9]+\.(mp4|mov|webm)$') then
        raise exception 'مسار الفيديو غير صالح';
      end if;
    end if;
  elsif not svc then
    new.scan := old.scan; new.scan_note := old.scan_note; new.image_path := old.image_path;
    new.video_path := old.video_path;
    if not public.is_admin() then new.video_live := old.video_live; end if;
  end if;
  if new.approved and new.image_path is not null and new.scan <> 'ok' then
    raise exception 'لا يمكن اعتماد صورة لم تجتز الفحص الآلي';
  end if;
  if new.approved and new.video_path is not null and not new.video_live then
    raise exception 'اعتمد الفيديو من لوحة الإدارة الكاملة';
  end if;
  return new;
end $$;
