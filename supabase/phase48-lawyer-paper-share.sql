-- Phase 48: a lawyer may share one case's court papers with the team, by their own choice per case (Irfan, Dec 25 2026).
-- Run after phase47. Safe to run again.
-- Off by default. Only the papers the lawyer ticks are uploaded (orders, petitions, statements). Private notes, client
-- names and numbers and anything not ticked never leave the phone. The lawyer can withdraw, which deletes the copies.
-- A person's own case shared this way goes straight onto the watch list (no one else is told).
-- The team can ask for papers from a case on its watch list; the lawyer accepts or declines. The team does not learn
-- which lawyer holds the case unless that lawyer accepts.

alter table public.help_shares alter column follow_id drop not null;
alter table public.help_shares add column if not exists case_id uuid;
alter table public.help_shares add column if not exists kind text not null default 'follow';
create unique index if not exists help_shares_case on public.help_shares(user_id, case_id) where case_id is not null;

create or replace function public.help_share_case_save(p_case uuid, p_title text, p_case_no text, p_court text, p_portal text,
  p_message text, p_files jsonb) returns uuid language plpgsql security definer set search_path = public
as $$
declare rid uuid;
begin
  if auth.uid() is null then raise exception 'sign in first'; end if;
  if not exists(select 1 from cases c where c.id = p_case and c.lawyer_id = auth.uid()) then raise exception 'not your case'; end if;
  if exists(select 1 from jsonb_array_elements(coalesce(p_files, '[]'::jsonb)) e
            where split_part(e->>'path', '/', 1) <> auth.uid()::text) then raise exception 'bad file'; end if;
  select id into rid from help_shares where user_id = auth.uid() and case_id = p_case;
  if rid is null then
    insert into help_shares(user_id, case_id, kind) values (auth.uid(), p_case, 'case') returning id into rid;
  end if;
  update help_shares set title = left(coalesce(p_title, ''), 300), case_no = left(coalesce(p_case_no, ''), 40),
    court = left(coalesce(p_court, ''), 300),
    portal_id = case when coalesce(p_portal, '') like 'https://dsj.punjab.gov.pk/casedetail/%' then p_portal else '' end,
    message = left(coalesce(p_message, ''), 2000), files = coalesce(p_files, '[]'::jsonb), consent_at = now()
  where id = rid;
  update paper_requests set status = 'accepted', answered_at = now()
    where user_id = auth.uid() and case_id = p_case and status = 'pending';
  return rid;
end $$;

-- the team's requests for papers, one row per account that holds the watched case
create table if not exists public.paper_requests (
  id uuid primary key default gen_random_uuid(),
  watched_id uuid not null references public.watched_cases(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  case_id uuid not null,
  status text not null default 'pending' check (status in ('pending', 'accepted', 'declined')),
  note text not null default '', asked_by uuid, created_at timestamptz not null default now(), answered_at timestamptz,
  unique (watched_id, case_id)
);
alter table public.paper_requests enable row level security;
revoke all on public.paper_requests from anon, authenticated;

-- returns how many lawyers were asked (never who)
create or replace function public.team_request_papers(p_watched uuid, p_note text) returns int language plpgsql security definer set search_path = public
as $$
declare pid text; n int;
begin
  if not public.team_can_watch() then raise exception 'not allowed'; end if;
  select portal_id into pid from watched_cases where id = p_watched;
  if coalesce(pid, '') = '' then return 0; end if;
  insert into paper_requests(watched_id, user_id, case_id, note, asked_by)
  select p_watched, c.lawyer_id, c.id, left(coalesce(p_note, ''), 500), auth.uid()
  from cases c join official_cases o on o.id = c.official_case_id
  where o.portal_id = pid and c.lawyer_id is not null
  on conflict (watched_id, case_id) do update set status = case when paper_requests.status = 'declined' then 'pending' else paper_requests.status end,
    note = excluded.note, created_at = case when paper_requests.status = 'declined' then now() else paper_requests.created_at end;
  get diagnostics n = row_count;
  return n;
end $$;

create or replace function public.team_paper_request_counts() returns table(watched_id uuid, pending int, accepted int, declined int)
language sql stable security definer set search_path = public
as $$ select watched_id, count(*) filter (where status = 'pending')::int, count(*) filter (where status = 'accepted')::int,
    count(*) filter (where status = 'declined')::int
  from paper_requests where public.team_can_watch() group by watched_id $$;

create or replace function public.my_paper_requests() returns table(id uuid, case_id uuid, note text, created_at timestamptz)
language sql stable security definer set search_path = public
as $$ select id, case_id, note, created_at from paper_requests where user_id = auth.uid() and status = 'pending' $$;

create or replace function public.paper_request_decline(p_id uuid) returns void language plpgsql security definer set search_path = public
as $$ begin
  update paper_requests set status = 'declined', answered_at = now() where id = p_id and user_id = auth.uid();
end $$;


-- A person's own "have the team check my case": sharing also puts the case on the team's watch list at once.
-- Nobody else (the lawyer included) is told. Withdrawing takes it off again, unless the team had added it themselves.
create or replace function public.help_share_save(p_follow uuid, p_title text, p_case_no text, p_court text, p_portal text,
  p_message text, p_files jsonb) returns uuid language plpgsql security definer set search_path = public
as $$
declare rid uuid; pid text := case when coalesce(p_portal, '') like 'https://dsj.punjab.gov.pk/casedetail/%' then p_portal else '' end;
begin
  if auth.uid() is null then raise exception 'sign in first'; end if;
  if not exists(select 1 from follows f where f.id = p_follow and f.client_id = auth.uid()) then raise exception 'not your case'; end if;
  if exists(select 1 from jsonb_array_elements(coalesce(p_files, '[]'::jsonb)) e
            where split_part(e->>'path', '/', 1) <> auth.uid()::text) then raise exception 'bad file'; end if;
  insert into help_shares(user_id, follow_id, title, case_no, court, portal_id, message, files)
  values (auth.uid(), p_follow, left(coalesce(p_title, ''), 300), left(coalesce(p_case_no, ''), 40), left(coalesce(p_court, ''), 300),
    pid, left(coalesce(p_message, ''), 2000), coalesce(p_files, '[]'::jsonb))
  on conflict (user_id, follow_id) do update set title = excluded.title, case_no = excluded.case_no, court = excluded.court,
    portal_id = excluded.portal_id, message = excluded.message, files = excluded.files, consent_at = now()
  returning id into rid;
  if pid <> '' then
    insert into watched_cases(portal_id, title, case_no, court, help_id, added_by)
    values (pid, left(coalesce(p_title, ''), 300), left(coalesce(p_case_no, ''), 40), left(coalesce(p_court, ''), 300), rid, auth.uid())
    on conflict (portal_id) where portal_id <> '' do update set help_id = coalesce(watched_cases.help_id, excluded.help_id);
  elsif not exists(select 1 from watched_cases where help_id = rid) then
    insert into watched_cases(title, case_no, court, help_id, added_by)
    values (left(coalesce(p_title, ''), 300), left(coalesce(p_case_no, ''), 40), left(coalesce(p_court, ''), 300), rid, auth.uid());
  end if;
  update help_shares set status = 'watching' where id = rid and status = 'new';
  return rid;
end $$;

-- the team's list now says whether a share came from a lawyer's case or a person's own case
drop function if exists public.team_help_list();
create function public.team_help_list() returns table(id uuid, user_id uuid, name text, phone text, title text, case_no text,
  court text, portal_id text, message text, files jsonb, status text, consent_at timestamptz, kind text)
language sql stable security definer set search_path = public
as $$ select h.id, h.user_id, p.name, p.phone, h.title, h.case_no, h.court, h.portal_id, h.message, h.files, h.status, h.consent_at, h.kind
  from help_shares h join profiles p on p.id = h.user_id where public.team_can_watch() order by h.consent_at desc $$;

-- withdrawing a lawyer's share also sets the request back so it is not shown as accepted
create or replace function public.help_share_withdraw(p_id uuid) returns void language plpgsql security definer set search_path = public
as $$
declare cid uuid;
begin
  delete from help_shares where id = p_id and user_id = auth.uid() returning case_id into cid;
  if cid is not null then
    update paper_requests set status = 'declined', answered_at = now() where user_id = auth.uid() and case_id = cid;
  end if;
  delete from watched_cases where help_id = p_id and added_by = auth.uid();
  update watched_cases set help_id = null where help_id = p_id;
end $$;

revoke all on function public.help_share_save(uuid, text, text, text, text, text, jsonb), public.help_share_case_save(uuid, text, text, text, text, text, jsonb), public.team_request_papers(uuid, text),
  public.team_paper_request_counts(), public.my_paper_requests(), public.paper_request_decline(uuid), public.team_help_list(),
  public.help_share_withdraw(uuid) from public, anon;
grant execute on function public.help_share_save(uuid, text, text, text, text, text, jsonb), public.help_share_case_save(uuid, text, text, text, text, text, jsonb), public.team_request_papers(uuid, text),
  public.team_paper_request_counts(), public.my_paper_requests(), public.paper_request_decline(uuid), public.team_help_list(),
  public.help_share_withdraw(uuid) to authenticated, service_role;
