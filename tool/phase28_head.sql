-- Phase 28: court directory. Every court has a district, a tehsil (where it sits), a level and a type.
-- A district-level court that sits at a tehsil (outstation court or branch) is listed under that tehsil too
-- (column serves), so people looking in their tehsil find it. Punjab is preloaded; other provinces follow.
-- Judge names are filled in by the app team or by the court's own judge, because transfers change them.
-- Run after phase27-easy-case.sql. Safe to run more than once.

alter table public.courts add column if not exists tehsil text not null default '';
alter table public.courts add column if not exists level text not null default '';   -- high, district, tehsil, special
alter table public.courts add column if not exists kind text not null default '';
alter table public.courts add column if not exists serves text[] not null default '{}';
alter table public.courts add column if not exists judge_name text not null default '';
alter table public.courts add column if not exists judge_updated_at timestamptz;
alter table public.courts add column if not exists preloaded boolean not null default false;
alter table public.courts add column if not exists hidden boolean not null default false;
create index if not exists courts_place on public.courts(country, province, district, tehsil);

-- the app team (courts permission) adds or edits any court
create or replace function public.court_save(p_id uuid, p_name text, p_district text, p_tehsil text, p_province text,
  p_level text, p_kind text, p_serves text[], p_judge text, p_hidden boolean) returns uuid
language plpgsql volatile security definer set search_path = public
as $$ declare c uuid := p_id; begin
  if not public.has_perm('courts') then raise exception 'only the app team can edit courts'; end if;
  if length(trim(coalesce(p_name, ''))) < 3 then raise exception 'court name is too short'; end if;
  if c is null then
    insert into courts(name, district, tehsil, province, level, kind, serves, judge_name, judge_updated_at, hidden, created_by)
    values (trim(p_name), trim(coalesce(p_district, '')), trim(coalesce(p_tehsil, '')), trim(coalesce(p_province, '')),
            coalesce(p_level, ''), coalesce(p_kind, ''), coalesce(p_serves, '{}'), trim(coalesce(p_judge, '')),
            case when trim(coalesce(p_judge, '')) <> '' then now() end, coalesce(p_hidden, false), auth.uid())
    returning id into c;
  else
    update courts set name = trim(p_name), district = trim(coalesce(p_district, '')), tehsil = trim(coalesce(p_tehsil, '')),
      province = trim(coalesce(p_province, province)), level = coalesce(p_level, ''), kind = coalesce(p_kind, ''),
      serves = coalesce(p_serves, '{}'), hidden = coalesce(p_hidden, false),
      judge_updated_at = case when judge_name is distinct from trim(coalesce(p_judge, '')) then now() else judge_updated_at end,
      judge_name = trim(coalesce(p_judge, ''))
    where id = c;
  end if;
  return c;
end $$;

alter table public.courts add column if not exists judge_proposed text not null default '';
alter table public.courts add column if not exists judge_proposed_by uuid references public.profiles(id) on delete set null;
alter table public.courts add column if not exists judge_proposed_at timestamptz;

do $$ begin
  if exists(select 1 from pg_proc where proname = 'court_set_judge_name' and prorettype = 'void'::regtype) then
    drop function public.court_set_judge_name(uuid, text);
  end if;
end $$;

-- Judge name after a transfer: the court's own judge or the app team change it at once.
-- The court's reader, ahlmad or staff can only propose it; it applies when the team approves (or the judge changes it).
create or replace function public.court_set_judge_name(p_court uuid, p_name text) returns text
language plpgsql volatile security definer set search_path = public
as $$ begin
  if public.has_perm('courts') or exists(select 1 from court_members where court_id = p_court and user_id = auth.uid()
          and post = 'judge' and status = 'approved') then
    update courts set judge_name = trim(coalesce(p_name, '')), judge_updated_at = now(),
      judge_proposed = '', judge_proposed_by = null, judge_proposed_at = null where id = p_court;
    return 'changed';
  end if;
  if exists(select 1 from court_members where court_id = p_court and user_id = auth.uid() and status = 'approved') then
    update courts set judge_proposed = trim(coalesce(p_name, '')), judge_proposed_by = auth.uid(), judge_proposed_at = now()
    where id = p_court;
    return 'proposed';
  end if;
  raise exception 'only this court''s people or the app team can change the judge name';
end $$;

create or replace function public.court_decide_judge_name(p_court uuid, p_ok boolean) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.has_perm('courts') then raise exception 'only the app team can approve this'; end if;
  update courts set
    judge_name = case when p_ok then judge_proposed else judge_name end,
    judge_updated_at = case when p_ok then now() else judge_updated_at end,
    judge_proposed = '', judge_proposed_by = null, judge_proposed_at = null
  where id = p_court and judge_proposed <> '';
end $$;

revoke all on function public.court_save(uuid, text, text, text, text, text, text, text[], text, boolean) from public, anon;
revoke all on function public.court_set_judge_name(uuid, text), public.court_decide_judge_name(uuid, boolean) from public, anon;
grant execute on function public.court_save(uuid, text, text, text, text, text, text, text[], text, boolean) to authenticated, service_role;
grant execute on function public.court_set_judge_name(uuid, text), public.court_decide_judge_name(uuid, boolean) to authenticated, service_role;
