-- Phase 19: every bar and court belongs to one country, and stays there.
-- Run after phase18-identity.sql. Safe to run more than once.
-- Country decides only the court system and the bar list; lawyer, public and bar accounts work the same everywhere.

alter table public.bars add column if not exists country text not null default 'PK';
alter table public.courts add column if not exists country text not null default 'PK';
alter table public.profiles add column if not exists country text not null default 'PK';
create index if not exists bars_country_idx on public.bars(country);
create index if not exists courts_country_idx on public.courts(country);
create index if not exists profiles_country_idx on public.profiles(country);

-- a new bar or court takes the country of the person who adds it (the app team switches its own country first)
create or replace function public.stamp_country() returns trigger
language plpgsql security definer set search_path = public
as $$ begin
  if auth.uid() is not null then
    new.country := coalesce((select country from profiles where id = auth.uid()), new.country, 'PK');
  end if;
  new.country := upper(left(coalesce(nullif(trim(new.country), ''), 'PK'), 2));
  return new;
end $$;
drop trigger if exists bars_country on public.bars;
create trigger bars_country before insert on public.bars for each row execute function public.stamp_country();
drop trigger if exists courts_country on public.courts;
create trigger courts_country before insert on public.courts for each row execute function public.stamp_country();

-- a person's bar is always in the person's own country
create or replace function public.profile_country_match() returns trigger
language plpgsql security definer set search_path = public
as $$
declare bc text;
begin
  new.country := upper(left(coalesce(nullif(trim(new.country), ''), 'PK'), 2));
  if new.bar_id is null then return new; end if;
  select country into bc from bars where id = new.bar_id;
  if bc is null or bc = new.country then return new; end if;
  if tg_op = 'INSERT' then
    new.country := bc;                       -- signing up with a bar: the bar's country is theirs
  elsif new.country is distinct from old.country and new.bar_id is not distinct from old.bar_id then
    new.bar_id := null;                      -- moved to another country: the old bar no longer applies
  else
    raise exception 'this bar is in another country';
  end if;
  return new;
end $$;
drop trigger if exists profiles_country_match on public.profiles;
create trigger profiles_country_match before insert or update of country, bar_id on public.profiles
  for each row execute function public.profile_country_match();

-- a judge or court staff member joins only a court of their own country
create or replace function public.court_member_country() returns trigger
language plpgsql security definer set search_path = public
as $$ begin
  if (select country from courts where id = new.court_id) is distinct from
     (select country from profiles where id = new.user_id) then
    raise exception 'this court is in another country';
  end if;
  return new;
end $$;
drop trigger if exists court_members_country on public.court_members;
create trigger court_members_country before insert on public.court_members
  for each row execute function public.court_member_country();

-- changing country also drops a bar of the old country
create or replace function public.set_my_country(p_country text) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  perform set_config('app.guard_off', 'on', true);
  update profiles set country = upper(left(coalesce(nullif(trim(p_country), ''), 'PK'), 2)) where id = auth.uid();
  perform set_config('app.guard_off', 'off', true);
end $$;
grant execute on function public.set_my_country(text) to authenticated;

-- one search: name/phone, country, city, field (case type), bar and court together
drop function if exists public.directory(text, text, uuid, text, text);
create or replace function public.directory(p_q text, p_field text, p_bar uuid, p_city text, p_court text default '',
  p_country text default '')
returns table(id uuid, name text, bar text, city text, bio text, fields text[], since int, phone text, won bigint, lost bigint,
  code text, photo text, pinned text, courts text[], office_address text, office_photos text[], is_demo boolean, country text)
language sql stable security definer set search_path = public
as $$ select p.id, p.name, coalesce(nullif(b.name_ur, ''), p.bar_council, ''), p.city, p.bio, p.fields, p.practice_since,
    case when p.show_phone and not p.is_demo then p.phone else '' end,
    (select count(*) from lawyer_results r where r.lawyer_id = p.id and r.result = 'won'),
    (select count(*) from lawyer_results r where r.lawyer_id = p.id and r.result = 'lost'),
    case when p.is_demo and not public.is_demo_user(auth.uid()) then '' else p.share_code end,
    p.photo_path, p.pinned, p.courts, p.office_address, p.office_photos, p.is_demo, p.country
  from profiles p left join bars b on b.id = p.bar_id
  where auth.uid() is not null and p.role = 'lawyer' and p.status = 'active' and p.listed
    and (coalesce(p_country, '') = '' or p.country = upper(p_country))
    and (coalesce(p_q, '') = '' or p.name ilike '%' || p_q || '%' or p.bio ilike '%' || p_q || '%'
      or p.office_address ilike '%' || p_q || '%'
      or (length(regexp_replace(p_q, '\D', '', 'g')) >= 10 and p.phone = regexp_replace(p_q, '\D', '', 'g')))
    and (coalesce(p_field, '') = '' or p_field = any(p.fields))
    and (p_bar is null or p.bar_id = p_bar)
    and (coalesce(p_city, '') = '' or p.city ilike '%' || p_city || '%' or coalesce(b.district, '') ilike '%' || p_city || '%')
    and (coalesce(p_court, '') = '' or exists(select 1 from unnest(p.courts) c where c ilike '%' || p_court || '%'))
  order by p.is_demo, (select count(*) from lawyer_results r where r.lawyer_id = p.id) desc, (p.photo_path <> '') desc, (p.bio <> '') desc, p.name
  limit 100 $$;
grant execute on function public.directory(text, text, uuid, text, text, text) to authenticated;

notify pgrst, 'reload schema';
