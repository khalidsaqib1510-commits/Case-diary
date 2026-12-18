-- Phase 35: official court lists from the Punjab district judiciary Case Management System (dsj.punjab.gov.pk).
-- For each district the site lists every court as "judge, designation, station" with its own court number.
-- The admin's phone reads these lists (the site opens only inside Pakistan; this list has no captcha) and saves them
-- here. People adding a case pick their court from this list. When a court's judge changes between two readings,
-- the change is kept as a transfer for the app team to see.
-- Run after phase34-security-2.sql. Safe to run more than once.

create table if not exists public.official_courts (
  id uuid primary key default gen_random_uuid(),
  country text not null default 'PK',
  province text not null default 'Punjab',
  district text not null,
  source text not null default 'dsj',     -- dsj = dsj.punjab.gov.pk
  source_district text not null default '',
  ext_id text not null,                   -- the site's own court number
  label text not null,                    -- as the site shows it: "Mr. X, AD&SJ, Taunsa"
  judge text not null default '',
  designation text not null default '',
  station text not null default '',
  kind text not null default '',          -- sessions, addl_sessions, scj_civil, civil, family, ... when known
  active boolean not null default true,
  fetched_at timestamptz not null default now()
);
create unique index if not exists official_courts_key on public.official_courts(source, source_district, ext_id);
create index if not exists official_courts_district on public.official_courts(country, lower(district)) where active;
alter table public.official_courts enable row level security;
revoke all on public.official_courts from public, anon, authenticated;
grant select on public.official_courts to authenticated;
drop policy if exists "signed-in users read official courts" on public.official_courts;
create policy "signed-in users read official courts" on public.official_courts for select using (auth.uid() is not null);

create table if not exists public.official_court_changes (
  id uuid primary key default gen_random_uuid(),
  court uuid references public.official_courts(id) on delete cascade,
  district text not null default '',
  station text not null default '',
  old_label text not null default '',
  new_label text not null default '',
  seen boolean not null default false,
  at timestamptz not null default now()
);
alter table public.official_court_changes enable row level security;
revoke all on public.official_court_changes from public, anon, authenticated;
grant select, update on public.official_court_changes to authenticated;
drop policy if exists "team reads court changes" on public.official_court_changes;
create policy "team reads court changes" on public.official_court_changes for select using (public.has_perm('courts'));
drop policy if exists "team marks court changes seen" on public.official_court_changes;
create policy "team marks court changes seen" on public.official_court_changes for update
  using (public.has_perm('courts')) with check (public.has_perm('courts'));

-- the team saves one district's list as read from the site: rows [{ext_id, label, judge, designation, station, kind, district}]
-- courts missing from the new reading are marked inactive; a new judge on the same court is logged as a change
create or replace function public.official_courts_save(p_source text, p_source_district text, p_rows jsonb)
returns int language plpgsql volatile security definer set search_path = public
as $$ declare r jsonb; old official_courts; n int := 0; begin
  if not public.has_perm('courts') then raise exception 'only the app team can save court lists'; end if;
  if jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) > 2000 then raise exception 'wrong list'; end if;
  update official_courts set active = false where source = p_source and source_district = p_source_district;
  for r in select * from jsonb_array_elements(p_rows) loop
    if coalesce(r->>'ext_id', '') = '' or coalesce(r->>'label', '') = '' then continue; end if;
    select * into old from official_courts where source = p_source and source_district = p_source_district and ext_id = r->>'ext_id';
    if old.id is not null and old.active is not null and old.label <> left(r->>'label', 300) and old.judge <> left(coalesce(r->>'judge', ''), 200) then
      insert into official_court_changes(court, district, station, old_label, new_label)
        values (old.id, old.district, coalesce(r->>'station', ''), old.label, left(r->>'label', 300));
    end if;
    insert into official_courts(source, source_district, ext_id, district, label, judge, designation, station, kind, active, fetched_at)
    values (p_source, p_source_district, r->>'ext_id', left(coalesce(r->>'district', p_source_district), 100), left(r->>'label', 300),
            left(coalesce(r->>'judge', ''), 200), left(coalesce(r->>'designation', ''), 100), left(coalesce(r->>'station', ''), 100),
            left(coalesce(r->>'kind', ''), 30), true, now())
    on conflict (source, source_district, ext_id) do update set district = excluded.district, label = excluded.label,
      judge = excluded.judge, designation = excluded.designation, station = excluded.station, kind = excluded.kind,
      active = true, fetched_at = now();
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.official_courts_save(text, text, jsonb) from public, anon;
grant execute on function public.official_courts_save(text, text, jsonb) to authenticated, service_role;

notify pgrst, 'reload schema';
