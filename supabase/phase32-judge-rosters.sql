-- Phase 32: official judge rosters. The district judiciary websites list the judges posted in each district by
-- designation (names only, not which court room or tehsil). The app shows these lists with the date they were read;
-- which judge sits in which court is still set by the judge on the app or by the team.
-- Run after phase31-licence-disputes.sql. Safe to run more than once.

create table if not exists public.judge_rosters (
  id uuid primary key default gen_random_uuid(),
  country text not null default 'PK',
  province text not null default '',
  district text not null,
  kind text not null,                      -- sessions, addl_sessions, scj_civil, scj_criminal, scj_family, scj_jsc, civil
  names text[] not null default '{}',
  source_url text not null default '',
  fetched_at timestamptz not null default now()
);
create unique index if not exists judge_rosters_key on public.judge_rosters(country, lower(district), kind);
alter table public.judge_rosters enable row level security;
grant select on public.judge_rosters to authenticated;
drop policy if exists "signed-in users read rosters" on public.judge_rosters;
create policy "signed-in users read rosters" on public.judge_rosters for select using (auth.uid() is not null);

-- the team (courts permission) saves a roster; an import file uses the same function or plain SQL in the editor
create or replace function public.roster_save(p_province text, p_district text, p_kind text, p_names text[], p_source text)
returns void language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.has_perm('courts') then raise exception 'only the app team can change rosters'; end if;
  insert into judge_rosters(province, district, kind, names, source_url, fetched_at)
  values (coalesce(p_province, ''), trim(p_district), p_kind, coalesce(p_names, '{}'), coalesce(p_source, ''), now())
  on conflict (country, lower(district), kind) do update
    set names = excluded.names, source_url = excluded.source_url, fetched_at = now(), province = excluded.province;
end $$;
revoke all on function public.roster_save(text, text, text, text[], text) from public, anon;
grant execute on function public.roster_save(text, text, text, text[], text) to authenticated, service_role;

notify pgrst, 'reload schema';
