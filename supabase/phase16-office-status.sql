-- Phase 16: lawyer's office (address + up to 3 photos), contact details on every profile, and a short
-- status that disappears by itself after 24 hours. Run after phase15b-web-default.sql. Safe to run again.
--
-- Office: shown on the lawyer's page in the app and on the open web page.
-- Public accounts: photo, address and phone on their own card. The address and phone show only if the
-- person allows it, and the card is seen only by lawyers they are connected with (never by the public).
-- Status: up to 5 a day, 500 letters, gone after 24 hours. A lawyer's status shows on their page to
-- everyone signed in; a public account's status only to their connected lawyers. Anyone can report one.

-- 1. Columns ---------------------------------------------------------------------------------------------
alter table public.profiles add column if not exists office_address text not null default '';
alter table public.profiles add column if not exists office_photos text[] not null default '{}';
alter table public.profiles add column if not exists address text not null default '';
alter table public.profiles add column if not exists show_address boolean not null default false;

create or replace function public.save_office(p_address text, p_photos text[]) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if public.my_role() <> 'lawyer' then raise exception 'only lawyers'; end if;
  if exists(select 1 from unnest(coalesce(p_photos, '{}')) x where split_part(x, '/', 1) <> auth.uid()::text) then
    raise exception 'not allowed';
  end if;
  perform set_config('app.guard_off', 'on', true);
  update profiles set office_address = left(coalesce(p_address, ''), 300),
    office_photos = coalesce((p_photos)[1:3], '{}') where id = auth.uid();
  perform set_config('app.guard_off', 'off', true);
end $$;

create or replace function public.save_my_contact(p_address text, p_show_address boolean, p_show_phone boolean) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  perform set_config('app.guard_off', 'on', true);
  update profiles set address = left(coalesce(p_address, ''), 300), show_address = coalesce(p_show_address, false),
    show_phone = coalesce(p_show_phone, false) where id = auth.uid();
  perform set_config('app.guard_off', 'off', true);
end $$;

-- may the signed-in user see this person's card and status?
create or replace function public.can_see_person(p_id uuid) returns boolean
language sql stable security definer set search_path = public
as $$ select auth.uid() is not null and (
    p_id = auth.uid()
    or exists(select 1 from profiles p where p.id = p_id and p.role = 'lawyer' and p.status = 'active')
    or public.has_perm('public')
    or exists(select 1 from lawyer_requests r where r.client_id = p_id and r.lawyer_id = auth.uid() and r.status in ('pending', 'accepted'))
    or exists(select 1 from lawyer_requests r where r.lawyer_id = p_id and r.client_id = auth.uid() and r.status = 'accepted')
    or exists(select 1 from cases c join profiles p on p.id = p_id where c.lawyer_id = auth.uid() and p.cnic = any(c.allowed_cnics))
    or exists(select 1 from cases c where c.lawyer_id = p_id and public.my_cnic() = any(c.allowed_cnics))) $$;

-- a public person's card, for their connected lawyers
create or replace function public.person_card(p_id uuid) returns table(id uuid, name text, role text, city text, photo text,
  address text, phone text)
language sql stable security definer set search_path = public
as $$ select p.id, p.name, p.role, p.city, p.photo_path,
    case when p.show_address or p.id = auth.uid() then p.address else '' end,
    case when p.show_phone or p.id = auth.uid() then p.phone else '' end
  from profiles p where p.id = p_id and public.can_see_person(p_id) $$;

-- 2. Status that lasts 24 hours ------------------------------------------------------------------------
create table if not exists public.statuses (
  id uuid primary key default gen_random_uuid(),
  author uuid not null references public.profiles(id) on delete cascade default auth.uid(),
  body text not null check (length(trim(body)) between 1 and 500),
  created_at timestamptz not null default now()
);
create index if not exists statuses_author on public.statuses(author, created_at desc);
alter table public.statuses enable row level security;
revoke all on public.statuses from authenticated;
drop policy if exists "add own status" on public.statuses;
drop policy if exists "delete own status" on public.statuses;

create or replace function public.add_status(p_body text) returns uuid
language plpgsql volatile security definer set search_path = public
as $$ declare nid uuid; begin
  if auth.uid() is null then raise exception 'not allowed'; end if;
  if (select count(*) from statuses where author = auth.uid() and created_at > now() - interval '24 hours') >= 5 then
    raise exception 'daily limit';
  end if;
  insert into statuses (author, body) values (auth.uid(), left(trim(p_body), 500)) returning id into nid;
  return nid;
end $$;

create or replace function public.delete_status(p_id uuid) returns void
language sql volatile security definer set search_path = public
as $$ delete from statuses where id = p_id and author = auth.uid() $$;

create or replace function public.statuses_of(p_user uuid) returns table(id uuid, body text, created_at timestamptz)
language sql stable security definer set search_path = public
as $$ select s.id, s.body, s.created_at from statuses s
  where s.author = p_user and s.created_at > now() - interval '24 hours' and public.can_see_person(p_user)
  order by s.created_at desc $$;

-- remove old statuses every hour
do $do$ begin
  perform cron.unschedule('case-diary-clean-statuses');
exception when others then null; end $do$;
do $do$ begin
  perform cron.schedule('case-diary-clean-statuses', '17 * * * *',
    $job$ delete from public.statuses where created_at < now() - interval '24 hours' $job$);
exception when others then raise notice 'pg_cron not available: old statuses are hidden but not deleted'; end $do$;

-- 3. Reports: a status, or photos (DP and office photos) ---------------------------------------------------
create or replace function public.report_content(p_kind text, p_id uuid, p_reason text) returns void
language plpgsql volatile security definer set search_path = public
as $$ declare u uuid; b text; begin
  if p_kind = 'post' then select author, title || E'\n' || body into u, b from posts where id = p_id;
  elsif p_kind = 'comment' then select author, body into u, b from post_comments where id = p_id;
  elsif p_kind = 'status' then select author, body into u, b from statuses where id = p_id;
  elsif p_kind = 'photo' then select id, photo_path into u, b from profiles where id = p_id and (photo_path <> '' or office_photos <> '{}');
  else raise exception 'wrong kind'; end if;
  if u is null then raise exception 'not found'; end if;
  insert into message_reports (user_id, message_id, body, reason, kind) values (u, p_id, left(coalesce(b, ''), 4000), left(coalesce(p_reason, ''), 500), p_kind);
end $$;

create or replace function public.hide_content(p_kind text, p_id uuid, p_hidden boolean) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.has_perm('posts') then raise exception 'not allowed'; end if;
  if p_kind = 'post' then update posts set hidden = p_hidden where id = p_id;
  elsif p_kind = 'status' then if p_hidden then delete from statuses where id = p_id; end if;
  elsif p_kind = 'photo' then
    if p_hidden then
      perform set_config('app.guard_off', 'on', true);
      update profiles set photo_path = '', office_photos = '{}' where id = p_id;
      perform set_config('app.guard_off', 'off', true);
    end if;
  else update post_comments set hidden = p_hidden where id = p_id; end if;
end $$;

create or replace function public.open_message_reports() returns table(id uuid, user_id uuid, name text, phone text,
  reporter text, body text, reason text, created_at timestamptz, kind text, message_id uuid)
language sql stable security definer set search_path = public
as $$ select r.id, r.user_id, u.name, u.phone, rp.name, r.body, r.reason, r.created_at, r.kind, r.message_id
  from message_reports r join profiles u on u.id = r.user_id join profiles rp on rp.id = r.reported_by
  where r.status = 'open' and (public.has_perm('bars') or (r.kind in ('post', 'comment', 'photo', 'status') and public.has_perm('posts')))
  order by r.created_at $$;

-- 4. Directory and web pages now carry the office -------------------------------------------------------
drop function if exists public.directory(text, text, uuid, text, text);
create or replace function public.directory(p_q text, p_field text, p_bar uuid, p_city text, p_court text default '')
returns table(id uuid, name text, bar text, city text, bio text, fields text[], since int, phone text, won bigint, lost bigint,
  code text, photo text, pinned text, courts text[], office_address text, office_photos text[])
language sql stable security definer set search_path = public
as $$ select p.id, p.name, coalesce(nullif(b.name_ur, ''), p.bar_council, ''), p.city, p.bio, p.fields, p.practice_since,
    case when p.show_phone then p.phone else '' end,
    (select count(*) from lawyer_results r where r.lawyer_id = p.id and r.result = 'won'),
    (select count(*) from lawyer_results r where r.lawyer_id = p.id and r.result = 'lost'),
    p.share_code, p.photo_path, p.pinned, p.courts, p.office_address, p.office_photos
  from profiles p left join bars b on b.id = p.bar_id
  where auth.uid() is not null and p.role = 'lawyer' and p.status = 'active' and p.listed
    and (coalesce(p_q, '') = '' or p.name ilike '%' || p_q || '%' or p.bio ilike '%' || p_q || '%'
      or p.office_address ilike '%' || p_q || '%'
      or (length(regexp_replace(p_q, '\D', '', 'g')) >= 10 and p.phone = regexp_replace(p_q, '\D', '', 'g')))
    and (coalesce(p_field, '') = '' or p_field = any(p.fields))
    and (p_bar is null or p.bar_id = p_bar)
    and (coalesce(p_city, '') = '' or p.city ilike '%' || p_city || '%' or coalesce(b.district, '') ilike '%' || p_city || '%')
    and (coalesce(p_court, '') = '' or exists(select 1 from unnest(p.courts) c where c ilike '%' || p_court || '%'))
  order by (select count(*) from lawyer_results r where r.lawyer_id = p.id) desc, (p.photo_path <> '') desc, (p.bio <> '') desc, p.name
  limit 100 $$;

drop function if exists public.public_lawyers();
create or replace function public.public_lawyers() returns table(id uuid, code text, name text, bar text, city text,
  fields text[], since int, bio text, pinned text, courts text[], photo text, phone text, won bigint, lost bigint,
  office_address text, office_photos text[])
language sql stable security definer set search_path = public
as $$ select p.id, p.share_code, p.name, coalesce(nullif(b.name_ur, ''), p.bar_council, ''), p.city, p.fields, p.practice_since,
    p.bio, p.pinned, p.courts, p.photo_path, case when p.show_phone then p.phone else '' end,
    (select count(*) from lawyer_results r where r.lawyer_id = p.id and r.result = 'won'),
    (select count(*) from lawyer_results r where r.lawyer_id = p.id and r.result = 'lost'),
    p.office_address, p.office_photos
  from profiles p left join bars b on b.id = p.bar_id
  where p.role = 'lawyer' and p.status = 'active' and p.listed and p.web_listed
  order by p.city, p.name limit 5000 $$;
revoke execute on function public.public_lawyers() from public;
grant execute on function public.public_lawyers() to anon, authenticated;

grant execute on function public.save_office(text, text[]), public.save_my_contact(text, boolean, boolean),
  public.can_see_person(uuid), public.person_card(uuid), public.statuses_of(uuid), public.add_status(text), public.delete_status(uuid), public.report_content(text, uuid, text),
  public.hide_content(text, uuid, boolean), public.open_message_reports(), public.directory(text, text, uuid, text, text) to authenticated;
