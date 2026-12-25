-- Phase 44: the team also watches the cases of people with the call service (Irfan, Dec 25 2026). Run after phase43. Safe to run again.
--
-- A person away from the app (phone off, app blocked) cannot find a warning themselves. So a team phone in Pakistan
-- opens, once a day, the saved official case page of each open case of people whose call service is ON and who agreed
-- to it, and puts any warning (absence, ex-parte, dismissal) or a very close new date into the call list.
-- Only addresses the site itself gave after the person's own lookup are used; nothing else is fetched.

create or replace function public.team_watch_list() returns table(user_id uuid, kind text, row_id uuid, title text, case_no text,
  next_date text, url text, court text)
language sql stable security definer set search_path = public
as $$
  with people as (
    select c.user_id from call_service c
    where c.service_on and c.consent and (c.until is null or c.until >= current_date) and public.team_can_call())
  select k.lawyer_id, 'case', k.id, k.title, k.case_no, k.next_date,
    coalesce(nullif(k.portal_id, ''), o.portal_id, ''), coalesce(o.court_name, '')
  from cases k join people p on p.user_id = k.lawyer_id left join official_cases o on o.id = k.official_case_id
  where not k.closed and coalesce(nullif(k.portal_id, ''), o.portal_id, '') like 'https://dsj.punjab.gov.pk/casedetail/%'
  union all
  select f.client_id, 'follow', f.id, f.title, f.case_no, f.next_date, coalesce(o.portal_id, ''), coalesce(o.court_name, '')
  from follows f join people p on p.user_id = f.client_id left join official_cases o on o.id = f.official_case_id
  where coalesce(o.portal_id, '') like 'https://dsj.punjab.gov.pk/casedetail/%'
  limit 500
$$;

create or replace function public.team_report_urgent(p_user uuid, p_kind text, p_case_kind text, p_case_id uuid, p_title text,
  p_case_no text, p_court text, p_text text, p_next text) returns text language plpgsql security definer set search_path = public
as $$
declare ok boolean;
begin
  if not public.team_can_call() then raise exception 'not allowed'; end if;
  if p_kind not in ('warning', 'soon') then return 'bad'; end if;
  select c.service_on and c.consent and (c.until is null or c.until >= current_date) into ok from call_service c where c.user_id = p_user;
  if not coalesce(ok, false) then return 'off'; end if;
  -- the same fact, from the person's phone or a team phone, is listed once
  if exists(select 1 from urgent_alerts where user_id = p_user and case_id = p_case_id and kind = p_kind
      and official_text = left(coalesce(p_text, ''), 1000) and next_date = coalesce(p_next, '') and created_at > now() - interval '3 days') then
    return 'dup'; end if;
  insert into urgent_alerts(user_id, kind, case_kind, case_id, case_title, case_no, court, official_text, next_date)
  values (p_user, p_kind, left(coalesce(p_case_kind, ''), 10), p_case_id, left(coalesce(p_title, ''), 300), left(coalesce(p_case_no, ''), 40),
    left(coalesce(p_court, ''), 300), left(coalesce(p_text, ''), 1000), left(coalesce(p_next, ''), 10));
  return 'ok';
end $$;

revoke all on function public.team_watch_list(), public.team_report_urgent(uuid, text, text, uuid, text, text, text, text, text) from public, anon;
grant execute on function public.team_watch_list(), public.team_report_urgent(uuid, text, text, uuid, text, text, text, text, text)
  to authenticated, service_role;
