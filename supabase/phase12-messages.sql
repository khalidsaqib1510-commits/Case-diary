-- Phase 10 part 3: messages kept with the case, and lawyer-to-lawyer connections.
-- Run after phase11-share.sql. Safe to run again.
--
-- Case messages are not an open chat. Each case has:
--   a thread per client (the case's lawyer and that client; only clients the lawyer allowed on the case), and
--   a team thread (the case's lawyer and the lawyers it is shared with).
-- Lawyers can also connect with each other (a request the other accepts). Only connected lawyers message
-- each other directly. Anyone can block a connection or report a message to the app team.

-- 1. Case threads ------------------------------------------------------------------------------------
create table if not exists public.case_messages (
  id uuid primary key default gen_random_uuid(),
  case_id uuid not null references public.cases(id) on delete cascade,
  client_id uuid references public.profiles(id) on delete cascade, -- null = team thread
  sender uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  body text not null check (length(trim(body)) between 1 and 4000),
  created_at timestamptz not null default now()
);
create index if not exists case_messages_thread on public.case_messages(case_id, client_id, created_at desc);
alter table public.case_messages enable row level security;
grant select, insert on public.case_messages to authenticated;

-- may the signed-in user read and write this thread?
create or replace function public.in_case_thread(p_case uuid, p_client uuid) returns boolean
language sql stable security definer set search_path = public
as $$ select exists(select 1 from cases c join profiles me on me.id = auth.uid()
  where c.id = p_case and me.status = 'active' and (
    c.lawyer_id = me.id
    or (p_client is null and public.has_case_share(p_case, false))
    or (p_client = me.id and me.cnic = any(c.allowed_cnics))))
  and (p_client is null or exists(select 1 from cases c join profiles cl on cl.id = p_client
        where c.id = p_case and cl.cnic = any(c.allowed_cnics))) $$;

drop policy if exists "thread members read" on public.case_messages;
create policy "thread members read" on public.case_messages for select using (public.in_case_thread(case_id, client_id));
drop policy if exists "thread members write" on public.case_messages;
create policy "thread members write" on public.case_messages for insert
  with check (sender = auth.uid() and public.in_case_thread(case_id, client_id));

-- 2. Lawyer connections ---------------------------------------------------------------------------------
create table if not exists public.lawyer_links (
  id uuid primary key default gen_random_uuid(),
  from_id uuid not null references public.profiles(id) on delete cascade,
  to_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'accepted', 'rejected', 'blocked')),
  blocked_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  check (from_id <> to_id)
);
create unique index if not exists lawyer_links_pair on public.lawyer_links(least(from_id, to_id), greatest(from_id, to_id));
alter table public.lawyer_links enable row level security;
grant select on public.lawyer_links to authenticated;
drop policy if exists "both sides see link" on public.lawyer_links;
create policy "both sides see link" on public.lawyer_links for select using (from_id = auth.uid() or to_id = auth.uid());

-- ask by the other lawyer's QR code or mobile number
create or replace function public.link_lawyer(p_code text, p_phone text) returns text
language plpgsql volatile security definer set search_path = public
as $$ declare o profiles; l lawyer_links; begin
  if not public.is_approved_lawyer() then raise exception 'only lawyers can connect'; end if;
  select * into o from profiles where role = 'lawyer' and status = 'active'
    and ((coalesce(p_code, '') <> '' and share_code = upper(trim(p_code)))
      or (coalesce(p_phone, '') <> '' and phone = regexp_replace(p_phone, '\D', '', 'g')));
  if o.id is null then raise exception 'lawyer not found'; end if;
  if o.id = auth.uid() then raise exception 'this is you'; end if;
  select * into l from lawyer_links where least(from_id, to_id) = least(o.id, auth.uid()) and greatest(from_id, to_id) = greatest(o.id, auth.uid());
  if l.id is null then
    insert into lawyer_links (from_id, to_id) values (auth.uid(), o.id);
  elsif l.status = 'blocked' then
    raise exception 'blocked';
  elsif l.status = 'rejected' then
    update lawyer_links set from_id = auth.uid(), to_id = o.id, status = 'pending', decided_at = null, created_at = now() where id = l.id;
  elsif l.status = 'pending' and l.to_id = auth.uid() then
    update lawyer_links set status = 'accepted', decided_at = now() where id = l.id; -- both asked: connected
  end if;
  return o.name;
end $$;

-- accept, reject, block, or (on an accepted link) remove; unblock only by the one who blocked
create or replace function public.decide_link(p_id uuid, p_action text) returns void
language plpgsql volatile security definer set search_path = public
as $$ declare l lawyer_links; begin
  select * into l from lawyer_links where id = p_id and (from_id = auth.uid() or to_id = auth.uid());
  if l.id is null then raise exception 'not allowed'; end if;
  if p_action = 'accept' and l.status = 'pending' and l.to_id = auth.uid() then
    update lawyer_links set status = 'accepted', decided_at = now() where id = p_id;
  elsif p_action = 'reject' and l.status = 'pending' and l.to_id = auth.uid() then
    update lawyer_links set status = 'rejected', decided_at = now() where id = p_id;
  elsif p_action = 'block' then
    update lawyer_links set status = 'blocked', blocked_by = auth.uid(), decided_at = now() where id = p_id;
  elsif p_action in ('remove', 'unblock') and (l.status <> 'blocked' or l.blocked_by = auth.uid()) then
    delete from lawyer_links where id = p_id;
  else
    raise exception 'not allowed';
  end if;
end $$;

create or replace function public.my_links() returns table(id uuid, other_id uuid, name text, phone text, bar text,
  status text, incoming boolean, blocked_by_me boolean, created_at timestamptz)
language sql stable security definer set search_path = public
as $$ select l.id, o.id, o.name, o.phone, coalesce(b.name_ur, o.bar_council, ''), l.status, l.to_id = auth.uid(),
    l.blocked_by = auth.uid(), l.created_at
  from lawyer_links l join profiles o on o.id = case when l.from_id = auth.uid() then l.to_id else l.from_id end
  left join bars b on b.id = o.bar_id
  where (l.from_id = auth.uid() or l.to_id = auth.uid()) and (l.status <> 'blocked' or l.blocked_by = auth.uid())
    and l.status <> 'rejected'
  order by l.created_at desc $$;

create table if not exists public.direct_messages (
  id uuid primary key default gen_random_uuid(),
  link_id uuid not null references public.lawyer_links(id) on delete cascade,
  sender uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  body text not null check (length(trim(body)) between 1 and 4000),
  created_at timestamptz not null default now()
);
create index if not exists direct_messages_link on public.direct_messages(link_id, created_at desc);
alter table public.direct_messages enable row level security;
grant select, insert on public.direct_messages to authenticated;
drop policy if exists "connected lawyers read" on public.direct_messages;
create policy "connected lawyers read" on public.direct_messages for select
  using (exists(select 1 from lawyer_links l where l.id = link_id and (l.from_id = auth.uid() or l.to_id = auth.uid())));
drop policy if exists "connected lawyers write" on public.direct_messages;
create policy "connected lawyers write" on public.direct_messages for insert
  with check (sender = auth.uid() and exists(select 1 from lawyer_links l join profiles me on me.id = auth.uid()
    where l.id = link_id and l.status = 'accepted' and me.status = 'active' and (l.from_id = auth.uid() or l.to_id = auth.uid())));

-- 3. Reports to the app team ------------------------------------------------------------------------------
create table if not exists public.message_reports (
  id uuid primary key default gen_random_uuid(),
  reported_by uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  message_id uuid,
  body text not null default '',
  reason text not null default '' check (length(reason) <= 500),
  status text not null default 'open' check (status in ('open', 'closed')),
  created_at timestamptz not null default now()
);
alter table public.message_reports enable row level security;
grant select on public.message_reports to authenticated;
drop policy if exists "reporter and team read" on public.message_reports;
create policy "reporter and team read" on public.message_reports for select using (reported_by = auth.uid() or public.has_perm('bars'));

-- report a message (case or direct) the reporter can see; its text is copied for the team
create or replace function public.report_message(p_kind text, p_id uuid, p_reason text) returns void
language plpgsql volatile security definer set search_path = public
as $$ declare u uuid; b text; begin
  if p_kind = 'case' then
    select m.sender, m.body into u, b from case_messages m where m.id = p_id and public.in_case_thread(m.case_id, m.client_id);
  else
    select m.sender, m.body into u, b from direct_messages m join lawyer_links l on l.id = m.link_id
      where m.id = p_id and (l.from_id = auth.uid() or l.to_id = auth.uid());
  end if;
  if u is null then raise exception 'not found'; end if;
  insert into message_reports (user_id, message_id, body, reason) values (u, p_id, b, left(coalesce(p_reason, ''), 500));
end $$;

create or replace function public.open_message_reports() returns table(id uuid, user_id uuid, name text, phone text,
  reporter text, body text, reason text, created_at timestamptz)
language sql stable security definer set search_path = public
as $$ select r.id, r.user_id, u.name, u.phone, rp.name, r.body, r.reason, r.created_at
  from message_reports r join profiles u on u.id = r.user_id join profiles rp on rp.id = r.reported_by
  where r.status = 'open' and public.has_perm('bars') order by r.created_at $$;

create or replace function public.close_message_report(p_id uuid) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.has_perm('bars') then raise exception 'not allowed'; end if;
  update message_reports set status = 'closed' where id = p_id;
end $$;

-- 4. Inbox: every thread the user is in, with its last message ----------------------------------------------
create or replace function public.my_threads() returns table(kind text, case_id uuid, client_id uuid, link_id uuid,
  title text, other_name text, last_body text, last_at timestamptz, last_mine boolean)
language sql stable security definer set search_path = public
as $$
  with cm as (
    select distinct on (m.case_id, m.client_id) m.case_id, m.client_id, m.body, m.created_at, m.sender
    from case_messages m where public.in_case_thread(m.case_id, m.client_id)
    order by m.case_id, m.client_id, m.created_at desc
  ), dm as (
    select distinct on (m.link_id) m.link_id, m.body, m.created_at, m.sender
    from direct_messages m join lawyer_links l on l.id = m.link_id
    where (l.from_id = auth.uid() or l.to_id = auth.uid()) and l.status <> 'blocked'
    order by m.link_id, m.created_at desc
  )
  select case when cm.client_id is null then 'team' else 'client' end, cm.case_id, cm.client_id, null::uuid,
    c.title, case when cm.client_id is null then '' when c.lawyer_id = auth.uid() then cl.name else lw.name end,
    cm.body, cm.created_at, cm.sender = auth.uid()
  from cm join cases c on c.id = cm.case_id join profiles lw on lw.id = c.lawyer_id left join profiles cl on cl.id = cm.client_id
  union all
  select 'direct', null, null, dm.link_id, '', o.name, dm.body, dm.created_at, dm.sender = auth.uid()
  from dm join lawyer_links l on l.id = dm.link_id
    join profiles o on o.id = case when l.from_id = auth.uid() then l.to_id else l.from_id end
  order by 8 desc
  limit 200
$$;

-- names of the people writing in a case thread (lawyer, shared lawyers, client)
create or replace function public.thread_names(p_case uuid, p_client uuid) returns table(id uuid, name text)
language sql stable security definer set search_path = public
as $$ select p.id, p.name from profiles p
  where public.in_case_thread(p_case, p_client) and p.id in (
    select m.sender from case_messages m where m.case_id = p_case and m.client_id is not distinct from p_client) $$;

grant execute on function public.in_case_thread(uuid, uuid), public.link_lawyer(text, text), public.decide_link(uuid, text),
  public.my_links(), public.report_message(text, uuid, text), public.open_message_reports(), public.close_message_report(uuid),
  public.my_threads(), public.thread_names(uuid, uuid) to authenticated;
