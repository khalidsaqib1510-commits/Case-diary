-- Phase 51: a lawyer and a client are linked on a case only when both say yes (Irfan, Dec 26 2026).
-- Run after phase50. Safe to run again.
--
-- Rules, enforced here and not only in the app:
-- 1. Either side starts: finds the other by the full ID card number (name and account type only, 20 lookups a day)
--    and sends a request. The link exists only after the other side presses yes.
-- 2. The client's case is the client's own record (follows). The lawyer can never change it, hide it or delete it.
--    When the lawyer deletes their case, removes the client or ends the link, the client keeps the case and its
--    official record, which goes on updating.
-- 3. Either side can end the link at any time without the other's consent; a client can then link a new lawyer.
-- 4. Through a link only the official record (court, number, title, dates, proceedings) reaches the client's case.
--    The client no longer reads the lawyer's case row: notes, papers and client details stay the lawyer's.
-- 5. The lawyer's own date, when it is not the official one, is shown to the client only as "from the lawyer".
-- cases.allowed_cnics is now kept by the server from active links: a lawyer adding a number there only sends a
-- request, and only the link functions can change it. Existing entries become requests the client accepts once.

create table if not exists public.case_links (
  id uuid primary key default gen_random_uuid(),
  case_id uuid,                     -- the lawyer's case (no foreign key: ending survives the case's deletion)
  follow_id uuid,                   -- the client's own record
  lawyer_id uuid not null references public.profiles(id) on delete cascade,
  client_id uuid not null references public.profiles(id) on delete cascade,
  started_by text not null check (started_by in ('lawyer', 'client')),
  status text not null default 'pending' check (status in ('pending', 'active', 'declined', 'ended')),
  created_at timestamptz not null default now(), answered_at timestamptz, ended_at timestamptz, ended_by uuid
);
alter table public.case_links enable row level security;
revoke all on public.case_links from anon, authenticated;
create index if not exists case_links_case on public.case_links(case_id);
create index if not exists case_links_client on public.case_links(client_id, status);
create index if not exists case_links_lawyer on public.case_links(lawyer_id, status);

create table if not exists public.link_lookups (user_id uuid not null, at timestamptz not null default now());
alter table public.link_lookups enable row level security;
revoke all on public.link_lookups from anon, authenticated;

-- 1. find the other side by the full ID card number: only a name, account type and city come back
create or replace function public.link_find_person(p_cnic text, p_want text) returns table(id uuid, name text, role text, city text)
language plpgsql volatile security definer set search_path = public
as $$
declare c text := upper(regexp_replace(coalesce(p_cnic, ''), '[^0-9A-Za-z]', '', 'g'));
begin
  if auth.uid() is null then raise exception 'sign in first'; end if;
  if length(c) < 5 then raise exception 'enter the full ID card number'; end if;
  delete from link_lookups where at < now() - interval '2 days';
  if (select count(*) from link_lookups where user_id = auth.uid() and at > now() - interval '1 day') >= 20 then
    raise exception 'too many searches today, try again tomorrow';
  end if;
  insert into link_lookups(user_id) values (auth.uid());
  return query select p.id, p.name, p.role, coalesce(p.city, '') from profiles p
    where p.cnic = c and p.id <> auth.uid() and p.role = case when p_want = 'lawyer' then 'lawyer' else 'client' end
      and p.status <> 'blocked' and not coalesce(p.is_demo, false)
    limit 1;
end $$;

-- the server's own changes to allowed_cnics pass with app.links_ok
create or replace function public.guard_allowed_cnics() returns trigger language plpgsql security definer set search_path = public
as $$
declare oldl text[] := case when tg_op = 'UPDATE' then coalesce(old.allowed_cnics, '{}') else '{}' end; x text; cl uuid;
begin
  if current_setting('app.links_ok', true) = '1' then return new; end if;
  if exists(select 1 from profiles where id = new.lawyer_id and is_demo) then return new; end if; -- training accounts
  -- a number the lawyer added becomes a request the client must accept
  for x in select unnest(coalesce(new.allowed_cnics, '{}')) except select unnest(oldl) loop
    select id into cl from profiles where cnic = x and role = 'client' and status <> 'blocked' limit 1;
    if cl is not null and not exists(select 1 from case_links l where l.case_id = new.id and l.client_id = cl
         and (l.status in ('pending', 'active') or (l.status = 'declined' and l.answered_at > now() - interval '7 days'))) then
      insert into case_links(case_id, lawyer_id, client_id, started_by) values (new.id, new.lawyer_id, cl, 'lawyer');
    end if;
  end loop;
  new.allowed_cnics := oldl; -- only the link functions change it
  return new;
end $$;
drop trigger if exists guard_allowed_cnics on public.cases;
create trigger guard_allowed_cnics before insert or update of allowed_cnics on public.cases
  for each row execute function public.guard_allowed_cnics();

-- when the lawyer deletes a case, its links end; the client's own records stay as they are
create or replace function public.end_links_of_case() returns trigger language plpgsql security definer set search_path = public
as $$ begin
  update case_links set status = 'ended', ended_at = now(), ended_by = old.lawyer_id
    where case_id = old.id and status in ('pending', 'active');
  update follows set linked_case = null where linked_case = old.id;
  return old;
end $$;
drop trigger if exists end_links_of_case on public.cases;
create trigger end_links_of_case after delete on public.cases for each row execute function public.end_links_of_case();

-- the client no longer reads the lawyer's case row
drop policy if exists "lawyer reads own cases" on public.cases;
create policy "lawyer reads own cases" on public.cases for select using (lawyer_id = auth.uid() or public.is_admin());

-- makes a link active: the client's record gets the official identity of the case, and the server notes the client
create or replace function public.link_activate(p_id uuid) returns void language plpgsql security definer set search_path = public
as $$
declare l case_links; c cases; o official_cases; cl profiles; fid uuid;
begin
  select * into l from case_links where id = p_id;
  select * into c from cases where id = l.case_id;
  if c.id is null then raise exception 'the lawyer''s case is not there any more'; end if;
  select * into cl from profiles where id = l.client_id;
  if c.official_case_id is not null then select * into o from official_cases where id = c.official_case_id; end if;
  fid := l.follow_id;
  if fid is null or not exists(select 1 from follows where id = fid and client_id = l.client_id) then
    insert into follows(client_id, court_type, case_no, case_year, title, court_name, district, court_id, next_date, stage, history, linked_case)
    values (l.client_id, c.court_type,
      coalesce(nullif(o.case_no, ''), nullif(c.case_no, ''), '?' || to_hex((extract(epoch from now()) * 1000)::bigint)),
      coalesce(nullif(o.case_year, ''), c.case_year),
      coalesce(nullif(o.title, ''), c.title), coalesce(nullif(o.court_name, ''), c.court_name), coalesce(nullif(o.district, ''), c.district),
      coalesce(o.court_id, c.court_id), coalesce(o.next_date, ''), coalesce(o.stage, ''), coalesce(o.history, '[]'::jsonb), c.id)
    returning id into fid;
  else
    -- the official record corrects what was typed by hand; the person's own notes and history stay
    update follows set linked_case = c.id,
      case_no = case when o.id is not null and o.case_no <> '' then o.case_no else case_no end,
      case_year = case when o.id is not null and o.case_year <> '' then o.case_year else case_year end,
      court_name = case when o.id is not null and o.court_name <> '' then o.court_name else court_name end,
      district = case when o.id is not null and o.district <> '' then o.district else district end,
      court_id = case when o.id is not null and o.court_id is not null then o.court_id else court_id end,
      title = case when o.id is not null and o.title <> '' then o.title else title end,
      next_date = case when o.id is not null and o.next_date <> '' and (next_date = '' or next_date < o.next_date) then o.next_date else next_date end
    where id = fid;
  end if;
  update case_links set status = 'active', follow_id = fid, answered_at = now() where id = p_id;
  perform set_config('app.links_ok', '1', true);
  update cases set allowed_cnics = array_append(array_remove(allowed_cnics, cl.cnic), cl.cnic) where id = c.id and cl.cnic <> '';
  perform set_config('app.links_ok', '0', true);
end $$;
revoke all on function public.link_activate(uuid) from public, anon, authenticated;

-- either side asks; p_case for a lawyer, p_follow for a client
create or replace function public.link_request(p_case uuid, p_follow uuid, p_other uuid) returns uuid language plpgsql security definer set search_path = public
as $$
declare rid uuid; lw uuid;
begin
  if p_case is not null then
    select lawyer_id into lw from cases where id = p_case and (lawyer_id = auth.uid() or lawyer_id = public.clerk_lawyer());
    if lw is null then raise exception 'not your case'; end if;
    if not exists(select 1 from profiles where id = p_other and role = 'client') then raise exception 'not a public account'; end if;
    select id into rid from case_links where case_id = p_case and client_id = p_other and status in ('pending', 'active');
    if rid is null then
      insert into case_links(case_id, lawyer_id, client_id, started_by) values (p_case, lw, p_other, 'lawyer') returning id into rid;
    end if;
  else
    if not exists(select 1 from follows where id = p_follow and client_id = auth.uid()) then raise exception 'not your case'; end if;
    if not exists(select 1 from profiles where id = p_other and role = 'lawyer') then raise exception 'not a lawyer'; end if;
    if (select count(*) from case_links where client_id = auth.uid() and started_by = 'client' and created_at > now() - interval '1 day') >= 10 then
      raise exception 'too many requests today';
    end if;
    select id into rid from case_links where follow_id = p_follow and lawyer_id = p_other and status in ('pending', 'active');
    if rid is null then
      insert into case_links(follow_id, lawyer_id, client_id, started_by) values (p_follow, p_other, auth.uid(), 'client') returning id into rid;
    end if;
  end if;
  return rid;
end $$;

-- the other side says yes. A client picks one of their own records (or none: a new one is made from the official
-- record). A lawyer picks one of their cases (or none: a new diary entry is made from the client's case details).
create or replace function public.link_accept(p_id uuid, p_target uuid) returns void language plpgsql security definer set search_path = public
as $$
declare l case_links; f follows; cl profiles; nid uuid;
begin
  select * into l from case_links where id = p_id and status = 'pending';
  if l.id is null then raise exception 'not found'; end if;
  if l.started_by = 'lawyer' then
    if l.client_id <> auth.uid() then raise exception 'not allowed'; end if;
    if p_target is not null then
      if not exists(select 1 from follows where id = p_target and client_id = auth.uid()) then raise exception 'not your case'; end if;
      if exists(select 1 from case_links where follow_id = p_target and lawyer_id = l.lawyer_id and status = 'active' and id <> p_id) then
        raise exception 'this lawyer is already linked to that case';
      end if;
      update case_links set follow_id = p_target where id = p_id;
    end if;
  else
    if l.lawyer_id <> auth.uid() then raise exception 'not allowed'; end if;
    if p_target is not null then
      if not exists(select 1 from cases where id = p_target and lawyer_id = auth.uid()) then raise exception 'not your case'; end if;
      nid := p_target;
    else
      select * into f from follows where id = l.follow_id;
      select * into cl from profiles where id = l.client_id;
      insert into cases(lawyer_id, title, case_no, case_year, court_type, district, court_name, court_id, client_name, client_phone, client_cnic)
      values (auth.uid(), coalesce(nullif(f.title, ''), cl.name), case when f.case_no like '?%' then '' else f.case_no end, f.case_year,
        f.court_type, f.district, f.court_name, f.court_id, cl.name, cl.phone, cl.cnic)
      returning id into nid;
    end if;
    if exists(select 1 from case_links where follow_id = l.follow_id and lawyer_id = l.lawyer_id and status = 'active' and id <> p_id) then
      raise exception 'this lawyer is already linked to that case';
    end if;
    update case_links set case_id = nid where id = p_id;
  end if;
  perform public.link_activate(p_id);
end $$;

create or replace function public.link_decline(p_id uuid) returns void language plpgsql security definer set search_path = public
as $$ begin
  update case_links set status = 'declined', answered_at = now()
  where id = p_id and status = 'pending'
    and ((started_by = 'lawyer' and client_id = auth.uid()) or (started_by = 'client' and lawyer_id = auth.uid()));
end $$;

-- either side ends a link (or takes back a request) without the other's consent
create or replace function public.link_end(p_id uuid) returns void language plpgsql security definer set search_path = public
as $$
declare l case_links; cn text;
begin
  select * into l from case_links where id = p_id and status in ('pending', 'active')
    and (client_id = auth.uid() or lawyer_id = auth.uid() or lawyer_id = public.clerk_lawyer());
  if l.id is null then raise exception 'not found'; end if;
  update case_links set status = 'ended', ended_at = now(), ended_by = auth.uid() where id = p_id;
  if l.status = 'active' then
    select cnic into cn from profiles where id = l.client_id;
    perform set_config('app.links_ok', '1', true);
    update cases set allowed_cnics = array_remove(allowed_cnics, cn) where id = l.case_id;
    perform set_config('app.links_ok', '0', true);
    update follows set linked_case = null where id = l.follow_id and linked_case = l.case_id;
  end if;
end $$;

-- my links and requests, both ways. The client sees from the lawyer's case only its dates and stage.
create or replace function public.my_case_links() returns table(id uuid, status text, started_by text, mine_started boolean,
  case_id uuid, follow_id uuid, other_id uuid, other_name text, other_phone text, title text,
  lawyer_next text, lawyer_stage text, official_next text, created_at timestamptz)
language sql stable security definer set search_path = public
as $$
  select l.id, l.status, l.started_by,
    (l.started_by = 'lawyer') = (l.lawyer_id = auth.uid() or l.lawyer_id = public.clerk_lawyer()),
    l.case_id, case when l.client_id = auth.uid() then l.follow_id end,
    case when l.client_id = auth.uid() then l.lawyer_id else l.client_id end,
    p.name, case when l.status = 'active' then p.phone else '' end,
    case when l.client_id = auth.uid() then coalesce(nullif(o.title, ''), c.title, '') else coalesce(nullif(f.title, ''), f.case_no, '') end,
    case when l.client_id = auth.uid() and l.status = 'active' then coalesce(c.next_date, '') else '' end,
    case when l.client_id = auth.uid() and l.status = 'active' then coalesce(c.stage, '') else '' end,
    coalesce(o.next_date, ''), l.created_at
  from case_links l
  join profiles p on p.id = case when l.client_id = auth.uid() then l.lawyer_id else l.client_id end
  left join cases c on c.id = l.case_id
  left join official_cases o on o.id = c.official_case_id
  left join follows f on f.id = l.follow_id
  where l.status in ('pending', 'active')
    and (l.client_id = auth.uid() or l.lawyer_id = auth.uid() or l.lawyer_id = public.clerk_lawyer())
  order by l.created_at desc
$$;

-- the old flows keep working, now as two-sided links:
-- a client's case sent to a lawyer and adopted by the lawyer (both said yes)
create or replace function public.adopt_follow(p_follow uuid) returns uuid
language plpgsql volatile security definer set search_path = public
as $$ declare f follows; me profiles; lid uuid; nid uuid; begin
  select * into me from profiles where id = auth.uid();
  if not public.is_approved_lawyer() then raise exception 'only lawyers'; end if;
  select * into f from follows where id = p_follow
    and (sent_to = me.id or regexp_replace(lawyer_phone, '\D', '', 'g') = me.phone);
  if f.id is null then raise exception 'not found'; end if;
  insert into case_links(follow_id, lawyer_id, client_id, started_by) values (f.id, me.id, f.client_id, 'client') returning id into lid;
  perform public.link_accept(lid, null);
  select case_id into nid from case_links where id = lid;
  update lawyer_requests set status = 'accepted', decided_at = now()
  where client_id = f.client_id and lawyer_id = me.id and status = 'pending';
  return nid;
end $$;

-- a client's connect request accepted with chosen cases (the client asked first)
create or replace function public.decide_lawyer_request(p_id uuid, p_ok boolean, p_cases uuid[]) returns void
language plpgsql volatile security definer set search_path = public
as $$ declare r lawyer_requests; cid uuid; lid uuid; begin
  select * into r from lawyer_requests where id = p_id and lawyer_id = auth.uid();
  if r.id is null then raise exception 'not allowed'; end if;
  update lawyer_requests set status = case when p_ok then 'accepted' else 'rejected' end, decided_at = now() where id = p_id;
  if p_ok then
    for cid in select x from unnest(coalesce(p_cases, '{}')) x where exists(select 1 from cases where id = x and lawyer_id = auth.uid()) loop
      if not exists(select 1 from case_links where case_id = cid and client_id = r.client_id and status = 'active') then
        insert into case_links(case_id, lawyer_id, client_id, started_by) values (cid, auth.uid(), r.client_id, 'client') returning id into lid;
        perform public.link_activate(lid);
      end if;
    end loop;
  end if;
end $$;

-- existing allowed numbers become requests the client accepts once (nothing shows until then)
do $$
declare c record; x text; cl uuid;
begin
  for c in select id, lawyer_id, allowed_cnics from cases where cardinality(allowed_cnics) > 0
           and not exists(select 1 from profiles p where p.id = cases.lawyer_id and p.is_demo) loop
    foreach x in array c.allowed_cnics loop
      select id into cl from profiles where cnic = x and role = 'client' limit 1;
      if cl is not null and not exists(select 1 from case_links l where l.case_id = c.id and l.client_id = cl) then
        insert into case_links(case_id, lawyer_id, client_id, started_by) values (c.id, c.lawyer_id, cl, 'lawyer');
      end if;
    end loop;
    if not exists(select 1 from case_links l where l.case_id = c.id and l.status = 'active') then
      perform set_config('app.links_ok', '1', true);
      update cases set allowed_cnics = '{}' where id = c.id;
      perform set_config('app.links_ok', '0', true);
    end if;
  end loop;
end $$;

revoke all on function public.link_find_person(text, text), public.link_request(uuid, uuid, uuid), public.link_accept(uuid, uuid),
  public.link_decline(uuid), public.link_end(uuid), public.my_case_links(), public.guard_allowed_cnics(), public.end_links_of_case() from public, anon;
grant execute on function public.link_find_person(text, text), public.link_request(uuid, uuid, uuid), public.link_accept(uuid, uuid),
  public.link_decline(uuid), public.link_end(uuid), public.my_case_links() to authenticated, service_role;
