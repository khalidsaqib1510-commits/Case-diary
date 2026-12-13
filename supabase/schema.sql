-- Case Diary database: run once in Supabase > SQL Editor.
-- Accounts are Supabase Auth users; profiles hold role, phone, CNIC.
-- Admin role is never chosen in the app: set it here by hand (see the end).

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  role text not null check (role in ('lawyer','client','admin')),
  name text not null,
  phone text not null unique,
  cnic text not null unique check (cnic ~ '^[0-9]{13}$'),
  license text not null default '',
  bar_council text not null default '',
  approved boolean not null default false,
  terms_accepted_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

create table if not exists public.cases (
  id uuid primary key default gen_random_uuid(),
  lawyer_id uuid not null references public.profiles(id) on delete cascade,
  title text not null default '',
  case_no text not null default '',
  case_year text not null default '',
  case_category text not null default '',
  court_type text not null default 'dist',
  province text not null default 'punjab',
  district text not null default '',
  court_name text not null default '',
  party_a text not null default '',
  party_b text not null default '',
  fir_no text not null default '',
  fir_year text not null default '',
  police_station text not null default '',
  institution_date text not null default '',
  client_name text not null default '',
  client_phone text not null default '',
  client_cnic text not null default '',
  next_date text not null default '',
  stage text not null default '',
  notes text not null default '',
  status text not null default 'pending' check (status in ('pending','decided','disposed','transferred')),
  closed boolean not null default false,
  history jsonb not null default '[]'::jsonb,
  allowed_cnics text[] not null default '{}',
  portal_id text not null default '',
  last_fetched timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists cases_lawyer_idx on public.cases(lawyer_id);
create index if not exists cases_next_idx on public.cases(next_date) where not closed;
create index if not exists cases_match_idx on public.cases(court_type, lower(replace(case_no,' ','')));

create table if not exists public.follows (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references public.profiles(id) on delete cascade,
  court_type text not null,
  case_no text not null,
  case_year text not null default '',
  created_at timestamptz not null default now(),
  unique (client_id, court_type, case_no, case_year)
);

-- helpers ---------------------------------------------------------------
create or replace function public.my_role() returns text language sql stable security definer set search_path = public
as $$ select role from profiles where id = auth.uid() $$;

create or replace function public.is_admin() returns boolean language sql stable security definer set search_path = public
as $$ select coalesce((select role = 'admin' from profiles where id = auth.uid()), false) $$;

create or replace function public.is_approved_lawyer() returns boolean language sql stable security definer set search_path = public
as $$ select coalesce((select role = 'lawyer' and approved from profiles where id = auth.uid()), false) $$;

create or replace function public.my_cnic() returns text language sql stable security definer set search_path = public
as $$ select cnic from profiles where id = auth.uid() $$;

create or replace function public.norm_no(t text) returns text language sql immutable
as $$ select lower(replace(coalesce(t,''),' ','')) $$;

-- users may not make themselves admin or approve themselves
create or replace function public.guard_profile() returns trigger language plpgsql security definer set search_path = public
as $$
begin
  if public.is_admin() then return new; end if;
  if tg_op = 'INSERT' then
    if new.role = 'admin' then raise exception 'admin role is set by the app team only'; end if;
    new.approved := new.role <> 'lawyer';
  else
    new.role := old.role; new.approved := old.approved; new.cnic := old.cnic;
  end if;
  return new;
end $$;
drop trigger if exists guard_profile on public.profiles;
create trigger guard_profile before insert or update on public.profiles
  for each row execute function public.guard_profile();

create or replace function public.touch_case() returns trigger language plpgsql as $$
begin new.updated_at := now(); return new; end $$;
drop trigger if exists touch_case on public.cases;
create trigger touch_case before update on public.cases for each row execute function public.touch_case();

-- one account per CNIC / phone: lets the app check before sign-up
create or replace function public.account_exists(p_cnic text, p_phone text) returns text
language sql stable security definer set search_path = public
as $$ select case when exists(select 1 from profiles where cnic = p_cnic) then 'cnic'
                  when exists(select 1 from profiles where phone = p_phone) then 'phone' end $$;

-- clients asking to see one of my cases, not yet allowed
create or replace function public.access_requests()
returns table(case_id uuid, client_id uuid, client_name text, client_phone text, client_cnic text)
language sql stable security definer set search_path = public
as $$
  select c.id, p.id, p.name, p.phone, p.cnic
  from cases c
  join follows f on f.court_type = c.court_type and norm_no(f.case_no) = norm_no(c.case_no)
                 and (f.case_year = '' or c.case_year = '' or f.case_year = c.case_year)
  join profiles p on p.id = f.client_id
  where c.lawyer_id = auth.uid() and not (p.cnic = any(c.allowed_cnics))
$$;

-- whether a followed case exists at all (without revealing it)
create or replace function public.case_exists(p_court text, p_no text, p_year text) returns boolean
language sql stable security definer set search_path = public
as $$ select exists(select 1 from cases where court_type = p_court and norm_no(case_no) = norm_no(p_no)
                    and (p_year = '' or case_year = '' or case_year = p_year)) $$;

-- names of people a lawyer allowed, and lawyer contact for clients
create or replace function public.people_by_cnic(p_cnics text[])
returns table(id uuid, name text, phone text, cnic text)
language sql stable security definer set search_path = public
as $$ select id, name, phone, cnic from profiles where cnic = any(p_cnics) and public.is_approved_lawyer() $$;

create or replace function public.lawyer_contact(p_lawyer uuid)
returns table(name text, phone text)
language sql stable security definer set search_path = public
as $$ select p.name, p.phone from profiles p
      where p.id = p_lawyer and exists(select 1 from cases c where c.lawyer_id = p_lawyer and public.my_cnic() = any(c.allowed_cnics)) $$;

-- row level security ----------------------------------------------------
-- let the app's signed-in users reach the tables (row level security below still limits what each one sees)
grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on public.profiles, public.cases, public.follows to authenticated;

alter table public.profiles enable row level security;
alter table public.cases enable row level security;
alter table public.follows enable row level security;

drop policy if exists "own profile" on public.profiles;
create policy "own profile" on public.profiles for select using (id = auth.uid() or public.is_admin());
drop policy if exists "create own profile" on public.profiles;
create policy "create own profile" on public.profiles for insert with check (id = auth.uid());
drop policy if exists "edit own profile" on public.profiles;
create policy "edit own profile" on public.profiles for update using (id = auth.uid() or public.is_admin());

drop policy if exists "lawyer reads own cases" on public.cases;
create policy "lawyer reads own cases" on public.cases for select
  using (lawyer_id = auth.uid() or public.is_admin() or public.my_cnic() = any(allowed_cnics));
drop policy if exists "approved lawyer adds cases" on public.cases;
create policy "approved lawyer adds cases" on public.cases for insert
  with check (lawyer_id = auth.uid() and public.is_approved_lawyer());
drop policy if exists "lawyer edits own cases" on public.cases;
create policy "lawyer edits own cases" on public.cases for update
  using (lawyer_id = auth.uid() and public.is_approved_lawyer());
drop policy if exists "lawyer deletes own cases" on public.cases;
create policy "lawyer deletes own cases" on public.cases for delete
  using (lawyer_id = auth.uid() and public.is_approved_lawyer());

drop policy if exists "client follows" on public.follows;
create policy "client follows" on public.follows for all
  using (client_id = auth.uid() or public.is_admin()) with check (client_id = auth.uid());

-- Security update 1 (Dec 2026). Safe to run more than once.

-- 1. A new profile must use the phone number of the login it belongs to,
--    and nobody but an admin can later change role, approval, CNIC or phone.
create or replace function public.guard_profile() returns trigger language plpgsql security definer set search_path = public
as $$
begin
  if public.is_admin() then return new; end if;
  if tg_op = 'INSERT' then
    if new.role = 'admin' then raise exception 'admin role is set by the app team only'; end if;
    if auth.uid() is not null and new.phone <> split_part(coalesce(auth.jwt()->>'email',''), '@', 1) then
      raise exception 'phone must match the sign-in number';
    end if;
    new.approved := new.role <> 'lawyer';
  else
    new.role := old.role; new.approved := old.approved; new.cnic := old.cnic; new.phone := old.phone;
  end if;
  return new;
end $$;

-- 2. A lawyer may look up names only for CNICs listed on the lawyer's own cases.
create or replace function public.people_by_cnic(p_cnics text[])
returns table(id uuid, name text, phone text, cnic text)
language sql stable security definer set search_path = public
as $$ select p.id, p.name, p.phone, p.cnic from profiles p
      where p.cnic = any(p_cnics) and public.is_approved_lawyer()
        and exists(select 1 from cases c where c.lawyer_id = auth.uid() and p.cnic = any(c.allowed_cnics)) $$;

-- 3. Signed-out visitors may only call the sign-up check; everything else needs a signed-in user.
revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;
grant execute on function public.account_exists(text, text) to anon;

-- AFTER you create your own account in the app as "Public / client",
-- make it the admin account by running (put your own mobile number):
--   update public.profiles set role = 'admin', approved = true where phone = '03XXXXXXXXX';
