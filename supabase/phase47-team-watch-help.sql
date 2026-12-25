-- Phase 47: cases the team keeps an eye on, and help requests (Irfan, Dec 25 2026). Run after phase46. Safe to run again.
--
-- 1. Watched cases: the team adds a case found on the official Punjab site (a team member solves the site's math
--    question). Only what the official site shows publicly is kept: title, number, court, dates, stages and orders.
--    Nothing is taken from any lawyer's or person's own entries.
-- 2. Help requests: a person who wants the team's help shares their own case and chosen papers with the team, by
--    clear consent. They can withdraw at any time, which deletes the shared copies.

-- 1. Watched cases -----------------------------------------------------------------------------------------------
create table if not exists public.watched_cases (
  id uuid primary key default gen_random_uuid(),
  portal_id text not null default '',
  district text not null default '', court text not null default '',
  case_no text not null default '', case_year text not null default '', category text not null default '',
  title text not null default '', status text not null default '', stage text not null default '',
  next_date text not null default '', instituted text not null default '',
  history jsonb not null default '[]'::jsonb, warning text not null default '', note text not null default '',
  help_id uuid, added_by uuid, created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  checked_at timestamptz
);
alter table public.watched_cases enable row level security;
revoke all on public.watched_cases from anon, authenticated;
create unique index if not exists watched_cases_portal on public.watched_cases(portal_id) where portal_id <> '';

create or replace function public.team_can_watch() returns boolean language sql stable security definer set search_path = public
as $$ select public.has_perm('public') or public.has_perm('lawyers') or public.has_perm('search') $$;

create or replace function public.watched_list() returns setof public.watched_cases language sql stable security definer set search_path = public
as $$ select * from watched_cases where public.team_can_watch() order by (warning <> '') desc, next_date, created_at desc $$;

-- add or refresh one case from its official page (the same page address updates the same row)
create or replace function public.watched_save(p jsonb) returns uuid language plpgsql security definer set search_path = public
as $$
declare rid uuid; pid text := coalesce(p->>'portal_id', '');
begin
  if not public.team_can_watch() then raise exception 'not allowed'; end if;
  if pid <> '' and pid not like 'https://dsj.punjab.gov.pk/casedetail/%' then raise exception 'not an official case page'; end if;
  select id into rid from watched_cases where (pid <> '' and portal_id = pid) or id = nullif(p->>'id', '')::uuid limit 1;
  if rid is null then
    insert into watched_cases(portal_id, added_by, help_id) values (pid, auth.uid(), nullif(p->>'help_id', '')::uuid) returning id into rid;
  end if;
  update watched_cases set
    portal_id = coalesce(nullif(pid, ''), portal_id),
    district = coalesce(nullif(p->>'district', ''), district), court = coalesce(nullif(p->>'court', ''), court),
    case_no = coalesce(nullif(p->>'case_no', ''), case_no), case_year = coalesce(nullif(p->>'case_year', ''), case_year),
    category = coalesce(nullif(p->>'category', ''), category), title = coalesce(nullif(p->>'title', ''), title),
    status = coalesce(nullif(p->>'status', ''), status), stage = coalesce(nullif(p->>'stage', ''), stage),
    next_date = coalesce(nullif(p->>'next_date', ''), next_date), instituted = coalesce(nullif(p->>'instituted', ''), instituted),
    history = case when jsonb_typeof(p->'history') = 'array' and jsonb_array_length(p->'history') > 0 then p->'history' else history end,
    warning = coalesce(p->>'warning', warning),
    updated_at = now(), checked_at = case when p ? 'checked' then now() else checked_at end
  where id = rid;
  return rid;
end $$;

create or replace function public.watched_note(p_id uuid, p_note text) returns void language plpgsql security definer set search_path = public
as $$ begin
  if not public.team_can_watch() then raise exception 'not allowed'; end if;
  update watched_cases set note = left(coalesce(p_note, ''), 2000), updated_at = now() where id = p_id;
end $$;

create or replace function public.watched_remove(p_id uuid) returns void language plpgsql security definer set search_path = public
as $$ begin
  if not public.team_can_watch() then raise exception 'not allowed'; end if;
  delete from watched_cases where id = p_id;
end $$;

-- 2. Help requests -----------------------------------------------------------------------------------------------
create table if not exists public.help_shares (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  follow_id uuid not null,
  title text not null default '', case_no text not null default '', court text not null default '',
  portal_id text not null default '', message text not null default '',
  files jsonb not null default '[]'::jsonb, -- [{path, name, hearing}] in the private bucket team-help
  status text not null default 'new' check (status in ('new', 'seen', 'watching', 'closed')),
  consent_at timestamptz not null default now(), created_at timestamptz not null default now(),
  unique (user_id, follow_id)
);
alter table public.help_shares enable row level security;
revoke all on public.help_shares from anon, authenticated;

create or replace function public.help_share_save(p_follow uuid, p_title text, p_case_no text, p_court text, p_portal text,
  p_message text, p_files jsonb) returns uuid language plpgsql security definer set search_path = public
as $$
declare rid uuid;
begin
  if auth.uid() is null then raise exception 'sign in first'; end if;
  if not exists(select 1 from follows f where f.id = p_follow and f.client_id = auth.uid()) then raise exception 'not your case'; end if;
  -- every shared file must sit in the person's own folder
  if exists(select 1 from jsonb_array_elements(coalesce(p_files, '[]'::jsonb)) e
            where split_part(e->>'path', '/', 1) <> auth.uid()::text) then raise exception 'bad file'; end if;
  insert into help_shares(user_id, follow_id, title, case_no, court, portal_id, message, files)
  values (auth.uid(), p_follow, left(coalesce(p_title, ''), 300), left(coalesce(p_case_no, ''), 40), left(coalesce(p_court, ''), 300),
    case when coalesce(p_portal, '') like 'https://dsj.punjab.gov.pk/casedetail/%' then p_portal else '' end,
    left(coalesce(p_message, ''), 2000), coalesce(p_files, '[]'::jsonb))
  on conflict (user_id, follow_id) do update set title = excluded.title, case_no = excluded.case_no, court = excluded.court,
    portal_id = excluded.portal_id, message = excluded.message, files = excluded.files, consent_at = now()
  returning id into rid;
  return rid;
end $$;

create or replace function public.my_help_shares() returns setof public.help_shares language sql stable security definer set search_path = public
as $$ select * from help_shares where user_id = auth.uid() $$;

-- withdrawing removes the row; the app deletes the shared copies from the bucket first
create or replace function public.help_share_withdraw(p_id uuid) returns void language plpgsql security definer set search_path = public
as $$ begin
  delete from help_shares where id = p_id and user_id = auth.uid();
  update watched_cases set help_id = null where help_id = p_id;
end $$;

create or replace function public.team_help_list() returns table(id uuid, user_id uuid, name text, phone text, title text, case_no text,
  court text, portal_id text, message text, files jsonb, status text, consent_at timestamptz)
language sql stable security definer set search_path = public
as $$ select h.id, h.user_id, p.name, p.phone, h.title, h.case_no, h.court, h.portal_id, h.message, h.files, h.status, h.consent_at
  from help_shares h join profiles p on p.id = h.user_id where public.team_can_watch() order by h.consent_at desc $$;

create or replace function public.team_help_status(p_id uuid, p_status text) returns void language plpgsql security definer set search_path = public
as $$ begin
  if not public.team_can_watch() then raise exception 'not allowed'; end if;
  update help_shares set status = p_status where id = p_id;
end $$;

-- private bucket: a person uploads into their own folder; the person and the team can read; the person deletes
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('team-help', 'team-help', false, 20 * 1024 * 1024, array['application/pdf', 'image/jpeg', 'image/png'])
on conflict (id) do nothing;
drop policy if exists "person uploads help files" on storage.objects;
create policy "person uploads help files" on storage.objects for insert to authenticated
  with check (bucket_id = 'team-help' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "person and team read help files" on storage.objects;
create policy "person and team read help files" on storage.objects for select to authenticated
  using (bucket_id = 'team-help' and ((storage.foldername(name))[1] = auth.uid()::text or public.team_can_watch()));
drop policy if exists "person deletes help files" on storage.objects;
create policy "person deletes help files" on storage.objects for delete to authenticated
  using (bucket_id = 'team-help' and (storage.foldername(name))[1] = auth.uid()::text);

revoke all on function public.team_can_watch(), public.watched_list(), public.watched_save(jsonb), public.watched_note(uuid, text),
  public.watched_remove(uuid), public.help_share_save(uuid, text, text, text, text, text, jsonb), public.my_help_shares(),
  public.help_share_withdraw(uuid), public.team_help_list(), public.team_help_status(uuid, text) from public, anon;
grant execute on function public.team_can_watch(), public.watched_list(), public.watched_save(jsonb), public.watched_note(uuid, text),
  public.watched_remove(uuid), public.help_share_save(uuid, text, text, text, text, text, jsonb), public.my_help_shares(),
  public.help_share_withdraw(uuid), public.team_help_list(), public.team_help_status(uuid, text) to authenticated, service_role;
