-- Phase 9: app team members (employees) with separate permissions.
-- Run after phase8b.sql. Safe to run again.
--
-- The owner is the account whose role is 'admin' (public.is_admin()). Only the owner adds, changes,
-- suspends or removes team members, edits SMS/call accounts and prices, and reads the activity log.
-- A team member keeps their own lawyer/client/court account and gets only the sections the owner ticks:
--   lawyers    lawyer list, approve / un-approve
--   public     public (client) list
--   search     search all people and cases
--   report     call/SMS report and sent announcements
--   bars       bar council requests, new bars, fake-account reports, suspend / block
--   courts     courts, judge and staff verification
--   broadcast  send announcements (app / SMS / call)
-- Every change a team member (or the owner) makes is written to team_log.

-- 1. Tables ---------------------------------------------------------------------------------------------
create table if not exists public.team_members (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  perms text[] not null default '{}',
  preset text not null default '',
  title text not null default '',
  status text not null default 'active' check (status in ('active', 'suspended')),
  added_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.team_members enable row level security;
grant select on public.team_members to authenticated;
drop policy if exists "owner and self read team" on public.team_members;
create policy "owner and self read team" on public.team_members for select using (user_id = auth.uid() or public.is_admin());
-- writes only through the functions below

create table if not exists public.team_log (
  id bigint generated always as identity primary key,
  actor uuid references public.profiles(id) on delete set null,
  actor_name text not null default '',
  action text not null,
  target text not null default '',
  detail jsonb not null default '{}',
  created_at timestamptz not null default now()
);
create index if not exists team_log_time on public.team_log(created_at desc);
create index if not exists team_log_actor on public.team_log(actor, created_at desc);
alter table public.team_log enable row level security;
grant select on public.team_log to authenticated;
drop policy if exists "owner reads team log" on public.team_log;
create policy "owner reads team log" on public.team_log for select using (public.is_admin());

-- 2. Helpers --------------------------------------------------------------------------------------------
create or replace function public.has_perm(p text) returns boolean language sql stable security definer set search_path = public
as $$ select public.is_admin() or exists(
  select 1 from team_members t join profiles pr on pr.id = t.user_id
  where t.user_id = auth.uid() and t.status = 'active' and pr.status = 'active' and p = any(t.perms)) $$;

create or replace function public.is_team() returns boolean language sql stable security definer set search_path = public
as $$ select public.is_admin() or exists(
  select 1 from team_members t where t.user_id = auth.uid() and t.status = 'active' and cardinality(t.perms) > 0) $$;

-- which profiles a team member may read
create or replace function public.team_sees_profile(p_role text) returns boolean language sql stable security definer set search_path = public
as $$ select public.has_perm('search') or public.has_perm('bars') or public.has_perm('courts')
  or (p_role = 'lawyer' and public.has_perm('lawyers')) or (p_role = 'client' and public.has_perm('public')) $$;

create or replace function public.team_note(p_action text, p_target text, p_detail jsonb) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if auth.uid() is null or not public.is_team() then return; end if;
  insert into team_log (actor, actor_name, action, target, detail)
  values (auth.uid(), coalesce((select name from profiles where id = auth.uid()), ''), p_action, coalesce(p_target, ''), coalesce(p_detail, '{}'));
end $$;

-- the signed-in user's own team permissions (owner gets every one)
create or replace function public.my_team() returns jsonb language sql stable security definer set search_path = public
as $$ select case
  when public.is_admin() then jsonb_build_object('owner', true, 'status', 'active',
    'perms', to_jsonb(array['lawyers','public','search','report','bars','courts','broadcast']))
  else (select jsonb_build_object('owner', false, 'status', t.status, 'title', t.title, 'preset', t.preset,
          'perms', case when t.status = 'active' then to_jsonb(t.perms) else '[]'::jsonb end)
        from team_members t where t.user_id = auth.uid())
  end $$;

-- 3. Activity log: a trigger on the tables the team changes --------------------------------------------
create or replace function public.log_team_change() returns trigger language plpgsql security definer set search_path = public
as $$
declare
  o jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end;
  n jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  d jsonb := '{}';
  k text;
begin
  if auth.uid() is null or not public.is_team() then return coalesce(new, old); end if;
  if tg_op = 'UPDATE' then
    for k in select jsonb_object_keys(n) loop
      if k not in ('updated_at') and (o->k) is distinct from (n->k) then d := d || jsonb_build_object(k, n->k); end if;
    end loop;
    if d = '{}' then return new; end if;
  elsif tg_op = 'INSERT' then d := n; else d := o; end if;
  -- leave secrets and long text out of the log
  d := d - 'api_key' - 'secret' - 'password' - 'token';
  perform public.team_note(tg_table_name || ' ' || lower(tg_op), coalesce(n->>'id', o->>'id', n->>'user_id', o->>'user_id', ''), d);
  return coalesce(new, old);
end $$;

do $$
declare tb text;
begin
  foreach tb in array array['profiles','bars','bar_roles','account_reports','courts','court_members','broadcasts','senders','team_members'] loop
    execute format('drop trigger if exists team_log_change on public.%I', tb);
    execute format('create trigger team_log_change after insert or update or delete on public.%I for each row execute function public.log_team_change()', tb);
  end loop;
end $$;

-- 4. Owner manages the team -----------------------------------------------------------------------------
create or replace function public.clean_perms(p text[]) returns text[] language sql immutable
as $$ select coalesce(array_agg(distinct x order by x), '{}') from unnest(p) x
  where x in ('lawyers','public','search','report','bars','courts','broadcast') $$;

create or replace function public.team_add(p_phone text, p_perms text[], p_preset text, p_title text) returns uuid
language plpgsql volatile security definer set search_path = public
as $$
declare u profiles;
begin
  if not public.is_admin() then raise exception 'only the owner manages the team'; end if;
  select * into u from profiles where phone = regexp_replace(coalesce(p_phone, ''), '\D', '', 'g');
  if u.id is null then raise exception 'no account with this number: ask them to sign up first'; end if;
  if u.role = 'admin' then raise exception 'this is the owner account'; end if;
  insert into team_members (user_id, perms, preset, title, status, added_by)
  values (u.id, public.clean_perms(p_perms), left(coalesce(p_preset, ''), 40), left(coalesce(p_title, ''), 80), 'active', auth.uid())
  on conflict (user_id) do update set perms = excluded.perms, preset = excluded.preset, title = excluded.title,
    status = 'active', updated_at = now();
  return u.id;
end $$;

create or replace function public.team_update(p_user uuid, p_perms text[], p_preset text, p_title text, p_status text) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.is_admin() then raise exception 'only the owner manages the team'; end if;
  if p_status not in ('active', 'suspended') then raise exception 'wrong status'; end if;
  update team_members set perms = public.clean_perms(p_perms), preset = left(coalesce(p_preset, ''), 40),
    title = left(coalesce(p_title, ''), 80), status = p_status, updated_at = now()
  where user_id = p_user;
  if not found then raise exception 'not a team member'; end if;
end $$;

create or replace function public.team_remove(p_user uuid) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.is_admin() then raise exception 'only the owner manages the team'; end if;
  delete from team_members where user_id = p_user;
end $$;

create or replace function public.team_list() returns table(user_id uuid, name text, phone text, role text, perms text[],
  preset text, title text, status text, created_at timestamptz, last_action timestamptz)
language sql stable security definer set search_path = public
as $$ select t.user_id, p.name, p.phone, p.role, t.perms, t.preset, t.title, t.status, t.created_at,
    (select max(l.created_at) from team_log l where l.actor = t.user_id)
  from team_members t join profiles p on p.id = t.user_id
  where public.is_admin() order by t.created_at $$;

-- lawyer approval by a team member (the profile guard is switched off just for this change)
create or replace function public.set_lawyer_approved(p_user uuid, p_ok boolean) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.has_perm('lawyers') then raise exception 'not allowed'; end if;
  perform set_config('app.guard_off', 'on', true);
  update profiles set approved = p_ok where id = p_user and role = 'lawyer';
  perform set_config('app.guard_off', 'off', true);
end $$;

-- 5. Existing team functions now check the matching permission -----------------------------------------
-- Each function is rewritten from its stored text with public.is_admin() replaced by public.has_perm('<perm>').
do $$
declare
  m jsonb := '{
    "audience_count":"broadcast", "send_broadcast":"broadcast",
    "add_bar":"bars", "add_bar_officer":"bars", "bar_audience":"bars", "bar_member_names":"bars",
    "decide_bar_role":"bars", "remove_bar_role":"bars", "set_account_status":"bars", "withdraw_report":"bars",
    "court_cause_list":"courts", "court_people":"courts", "decide_court_member":"courts", "remove_court_member":"courts",
    "set_court_staff_cap":"courts", "set_judge_seats":"courts", "verify_court_member":"courts"}';
  f record;
  def text;
begin
  for f in select p.oid, p.proname from pg_proc p join pg_namespace s on s.oid = p.pronamespace
           where s.nspname = 'public' and p.proname in (select jsonb_object_keys(m)) loop
    def := pg_get_functiondef(f.oid);
    if position('public.is_admin()' in def) > 0 then
      execute replace(def, 'public.is_admin()', format('public.has_perm(%L)', m->>f.proname));
    end if;
  end loop;
  -- a team member with the courts permission may also add a court
  for f in select p.oid from pg_proc p join pg_namespace s on s.oid = p.pronamespace where s.nspname = 'public' and p.proname = 'create_court' loop
    def := pg_get_functiondef(f.oid);
    if position('public.my_role() in (''court'', ''admin'')' in def) > 0 then
      execute replace(def, 'public.my_role() in (''court'', ''admin'')', '(public.my_role() = ''court'' or public.has_perm(''courts''))');
    end if;
  end loop;
end $$;

-- 6. What team members may read or change, by permission ------------------------------------------------
drop policy if exists "own profile" on public.profiles;
create policy "own profile" on public.profiles for select using (id = auth.uid() or public.is_admin() or public.team_sees_profile(role));

drop policy if exists "team reads cases" on public.cases;
create policy "team reads cases" on public.cases for select using (public.has_perm('search'));
drop policy if exists "team reads follows" on public.follows;
create policy "team reads follows" on public.follows for select using (public.has_perm('search') or public.has_perm('public'));

drop policy if exists "team reads reminders" on public.reminders;
create policy "team reads reminders" on public.reminders for select using (public.has_perm('report'));
drop policy if exists "team reads broadcasts" on public.broadcasts;
create policy "team reads broadcasts" on public.broadcasts for select using (public.has_perm('report') or public.has_perm('broadcast'));
drop policy if exists "team reads outbox" on public.outbox;
create policy "team reads outbox" on public.outbox for select using (public.has_perm('report'));

drop policy if exists "team manages bars" on public.bars;
create policy "team manages bars" on public.bars for all using (public.has_perm('bars')) with check (public.has_perm('bars'));
drop policy if exists "team reads bar roles" on public.bar_roles;
create policy "team reads bar roles" on public.bar_roles for select using (public.has_perm('bars'));
drop policy if exists "team reads reports" on public.account_reports;
create policy "team reads reports" on public.account_reports for select using (public.has_perm('bars'));
drop policy if exists "team reads bar letters" on storage.objects;
create policy "team reads bar letters" on storage.objects for select to authenticated
  using (bucket_id = 'bar-letters' and public.has_perm('bars'));

drop policy if exists "team edits courts" on public.courts;
create policy "team edits courts" on public.courts for update using (public.has_perm('courts')) with check (public.has_perm('courts'));
drop policy if exists "team reads court members" on public.court_members;
create policy "team reads court members" on public.court_members for select using (public.has_perm('courts'));
drop policy if exists "team reads court docs" on storage.objects;
create policy "team reads court docs" on storage.objects for select to authenticated
  using (bucket_id = 'court-docs' and public.has_perm('courts'));

drop policy if exists "team reads notices" on public.notices;
create policy "team reads notices" on public.notices for select using (public.has_perm('broadcast') or public.has_perm('courts'));

-- SMS/call accounts stay owner-only ("admin manages senders" in senders.sql).

grant execute on function public.has_perm(text), public.is_team(), public.my_team(), public.team_add(text, text[], text, text),
  public.team_update(uuid, text[], text, text, text), public.team_remove(uuid), public.team_list(),
  public.set_lawyer_approved(uuid, boolean) to authenticated;
revoke execute on function public.team_note(text, text, jsonb) from public, anon, authenticated;
