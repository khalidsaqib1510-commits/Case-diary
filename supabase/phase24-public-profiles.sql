-- Phase 24: any account can choose to make its profile public and appear in the people search.
-- Account details (ID card number, login) are never public. Each profile item has its own show/hide switch.
-- Run after phase23-google.sql. Safe to run more than once.

alter table public.profiles add column if not exists public_profile boolean not null default false;
alter table public.profiles add column if not exists bio_public text not null default '';
alter table public.profiles add column if not exists contact_email text not null default '';
alter table public.profiles add column if not exists pub_phone boolean not null default false;
alter table public.profiles add column if not exists pub_email boolean not null default false;
alter table public.profiles add column if not exists pub_address boolean not null default false;
alter table public.profiles add column if not exists pub_photo boolean not null default true;
alter table public.profiles add column if not exists pub_status boolean not null default true;
create index if not exists profiles_public_idx on public.profiles(public_profile) where public_profile;

-- someone already linked to this person (their lawyer, their client, the team)
create or replace function public.is_connected_to(p_id uuid) returns boolean
language sql stable security definer set search_path = public
as $$ select auth.uid() is not null and (
    p_id = auth.uid()
    or public.has_perm('public') or public.has_perm('lawyers')
    or exists(select 1 from lawyer_requests r where r.client_id = p_id and r.lawyer_id = auth.uid() and r.status in ('pending', 'accepted'))
    or exists(select 1 from lawyer_requests r where r.lawyer_id = p_id and r.client_id = auth.uid() and r.status = 'accepted')
    or exists(select 1 from cases c join profiles p on p.id = p_id where c.lawyer_id = auth.uid() and p.cnic = any(c.allowed_cnics))
    or exists(select 1 from cases c where c.lawyer_id = p_id and public.my_cnic() = any(c.allowed_cnics))) $$;

-- who may open a profile at all: connected people, any active lawyer (as before), or anyone if the profile is public
create or replace function public.can_see_person(p_id uuid) returns boolean
language sql stable security definer set search_path = public
as $$ select auth.uid() is not null and (
    public.is_connected_to(p_id)
    or exists(select 1 from profiles p where p.id = p_id and p.status = 'active'
      and (p.role = 'lawyer' or (p.public_profile and not p.is_demo)))) $$;

-- the card: connected people see what the person shares with their lawyers; everyone else only the public items
drop function if exists public.person_card(uuid);
create or replace function public.person_card(p_id uuid) returns table(id uuid, name text, role text, city text, photo text,
  address text, phone text, email text, bio text, is_public boolean, show_status boolean)
language sql stable security definer set search_path = public
as $$ select p.id, p.name, p.role, p.city,
    case when c.conn or p.pub_photo or p.role = 'lawyer' then p.photo_path else '' end,
    case when p.id = auth.uid() or (c.conn and p.show_address) or (p.public_profile and p.pub_address) then p.address else '' end,
    case when p.id = auth.uid() or (c.conn and p.show_phone) or (p.public_profile and p.pub_phone) then p.phone else '' end,
    case when p.id = auth.uid() or (p.public_profile and p.pub_email) then p.contact_email else '' end,
    case when p.id = auth.uid() or p.public_profile or c.conn then p.bio_public else '' end,
    p.public_profile,
    c.conn or p.pub_status or p.role = 'lawyer'
  from profiles p, lateral (select public.is_connected_to(p_id) as conn) c
  where p.id = p_id and public.can_see_person(p_id) $$;
grant execute on function public.person_card(uuid) to authenticated;

create or replace function public.statuses_of(p_user uuid) returns table(id uuid, body text, created_at timestamptz)
language sql stable security definer set search_path = public
as $$ select s.id, s.body, s.created_at from statuses s
  where s.author = p_user and s.created_at > now() - interval '24 hours' and public.can_see_person(p_user)
    and (public.is_connected_to(p_user)
      or exists(select 1 from profiles p where p.id = p_user and (p.role = 'lawyer' or p.pub_status)))
  order by s.created_at desc $$;

-- my public profile settings
create or replace function public.save_public_profile(p_public boolean, p_bio text, p_email text, p_pub_phone boolean,
  p_pub_email boolean, p_pub_address boolean, p_pub_photo boolean, p_pub_status boolean) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if auth.uid() is null then raise exception 'not allowed'; end if;
  if coalesce(p_email, '') <> '' and p_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'wrong email'; end if;
  perform set_config('app.guard_off', 'on', true);
  update profiles set public_profile = coalesce(p_public, false), bio_public = left(coalesce(p_bio, ''), 500),
    contact_email = left(coalesce(p_email, ''), 120), pub_phone = coalesce(p_pub_phone, false),
    pub_email = coalesce(p_pub_email, false), pub_address = coalesce(p_pub_address, false),
    pub_photo = coalesce(p_pub_photo, true), pub_status = coalesce(p_pub_status, true)
  where id = auth.uid();
  perform set_config('app.guard_off', 'off', true);
end $$;

-- search everyone who made their profile public (lawyers have their own lawyer search)
create or replace function public.people_search(p_q text, p_country text default '', p_city text default '', p_role text default '')
returns table(id uuid, name text, role text, city text, photo text, country text, bio text)
language sql stable security definer set search_path = public
as $$ select p.id, p.name, p.role, p.city, case when p.pub_photo then p.photo_path else '' end, p.country,
    left(p.bio_public, 120)
  from profiles p
  where auth.uid() is not null and p.public_profile and p.status = 'active' and not p.is_demo and p.role <> 'admin'
    and (coalesce(p_country, '') = '' or p.country = upper(p_country))
    and (coalesce(p_city, '') = '' or p.city ilike '%' || p_city || '%')
    and (coalesce(p_role, '') = '' or p.role = p_role)
    and (coalesce(p_q, '') = '' or p.name ilike '%' || p_q || '%' or p.bio_public ilike '%' || p_q || '%'
      or (p.pub_phone and length(regexp_replace(p_q, '\D', '', 'g')) >= 10 and p.phone = regexp_replace(p_q, '\D', '', 'g')))
  order by (p.photo_path <> '') desc, p.name
  limit 100 $$;

grant execute on function public.is_connected_to(uuid), public.can_see_person(uuid), public.statuses_of(uuid),
  public.save_public_profile(boolean, text, text, boolean, boolean, boolean, boolean, boolean),
  public.people_search(text, text, text, text) to authenticated;

notify pgrst, 'reload schema';
