-- Phase 40: one official record per case, shared by every account that has the case (Irfan, Dec 19 2026).
-- Run after phase39-tehsils-case-types.sql. Safe to run again.
--
-- A case can have several lawyers and hundreds or thousands of parties, each adding it from their own account.
-- The hearing date, stage, proceedings and judge are kept once, in official_cases (key: district + court +
-- case number + year). Every lawyer's case and every public follow with that key links to it.
-- Each account keeps its own side (plaintiff / defendant / other), own lawyer, own notes, files and reminders,
-- and linked accounts never see each other. Only the official source changes the shared record: the team
-- (from the official site, the daily update) or the approved judge / staff of that court on the app. When it
-- changes, every linked account's next date moves with it in one step, unless the person wrote a later date of
-- their own (the app then shows the difference in amber).

-- 1. The shared record --------------------------------------------------------------------------------------------
create table if not exists public.official_cases (
  id uuid primary key default gen_random_uuid(),
  case_key text not null unique,
  country text not null default 'PK',
  district text not null default '',
  court_id uuid references public.courts(id) on delete set null,
  court_name text not null default '',
  case_no text not null default '',
  case_year text not null default '',
  case_nature text not null default '',
  title text not null default '',
  next_date text not null default '',
  stage text not null default '',
  last_proc text not null default '',
  judge text not null default '',
  history jsonb not null default '[]'::jsonb,
  portal_id text not null default '',
  updated_by_kind text not null default '',      -- '', 'team', 'court'
  updated_at timestamptz,
  created_at timestamptz not null default now()
);
alter table public.official_cases enable row level security;
revoke all on public.official_cases from anon, authenticated;

alter table public.cases add column if not exists official_case_id uuid references public.official_cases(id) on delete set null;
alter table public.cases add column if not exists our_side text not null default '';
alter table public.follows add column if not exists official_case_id uuid references public.official_cases(id) on delete set null;
alter table public.follows add column if not exists party_side text not null default '';
alter table public.cases add column if not exists official_unlinked boolean not null default false;
alter table public.follows add column if not exists official_unlinked boolean not null default false;
create index if not exists cases_official on public.cases(official_case_id);
create index if not exists follows_official on public.follows(official_case_id);

-- the key: the court on the app (or district + court name), case number, year
create or replace function public.case_key(p_district text, p_court_id uuid, p_court_name text, p_no text, p_year text)
returns text language sql immutable set search_path = public
as $$ select case
  when coalesce(regexp_replace(upper(p_no), '[^0-9A-Z]', '', 'g'), '') = '' or left(coalesce(p_no, ''), 1) = '?' then null
  when p_court_id is null and coalesce(trim(p_court_name), '') = '' then null
  else coalesce('c:' || p_court_id::text,   -- a court on the app is the same court whichever district name was picked
         lower(regexp_replace(coalesce(p_district, ''), '\s+', '', 'g')) || '|' || lower(regexp_replace(p_court_name, '[^[:alnum:]]', '', 'g'))) || '|' ||
       regexp_replace(upper(p_no), '[^0-9A-Z]', '', 'g') || '|' || regexp_replace(coalesce(p_year, ''), '[^0-9]', '', 'g')
  end $$;

drop function if exists public.link_case(text, uuid);
drop function if exists public.unlink_case(text, uuid);

-- 2. Linking ------------------------------------------------------------------------------------------------------
-- Every case and follow links itself when saved: same court + number + year = same record, whoever adds it.
create or replace function public.official_find_or_make(p_row jsonb, p_nature text) returns uuid
language plpgsql volatile security definer set search_path = public
as $$
declare k text; o uuid;
begin
  k := public.case_key(p_row->>'district', nullif(p_row->>'court_id', '')::uuid, p_row->>'court_name', p_row->>'case_no', p_row->>'case_year');
  if k is null then return null; end if;
  select id into o from official_cases where case_key = k;
  if o is null then
    insert into official_cases (case_key, country, district, court_id, court_name, case_no, case_year, case_nature, title)
    values (k, coalesce((select country from profiles where id = auth.uid()), 'PK'), coalesce(p_row->>'district', ''),
      nullif(p_row->>'court_id', '')::uuid, coalesce(p_row->>'court_name', ''), coalesce(p_row->>'case_no', ''),
      coalesce(p_row->>'case_year', ''), coalesce(p_nature, ''), coalesce(p_row->>'title', ''))
    on conflict (case_key) do nothing returning id into o;
    if o is null then select id into o from official_cases where case_key = k; end if;
  end if;
  return o;
end $$;

create or replace function public.official_link_row() returns trigger language plpgsql security definer set search_path = public
as $$
declare j jsonb := to_jsonb(new); oj jsonb;
begin
  if new.official_unlinked then new.official_case_id := null; return new; end if;
  if tg_op = 'UPDATE' then
    oj := to_jsonb(old);
    if new.official_case_id is not null and old.official_case_id is not distinct from new.official_case_id
       and j->>'district' is not distinct from oj->>'district' and j->>'court_id' is not distinct from oj->>'court_id'
       and j->>'court_name' is not distinct from oj->>'court_name' and j->>'case_no' is not distinct from oj->>'case_no'
       and j->>'case_year' is not distinct from oj->>'case_year' then
      return new;
    end if;
  end if;
  new.official_case_id := public.official_find_or_make(j, coalesce(j->>'case_category', j->>'case_nature', ''));
  return new;
end $$;
drop trigger if exists official_link on public.cases;
create trigger official_link before insert or update on public.cases for each row execute function public.official_link_row();
drop trigger if exists official_link on public.follows;
create trigger official_link before insert or update on public.follows for each row execute function public.official_link_row();

-- a person takes their case off the shared record (their own copy stays), or joins it again
create or replace function public.unlink_case(p_kind text, p_id uuid, p_unlink boolean default true) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if p_kind = 'case' then
    update cases set official_unlinked = p_unlink where id = p_id and (lawyer_id = auth.uid() or lawyer_id = public.clerk_lawyer());
  else
    update follows set official_unlinked = p_unlink where id = p_id and client_id = auth.uid();
  end if;
end $$;

-- cases already on the app join their records now
update public.cases set official_unlinked = official_unlinked where official_case_id is null;
update public.follows set official_unlinked = official_unlinked where official_case_id is null;

-- 3. Reading: only what I am linked to. No list of who else has the case. ---------------------------------------
create or replace function public.my_official_cases() returns table(id uuid, next_date text, stage text, last_proc text,
  judge text, history jsonb, case_nature text, updated_by_kind text, updated_at timestamptz)
language sql stable security definer set search_path = public
as $$ select o.id, o.next_date, o.stage, o.last_proc, o.judge, o.history, o.case_nature, o.updated_by_kind, o.updated_at
  from official_cases o
  where o.id in (
    select official_case_id from cases where official_case_id is not null
      and (lawyer_id = auth.uid() or lawyer_id = public.clerk_lawyer() or public.my_cnic() = any(allowed_cnics) or public.has_case_share(id, false))
    union select official_case_id from follows where official_case_id is not null and client_id = auth.uid()) $$;

-- 4. Updating from the official source -----------------------------------------------------------------------------
-- The team (courts or search permission: the daily official update) or the approved judge / staff of the court.
-- Every linked case and follow moves to the new date in one step, unless its own date is later than the new one
-- and different from the old official date (a date the person set themselves).
create or replace function public.official_case_update(p_id uuid, p_next text, p_stage text, p_proc text, p_judge text,
  p_portal_id text default null) returns int
language plpgsql volatile security definer set search_path = public
as $$
declare o record; who text; n1 int; n2 int; d text;
begin
  select * into o from official_cases where id = p_id;
  if not found then raise exception 'not found'; end if;
  if public.has_perm('courts') or public.has_perm('search') then who := 'team';
  elsif o.court_id is not null and exists(select 1 from court_members m where m.court_id = o.court_id
      and m.user_id = auth.uid() and m.status = 'approved') then who := 'court';
  else raise exception 'only the official source can change the shared record'; end if;
  d := coalesce(nullif(trim(p_next), ''), o.next_date);
  if d <> '' and d !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'date must be YYYY-MM-DD'; end if;

  update official_cases set
    next_date = d, stage = coalesce(nullif(trim(p_stage), ''), stage), last_proc = coalesce(p_proc, last_proc),
    judge = coalesce(nullif(trim(p_judge), ''), judge), portal_id = coalesce(nullif(trim(p_portal_id), ''), portal_id),
    history = case when coalesce(trim(p_proc), '') = '' and d = o.next_date then history
      else history || jsonb_build_array(jsonb_build_object('date', coalesce(nullif(o.next_date, ''), to_char(now() at time zone 'Asia/Karachi', 'YYYY-MM-DD')),
        'proc', coalesce(p_proc, ''), 'stage', coalesce(p_stage, ''), 'next', d, 'judge', coalesce(p_judge, ''), 'by', who)) end,
    updated_by_kind = who, updated_at = now()
  where id = p_id;

  if d <> '' then
    update cases set next_date = d, stage = coalesce(nullif(trim(p_stage), ''), stage), updated_at = now()
      where official_case_id = p_id and (coalesce(next_date, '') = '' or next_date <= d or next_date = o.next_date);
    get diagnostics n1 = row_count;
    update follows set next_date = d, stage = coalesce(nullif(trim(p_stage), ''), stage), updated_at = now()
      where official_case_id = p_id and (coalesce(next_date, '') = '' or next_date <= d or next_date = o.next_date);
    get diagnostics n2 = row_count;
    return n1 + n2;
  end if;
  return 0;
end $$;

-- the team sees how many accounts share a record (numbers only)
create or replace function public.official_case_links(p_id uuid) returns table(cases bigint, follows bigint)
language sql stable security definer set search_path = public
as $$ select (select count(*) from cases where official_case_id = p_id), (select count(*) from follows where official_case_id = p_id)
  where public.has_perm('courts') or public.has_perm('search') $$;

-- 5. Access ------------------------------------------------------------------------------------------------------
revoke all on function public.official_link_row(), public.official_find_or_make(jsonb, text) from public, anon, authenticated;
revoke all on function public.case_key(text, uuid, text, text, text), public.unlink_case(text, uuid, boolean),
  public.my_official_cases(), public.official_case_update(uuid, text, text, text, text, text), public.official_case_links(uuid)
  from public, anon;
grant execute on function public.unlink_case(text, uuid, boolean), public.my_official_cases(),
  public.official_case_update(uuid, text, text, text, text, text), public.official_case_links(uuid) to authenticated, service_role;
grant execute on function public.case_key(text, uuid, text, text, text) to service_role;

notify pgrst, 'reload schema';
