-- Phase 30: lawyer licence checks and clerk accounts.
-- 1. One licence number = one lawyer account. A second account on the same number waits for the app team.
-- 2. A lawyer without a working licence number sends a request to the team (situation + contact); the
--    account stays "under review" until the team approves, keeps it pending, or rejects it.
-- 3. A public account can become a clerk account. The clerk asks a lawyer to link; once the lawyer accepts,
--    both work on the same case diary: see, add, edit and delete the lawyer's cases.
-- Run after phase29-pakistan-courts.sql. Safe to run more than once.

-- ---------- 1 and 2: licence review ----------
alter table public.profiles add column if not exists review_state text not null default '';   -- '', pending, rejected
alter table public.profiles add column if not exists review_reason text not null default '';  -- no_licence, licence_problem, duplicate
alter table public.profiles add column if not exists review_note text not null default '';    -- the lawyer's own explanation
alter table public.profiles add column if not exists review_contact text not null default ''; -- phone or email to reach them
alter table public.profiles add column if not exists review_reply text not null default '';   -- the team's answer
alter table public.profiles add column if not exists review_at timestamptz;

create or replace function public.norm_licence(t text) returns text language sql immutable
as $$ select upper(regexp_replace(coalesce(t, ''), '[^0-9A-Za-z]', '', 'g')) $$;
create index if not exists profiles_licence on public.profiles(country, public.norm_licence(license)) where role = 'lawyer';

-- Runs after the other profile guards (trigger names sort after them).
create or replace function public.guard_profile_review() returns trigger
language plpgsql security definer set search_path = public
as $$
declare lic text;
begin
  if current_setting('app.guard_off', true) = 'on' then return new; end if;
  if tg_op = 'INSERT' then
    new.review_reply := ''; new.review_at := null;
    if new.role <> 'lawyer' then
      new.review_state := ''; new.review_reason := ''; return new;
    end if;
    lic := public.norm_licence(new.license);
    if lic = '' then
      new.review_reason := 'no_licence';
    elsif exists(select 1 from profiles p where p.role = 'lawyer' and p.id <> new.id
                 and p.country = coalesce((select country from bars where id = new.bar_id), new.country)
                 and public.norm_licence(p.license) = lic) then
      new.review_reason := 'duplicate';
    elsif new.review_reason <> 'licence_problem' then
      new.review_reason := '';
    end if;
    if new.review_reason = '' then
      new.review_state := '';
    else
      new.review_state := 'pending'; new.approved := false; new.review_at := now();
    end if;
    return new;
  end if;
  -- UPDATE: the team decides through lawyer_review_decide; a person may only add to their own explanation.
  if public.has_perm('lawyers') and auth.uid() <> new.id then return new; end if;
  new.review_state := old.review_state; new.review_reason := old.review_reason;
  new.review_reply := old.review_reply; new.review_at := old.review_at;
  if old.role = 'lawyer' and old.approved then
    new.license := old.license;   -- an approved lawyer's licence number changes only through the team
  end if;
  return new;
end $$;
drop trigger if exists guard_profile_review on public.profiles;
create trigger guard_profile_review before insert or update on public.profiles
  for each row execute function public.guard_profile_review();

-- Team: approve, keep pending (with an answer), or reject.
create or replace function public.lawyer_review_decide(p_user uuid, p_decision text, p_reply text) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.has_perm('lawyers') then raise exception 'not allowed'; end if;
  if p_decision not in ('approve', 'pending', 'reject') then raise exception 'wrong decision'; end if;
  perform set_config('app.guard_off', 'on', true);
  update profiles set
    approved = (p_decision = 'approve'),
    review_state = case p_decision when 'approve' then '' when 'pending' then 'pending' else 'rejected' end,
    review_reply = coalesce(p_reply, ''), review_at = now()
  where id = p_user and role = 'lawyer';
  perform set_config('app.guard_off', 'off', true);
end $$;

-- Team: lawyers waiting for review, with any other account that uses the same licence number.
create or replace function public.lawyer_reviews()
returns table(id uuid, name text, phone text, license text, bar_council text, city text, country text,
              review_state text, review_reason text, review_note text, review_contact text, review_reply text,
              review_at timestamptz, same_licence jsonb)
language sql stable security definer set search_path = public
as $$
  select p.id, p.name, p.phone, p.license, p.bar_council, p.city, p.country,
         p.review_state, p.review_reason, p.review_note, p.review_contact, p.review_reply, p.review_at,
         coalesce((select jsonb_agg(jsonb_build_object('name', o.name, 'phone', o.phone, 'approved', o.approved))
                   from profiles o where o.role = 'lawyer' and o.id <> p.id and o.country = p.country
                     and public.norm_licence(p.license) <> '' and public.norm_licence(o.license) = public.norm_licence(p.license)), '[]')
  from profiles p
  where public.has_perm('lawyers') and p.role = 'lawyer' and p.review_state <> ''
  order by p.review_state, p.review_at desc
$$;

-- The lawyer explains the situation or gives a contact while waiting (and may correct the licence number).
create or replace function public.lawyer_review_request(p_reason text, p_note text, p_contact text, p_license text) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not exists(select 1 from profiles where id = auth.uid() and role = 'lawyer' and not approved) then
    raise exception 'only a lawyer waiting for approval can send this';
  end if;
  perform set_config('app.guard_off', 'on', true);
  update profiles set
    review_state = 'pending',
    review_reason = case when public.norm_licence(coalesce(p_license, license)) = '' then 'no_licence'
                         when review_reason = 'duplicate' then 'duplicate'
                         else coalesce(nullif(p_reason, ''), 'licence_problem') end,
    review_note = left(coalesce(p_note, ''), 1000), review_contact = left(coalesce(p_contact, ''), 200),
    license = coalesce(p_license, license), review_at = now()
  where id = auth.uid();
  perform set_config('app.guard_off', 'off', true);
end $$;

-- ---------- 3: clerks ----------
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check check (role in ('lawyer', 'client', 'admin', 'court', 'clerk'));

create table if not exists public.clerk_links (
  id uuid primary key default gen_random_uuid(),
  lawyer_id uuid not null references public.profiles(id) on delete cascade,
  clerk_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'active', 'removed', 'rejected')),
  created_at timestamptz not null default now(),
  decided_at timestamptz
);
create unique index if not exists clerk_links_live on public.clerk_links(clerk_id) where status in ('pending', 'active');
alter table public.clerk_links enable row level security;
grant select on public.clerk_links to authenticated;
drop policy if exists "both sides read clerk links" on public.clerk_links;
create policy "both sides read clerk links" on public.clerk_links for select
  using (lawyer_id = auth.uid() or clerk_id = auth.uid() or public.has_perm('lawyers'));

-- the lawyer whose diary I work on as a clerk (null if none)
create or replace function public.clerk_lawyer() returns uuid language sql stable security definer set search_path = public
as $$ select l.lawyer_id from clerk_links l join profiles p on p.id = l.lawyer_id and p.approved and p.status = 'active'
      join profiles me on me.id = l.clerk_id and me.role = 'clerk' and me.status = 'active'
      where l.clerk_id = auth.uid() and l.status = 'active' limit 1 $$;

-- public account <-> clerk account
create or replace function public.become_clerk(p_on boolean) returns void
language plpgsql volatile security definer set search_path = public
as $$ declare n int; begin
  perform set_config('app.guard_off', 'on', true);
  if p_on then
    update profiles set role = 'clerk' where id = auth.uid() and role = 'client';
  else
    update clerk_links set status = 'removed', decided_at = now() where clerk_id = auth.uid() and status in ('pending', 'active');
    update profiles set role = 'client' where id = auth.uid() and role = 'clerk';
  end if;
  get diagnostics n = row_count;
  perform set_config('app.guard_off', 'off', true);
  if n = 0 then raise exception 'only a public account can become a clerk account'; end if;
end $$;

-- clerk asks a lawyer (by mobile number or the lawyer's share code) to link
create or replace function public.clerk_request(p_lawyer text) returns text
language plpgsql volatile security definer set search_path = public
as $$ declare l uuid; n text; begin
  if (select role from profiles where id = auth.uid()) <> 'clerk' then raise exception 'make your account a clerk account first'; end if;
  select id, name into l, n from profiles
    where role = 'lawyer' and approved and status = 'active'
      and (phone = trim(p_lawyer) or upper(coalesce(share_code, '')) = upper(trim(p_lawyer)))
    limit 1;
  if l is null then raise exception 'no lawyer found with this number or code'; end if;
  update clerk_links set status = 'removed', decided_at = now() where clerk_id = auth.uid() and status in ('pending', 'active');
  insert into clerk_links(lawyer_id, clerk_id) values (l, auth.uid());
  return n;
end $$;

-- lawyer accepts / rejects a request, or removes a clerk; the clerk may also leave
create or replace function public.clerk_decide(p_link uuid, p_status text) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if p_status not in ('active', 'rejected', 'removed') then raise exception 'wrong status'; end if;
  update clerk_links set status = p_status, decided_at = now()
    where id = p_link and status in ('pending', 'active')
      and (lawyer_id = auth.uid() or (clerk_id = auth.uid() and p_status = 'removed'));
  if not found then raise exception 'not allowed'; end if;
end $$;

-- names on both sides of my links
create or replace function public.my_clerk_links()
returns table(id uuid, lawyer_id uuid, clerk_id uuid, status text, other_name text, other_phone text, created_at timestamptz)
language sql stable security definer set search_path = public
as $$ select l.id, l.lawyer_id, l.clerk_id, l.status,
             o.name, o.phone, l.created_at
      from clerk_links l join profiles o on o.id = case when l.lawyer_id = auth.uid() then l.clerk_id else l.lawyer_id end
      where (l.lawyer_id = auth.uid() or l.clerk_id = auth.uid()) and l.status in ('pending', 'active')
      order by l.created_at desc $$;

-- the clerk works on the linked lawyer's cases exactly like the lawyer
drop policy if exists "clerk reads lawyer cases" on public.cases;
create policy "clerk reads lawyer cases" on public.cases for select using (lawyer_id = public.clerk_lawyer());
drop policy if exists "clerk adds lawyer cases" on public.cases;
create policy "clerk adds lawyer cases" on public.cases for insert with check (lawyer_id = public.clerk_lawyer());
drop policy if exists "clerk edits lawyer cases" on public.cases;
create policy "clerk edits lawyer cases" on public.cases for update
  using (lawyer_id = public.clerk_lawyer()) with check (lawyer_id = public.clerk_lawyer());
drop policy if exists "clerk deletes lawyer cases" on public.cases;
create policy "clerk deletes lawyer cases" on public.cases for delete using (lawyer_id = public.clerk_lawyer());

revoke all on function public.lawyer_review_decide(uuid, text, text), public.lawyer_reviews(),
  public.lawyer_review_request(text, text, text, text), public.clerk_lawyer(), public.become_clerk(boolean),
  public.clerk_request(text), public.clerk_decide(uuid, text), public.my_clerk_links() from public, anon;
grant execute on function public.lawyer_review_decide(uuid, text, text), public.lawyer_reviews(),
  public.lawyer_review_request(text, text, text, text), public.clerk_lawyer(), public.become_clerk(boolean),
  public.clerk_request(text), public.clerk_decide(uuid, text), public.my_clerk_links() to authenticated, service_role;

notify pgrst, 'reload schema';
