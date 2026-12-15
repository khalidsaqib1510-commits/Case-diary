-- Phase 10 part 2: QR codes for lawyers and cases, case sharing between lawyers, client connect requests.
-- Run after phase10-files.sql. Safe to run again.
--
-- Every lawyer and every case gets a random share code. The app shows it as a QR code holding a link
--   https://khalidsaqib1510-commits.github.io/Case-diary/?case=<code>   or   ...?lawyer=<code>
-- A client who scans a case code asks the lawyer to see that case (the existing follow request).
-- A lawyer who scans a case code asks the owner for access: view only, or view and record hearings.
-- A client who scans a lawyer code sends their details; the lawyer accepts and picks which cases they may see.
-- The owner can change or take back any access at any time, and can make a new code so old QR codes stop working.

create or replace function public.new_share_code() returns text language sql volatile
as $$ select string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', 1 + (get_byte(b, i) % 32), 1), '')
  from (select gen_random_bytes(10) b) x, generate_series(0, 9) i $$;

alter table public.cases add column if not exists share_code text;
alter table public.profiles add column if not exists share_code text;
select set_config('app.new_code', 'on', false), set_config('app.guard_off', 'on', false);
update public.cases set share_code = public.new_share_code() where share_code is null;
update public.profiles set share_code = public.new_share_code() where share_code is null;
select set_config('app.new_code', 'off', false), set_config('app.guard_off', 'off', false);
alter table public.cases alter column share_code set default public.new_share_code();
alter table public.profiles alter column share_code set default public.new_share_code();
create unique index if not exists cases_share_code on public.cases(share_code);
create unique index if not exists profiles_share_code on public.profiles(share_code);

-- people cannot pick their own codes; only the functions below change them
create or replace function public.keep_share_code() returns trigger language plpgsql as $$
begin
  if current_setting('app.new_code', true) = 'on' then return new; end if;
  if tg_op = 'INSERT' then new.share_code := public.new_share_code(); else new.share_code := old.share_code; end if;
  return new;
end $$;
drop trigger if exists keep_share_code on public.cases;
create trigger keep_share_code before insert or update of share_code on public.cases for each row execute function public.keep_share_code();
drop trigger if exists keep_share_code on public.profiles;
create trigger keep_share_code before insert or update of share_code on public.profiles for each row execute function public.keep_share_code();

create or replace function public.renew_case_code(p_case uuid) returns text language plpgsql volatile security definer set search_path = public
as $$ declare c text := public.new_share_code(); begin
  perform set_config('app.new_code', 'on', true);
  update cases set share_code = c where id = p_case and lawyer_id = auth.uid();
  perform set_config('app.new_code', 'off', true);
  if not found then raise exception 'not allowed'; end if;
  return c;
end $$;

create or replace function public.renew_my_code() returns text language plpgsql volatile security definer set search_path = public
as $$ declare c text := public.new_share_code(); begin
  perform set_config('app.new_code', 'on', true);
  perform set_config('app.guard_off', 'on', true);
  update profiles set share_code = c where id = auth.uid();
  perform set_config('app.guard_off', 'off', true);
  perform set_config('app.new_code', 'off', true);
  return c;
end $$;

-- 1. Sharing a case with another lawyer ---------------------------------------------------------------
create table if not exists public.case_shares (
  id uuid primary key default gen_random_uuid(),
  case_id uuid not null references public.cases(id) on delete cascade,
  lawyer_id uuid not null references public.profiles(id) on delete cascade,
  level text not null default 'view' check (level in ('view', 'edit')),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'revoked')),
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  unique (case_id, lawyer_id)
);
alter table public.case_shares enable row level security;
grant select on public.case_shares to authenticated;
drop policy if exists "both lawyers see the share" on public.case_shares;
create policy "both lawyers see the share" on public.case_shares for select
  using (lawyer_id = auth.uid() or exists(select 1 from cases c where c.id = case_id and c.lawyer_id = auth.uid()));

create or replace function public.has_case_share(p_case uuid, p_edit boolean) returns boolean
language sql stable security definer set search_path = public
as $$ select exists(select 1 from case_shares s join profiles p on p.id = s.lawyer_id
  where s.case_id = p_case and s.lawyer_id = auth.uid() and s.status = 'approved' and p.status = 'active'
    and (not p_edit or s.level = 'edit')) $$;

drop policy if exists "shared lawyers read cases" on public.cases;
create policy "shared lawyers read cases" on public.cases for select using (public.has_case_share(id, false));

-- what a scanned case code is (only enough to decide, nothing private)
create or replace function public.case_by_code(p_code text) returns table(id uuid, title text, case_no text, case_year text,
  court_type text, court_name text, lawyer_name text, mine boolean)
language sql stable security definer set search_path = public
as $$ select c.id, c.title, c.case_no, c.case_year, c.court_type, c.court_name, p.name, c.lawyer_id = auth.uid()
  from cases c join profiles p on p.id = c.lawyer_id
  where auth.uid() is not null and c.share_code = upper(trim(p_code)) $$;

create or replace function public.lawyer_by_code(p_code text) returns table(id uuid, name text, phone text, bar text, mine boolean)
language sql stable security definer set search_path = public
as $$ select p.id, p.name, p.phone, coalesce(b.name_ur, p.bar_council, ''), p.id = auth.uid()
  from profiles p left join bars b on b.id = p.bar_id
  where auth.uid() is not null and p.role = 'lawyer' and p.status = 'active' and p.share_code = upper(trim(p_code)) $$;

create or replace function public.request_case_share(p_code text, p_level text) returns void
language plpgsql volatile security definer set search_path = public
as $$ declare c cases; begin
  if not public.is_approved_lawyer() then raise exception 'only lawyers can ask for a shared case'; end if;
  if p_level not in ('view', 'edit') then raise exception 'wrong level'; end if;
  select * into c from cases where share_code = upper(trim(p_code));
  if c.id is null then raise exception 'code not found'; end if;
  if c.lawyer_id = auth.uid() then raise exception 'this is your own case'; end if;
  insert into case_shares (case_id, lawyer_id, level, status) values (c.id, auth.uid(), p_level, 'pending')
  on conflict (case_id, lawyer_id) do update set level = excluded.level, status = 'pending', decided_at = null
    where case_shares.status <> 'approved';
end $$;

-- the case owner approves, changes the level, rejects or takes back access
create or replace function public.decide_case_share(p_id uuid, p_status text, p_level text) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if p_status not in ('approved', 'rejected', 'revoked') or p_level not in ('view', 'edit') then raise exception 'wrong value'; end if;
  update case_shares s set status = p_status, level = p_level, decided_at = now()
  where s.id = p_id and exists(select 1 from cases c where c.id = s.case_id and c.lawyer_id = auth.uid());
  if not found then raise exception 'not allowed'; end if;
end $$;

-- a lawyer leaves a case shared with them
create or replace function public.leave_case_share(p_case uuid) returns void
language sql volatile security definer set search_path = public
as $$ update case_shares set status = 'revoked', decided_at = now() where case_id = p_case and lawyer_id = auth.uid() $$;

-- shares of my cases, and cases shared with me, with names
create or replace function public.case_share_list() returns table(id uuid, case_id uuid, case_title text, lawyer_id uuid,
  lawyer_name text, lawyer_phone text, owner_name text, owner_phone text, level text, status text, created_at timestamptz)
language sql stable security definer set search_path = public
as $$ select s.id, s.case_id, c.title, s.lawyer_id, l.name, l.phone, o.name, o.phone, s.level, s.status, s.created_at
  from case_shares s join cases c on c.id = s.case_id join profiles l on l.id = s.lawyer_id join profiles o on o.id = c.lawyer_id
  where (c.lawyer_id = auth.uid() and s.status in ('pending', 'approved'))
     or (s.lawyer_id = auth.uid() and s.status in ('pending', 'approved'))
  order by s.created_at desc $$;

-- a lawyer with "edit" access (or the owner) records a hearing
create or replace function public.shared_add_hearing(p_case uuid, p_hearing jsonb, p_closed boolean) returns void
language plpgsql volatile security definer set search_path = public
as $$ declare h jsonb; begin
  if not (exists(select 1 from cases where id = p_case and lawyer_id = auth.uid()) or public.has_case_share(p_case, true)) then
    raise exception 'not allowed';
  end if;
  h := jsonb_build_object('date', left(coalesce(p_hearing->>'date', ''), 10), 'proc', left(coalesce(p_hearing->>'proc', ''), 4000),
    'stage', left(coalesce(p_hearing->>'stage', ''), 200), 'next', left(coalesce(p_hearing->>'next', ''), 10),
    'judge', left(coalesce(p_hearing->>'judge', ''), 200), 'source', 'manual',
    'by', coalesce((select name from profiles where id = auth.uid()), ''));
  update cases set
    history = (select coalesce(jsonb_agg(x order by x->>'date'), '[]') from jsonb_array_elements(history || jsonb_build_array(h)) x),
    stage = case when h->>'stage' <> '' then h->>'stage' else stage end,
    next_date = case when p_closed then '' else h->>'next' end,
    closed = p_closed, updated_at = now()
  where id = p_case;
end $$;

-- 2. A client connects to a lawyer by the lawyer's code -----------------------------------------------
create table if not exists public.lawyer_requests (
  id uuid primary key default gen_random_uuid(),
  client_id uuid not null references public.profiles(id) on delete cascade,
  lawyer_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'accepted', 'rejected')),
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  unique (client_id, lawyer_id)
);
alter table public.lawyer_requests enable row level security;
grant select on public.lawyer_requests to authenticated;
drop policy if exists "client and lawyer see request" on public.lawyer_requests;
create policy "client and lawyer see request" on public.lawyer_requests for select using (client_id = auth.uid() or lawyer_id = auth.uid());

create or replace function public.connect_lawyer(p_code text) returns text
language plpgsql volatile security definer set search_path = public
as $$ declare l profiles; begin
  if public.my_role() <> 'client' then raise exception 'only public accounts connect this way'; end if;
  select * into l from profiles where share_code = upper(trim(p_code)) and role = 'lawyer' and status = 'active';
  if l.id is null then raise exception 'code not found'; end if;
  insert into lawyer_requests (client_id, lawyer_id) values (auth.uid(), l.id)
  on conflict (client_id, lawyer_id) do update set status = 'pending', decided_at = null, created_at = now()
    where lawyer_requests.status = 'rejected';
  return l.name;
end $$;

-- a client asks to see a case by its code (same as following it by number)
create or replace function public.follow_by_code(p_code text) returns text
language plpgsql volatile security definer set search_path = public
as $$ declare c cases; begin
  if public.my_role() <> 'client' then raise exception 'only public accounts follow cases'; end if;
  select * into c from cases where share_code = upper(trim(p_code));
  if c.id is null then raise exception 'code not found'; end if;
  insert into follows (client_id, court_type, case_no, case_year) values (auth.uid(), c.court_type, c.case_no, c.case_year)
  on conflict do nothing;
  return c.title;
end $$;

-- the lawyer's list of client connect requests, with the client's details
create or replace function public.my_lawyer_requests() returns table(id uuid, client_id uuid, name text, phone text, cnic text,
  status text, created_at timestamptz)
language sql stable security definer set search_path = public
as $$ select r.id, r.client_id, p.name, p.phone, p.cnic, r.status, r.created_at
  from lawyer_requests r join profiles p on p.id = r.client_id
  where r.lawyer_id = auth.uid() and r.status = 'pending' order by r.created_at desc $$;

-- accept (giving access to the chosen own cases) or reject
create or replace function public.decide_lawyer_request(p_id uuid, p_ok boolean, p_cases uuid[]) returns void
language plpgsql volatile security definer set search_path = public
as $$ declare r lawyer_requests; cn text; begin
  select * into r from lawyer_requests where id = p_id and lawyer_id = auth.uid();
  if r.id is null then raise exception 'not allowed'; end if;
  update lawyer_requests set status = case when p_ok then 'accepted' else 'rejected' end, decided_at = now() where id = p_id;
  if p_ok then
    select cnic into cn from profiles where id = r.client_id;
    update cases set allowed_cnics = array_append(allowed_cnics, cn), updated_at = now()
    where id = any(coalesce(p_cases, '{}')) and lawyer_id = auth.uid() and not (cn = any(allowed_cnics));
  end if;
end $$;

grant execute on function public.renew_case_code(uuid), public.renew_my_code(), public.case_by_code(text), public.lawyer_by_code(text),
  public.request_case_share(text, text), public.decide_case_share(uuid, text, text), public.leave_case_share(uuid),
  public.case_share_list(), public.shared_add_hearing(uuid, jsonb, boolean), public.connect_lawyer(text),
  public.follow_by_code(text), public.my_lawyer_requests(), public.decide_lawyer_request(uuid, boolean, uuid[]) to authenticated;
