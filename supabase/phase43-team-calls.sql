-- Phase 43: team phone call on an urgent case (Irfan, Dec 25 2026). Run after phase42. Safe to run again.
--
-- When the official record of a case shows absence, an ex-parte order or dismissal, or a new date comes much
-- sooner than usual, the person's phone sends that fact here. If the team has switched the call service on for that
-- person (paid service, switched on by hand until payments exist) AND the person has agreed to be called, the case
-- shows in the team's "Urgent cases to call" list with the person's numbers, so a team member can phone them.
-- Only facts from the official record are stored; nothing is said about the lawyer.

-- 1. Who gets calls ----------------------------------------------------------------------------------------------
create table if not exists public.call_service (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  service_on boolean not null default false,   -- switched on by the team (paid)
  consent boolean not null default false,      -- the person agreed to be called
  phone2 text not null default '',             -- a second number to try
  until date,                                  -- optional end of the paid period
  note text not null default '',
  changed_by uuid, updated_at timestamptz not null default now()
);
alter table public.call_service enable row level security;
revoke all on public.call_service from anon, authenticated;

-- 2. Urgent cases -----------------------------------------------------------------------------------------------
create table if not exists public.urgent_alerts (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('warning', 'soon')),
  case_kind text not null default '', case_id uuid,
  case_title text not null default '', case_no text not null default '', court text not null default '',
  official_text text not null default '', next_date text not null default '',
  status text not null default 'open' check (status in ('open', 'no_answer', 'called', 'closed')),
  call_note text not null default '', called_by uuid, called_at timestamptz, tries int not null default 0,
  created_at timestamptz not null default now()
);
alter table public.urgent_alerts enable row level security;
revoke all on public.urgent_alerts from anon, authenticated;
create index if not exists urgent_alerts_status on public.urgent_alerts(status, created_at desc);
create index if not exists urgent_alerts_user on public.urgent_alerts(user_id, created_at);

-- 3. The person: my state, and agree or not --------------------------------------------------------------------
create or replace function public.my_call_service() returns jsonb language sql stable security definer set search_path = public
as $$ select coalesce((select jsonb_build_object('service_on', c.service_on and (c.until is null or c.until >= current_date),
  'consent', c.consent, 'phone2', c.phone2, 'until', c.until) from call_service c where c.user_id = auth.uid()),
  '{"service_on": false, "consent": false, "phone2": ""}'::jsonb) $$;

create or replace function public.set_call_consent(p_ok boolean, p_phone2 text) returns void language plpgsql security definer set search_path = public
as $$
declare ph text := left(regexp_replace(coalesce(p_phone2, ''), '[^0-9+]', '', 'g'), 20);
begin
  if auth.uid() is null then raise exception 'sign in first'; end if;
  insert into call_service(user_id, consent, phone2, updated_at) values (auth.uid(), coalesce(p_ok, false), ph, now())
  on conflict (user_id) do update set consent = excluded.consent, phone2 = excluded.phone2, updated_at = now();
end $$;

-- 4. The phone reports an urgent fact (kept only for people with the service on and consent) --------------------
create or replace function public.report_urgent(p_kind text, p_case_kind text, p_case_id uuid, p_title text, p_case_no text,
  p_court text, p_text text, p_next text) returns text language plpgsql security definer set search_path = public
as $$
declare ok boolean;
begin
  if auth.uid() is null then return 'no'; end if;
  select c.service_on and c.consent and (c.until is null or c.until >= current_date) into ok from call_service c where c.user_id = auth.uid();
  if not coalesce(ok, false) then return 'off'; end if;
  if (select count(*) from urgent_alerts where user_id = auth.uid() and created_at > now() - interval '1 day') >= 20 then return 'limit'; end if;
  -- the same fact for the same case within 3 days is not listed twice
  if exists(select 1 from urgent_alerts where user_id = auth.uid() and case_id = p_case_id and kind = p_kind
      and official_text = left(coalesce(p_text, ''), 1000) and next_date = coalesce(p_next, '') and created_at > now() - interval '3 days') then
    return 'dup'; end if;
  insert into urgent_alerts(user_id, kind, case_kind, case_id, case_title, case_no, court, official_text, next_date)
  values (auth.uid(), p_kind, left(coalesce(p_case_kind, ''), 10), p_case_id, left(coalesce(p_title, ''), 300), left(coalesce(p_case_no, ''), 40),
    left(coalesce(p_court, ''), 300), left(coalesce(p_text, ''), 1000), left(coalesce(p_next, ''), 10));
  return 'ok';
end $$;

-- 5. The team ---------------------------------------------------------------------------------------------------
create or replace function public.team_can_call() returns boolean language sql stable security definer set search_path = public
as $$ select public.has_perm('public') or public.has_perm('lawyers') $$;

create or replace function public.team_urgent_list(p_open boolean) returns table(id bigint, user_id uuid, name text, role text,
  phone text, phone2 text, kind text, case_kind text, case_title text, case_no text, court text, official_text text, next_date text,
  status text, call_note text, called_by_name text, called_at timestamptz, tries int, created_at timestamptz)
language sql stable security definer set search_path = public
as $$ select a.id, a.user_id, p.name, p.role, p.phone, coalesce(c.phone2, ''), a.kind, a.case_kind, a.case_title, a.case_no, a.court,
    a.official_text, a.next_date, a.status, a.call_note, coalesce(w.name, ''), a.called_at, a.tries, a.created_at
  from urgent_alerts a join profiles p on p.id = a.user_id left join call_service c on c.user_id = a.user_id
  left join profiles w on w.id = a.called_by
  where public.team_can_call() and (case when p_open then a.status in ('open', 'no_answer') else a.status in ('called', 'closed') end)
  order by (a.kind = 'warning') desc, a.created_at desc limit 300 $$;

create or replace function public.team_urgent_mark(p_id bigint, p_status text, p_note text) returns void language plpgsql security definer set search_path = public
as $$
begin
  if not public.team_can_call() then raise exception 'not allowed'; end if;
  if p_status not in ('open', 'no_answer', 'called', 'closed') then raise exception 'bad status'; end if;
  update urgent_alerts set status = p_status, call_note = left(coalesce(p_note, ''), 500), called_by = auth.uid(), called_at = now(),
    tries = tries + case when p_status in ('no_answer', 'called') then 1 else 0 end
  where id = p_id;
end $$;

create or replace function public.team_call_service_get(p_user uuid) returns jsonb language sql stable security definer set search_path = public
as $$ select case when not public.team_can_call() then null else coalesce((select jsonb_build_object('service_on', c.service_on,
  'consent', c.consent, 'phone2', c.phone2, 'until', c.until, 'note', c.note) from call_service c where c.user_id = p_user),
  '{"service_on": false, "consent": false, "phone2": "", "note": ""}'::jsonb) end $$;

create or replace function public.team_call_service_set(p_user uuid, p_on boolean, p_until date, p_note text) returns void language plpgsql security definer set search_path = public
as $$
begin
  if not public.team_can_call() then raise exception 'not allowed'; end if;
  insert into call_service(user_id, service_on, until, note, changed_by, updated_at)
  values (p_user, coalesce(p_on, false), p_until, left(coalesce(p_note, ''), 300), auth.uid(), now())
  on conflict (user_id) do update set service_on = excluded.service_on, until = excluded.until, note = excluded.note,
    changed_by = auth.uid(), updated_at = now();
end $$;

-- 6. Grants -----------------------------------------------------------------------------------------------------
revoke all on function public.my_call_service(), public.set_call_consent(boolean, text),
  public.report_urgent(text, text, uuid, text, text, text, text, text), public.team_can_call(), public.team_urgent_list(boolean),
  public.team_urgent_mark(bigint, text, text), public.team_call_service_get(uuid), public.team_call_service_set(uuid, boolean, date, text)
  from public, anon;
grant execute on function public.my_call_service(), public.set_call_consent(boolean, text),
  public.report_urgent(text, text, uuid, text, text, text, text, text), public.team_can_call(), public.team_urgent_list(boolean),
  public.team_urgent_mark(bigint, text, text), public.team_call_service_get(uuid), public.team_call_service_set(uuid, boolean, date, text)
  to authenticated, service_role;
