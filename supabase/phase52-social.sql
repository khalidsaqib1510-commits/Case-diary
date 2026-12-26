-- Phase 52: friends, follow, messages and finding people (Irfan, Dec 26 2026). Run after phase51. Safe to run again.
-- 1. Anyone (not only lawyers) can send a connection (friend) request, with a short first message. Messages flow
--    only after the other side accepts; they can reject or block. A stranger's first message is that request.
-- 2. Anyone can follow a profile they can open (public profiles, lawyers) and stop; a person can remove a follower.
-- 3. A public profile is found by the normal search and shows what its owner made public: the mobile number, and
--    now also the ID card number if the owner chose it (off by default). A non-public person is found only by the
--    exact mobile number, exact ID card number or their QR, and the app shows only their name and account type.
-- 4. Block and report work on every person. The owner (admin) account stays invisible.
-- Friends and followers get no access to any case: case access is only the two-sided case link (phase51).

alter table public.lawyer_links add column if not exists first_message text not null default '';
alter table public.profiles add column if not exists pub_cnic boolean not null default false;

create table if not exists public.person_follows (
  follower uuid not null references public.profiles(id) on delete cascade,
  followed uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (follower, followed), check (follower <> followed)
);
alter table public.person_follows enable row level security;
revoke all on public.person_follows from anon, authenticated;

create or replace function public.blocked_between(a uuid, b uuid) returns boolean language sql stable security definer set search_path = public
as $$ select exists(select 1 from lawyer_links l where l.status = 'blocked'
  and least(l.from_id, l.to_id) = least(a, b) and greatest(l.from_id, l.to_id) = greatest(a, b)) $$;

-- the exact lookups share the daily limit of phase51 (20 a day)
create or replace function public.lookup_count() returns void language plpgsql security definer set search_path = public
as $$ begin
  if (select count(*) from link_lookups where user_id = auth.uid() and at > now() - interval '1 day') >= 20 then
    raise exception 'too many searches today, try again tomorrow';
  end if;
  insert into link_lookups(user_id) values (auth.uid());
end $$;

-- the person behind an exact mobile number, ID card number or QR code: id, name, type, and a photo only if public
create or replace function public.find_person_exact(p_text text) returns table(id uuid, name text, role text, city text, photo text, is_public boolean)
language plpgsql volatile security definer set search_path = public
as $$
declare d text := regexp_replace(coalesce(p_text, ''), '\D', '', 'g'); a text := upper(regexp_replace(coalesce(p_text, ''), '[^0-9A-Za-z]', '', 'g'));
begin
  if auth.uid() is null then raise exception 'sign in first'; end if;
  if length(a) < 5 then raise exception 'enter the full number'; end if;
  perform public.lookup_count();
  if d like '92%' and length(d) = 12 then d := '0' || substr(d, 3); end if;
  return query select p.id, p.name, p.role, coalesce(p.city, ''), case when p.pub_photo or p.role = 'lawyer' then p.photo_path else '' end, p.public_profile
    from profiles p
    where p.id <> auth.uid() and p.role <> 'admin' and p.status = 'active' and not coalesce(p.is_demo, false)
      and not public.blocked_between(p.id, auth.uid())
      and ((length(d) >= 10 and p.phone = d) or p.cnic = a or (p.share_code <> '' and p.share_code = a))
    limit 1;
end $$;

-- a connection (friend) request to anyone, by id (from search or a profile), or found by an exact lookup
create or replace function public.connect_person(p_id uuid, p_message text) returns text
language plpgsql volatile security definer set search_path = public
as $$ declare o profiles; l lawyer_links; begin
  if auth.uid() is null or public.my_role() = 'admin' then raise exception 'not allowed'; end if;
  select * into o from profiles where id = p_id and status = 'active' and role <> 'admin';
  if o.id is null then raise exception 'person not found'; end if;
  if o.id = auth.uid() then raise exception 'this is you'; end if;
  if (select count(*) from lawyer_links where from_id = auth.uid() and created_at > now() - interval '1 day') >= 30 then
    raise exception 'too many requests today';
  end if;
  select * into l from lawyer_links where least(from_id, to_id) = least(o.id, auth.uid()) and greatest(from_id, to_id) = greatest(o.id, auth.uid());
  if l.id is null then
    insert into lawyer_links (from_id, to_id, first_message) values (auth.uid(), o.id, left(coalesce(p_message, ''), 500));
  elsif l.status = 'blocked' then
    raise exception 'blocked';
  elsif l.status = 'rejected' then
    update lawyer_links set from_id = auth.uid(), to_id = o.id, status = 'pending', decided_at = null, created_at = now(),
      first_message = left(coalesce(p_message, ''), 500) where id = l.id;
  elsif l.status = 'pending' and l.to_id = auth.uid() then
    update lawyer_links set status = 'accepted', decided_at = now() where id = l.id; -- both asked: connected
  end if;
  return o.name;
end $$;

-- the old lawyer-only button (QR code or mobile number) now reaches anyone
create or replace function public.link_lawyer(p_code text, p_phone text) returns text
language plpgsql volatile security definer set search_path = public
as $$ declare o uuid; begin
  select id into o from profiles where status = 'active' and role <> 'admin'
    and ((coalesce(p_code, '') <> '' and share_code = upper(trim(p_code)))
      or (coalesce(p_phone, '') <> '' and phone = regexp_replace(p_phone, '\D', '', 'g')))
  limit 1;
  if o is null then raise exception 'lawyer not found'; end if;
  return public.connect_person(o, '');
end $$;

-- block anyone (with or without a connection); also ends following both ways
create or replace function public.block_person(p_id uuid) returns void language plpgsql security definer set search_path = public
as $$ declare l uuid; begin
  if p_id = auth.uid() then raise exception 'this is you'; end if;
  select id into l from lawyer_links where least(from_id, to_id) = least(p_id, auth.uid()) and greatest(from_id, to_id) = greatest(p_id, auth.uid());
  if l is null then
    insert into lawyer_links(from_id, to_id, status, blocked_by, decided_at) values (auth.uid(), p_id, 'blocked', auth.uid(), now());
  else
    update lawyer_links set status = 'blocked', blocked_by = auth.uid(), decided_at = now() where id = l;
  end if;
  delete from person_follows where (follower = auth.uid() and followed = p_id) or (follower = p_id and followed = auth.uid());
end $$;

create or replace function public.report_person(p_id uuid, p_reason text) returns void language plpgsql security definer set search_path = public
as $$ begin
  if auth.uid() is null or p_id = auth.uid() then raise exception 'not allowed'; end if;
  if exists(select 1 from account_reports where user_id = p_id and reported_by = auth.uid() and status = 'open') then
    raise exception 'already reported';
  end if;
  insert into account_reports(user_id, reported_by, reason) values (p_id, auth.uid(), left(coalesce(p_reason, ''), 500));
end $$;

create or replace function public.follow_person(p_id uuid, p_on boolean) returns void language plpgsql security definer set search_path = public
as $$ begin
  if not p_on then delete from person_follows where follower = auth.uid() and followed = p_id; return; end if;
  if not public.can_see_person(p_id) or public.blocked_between(p_id, auth.uid())
     or exists(select 1 from profiles where id = p_id and (role = 'admin' or status <> 'active')) then
    raise exception 'not allowed';
  end if;
  insert into person_follows(follower, followed) values (auth.uid(), p_id) on conflict do nothing;
end $$;

create or replace function public.remove_follower(p_id uuid) returns void language sql security definer set search_path = public
as $$ delete from person_follows where follower = p_id and followed = auth.uid() $$;

-- my followers and the people I follow
create or replace function public.my_follow_lists() returns table(other_id uuid, name text, role text, photo text, i_follow boolean)
language sql stable security definer set search_path = public
as $$ select p.id, p.name, p.role, case when p.pub_photo or p.role = 'lawyer' then p.photo_path else '' end, f.follower = auth.uid()
  from person_follows f join profiles p on p.id = case when f.follower = auth.uid() then f.followed else f.follower end
  where (f.follower = auth.uid() or f.followed = auth.uid()) and p.role <> 'admin'
  order by f.created_at desc $$;

-- where I stand with one person: connection, following, counts
create or replace function public.relation_with(p_id uuid) returns table(link_id uuid, status text, incoming boolean, blocked_by_me boolean,
  i_follow boolean, follows_me boolean, followers int, following int)
language sql stable security definer set search_path = public
as $$ select l.id, l.status, l.to_id = auth.uid(), l.blocked_by = auth.uid(),
    exists(select 1 from person_follows where follower = auth.uid() and followed = p_id),
    exists(select 1 from person_follows where follower = p_id and followed = auth.uid()),
    (select count(*)::int from person_follows where followed = p_id),
    (select count(*)::int from person_follows where follower = p_id)
  from (select 1) x
  left join lawyer_links l on least(l.from_id, l.to_id) = least(p_id, auth.uid()) and greatest(l.from_id, l.to_id) = greatest(p_id, auth.uid())
  where auth.uid() is not null and (l.id is null or l.status <> 'blocked' or l.blocked_by = auth.uid()) $$;

-- the connections list now carries the account type and the first message of a request
drop function if exists public.my_links();
create function public.my_links() returns table(id uuid, other_id uuid, name text, phone text, bar text,
  status text, incoming boolean, blocked_by_me boolean, created_at timestamptz, role text, first_message text)
language sql stable security definer set search_path = public
as $$ select l.id, o.id, o.name, case when l.status = 'accepted' and (o.show_phone or o.role <> 'lawyer' and o.pub_phone) then o.phone else '' end,
    coalesce(b.name_ur, o.bar_council, ''), l.status, l.to_id = auth.uid(),
    l.blocked_by = auth.uid(), l.created_at, o.role, case when l.status = 'pending' then l.first_message else '' end
  from lawyer_links l join profiles o on o.id = case when l.from_id = auth.uid() then l.to_id else l.from_id end
  left join bars b on b.id = o.bar_id
  where (l.from_id = auth.uid() or l.to_id = auth.uid()) and (l.status <> 'blocked' or l.blocked_by = auth.uid())
    and l.status <> 'rejected'
  order by l.created_at desc $$;

-- the owner's choice to show the ID card number on the public profile
create or replace function public.set_pub_cnic(p_on boolean) returns void language plpgsql security definer set search_path = public
as $$ begin
  perform set_config('app.guard_off', 'on', true);
  update profiles set pub_cnic = coalesce(p_on, false) where id = auth.uid();
  perform set_config('app.guard_off', 'off', true);
end $$;

-- the profile card shows the ID card number only when the owner made the profile and the number public
drop function if exists public.person_card(uuid);
create function public.person_card(p_id uuid) returns table(id uuid, name text, role text, city text, photo text,
  address text, phone text, email text, bio text, is_public boolean, show_status boolean, cnic text)
language sql stable security definer set search_path = public
as $$ select p.id, p.name, p.role, p.city,
    case when c.conn or p.pub_photo or p.role = 'lawyer' then p.photo_path else '' end,
    case when p.id = auth.uid() or (c.conn and p.show_address) or (p.public_profile and p.pub_address) then p.address else '' end,
    case when p.id = auth.uid() or (c.conn and p.show_phone) or (p.public_profile and p.pub_phone) then p.phone else '' end,
    case when p.id = auth.uid() or (p.public_profile and p.pub_email) then p.contact_email else '' end,
    case when p.id = auth.uid() or p.public_profile or c.conn then p.bio_public else '' end,
    p.public_profile,
    c.conn or p.pub_status or p.role = 'lawyer',
    case when p.id = auth.uid() or (p.public_profile and p.pub_cnic) then p.cnic else '' end
  from profiles p, lateral (select public.is_connected_to(p_id) as conn) c
  where p.id = p_id and public.can_see_person(p_id) and not public.blocked_between(p_id, auth.uid()) $$;

-- people search also finds a public profile by its ID card number when the owner made it public
drop function if exists public.people_search(text, text, text, text);
create function public.people_search(p_q text, p_country text default '', p_city text default '', p_role text default '')
returns table(id uuid, name text, role text, city text, photo text, country text, bio text, is_demo boolean, ai_class text, ai_sub text)
language sql stable security definer set search_path = public
as $$ select p.id, p.name, p.role, p.city, case when p.pub_photo then p.photo_path else '' end, p.country,
    left(p.bio_public, 120), p.is_demo, p.ai_class, p.ai_sub
  from profiles p
  where auth.uid() is not null and p.public_profile and p.status = 'active' and p.role <> 'admin'
    and not public.blocked_between(p.id, auth.uid())
    and (coalesce(p_country, '') = '' or p.country = upper(p_country) or p.is_demo)
    and (coalesce(p_city, '') = '' or public.place_hit(p.city, p_city))
    and (coalesce(p_role, '') = '' or p.role = p_role or (p_role = 'ai' and p.is_demo))
    and (coalesce(p_q, '') = '' or p.name ilike '%' || p_q || '%' or p.bio_public ilike '%' || p_q || '%'
      or public.place_hit(p.city, p_q)
      or (p.pub_phone and not p.is_demo and length(regexp_replace(p_q, '\D', '', 'g')) >= 10 and p.phone = regexp_replace(p_q, '\D', '', 'g'))
      or (p.pub_cnic and not p.is_demo and length(regexp_replace(p_q, '\D', '', 'g')) >= 13 and p.cnic = regexp_replace(p_q, '\D', '', 'g')))
  order by p.is_demo, (p.photo_path <> '') desc, p.name
  limit 100 $$;

-- an accepted connection counts as connected for seeing each other's profile and statuses (never cases)
create or replace function public.is_connected_to(p_id uuid) returns boolean
language sql stable security definer set search_path = public
as $$ select auth.uid() is not null and (
    p_id = auth.uid()
    or public.has_perm('public') or public.has_perm('lawyers')
    or exists(select 1 from lawyer_requests r where r.client_id = p_id and r.lawyer_id = auth.uid() and r.status in ('pending', 'accepted'))
    or exists(select 1 from lawyer_requests r where r.lawyer_id = p_id and r.client_id = auth.uid() and r.status = 'accepted')
    or exists(select 1 from cases c join profiles p on p.id = p_id where c.lawyer_id = auth.uid() and p.cnic = any(c.allowed_cnics))
    or exists(select 1 from cases c where c.lawyer_id = p_id and public.my_cnic() = any(c.allowed_cnics))
    or exists(select 1 from lawyer_links l where l.status = 'accepted'
      and least(l.from_id, l.to_id) = least(p_id, auth.uid()) and greatest(l.from_id, l.to_id) = greatest(p_id, auth.uid()))) $$;

-- messages need an accepted connection, and stop at once when either side blocks (status changes from accepted)
-- (the phase12 policy already checks status = 'accepted')

revoke all on function public.blocked_between(uuid, uuid), public.lookup_count() from public, anon, authenticated;
revoke all on function public.find_person_exact(text), public.connect_person(uuid, text), public.link_lawyer(text, text),
  public.block_person(uuid), public.report_person(uuid, text), public.follow_person(uuid, boolean), public.remove_follower(uuid),
  public.my_follow_lists(), public.relation_with(uuid), public.my_links(), public.set_pub_cnic(boolean), public.person_card(uuid),
  public.people_search(text, text, text, text), public.is_connected_to(uuid) from public, anon;
grant execute on function public.find_person_exact(text), public.connect_person(uuid, text), public.link_lawyer(text, text),
  public.block_person(uuid), public.report_person(uuid, text), public.follow_person(uuid, boolean), public.remove_follower(uuid),
  public.my_follow_lists(), public.relation_with(uuid), public.my_links(), public.set_pub_cnic(boolean), public.person_card(uuid),
  public.people_search(text, text, text, text), public.is_connected_to(uuid) to authenticated, service_role;
