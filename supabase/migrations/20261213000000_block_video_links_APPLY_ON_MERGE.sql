-- CREVA: refuse new YouTube / Drive links (they expose the professional's channel
-- or account). APPLY ONLY WHEN THE PULL REQUEST IS MERGED: the old site still offers
-- the link field until then.

create or replace function public.block_video_links()
returns trigger language plpgsql set search_path to 'public' as $$
begin
  if new.video_url is not null and (tg_op = 'INSERT' or new.video_url is distinct from old.video_url) then
    raise exception 'الروابط غير مسموحة، ارفع الفيديو نفسه';
  end if;
  return new;
end $$;

create trigger block_video_links_t before insert or update on public.works
  for each row execute function public.block_video_links();
