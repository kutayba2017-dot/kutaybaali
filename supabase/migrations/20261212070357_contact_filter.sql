-- CREVA: hide contact details (Iraqi phone numbers, @handles, links, social app
-- invitations) in every user-written public field, and log each attempt for admins.
-- Additive only: no existing row is changed.

create table if not exists public.contact_attempts (
  id bigint generated always as identity primary key,
  user_id uuid default auth.uid(),
  source text not null,
  field text not null,
  original text not null,
  kinds text not null,
  created_at timestamptz not null default now()
);
alter table public.contact_attempts enable row level security;
create policy contact_attempts_admin_read on public.contact_attempts
  for select to authenticated using (public.is_admin());
create policy contact_attempts_admin_delete on public.contact_attempts
  for delete to authenticated using (public.is_admin());

create or replace function public.mask_contacts(t text, out clean text, out kinds text)
language plpgsql immutable set search_path to 'public' as $$
declare
  m constant text := '•••';
  dg constant text := '[0-9٠-٩۰-۹]';
  sp constant text := '[[:space:]_.*()/|,،·•–—-]*';
  platform constant text := '(?:واتس(?:[[:space:]]*[اآ][بپ]|ئاپ)?|وا?ت[[:space:]]?ساب|[إأا]نست(?:ا(?:[[:space:]]?[غكگج]رام)?|[غكگج]رام)|ت[ي]?لي?[كغگ]رام|سناب(?:[[:space:]]?[شچ]ات)?|ئینستا(?:گرام)?|تێلیگرام|سناپ|whats[[:space:]]?app|wats?app|instagram|(?<![a-z])insta(?![a-z])|telegram|snap[[:space:]]?chat)';
  invite constant text := '(?:راسل(?:ني|وني|ونا)|تابع(?:ني|وني|ونا|نا)|تواصل(?:وا)?[[:space:]]+(?:معي|معنا|وياي|ويانا|عبر|على|عل)|كلمني|دز[[:space:]]?لي|ضيف(?:ني|وني)|حسابي|حسابنا|رقمي|رقمنا|يوزري|معرفي|عالخاص|على الخاص|پەیوەندی|فۆڵۆ|ژمارەم|ژمارەکەم|ئەکاونتم|ئەکاونتەکەم|هەژمارم|حسابم|نامەم|follow[[:space:]]+(?:me|us)|contact[[:space:]]+(?:me|us)|message[[:space:]]+me|text[[:space:]]+me|add[[:space:]]+me|(?<![a-z])dm(?![a-z])|my[[:space:]]+(?:number|account|page|handle))';
  r record;
  s text;
  found text[] := '{}';
begin
  clean := t; kinds := null;
  if t is null or btrim(t) = '' then return; end if;
  s := t;
  for r in select * from (values
      (1, 'email', '[a-z0-9._%+-]+[[:space:]]*[@＠][[:space:]]*[a-z0-9-]+(?:\.[a-z0-9-]+)+'),
      (2, 'link',  '(?:https?://|www\.)[^[:space:]]+'),
      (3, 'link',  '[a-z0-9-]+(?:\.[a-z0-9-]+)*\.(?:com|net|org|iq|me|io|co|link|ly|tv|app|page|site|info|xyz)(?![a-z])(?:/[^[:space:]]*)?'),
      -- Iraqi mobile: +964 7xx…, 00964…, 07xx…, or bare 7xxxxxxxxx; Arabic digits and spacing included
      (4, 'phone', '(?<![0-9٠-٩۰-۹])(?:(?:\+|＋|00|٠٠)?' || sp || '[9٩۹]' || sp || '[6٦۶]' || sp || '[4٤۴]' || sp || '(?:[0٠۰]' || sp || ')?|[0٠۰]' || sp || ')?[7٧۷]' || sp || '[3-9٣-٩۳-۹](?:' || sp || dg || '){8}(?![0-9٠-٩۰-۹])'),
      (5, 'handle', '[@＠][[:space:]]?[a-z0-9._]{2,}'),
      -- "insta: name" or "انستا ali_92"
      (6, 'handle', platform || '[[:space:]]*[:：=][[:space:]]*[a-z0-9._]{3,}'),
      (7, 'handle', platform || '[[:space:]]+(?=[a-z0-9._]*[a-z])(?=[a-z]*[0-9._])[a-z0-9._]{3,}')
    ) as p(o, kind, pat) order by o
  loop
    if s ~* r.pat then
      s := regexp_replace(s, r.pat, m, 'gi');
      found := found || r.kind;
    end if;
  end loop;
  -- A platform name alone is a legitimate service ("Instagram post design").
  -- It is hidden only next to a number/handle or an invitation to get in touch.
  if s ~* platform and (cardinality(found) > 0 or s ~* invite) then
    s := regexp_replace(s, platform || '(?:[[:space:]]+[a-z0-9._]{3,})?', m, 'gi');
    found := found || 'platform'::text;
  end if;
  if cardinality(found) > 0 then
    clean := s;
    select string_agg(distinct k, ',') into kinds from unnest(found) k;
  end if;
end $$;

create or replace function public.clean_field(val text, src text, fld text)
returns text language plpgsql security definer set search_path to 'public' as $$
declare r record;
begin
  if val is null then return null; end if;
  select * into r from public.mask_contacts(val);
  if r.kinds is null then return val; end if;
  insert into public.contact_attempts(user_id, source, field, original, kinds)
  values (auth.uid(), src, fld, left(val, 2000), r.kinds);
  return r.clean;
end $$;

create or replace function public.contact_guard()
returns trigger language plpgsql security definer set search_path to 'public' as $$
declare r text := current_setting('role', true);
begin
  -- admins and server-side jobs are exempt, like text_guard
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
  end if;
  return new;
end $$;

revoke all on function public.mask_contacts(text) from public, anon, authenticated;
revoke all on function public.clean_field(text, text, text) from public, anon, authenticated;
revoke all on function public.contact_guard() from public, anon, authenticated;

create trigger c_contact_guard_t before insert or update on public.pros
  for each row execute function public.contact_guard();
create trigger c_contact_guard_t before insert or update on public.works
  for each row execute function public.contact_guard();
create trigger c_contact_guard_t before insert or update on public.bookings
  for each row execute function public.contact_guard();
