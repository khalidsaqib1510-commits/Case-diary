-- Phase 41: "Check online" (Irfan, Dec 19-21 2026). Run after phase40-shared-cases.sql. Safe to run again.
--
-- A lawyer, clerk or public user opens the Punjab case management site inside the app, solves its math question
-- there, and the app reads the result page. After the person confirms "this is my case", the date and proceedings
-- read from the official page update their own case and, when the case is linked, the shared official record of
-- everyone who has the case (no wait for an official API).
-- Guards, because the reading happens on the phone: the case number on the page must match the case, every
-- check is logged (who, when, what the page said), limits per person and per record, and when a later check
-- says something different from a recent one, nothing is overwritten and the record is flagged for the team.

-- 1. Log and flag ----------------------------------------------------------------------------------------------
create table if not exists public.portal_checks (
  id bigint generated always as identity primary key,
  official_id uuid references public.official_cases(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  kind text not null, row_id uuid not null,
  case_no text not null default '', next_date text not null default '', stage text not null default '',
  proc text not null default '', judge text not null default '', portal_id text not null default '',
  raw text not null default '', result text not null default '',
  created_at timestamptz not null default now()
);
alter table public.portal_checks enable row level security;
revoke all on public.portal_checks from anon, authenticated;
create index if not exists portal_checks_user on public.portal_checks(user_id, created_at);
create index if not exists portal_checks_official on public.portal_checks(official_id, created_at);

alter table public.official_cases add column if not exists flag text not null default '';
alter table public.official_cases add column if not exists checked_at timestamptz;

-- 2. One place that writes the shared record and moves every linked account -------------------------------------
create or replace function public.official_apply(p_id uuid, p_next text, p_stage text, p_proc text, p_judge text,
  p_portal_id text, p_who text) returns int
language plpgsql volatile security definer set search_path = public
as $$
declare o record; n1 int; n2 int; d text;
begin
  select * into o from official_cases where id = p_id for update;
  if not found then raise exception 'not found'; end if;
  d := coalesce(nullif(trim(p_next), ''), o.next_date);
  if d <> '' and d !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'date must be YYYY-MM-DD'; end if;
  update official_cases set
    next_date = d, stage = coalesce(nullif(trim(p_stage), ''), stage), last_proc = coalesce(nullif(trim(p_proc), ''), last_proc),
    judge = coalesce(nullif(trim(p_judge), ''), judge), portal_id = coalesce(nullif(trim(p_portal_id), ''), portal_id),
    history = case when coalesce(trim(p_proc), '') = '' and d = o.next_date then history
      else history || jsonb_build_array(jsonb_build_object('date', coalesce(nullif(o.next_date, ''), to_char(now() at time zone 'Asia/Karachi', 'YYYY-MM-DD')),
        'proc', coalesce(p_proc, ''), 'stage', coalesce(p_stage, ''), 'next', d, 'judge', coalesce(p_judge, ''), 'by', p_who)) end,
    updated_by_kind = p_who, updated_at = now(), checked_at = case when p_who = 'portal' then now() else checked_at end
  where id = p_id;
  if d = '' then return 0; end if;
  update cases set next_date = d, stage = coalesce(nullif(trim(p_stage), ''), stage), updated_at = now()
    where official_case_id = p_id and (coalesce(next_date, '') = '' or next_date <= d or next_date = o.next_date);
  get diagnostics n1 = row_count;
  update follows set next_date = d, stage = coalesce(nullif(trim(p_stage), ''), stage), updated_at = now()
    where official_case_id = p_id and (coalesce(next_date, '') = '' or next_date <= d or next_date = o.next_date);
  get diagnostics n2 = row_count;
  return n1 + n2;
end $$;

-- the team or the court's own staff (same rules as phase40, now through official_apply)
create or replace function public.official_case_update(p_id uuid, p_next text, p_stage text, p_proc text, p_judge text,
  p_portal_id text default null) returns int
language plpgsql volatile security definer set search_path = public
as $$
declare o record; who text;
begin
  select * into o from official_cases where id = p_id;
  if not found then raise exception 'not found'; end if;
  if public.has_perm('courts') or public.has_perm('search') then who := 'team';
  elsif o.court_id is not null and exists(select 1 from court_members m where m.court_id = o.court_id
      and m.user_id = auth.uid() and m.status = 'approved') then who := 'court';
  else raise exception 'only the official source can change the shared record'; end if;
  update official_cases set flag = '' where id = p_id;
  return public.official_apply(p_id, p_next, p_stage, p_proc, p_judge, p_portal_id, who);
end $$;

-- 3. A check read from the official page by the person who has the case ------------------------------------------
-- Returns 'shared' (own case and the shared record updated), 'own' (own case only: not linked),
-- 'conflict' (own case updated; the shared record differs from a recent check, so the team decides).
create or replace function public.case_from_portal(p_kind text, p_row uuid, p_case_no text, p_next text, p_stage text,
  p_proc text, p_judge text, p_portal_id text, p_raw text) returns text
language plpgsql volatile security definer set search_path = public
as $$
declare r jsonb; mine text; page text; o record; res text; d text := coalesce(trim(p_next), '');
begin
  if p_kind = 'case' then
    select to_jsonb(c) into r from cases c where c.id = p_row and (c.lawyer_id = auth.uid() or c.lawyer_id = public.clerk_lawyer());
  elsif p_kind = 'follow' then
    select to_jsonb(f) into r from follows f where f.id = p_row and f.client_id = auth.uid();
  end if;
  if r is null then raise exception 'not your case'; end if;
  if d <> '' and d !~ '^\d{4}-\d{2}-\d{2}$' then raise exception 'date must be YYYY-MM-DD'; end if;
  if (select count(*) from portal_checks where user_id = auth.uid() and created_at > now() - interval '1 day') >= 40 then
    raise exception 'daily online check limit';
  end if;

  -- the number on the official page must be this case's number (when the person knows it)
  mine := regexp_replace(upper(coalesce(r->>'case_no', '')), '[^0-9A-Z]', '', 'g');
  page := regexp_replace(upper(coalesce(p_case_no, '')), '[^0-9A-Z]', '', 'g');
  if left(coalesce(r->>'case_no', ''), 1) <> '?' and mine <> '' and position(mine in page) = 0 then
    raise exception 'case number on the official page does not match';
  end if;

  -- own case first
  if p_kind = 'case' then
    update cases set next_date = case when d <> '' then d else next_date end,
      stage = coalesce(nullif(trim(p_stage), ''), stage),
      portal_id = coalesce(nullif(trim(p_portal_id), ''), portal_id), last_fetched = now(), updated_at = now()
    where id = p_row;
  else
    update follows set next_date = case when d <> '' then d else next_date end,
      stage = coalesce(nullif(trim(p_stage), ''), stage), updated_at = now()
    where id = p_row;
  end if;

  select * into o from official_cases where id = nullif(r->>'official_case_id', '')::uuid;
  if not found then
    res := 'own';
  elsif (select count(*) from portal_checks where official_id = o.id and created_at > now() - interval '1 hour') >= 6 then
    res := 'own';   -- the record was checked often in the last hour: keep the shared one as it is
  elsif d <> '' and o.next_date <> '' and o.next_date <> d and o.updated_by_kind = 'portal'
        and o.checked_at > now() - interval '12 hours' then
    update official_cases set flag = 'conflict' where id = o.id;
    res := 'conflict';
  else
    perform public.official_apply(o.id, d, p_stage, p_proc, p_judge, p_portal_id, 'portal');
    res := 'shared';
  end if;

  insert into portal_checks (official_id, kind, row_id, case_no, next_date, stage, proc, judge, portal_id, raw, result)
  values (o.id, p_kind, p_row, left(coalesce(p_case_no, ''), 60), d, left(coalesce(p_stage, ''), 200), left(coalesce(p_proc, ''), 1000),
    left(coalesce(p_judge, ''), 200), left(coalesce(p_portal_id, ''), 100), left(coalesce(p_raw, ''), 4000), res);
  return res;
end $$;

-- 4. The team: records where checks disagree --------------------------------------------------------------------
create or replace function public.official_conflicts() returns table(id uuid, title text, court_name text, district text,
  case_no text, case_year text, next_date text, checks jsonb)
language sql stable security definer set search_path = public
as $$ select o.id, o.title, o.court_name, o.district, o.case_no, o.case_year, o.next_date,
    (select coalesce(jsonb_agg(jsonb_build_object('at', p.created_at, 'next', p.next_date, 'stage', p.stage, 'proc', p.proc,
       'raw', left(p.raw, 600), 'result', p.result) order by p.created_at desc), '[]'::jsonb)
     from (select * from portal_checks pc where pc.official_id = o.id order by pc.created_at desc limit 6) p)
  from official_cases o where o.flag = 'conflict' and (public.has_perm('courts') or public.has_perm('search'))
  order by o.checked_at desc nulls last limit 200 $$;

-- the shared record also tells the app the last official page address, to try it first next time
drop function if exists public.my_official_cases();
create or replace function public.my_official_cases() returns table(id uuid, next_date text, stage text, last_proc text,
  judge text, history jsonb, case_nature text, updated_by_kind text, updated_at timestamptz, portal_id text)
language sql stable security definer set search_path = public
as $$ select o.id, o.next_date, o.stage, o.last_proc, o.judge, o.history, o.case_nature, o.updated_by_kind, o.updated_at, o.portal_id
  from official_cases o
  where o.id in (
    select official_case_id from cases where official_case_id is not null
      and (lawyer_id = auth.uid() or lawyer_id = public.clerk_lawyer() or public.my_cnic() = any(allowed_cnics) or public.has_case_share(id, false))
    union select official_case_id from follows where official_case_id is not null and client_id = auth.uid()) $$;
revoke all on function public.my_official_cases() from public, anon;
grant execute on function public.my_official_cases() to authenticated, service_role;

-- 5. Access ------------------------------------------------------------------------------------------------------
revoke all on function public.official_apply(uuid, text, text, text, text, text, text) from public, anon, authenticated;
revoke all on function public.case_from_portal(text, uuid, text, text, text, text, text, text, text),
  public.official_case_update(uuid, text, text, text, text, text), public.official_conflicts() from public, anon;
grant execute on function public.case_from_portal(text, uuid, text, text, text, text, text, text, text),
  public.official_case_update(uuid, text, text, text, text, text), public.official_conflicts() to authenticated, service_role;

notify pgrst, 'reload schema';
