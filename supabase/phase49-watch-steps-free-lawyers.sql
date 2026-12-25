-- Phase 49: finding a case from a news story, steps on each watched case, and lawyers who take free cases
-- (Irfan, Dec 25 2026). Run after phase48. Safe to run again.

-- 1. Search the official records already in the app (filled from the official site). Only the official record is
--    returned, never which lawyer or person has the case in the app. The app ranks by party names.
create or replace function public.team_find_official(p_district text, p_court text, p_words text[])
returns table(id uuid, district text, court_name text, case_no text, case_year text, case_nature text, title text,
  next_date text, stage text, judge text, portal_id text, history jsonb)
language plpgsql stable security definer set search_path = public
as $$ begin
  if not public.team_can_watch() then raise exception 'not allowed'; end if;
  return query
  select o.id, o.district, o.court_name, o.case_no, o.case_year, o.case_nature, o.title, o.next_date, o.stage, o.judge, o.portal_id, o.history
  from official_cases o
  where (coalesce(p_district, '') = '' or public.place_hit(o.district, p_district) or public.place_hit(o.court_name, p_district))
    and (coalesce(p_court, '') = '' or o.court_name ilike '%' || p_court || '%')
    and (coalesce(array_length(p_words, 1), 0) = 0 or exists(select 1 from unnest(p_words) w where length(w) >= 3 and o.title ilike '%' || w || '%'))
  order by o.updated_at desc nulls last
  limit 300;
end $$;

-- 2. Steps and papers on each watched case
alter table public.watched_cases add column if not exists official_id uuid;
alter table public.watched_cases add column if not exists step text not null default 'papers';
alter table public.watched_cases add column if not exists step_log jsonb not null default '[]'::jsonb;
alter table public.watched_cases add column if not exists papers jsonb not null default '[]'::jsonb; -- [{path,name,source,added_at}]
alter table public.watched_cases add column if not exists lawyer_id uuid references public.profiles(id) on delete set null;
do $$ begin
  alter table public.watched_cases add constraint watched_step_ok check (step in ('papers', 'checking', 'problem', 'lawyer', 'closed'));
exception when duplicate_object then null; end $$;

-- add a case straight from an official record already in the app
create or replace function public.watched_from_official(p_official uuid) returns uuid language plpgsql security definer set search_path = public
as $$
declare o official_cases; rid uuid;
begin
  if not public.team_can_watch() then raise exception 'not allowed'; end if;
  select * into o from official_cases where id = p_official;
  if o.id is null then raise exception 'not found'; end if;
  select id into rid from watched_cases where official_id = o.id or (o.portal_id <> '' and portal_id = o.portal_id) limit 1;
  if rid is null then
    insert into watched_cases(official_id, portal_id, district, court, case_no, case_year, category, title, stage, next_date, history, added_by, checked_at)
    values (o.id, o.portal_id, o.district, coalesce(nullif(o.judge, ''), o.court_name), o.case_no, o.case_year, o.case_nature, o.title,
      o.stage, o.next_date, o.history, auth.uid(), o.updated_at)
    returning id into rid;
  end if;
  return rid;
end $$;

create or replace function public.watched_set_step(p_id uuid, p_step text, p_note text) returns void language plpgsql security definer set search_path = public
as $$ begin
  if not public.team_can_watch() then raise exception 'not allowed'; end if;
  update watched_cases set step = p_step, updated_at = now(),
    step_log = step_log || jsonb_build_array(jsonb_build_object('step', p_step, 'note', left(coalesce(p_note, ''), 500), 'at', now(), 'by', auth.uid()))
  where id = p_id;
end $$;

-- a paper the team got (certified copy from the court, the party, etc.), with where it came from
create or replace function public.watched_add_paper(p_id uuid, p_path text, p_name text, p_source text) returns void
language plpgsql security definer set search_path = public
as $$ begin
  if not public.team_can_watch() then raise exception 'not allowed'; end if;
  if split_part(p_path, '/', 1) <> 'team' then raise exception 'bad file'; end if;
  update watched_cases set updated_at = now(), papers = papers || jsonb_build_array(jsonb_build_object(
    'path', p_path, 'name', left(coalesce(p_name, ''), 200), 'source', left(coalesce(p_source, ''), 300), 'added_at', now(), 'by', auth.uid()))
  where id = p_id;
end $$;

create or replace function public.watched_remove_paper(p_id uuid, p_path text) returns void language plpgsql security definer set search_path = public
as $$ begin
  if not public.team_can_watch() then raise exception 'not allowed'; end if;
  update watched_cases set papers = coalesce((select jsonb_agg(e) from jsonb_array_elements(papers) e where e->>'path' <> p_path), '[]'::jsonb)
  where id = p_id;
end $$;

drop policy if exists "team adds case papers" on storage.objects;
create policy "team adds case papers" on storage.objects for insert to authenticated
  with check (bucket_id = 'team-help' and (storage.foldername(name))[1] = 'team' and public.team_can_watch());
drop policy if exists "team deletes case papers" on storage.objects;
create policy "team deletes case papers" on storage.objects for delete to authenticated
  using (bucket_id = 'team-help' and (storage.foldername(name))[1] = 'team' and public.team_can_watch());

-- 3. Lawyers who are willing to take free cases (their own choice, they can turn it off)
alter table public.profiles add column if not exists free_cases boolean not null default false;

create or replace function public.set_free_cases(p_on boolean) returns void language plpgsql security definer set search_path = public
as $$ begin
  perform set_config('app.guard_off', '1', true);
  update profiles set free_cases = coalesce(p_on, false) where id = auth.uid() and role = 'lawyer';
end $$;

create or replace function public.my_free_cases() returns boolean language sql stable security definer set search_path = public
as $$ select coalesce((select free_cases from profiles where id = auth.uid()), false) $$;

create or replace function public.team_free_lawyers(p_q text) returns table(id uuid, name text, phone text, city text, bar text, fields text[], on_cases int)
language plpgsql stable security definer set search_path = public
as $$ begin
  if not public.team_can_watch() then raise exception 'not allowed'; end if;
  return query
  select p.id, p.name, p.phone, p.city, coalesce(nullif(b.name_ur, ''), b.name_en, ''), p.fields,
    (select count(*)::int from watched_cases w where w.lawyer_id = p.id and w.step <> 'closed')
  from profiles p left join bars b on b.id = p.bar_id
  where p.role = 'lawyer' and p.free_cases and not coalesce(p.is_demo, false)
    and (coalesce(p_q, '') = '' or public.place_hit(coalesce(p.city, ''), p_q) or public.place_hit(coalesce(b.name_en, '') || ' ' || coalesce(b.name_ur, ''), p_q) or p.name ilike '%' || p_q || '%')
  order by 7, p.name
  limit 200;
end $$;

create or replace function public.watched_assign_lawyer(p_id uuid, p_lawyer uuid) returns void language plpgsql security definer set search_path = public
as $$ begin
  if not public.team_can_watch() then raise exception 'not allowed'; end if;
  if p_lawyer is not null and not exists(select 1 from profiles where id = p_lawyer and role = 'lawyer' and free_cases) then
    raise exception 'this lawyer does not take free cases';
  end if;
  update watched_cases set lawyer_id = p_lawyer, updated_at = now(),
    step = case when p_lawyer is not null and step <> 'closed' then 'lawyer' else step end,
    step_log = step_log || jsonb_build_array(jsonb_build_object('step', 'lawyer', 'note',
      coalesce((select name from profiles where id = p_lawyer), '-'), 'at', now(), 'by', auth.uid()))
  where id = p_id;
end $$;

-- the list carries the assigned lawyer's name and number for the team
drop function if exists public.watched_list();
create function public.watched_list() returns table(id uuid, portal_id text, district text, court text, case_no text, case_year text,
  category text, title text, status text, stage text, next_date text, instituted text, history jsonb, warning text, note text,
  help_id uuid, created_at timestamptz, updated_at timestamptz, checked_at timestamptz, official_id uuid, step text, step_log jsonb,
  papers jsonb, lawyer_id uuid, lawyer_name text, lawyer_phone text)
language sql stable security definer set search_path = public
as $$ select w.id, w.portal_id, w.district, w.court, w.case_no, w.case_year, w.category, w.title, w.status, w.stage, w.next_date,
    w.instituted, w.history, w.warning, w.note, w.help_id, w.created_at, w.updated_at, w.checked_at, w.official_id, w.step, w.step_log,
    w.papers, w.lawyer_id, coalesce(p.name, ''), coalesce(p.phone, '')
  from watched_cases w left join profiles p on p.id = w.lawyer_id
  where public.team_can_watch()
  order by (w.step = 'closed'), (w.warning <> '') desc, w.next_date, w.created_at desc $$;

revoke all on function public.team_find_official(text, text, text[]), public.watched_from_official(uuid), public.watched_set_step(uuid, text, text),
  public.watched_add_paper(uuid, text, text, text), public.watched_remove_paper(uuid, text), public.set_free_cases(boolean), public.my_free_cases(),
  public.team_free_lawyers(text), public.watched_assign_lawyer(uuid, uuid), public.watched_list() from public, anon;
grant execute on function public.team_find_official(text, text, text[]), public.watched_from_official(uuid), public.watched_set_step(uuid, text, text),
  public.watched_add_paper(uuid, text, text, text), public.watched_remove_paper(uuid, text), public.set_free_cases(boolean), public.my_free_cases(),
  public.team_free_lawyers(text), public.watched_assign_lawyer(uuid, uuid), public.watched_list() to authenticated, service_role;
