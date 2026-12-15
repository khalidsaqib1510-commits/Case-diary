-- Phase 15: profile photo (DP) for every account, and a full public page for lawyers.
-- Run after phase14-community.sql. Safe to run again.
--
-- Photo: every account can put one photo (jpg/png/webp, up to 1 MB). It is stored in the public bucket
-- "avatars" under <user id>/<file>. Anyone can report a bad photo; the team (permission "posts") removes it.
-- Lawyer page: photo, name, bar, city, courts where they practise, fields, bio, a pinned message that always
-- shows at the top, the number only if the lawyer allows it, and won/lost counts.
-- Search: by name, bio, field, bar, city, court, or the lawyer's full phone number.
-- From the page a public user sends a connect request and can attach one of their own cases; the case then
-- shows in the lawyer's "clients who named you" list, where one tap adds it to the lawyer's diary.
-- Web page (on by default; the lawyer can turn it off): a lawyer with "show my page on Google" gets an open web page (photo, name, fields, bio)
-- that Google can find and that shows a preview on Facebook and WhatsApp. The pages are made once a day by
-- GitHub Actions from public_lawyers(), which only returns lawyers who turned this on.

-- 1. Columns ---------------------------------------------------------------------------------------------
alter table public.profiles add column if not exists photo_path text not null default '';
alter table public.profiles add column if not exists pinned text not null default '';
alter table public.profiles add column if not exists courts text[] not null default '{}';
alter table public.profiles add column if not exists web_listed boolean not null default true;
alter table public.follows add column if not exists sent_to uuid references public.profiles(id) on delete set null;
alter table public.lawyer_requests add column if not exists follow_id uuid references public.follows(id) on delete set null;

-- 2. Photo storage -----------------------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', true, 1024 * 1024, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = true, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "own photo upload" on storage.objects;
create policy "own photo upload" on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "own photo read" on storage.objects;
create policy "own photo read" on storage.objects for select to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "own photo delete" on storage.objects;
create policy "own photo delete" on storage.objects for delete to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

create or replace function public.set_my_photo(p_path text) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if coalesce(p_path, '') <> '' and split_part(p_path, '/', 1) <> auth.uid()::text then raise exception 'not allowed'; end if;
  perform set_config('app.guard_off', 'on', true);
  update profiles set photo_path = coalesce(p_path, '') where id = auth.uid();
  perform set_config('app.guard_off', 'off', true);
end $$;

-- 3. Saving the lawyer page --------------------------------------------------------------------------------
drop function if exists public.save_my_profile(text, text[], int, boolean, boolean, text);
create or replace function public.save_my_profile(p_bio text, p_fields text[], p_since int, p_listed boolean,
  p_show_phone boolean, p_city text, p_pinned text default '', p_courts text[] default '{}', p_web boolean default true)
returns void language plpgsql volatile security definer set search_path = public
as $$ begin
  perform set_config('app.guard_off', 'on', true);
  update profiles set bio = left(coalesce(p_bio, ''), 1500),
    fields = coalesce((select array_agg(distinct f) from unnest(p_fields) f where f in
      ('civil','criminal','family','revenue','rent','banking','tax','labour','service','constitutional','corporate','cyber','property','other')), '{}'),
    practice_since = case when p_since between 1950 and extract(year from now())::int then p_since end,
    listed = coalesce(p_listed, true), show_phone = coalesce(p_show_phone, false), city = left(coalesce(p_city, city), 80),
    pinned = left(coalesce(p_pinned, ''), 300), web_listed = coalesce(p_web, false) and coalesce(p_listed, true),
    courts = coalesce((select array_agg(left(trim(c), 80)) from (select distinct c from unnest(p_courts) c where trim(c) <> '' limit 10) x), '{}')
  where id = auth.uid();
  perform set_config('app.guard_off', 'off', true);
end $$;

-- 4. Directory with photo, courts, pinned message and phone search ------------------------------------------
drop function if exists public.directory(text, text, uuid, text);
drop function if exists public.directory(text, text, uuid, text, text);
create or replace function public.directory(p_q text, p_field text, p_bar uuid, p_city text, p_court text default '')
returns table(id uuid, name text, bar text, city text, bio text, fields text[], since int, phone text, won bigint, lost bigint,
  code text, photo text, pinned text, courts text[])
language sql stable security definer set search_path = public
as $$ select p.id, p.name, coalesce(nullif(b.name_ur, ''), p.bar_council, ''), p.city, p.bio, p.fields, p.practice_since,
    case when p.show_phone then p.phone else '' end,
    (select count(*) from lawyer_results r where r.lawyer_id = p.id and r.result = 'won'),
    (select count(*) from lawyer_results r where r.lawyer_id = p.id and r.result = 'lost'),
    p.share_code, p.photo_path, p.pinned, p.courts
  from profiles p left join bars b on b.id = p.bar_id
  where auth.uid() is not null and p.role = 'lawyer' and p.status = 'active' and p.listed
    and (coalesce(p_q, '') = '' or p.name ilike '%' || p_q || '%' or p.bio ilike '%' || p_q || '%'
      or (length(regexp_replace(p_q, '\D', '', 'g')) >= 10 and p.phone = regexp_replace(p_q, '\D', '', 'g')))
    and (coalesce(p_field, '') = '' or p_field = any(p.fields))
    and (p_bar is null or p.bar_id = p_bar)
    and (coalesce(p_city, '') = '' or p.city ilike '%' || p_city || '%' or coalesce(b.district, '') ilike '%' || p_city || '%')
    and (coalesce(p_court, '') = '' or exists(select 1 from unnest(p.courts) c where c ilike '%' || p_court || '%'))
  order by (select count(*) from lawyer_results r where r.lawyer_id = p.id) desc, (p.photo_path <> '') desc, (p.bio <> '') desc, p.name
  limit 100 $$;

-- 5. Connect request with a case attached -------------------------------------------------------------------
drop function if exists public.connect_lawyer(text);
create or replace function public.connect_lawyer(p_code text, p_follow uuid default null) returns text
language plpgsql volatile security definer set search_path = public
as $$ declare l profiles; begin
  if public.my_role() <> 'client' then raise exception 'only public accounts connect this way'; end if;
  select * into l from profiles where share_code = upper(trim(p_code)) and role = 'lawyer' and status = 'active';
  if l.id is null then raise exception 'code not found'; end if;
  if p_follow is not null and not exists(select 1 from follows where id = p_follow and client_id = auth.uid()) then
    raise exception 'not your case';
  end if;
  insert into lawyer_requests (client_id, lawyer_id, follow_id) values (auth.uid(), l.id, p_follow)
  on conflict (client_id, lawyer_id) do update set status = 'pending', decided_at = null, created_at = now(),
    follow_id = coalesce(excluded.follow_id, lawyer_requests.follow_id)
    where lawyer_requests.status = 'rejected' or excluded.follow_id is not null;
  if p_follow is not null then
    update follows set sent_to = l.id, lawyer_name = case when coalesce(lawyer_name, '') = '' then l.name else lawyer_name end
    where id = p_follow and client_id = auth.uid();
  end if;
  return l.name;
end $$;

-- the lawyer's list of clients who named them now also holds cases sent from the lawyer page
create or replace function public.clients_waiting_for_me() returns table(follow_id uuid, client_name text, client_phone text,
  court_type text, court_name text, case_no text, case_year text, title text, created_at timestamptz)
language sql stable security definer set search_path = public
as $$ select f.id, p.name, p.phone, f.court_type, f.court_name, f.case_no, f.case_year, f.title, f.created_at
  from follows f join profiles p on p.id = f.client_id join profiles me on me.id = auth.uid()
  where me.role = 'lawyer'
    and (f.sent_to = me.id or (f.lawyer_phone <> '' and regexp_replace(f.lawyer_phone, '\D', '', 'g') = me.phone))
    and not exists(select 1 from cases c where c.lawyer_id = me.id and c.court_type = f.court_type
      and lower(replace(c.case_no, ' ', '')) = lower(replace(f.case_no, ' ', '')) and c.case_year = f.case_year)
  order by f.created_at desc $$;

create or replace function public.adopt_follow(p_follow uuid) returns uuid
language plpgsql volatile security definer set search_path = public
as $$ declare f follows; cl profiles; me profiles; nid uuid; begin
  select * into me from profiles where id = auth.uid();
  if not public.is_approved_lawyer() then raise exception 'only lawyers'; end if;
  select * into f from follows where id = p_follow
    and (sent_to = me.id or regexp_replace(lawyer_phone, '\D', '', 'g') = me.phone);
  if f.id is null then raise exception 'not found'; end if;
  select * into cl from profiles where id = f.client_id;
  insert into cases (lawyer_id, title, case_no, case_year, court_type, district, court_name, client_name, client_phone,
    client_cnic, next_date, stage, history, allowed_cnics, court_id)
  values (me.id, coalesce(nullif(f.title, ''), cl.name), f.case_no, f.case_year, f.court_type, f.district, f.court_name,
    cl.name, cl.phone, cl.cnic, f.next_date, f.stage, f.history, array[cl.cnic], f.court_id)
  returning id into nid;
  update lawyer_requests set status = 'accepted', decided_at = now()
  where client_id = f.client_id and lawyer_id = me.id and status = 'pending';
  return nid;
end $$;

-- 6. Reporting a photo --------------------------------------------------------------------------------------
create or replace function public.report_content(p_kind text, p_id uuid, p_reason text) returns void
language plpgsql volatile security definer set search_path = public
as $$ declare u uuid; b text; begin
  if p_kind = 'post' then select author, title || E'\n' || body into u, b from posts where id = p_id;
  elsif p_kind = 'comment' then select author, body into u, b from post_comments where id = p_id;
  elsif p_kind = 'photo' then select id, photo_path into u, b from profiles where id = p_id and photo_path <> '';
  else raise exception 'wrong kind'; end if;
  if u is null then raise exception 'not found'; end if;
  insert into message_reports (user_id, message_id, body, reason, kind) values (u, p_id, left(b, 4000), left(coalesce(p_reason, ''), 500), p_kind);
end $$;

create or replace function public.hide_content(p_kind text, p_id uuid, p_hidden boolean) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.has_perm('posts') then raise exception 'not allowed'; end if;
  if p_kind = 'post' then update posts set hidden = p_hidden where id = p_id;
  elsif p_kind = 'photo' then
    if p_hidden then
      perform set_config('app.guard_off', 'on', true);
      update profiles set photo_path = '' where id = p_id;
      perform set_config('app.guard_off', 'off', true);
    end if;
  else update post_comments set hidden = p_hidden where id = p_id; end if;
end $$;

create or replace function public.open_message_reports() returns table(id uuid, user_id uuid, name text, phone text,
  reporter text, body text, reason text, created_at timestamptz, kind text, message_id uuid)
language sql stable security definer set search_path = public
as $$ select r.id, r.user_id, u.name, u.phone, rp.name, r.body, r.reason, r.created_at, r.kind, r.message_id
  from message_reports r join profiles u on u.id = r.user_id join profiles rp on rp.id = r.reported_by
  where r.status = 'open' and (public.has_perm('bars') or (r.kind in ('post', 'comment', 'photo') and public.has_perm('posts')))
  order by r.created_at $$;

-- 7. A QR or directory code no longer reveals a hidden number --------------------------------------------------
create or replace function public.lawyer_by_code(p_code text) returns table(id uuid, name text, phone text, bar text, mine boolean)
language sql stable security definer set search_path = public
as $$ select p.id, p.name, case when p.show_phone or p.id = auth.uid() then p.phone else '' end,
    coalesce(b.name_ur, p.bar_council, ''), p.id = auth.uid()
  from profiles p left join bars b on b.id = p.bar_id
  where auth.uid() is not null and p.role = 'lawyer' and p.status = 'active' and p.share_code = upper(trim(p_code)) $$;

-- 8. Open web pages: only lawyers who turned on "show my page on Google" --------------------------------------
create or replace function public.public_lawyers() returns table(id uuid, code text, name text, bar text, city text,
  fields text[], since int, bio text, pinned text, courts text[], photo text, phone text, won bigint, lost bigint)
language sql stable security definer set search_path = public
as $$ select p.id, p.share_code, p.name, coalesce(nullif(b.name_ur, ''), p.bar_council, ''), p.city, p.fields, p.practice_since,
    p.bio, p.pinned, p.courts, p.photo_path, case when p.show_phone then p.phone else '' end,
    (select count(*) from lawyer_results r where r.lawyer_id = p.id and r.result = 'won'),
    (select count(*) from lawyer_results r where r.lawyer_id = p.id and r.result = 'lost')
  from profiles p left join bars b on b.id = p.bar_id
  where p.role = 'lawyer' and p.status = 'active' and p.listed and p.web_listed
  order by p.city, p.name limit 5000 $$;
revoke execute on function public.public_lawyers() from public;
grant execute on function public.public_lawyers() to anon, authenticated;

-- 9. Photo of the other person in messages and requests -------------------------------------------------------
create or replace function public.photos_of(p_ids uuid[]) returns table(id uuid, photo text)
language sql stable security definer set search_path = public
as $$ select id, photo_path from profiles where id = any(p_ids) and photo_path <> '' and auth.uid() is not null $$;

grant execute on function public.set_my_photo(text), public.save_my_profile(text, text[], int, boolean, boolean, text, text, text[], boolean),
  public.directory(text, text, uuid, text, text), public.connect_lawyer(text, uuid),
  public.clients_waiting_for_me(), public.adopt_follow(uuid), public.report_content(text, uuid, text),
  public.hide_content(text, uuid, boolean), public.open_message_reports(), public.photos_of(uuid[]), public.lawyer_by_code(text) to authenticated;
