-- Phase 7: bar councils. Run once in Supabase > SQL Editor after phase6.sql. Safe to run again.
-- Lawyers pick their bar at sign-up and no longer wait for approval. A president is approved by the
-- app team after uploading the election letter; the president adds the general secretary; president
-- and GS add up to 10 office-bearers, message all lawyers of the bar, post or cancel a strike, see a
-- names-only list of the bar, and report fake accounts to the app team.

-- 1. Bars -------------------------------------------------------------------------------------------
create table if not exists public.bars (
  id uuid primary key default gen_random_uuid(),
  name_en text not null unique,
  name_ur text not null default '',
  province text not null default '',
  district text not null default '',
  kind text not null default 'district' check (kind in ('supreme', 'high_court', 'district', 'tehsil', 'other')),
  approved boolean not null default true,
  added_by uuid references public.profiles(id) on delete set null,
  monthly_free int not null default 2000,
  created_at timestamptz not null default now()
);
alter table public.bars enable row level security;
grant select, insert, update, delete on public.bars to authenticated;
grant select on public.bars to anon;
drop policy if exists "anyone reads approved bars" on public.bars;
create policy "anyone reads approved bars" on public.bars for select using (approved or added_by = auth.uid() or public.is_admin());
drop policy if exists "admin manages bars" on public.bars;
create policy "admin manages bars" on public.bars for all using (public.is_admin()) with check (public.is_admin());

-- a lawyer whose bar is missing can add it; others see it once the app team approves it
create or replace function public.add_bar(p_name text, p_district text, p_province text) returns uuid
language plpgsql volatile security definer set search_path = public
as $$ declare b uuid; begin
  if auth.uid() is null then raise exception 'not allowed'; end if;
  if length(trim(p_name)) < 3 then raise exception 'bar name is too short'; end if;
  select id into b from bars where lower(name_en) = lower(trim(p_name)) or name_ur = trim(p_name);
  if b is not null then return b; end if;
  insert into bars(name_en, name_ur, district, province, kind, approved, added_by)
    values (trim(p_name), trim(p_name), trim(p_district), trim(p_province), 'other', public.is_admin(), auth.uid())
    returning id into b;
  return b;
end $$;

-- 2. Profiles: bar, account status -------------------------------------------------------------------
alter table public.profiles add column if not exists bar_id uuid references public.bars(id) on delete set null;
alter table public.profiles add column if not exists status text not null default 'active';
alter table public.profiles add column if not exists status_note text not null default '';
alter table public.profiles add column if not exists status_until timestamptz;
do $$ begin
  alter table public.profiles add constraint profiles_status_check check (status in ('active', 'suspended', 'blocked'));
exception when duplicate_object then null; end $$;
create index if not exists profiles_bar_idx on public.profiles(bar_id);

-- lawyers no longer need approval; status is set only by the app team
create or replace function public.guard_profile() returns trigger language plpgsql security definer set search_path = public
as $$
begin
  if public.is_admin() or current_setting('app.guard_off', true) = 'on' then return new; end if;
  if tg_op = 'INSERT' then
    if new.role = 'admin' then raise exception 'admin role is set by the app team only'; end if;
    if auth.uid() is not null and new.phone <> split_part(coalesce(auth.jwt()->>'email',''), '@', 1) then
      raise exception 'phone must match the sign-in number';
    end if;
    new.approved := true;
    new.status := 'active'; new.status_note := ''; new.status_until := null;
  else
    new.role := old.role; new.approved := old.approved; new.cnic := old.cnic; new.phone := old.phone;
    new.status := old.status; new.status_note := old.status_note; new.status_until := old.status_until;
  end if;
  return new;
end $$;

-- a suspended or blocked lawyer cannot change cases
create or replace function public.is_approved_lawyer() returns boolean language sql stable security definer set search_path = public
as $$ select coalesce((select role = 'lawyer' and approved and status = 'active' from profiles where id = auth.uid()), false) $$;

-- approve lawyers who were still waiting (the guard would undo this, so it is switched off around it)
alter table public.profiles disable trigger user;
update public.profiles set approved = true where role = 'lawyer' and not approved;
alter table public.profiles enable trigger user;

-- 3. Office-bearers -----------------------------------------------------------------------------------
create table if not exists public.bar_roles (
  id uuid primary key default gen_random_uuid(),
  bar_id uuid not null references public.bars(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null check (role in ('president', 'gs', 'office')),
  title text not null default '',
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'removed')),
  letter_path text not null default '',
  note text not null default '',
  added_by uuid references public.profiles(id) on delete set null,
  decided_by uuid references public.profiles(id) on delete set null,
  decided_at timestamptz,
  created_at timestamptz not null default now()
);
create unique index if not exists bar_roles_one_president on public.bar_roles(bar_id) where role = 'president' and status = 'approved';
create unique index if not exists bar_roles_one_gs on public.bar_roles(bar_id) where role = 'gs' and status = 'approved';
create unique index if not exists bar_roles_one_live on public.bar_roles(bar_id, user_id) where status in ('pending', 'approved');
alter table public.bar_roles enable row level security;
grant select on public.bar_roles to authenticated;

create or replace function public.is_bar_head(p_bar uuid) returns boolean language sql stable security definer set search_path = public
as $$ select exists(select 1 from bar_roles r join profiles p on p.id = r.user_id
  where r.bar_id = p_bar and r.user_id = auth.uid() and r.status = 'approved' and r.role in ('president', 'gs') and p.status = 'active') $$;

drop policy if exists "see own and own bar roles" on public.bar_roles;
create policy "see own and own bar roles" on public.bar_roles for select
  using (user_id = auth.uid() or public.is_admin() or public.is_bar_head(bar_id));

-- election letters: private files, the owner uploads into a folder named by their id, only the app team reads
insert into storage.buckets (id, name, public) values ('bar-letters', 'bar-letters', false) on conflict (id) do nothing;
drop policy if exists "upload own bar letter" on storage.objects;
create policy "upload own bar letter" on storage.objects for insert to authenticated
  with check (bucket_id = 'bar-letters' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "app team reads bar letters" on storage.objects;
create policy "app team reads bar letters" on storage.objects for select to authenticated
  using (bucket_id = 'bar-letters' and (public.is_admin() or (storage.foldername(name))[1] = auth.uid()::text));

-- a lawyer applies to be president or general secretary of a bar
create or replace function public.apply_bar_role(p_bar uuid, p_role text, p_letter text, p_note text) returns uuid
language plpgsql volatile security definer set search_path = public
as $$ declare r uuid; begin
  if not public.is_approved_lawyer() then raise exception 'only lawyers can apply'; end if;
  if p_role not in ('president', 'gs') then raise exception 'wrong role'; end if;
  if coalesce(p_letter, '') = '' then raise exception 'election letter is required'; end if;
  if exists(select 1 from bar_roles where bar_id = p_bar and user_id = auth.uid() and status in ('pending', 'approved')) then
    raise exception 'you already have a request or post in this bar';
  end if;
  insert into bar_roles(bar_id, user_id, role, title, letter_path, note, added_by)
    values (p_bar, auth.uid(), p_role, case p_role when 'president' then 'صدر' else 'جنرل سیکرٹری' end,
            p_letter, left(coalesce(p_note, ''), 300), auth.uid())
    returning id into r;
  return r;
end $$;

-- the app team approves or rejects a request; approving replaces whoever held that post
create or replace function public.decide_bar_role(p_id uuid, p_ok boolean) returns void
language plpgsql volatile security definer set search_path = public
as $$ declare x bar_roles; begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  select * into x from bar_roles where id = p_id;
  if x.id is null or x.status <> 'pending' then raise exception 'request not found'; end if;
  if p_ok then
    update bar_roles set status = 'removed', decided_by = auth.uid(), decided_at = now()
      where bar_id = x.bar_id and role = x.role and status = 'approved' and x.role in ('president', 'gs');
    update bar_roles set status = 'approved', decided_by = auth.uid(), decided_at = now() where id = p_id;
    perform set_config('app.guard_off', 'on', true);
    update profiles set bar_id = x.bar_id where id = x.user_id;
    perform set_config('app.guard_off', 'off', true);
  else
    update bar_roles set status = 'rejected', decided_by = auth.uid(), decided_at = now() where id = p_id;
  end if;
end $$;

-- president adds the GS; president or GS add up to 10 office-bearers. The person must be a lawyer.
create or replace function public.add_bar_officer(p_bar uuid, p_phone text, p_role text, p_title text) returns uuid
language plpgsql volatile security definer set search_path = public
as $$ declare u uuid; r uuid; begin
  if p_role not in ('gs', 'office') then raise exception 'wrong role'; end if;
  if not (public.is_admin() or (p_role = 'gs' and exists(select 1 from bar_roles where bar_id = p_bar and user_id = auth.uid()
            and role = 'president' and status = 'approved')) or (p_role = 'office' and public.is_bar_head(p_bar))) then
    raise exception 'not allowed';
  end if;
  select id into u from profiles where phone = p_phone and role = 'lawyer' and status = 'active';
  if u is null then raise exception 'no lawyer account with this number'; end if;
  if p_role = 'office' and (select count(*) from bar_roles where bar_id = p_bar and role = 'office' and status = 'approved') >= 10 then
    raise exception 'all 10 office-bearer seats are filled';
  end if;
  update bar_roles set status = 'removed', decided_by = auth.uid(), decided_at = now()
    where bar_id = p_bar and status in ('pending', 'approved') and (user_id = u or (p_role = 'gs' and role = 'gs'));
  insert into bar_roles(bar_id, user_id, role, title, status, added_by, decided_by, decided_at)
    values (p_bar, u, p_role, coalesce(nullif(trim(p_title), ''), case p_role when 'gs' then 'جنرل سیکرٹری' else 'عہدیدار' end),
            'approved', auth.uid(), auth.uid(), now())
    returning id into r;
  return r;
end $$;

-- the app team removes anyone (e.g. after an election); president removes GS and office-bearers; GS removes office-bearers
create or replace function public.remove_bar_role(p_id uuid) returns void
language plpgsql volatile security definer set search_path = public
as $$ declare x bar_roles; begin
  select * into x from bar_roles where id = p_id;
  if x.id is null then raise exception 'not found'; end if;
  if not (public.is_admin() or x.user_id = auth.uid()
          or (x.role = 'office' and public.is_bar_head(x.bar_id))
          or (x.role = 'gs' and exists(select 1 from bar_roles where bar_id = x.bar_id and user_id = auth.uid()
                and role = 'president' and status = 'approved'))) then
    raise exception 'not allowed';
  end if;
  update bar_roles set status = 'removed', decided_by = auth.uid(), decided_at = now() where id = p_id;
end $$;

-- the president's names-only list of the bar
create or replace function public.bar_member_names(p_bar uuid) returns table(id uuid, name text, post text)
language plpgsql stable security definer set search_path = public
as $$ begin
  if not (public.is_admin() or public.is_bar_head(p_bar)) then raise exception 'not allowed'; end if;
  return query select p.id, p.name, coalesce((select r.title from bar_roles r where r.bar_id = p_bar and r.user_id = p.id
      and r.status = 'approved' limit 1), '')
    from profiles p where p.bar_id = p_bar and p.role = 'lawyer' and p.status <> 'blocked' order by p.name;
end $$;

-- 4. Fake-account reports and account status -----------------------------------------------------------
create table if not exists public.account_reports (
  id uuid primary key default gen_random_uuid(),
  bar_id uuid references public.bars(id) on delete set null,
  user_id uuid not null references public.profiles(id) on delete cascade,
  reported_by uuid references public.profiles(id) on delete set null,
  reason text not null default '',
  status text not null default 'open' check (status in ('open', 'withdrawn', 'upheld', 'dismissed')),
  created_at timestamptz not null default now(),
  closed_at timestamptz
);
alter table public.account_reports enable row level security;
grant select on public.account_reports to authenticated;
drop policy if exists "reporter and team read reports" on public.account_reports;
create policy "reporter and team read reports" on public.account_reports for select
  using (public.is_admin() or reported_by = auth.uid());

create or replace function public.report_account(p_bar uuid, p_user uuid, p_reason text) returns uuid
language plpgsql volatile security definer set search_path = public
as $$ declare r uuid; begin
  if not public.is_bar_head(p_bar) then raise exception 'not allowed'; end if;
  if not exists(select 1 from profiles where id = p_user and bar_id = p_bar) then raise exception 'not in this bar'; end if;
  if exists(select 1 from account_reports where user_id = p_user and status = 'open') then raise exception 'already reported'; end if;
  insert into account_reports(bar_id, user_id, reported_by, reason) values (p_bar, p_user, auth.uid(), left(coalesce(p_reason, ''), 500))
    returning id into r;
  return r;
end $$;

-- the president withdraws a report; a suspension it caused is lifted
create or replace function public.withdraw_report(p_id uuid) returns void
language plpgsql volatile security definer set search_path = public
as $$ declare x account_reports; begin
  select * into x from account_reports where id = p_id;
  if x.id is null or x.status <> 'open' then raise exception 'not found'; end if;
  if not (x.reported_by = auth.uid() or public.is_admin()) then raise exception 'not allowed'; end if;
  update account_reports set status = 'withdrawn', closed_at = now() where id = p_id;
  perform set_config('app.guard_off', 'on', true);
  update profiles set status = 'active', status_note = '', status_until = null where id = x.user_id and status = 'suspended';
  perform set_config('app.guard_off', 'off', true);
end $$;

-- the app team suspends (for some days, to give time to prove), restores or blocks an account
create or replace function public.set_account_status(p_user uuid, p_status text, p_days int, p_note text) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  if p_status not in ('active', 'suspended', 'blocked') then raise exception 'wrong status'; end if;
  perform set_config('app.guard_off', 'on', true);
  update profiles set status = p_status, status_note = left(coalesce(p_note, ''), 300),
    status_until = case when p_status = 'suspended' and coalesce(p_days, 0) > 0 then now() + make_interval(days => p_days) end
    where id = p_user and role <> 'admin';
    perform set_config('app.guard_off', 'off', true);
  update account_reports set status = case p_status when 'blocked' then 'upheld' else 'dismissed' end, closed_at = now()
    where user_id = p_user and status = 'open' and p_status <> 'suspended';
  if p_status <> 'active' then
    update bar_roles set status = 'removed', decided_by = auth.uid(), decided_at = now()
      where user_id = p_user and status in ('pending', 'approved') and p_status = 'blocked';
  end if;
end $$;

-- 5. Bar messages and strikes ------------------------------------------------------------------------
create table if not exists public.strikes (
  id uuid primary key default gen_random_uuid(),
  bar_id uuid not null references public.bars(id) on delete cascade,
  day date not null,
  message text not null default '',
  cancelled boolean not null default false,
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  cancelled_at timestamptz
);
create index if not exists strikes_bar_day on public.strikes(bar_id, day);
alter table public.strikes enable row level security;
grant select on public.strikes to authenticated;
drop policy if exists "signed-in users read strikes" on public.strikes;
create policy "signed-in users read strikes" on public.strikes for select using (auth.uid() is not null);

alter table public.broadcasts add column if not exists bar_id uuid references public.bars(id) on delete set null;

-- audiences: the phase 6 ones, plus {"to":"bar","value":"<bar id>"} (all lawyers of a bar) and
-- {"to":"bar_day","value":"<bar id>","date":"YYYY-MM-DD"} (lawyers of that bar with a hearing that day, and their clients)
create or replace function public.audience_phones(aud jsonb) returns table(phone text)
language sql stable security definer set search_path = public
as $$
  with a as (select coalesce(aud->>'to', '') as t, coalesce(aud->>'value', '') as v, coalesce(aud->>'date', '') as d,
                    coalesce(array(select jsonb_array_elements_text(coalesce(aud->'ids', '[]'::jsonb))), '{}') as ids),
  p as (
    select pr.phone from profiles pr, a where pr.role <> 'admin' and pr.status = 'active' and (
         a.t = 'all'
      or (a.t = 'lawyers' and pr.role = 'lawyer')
      or (a.t = 'clients' and pr.role = 'client')
      or (a.t = 'city' and a.v <> '' and pr.city ilike '%' || a.v || '%')
      or (a.t = 'users' and pr.id::text = any(a.ids))
      or (a.t = 'bar' and pr.role = 'lawyer' and pr.bar_id::text = a.v))
    union
    select c.client_phone from cases c, a where c.client_phone <> '' and not c.closed and (
         a.t in ('all', 'clients')
      or (a.t = 'court' and a.v <> '' and (c.court_name ilike '%' || a.v || '%' or c.district ilike '%' || a.v || '%')))
    union
    select pr.phone from cases c join profiles pr on pr.id = c.lawyer_id, a
      where a.t = 'court' and a.v <> '' and not c.closed
        and (c.court_name ilike '%' || a.v || '%' or c.district ilike '%' || a.v || '%')
    union
    select x.phone from a, cases c join profiles pr on pr.id = c.lawyer_id,
      lateral (values (pr.phone), (c.client_phone)) x(phone)
      where a.t = 'bar_day' and pr.bar_id::text = a.v and not c.closed and c.next_date = a.d and x.phone <> ''
  )
  select distinct phone from p where phone ~ '^03[0-9]{9}$'
$$;
revoke execute on function public.audience_phones(jsonb) from public, anon, authenticated;

-- shared queueing used by the admin and by bar heads
create or replace function public.queue_broadcast(aud jsonb, msg text, want_sms boolean, want_call boolean, notice_kind text, p_bar uuid)
returns uuid language plpgsql volatile security definer set search_path = public
as $$
declare b uuid; n int;
begin
  if not (want_sms or want_call) then raise exception 'choose SMS or call'; end if;
  insert into broadcasts(created_by, kind, audience, message, send_sms, send_call, bar_id)
    values (auth.uid(), notice_kind, aud, trim(msg), want_sms, want_call, p_bar) returning id into b;
  insert into outbox(broadcast_id, to_phone, kind)
    select b, ph.phone, k.kind from public.audience_phones(aud) ph,
      (select 'sms' as kind where want_sms union all select 'call' where want_call) k
    on conflict do nothing;
  get diagnostics n = row_count;
  update broadcasts set total = n where id = b;
  return b;
end $$;
revoke execute on function public.queue_broadcast(jsonb, text, boolean, boolean, text, uuid) from public, anon, authenticated;

create or replace function public.send_broadcast(aud jsonb, msg text, want_sms boolean, want_call boolean, notice_kind text default 'announcement')
returns uuid language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  return public.queue_broadcast(aud, msg, want_sms, want_call, notice_kind, null);
end $$;

-- messages a bar has used this month (SMS and calls)
create or replace function public.bar_month_used(p_bar uuid) returns int
language sql stable security definer set search_path = public
as $$ select coalesce(sum(total), 0)::int from broadcasts where bar_id = p_bar and created_at >= date_trunc('month', now()) $$;

-- how many numbers a bar message would reach, and how much of the monthly free quota is left
create or replace function public.bar_audience(p_bar uuid, p_day text default '') returns jsonb
language plpgsql stable security definer set search_path = public
as $$ begin
  if not (public.is_admin() or public.is_bar_head(p_bar)) then raise exception 'not allowed'; end if;
  return jsonb_build_object(
    'count', (select count(*) from public.audience_phones(case when coalesce(p_day, '') = '' then jsonb_build_object('to', 'bar', 'value', p_bar)
                else jsonb_build_object('to', 'bar_day', 'value', p_bar, 'date', p_day) end)),
    'used', public.bar_month_used(p_bar),
    'free', (select monthly_free from bars where id = p_bar));
end $$;

create or replace function public.bar_send(p_bar uuid, msg text, want_sms boolean, want_call boolean) returns uuid
language plpgsql volatile security definer set search_path = public
as $$ declare aud jsonb := jsonb_build_object('to', 'bar', 'value', p_bar); need int; begin
  if not public.is_bar_head(p_bar) then raise exception 'not allowed'; end if;
  need := (select count(*) from public.audience_phones(aud)) * ((want_sms)::int + (want_call)::int);
  if public.bar_month_used(p_bar) + need > (select monthly_free from bars where id = p_bar) then
    raise exception 'monthly free limit reached: contact the app team for a bar package';
  end if;
  return public.queue_broadcast(aud, msg, want_sms, want_call, 'announcement', p_bar);
end $$;

-- post or cancel a strike; that day's lawyers of the bar and their clients are told at once
create or replace function public.bar_strike(p_bar uuid, p_day date, msg text, p_cancel boolean, want_call boolean default false) returns uuid
language plpgsql volatile security definer set search_path = public
as $$ declare s uuid; begin
  if not public.is_bar_head(p_bar) then raise exception 'not allowed'; end if;
  if p_day < current_date then raise exception 'date has passed'; end if;
  if p_cancel then
    update strikes set cancelled = true, cancelled_at = now() where bar_id = p_bar and day = p_day and not cancelled returning id into s;
    if s is null then raise exception 'no strike on this date'; end if;
  else
    if exists(select 1 from strikes where bar_id = p_bar and day = p_day and not cancelled) then raise exception 'strike already posted for this date'; end if;
    insert into strikes(bar_id, day, message, created_by) values (p_bar, p_day, trim(msg), auth.uid()) returning id into s;
  end if;
  perform public.queue_broadcast(jsonb_build_object('to', 'bar_day', 'value', p_bar, 'date', p_day::text),
    msg, true, want_call, case when p_cancel then 'strike_cancel' else 'strike' end, p_bar);
  return s;
end $$;

-- 6. Permissions ----------------------------------------------------------------------------------------
revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;
grant execute on function public.account_exists(text, text) to anon;
revoke execute on function public.audience_phones(jsonb) from authenticated;
revoke execute on function public.queue_broadcast(jsonb, text, boolean, boolean, text, uuid) from authenticated;
revoke execute on function public.broadcast_counts(uuid) from authenticated;
grant execute on function public.broadcast_counts(uuid) to service_role;
grant execute on function public.due_reminders() to service_role;

-- 7. Bar list for all of Pakistan (district bars and high-court bars). Tehsil bars can be added by the
-- app team or by a lawyer (shown to others after approval).
insert into public.bars(name_en, name_ur, province, district, kind) values
 ('Supreme Court Bar Association', 'سپریم کورٹ بار ایسوسی ایشن', 'federal', 'Islamabad', 'supreme'),
 ('Islamabad High Court Bar Association', 'اسلام آباد ہائی کورٹ بار ایسوسی ایشن', 'islamabad', 'Islamabad', 'high_court'),
 ('Lahore High Court Bar Association', 'لاہور ہائی کورٹ بار ایسوسی ایشن', 'punjab', 'Lahore', 'high_court'),
 ('High Court Bar Association Multan', 'ہائی کورٹ بار ایسوسی ایشن ملتان', 'punjab', 'Multan', 'high_court'),
 ('High Court Bar Association Bahawalpur', 'ہائی کورٹ بار ایسوسی ایشن بہاولپور', 'punjab', 'Bahawalpur', 'high_court'),
 ('High Court Bar Association Rawalpindi', 'ہائی کورٹ بار ایسوسی ایشن راولپنڈی', 'punjab', 'Rawalpindi', 'high_court'),
 ('Sindh High Court Bar Association', 'سندھ ہائی کورٹ بار ایسوسی ایشن', 'sindh', 'Karachi South', 'high_court'),
 ('High Court Bar Association Hyderabad', 'ہائی کورٹ بار ایسوسی ایشن حیدرآباد', 'sindh', 'Hyderabad', 'high_court'),
 ('High Court Bar Association Sukkur', 'ہائی کورٹ بار ایسوسی ایشن سکھر', 'sindh', 'Sukkur', 'high_court'),
 ('High Court Bar Association Larkana', 'ہائی کورٹ بار ایسوسی ایشن لاڑکانہ', 'sindh', 'Larkana', 'high_court'),
 ('Peshawar High Court Bar Association', 'پشاور ہائی کورٹ بار ایسوسی ایشن', 'kp', 'Peshawar', 'high_court'),
 ('High Court Bar Association Abbottabad', 'ہائی کورٹ بار ایسوسی ایشن ایبٹ آباد', 'kp', 'Abbottabad', 'high_court'),
 ('High Court Bar Association Mingora', 'ہائی کورٹ بار ایسوسی ایشن مینگورہ', 'kp', 'Swat', 'high_court'),
 ('High Court Bar Association Dera Ismail Khan', 'ہائی کورٹ بار ایسوسی ایشن ڈیرہ اسماعیل خان', 'kp', 'Dera Ismail Khan', 'high_court'),
 ('High Court Bar Association Bannu', 'ہائی کورٹ بار ایسوسی ایشن بنوں', 'kp', 'Bannu', 'high_court'),
 ('Balochistan High Court Bar Association', 'بلوچستان ہائی کورٹ بار ایسوسی ایشن', 'balochistan', 'Quetta', 'high_court'),
 ('Karachi Bar Association', 'کراچی بار ایسوسی ایشن', 'sindh', 'Karachi South', 'district'),
 ('Malir Bar Association', 'ملیر بار ایسوسی ایشن', 'sindh', 'Malir', 'district')
on conflict (name_en) do nothing;

insert into public.bars(name_en, name_ur, province, district, kind)
select 'District Bar Association ' || d.en, 'ڈسٹرکٹ بار ایسوسی ایشن ' || d.ur, d.prov, d.en, 'district'
from (values
 ('islamabad','Islamabad','اسلام آباد'),
 ('punjab','Attock','اٹک'),('punjab','Bahawalnagar','بہاولنگر'),('punjab','Bahawalpur','بہاولپور'),('punjab','Bhakkar','بھکر'),
 ('punjab','Chakwal','چکوال'),('punjab','Chiniot','چنیوٹ'),('punjab','Dera Ghazi Khan','ڈیرہ غازی خان'),('punjab','Faisalabad','فیصل آباد'),
 ('punjab','Gujranwala','گوجرانوالہ'),('punjab','Gujrat','گجرات'),('punjab','Hafizabad','حافظ آباد'),('punjab','Jhang','جھنگ'),
 ('punjab','Jhelum','جہلم'),('punjab','Kasur','قصور'),('punjab','Khanewal','خانیوال'),('punjab','Khushab','خوشاب'),
 ('punjab','Kot Addu','کوٹ ادو'),('punjab','Lahore','لاہور'),('punjab','Layyah','لیہ'),('punjab','Lodhran','لودھراں'),
 ('punjab','Mandi Bahauddin','منڈی بہاؤالدین'),('punjab','Mianwali','میانوالی'),('punjab','Multan','ملتان'),('punjab','Murree','مری'),
 ('punjab','Muzaffargarh','مظفرگڑھ'),('punjab','Nankana Sahib','ننکانہ صاحب'),('punjab','Narowal','نارووال'),('punjab','Okara','اوکاڑہ'),
 ('punjab','Pakpattan','پاکپتن'),('punjab','Rahim Yar Khan','رحیم یار خان'),('punjab','Rajanpur','راجن پور'),('punjab','Rawalpindi','راولپنڈی'),
 ('punjab','Sahiwal','ساہیوال'),('punjab','Sargodha','سرگودھا'),('punjab','Sheikhupura','شیخوپورہ'),('punjab','Sialkot','سیالکوٹ'),
 ('punjab','Talagang','تلہ گنگ'),('punjab','Taunsa','تونسہ'),('punjab','Toba Tek Singh','ٹوبہ ٹیک سنگھ'),('punjab','Vehari','وہاڑی'),
 ('punjab','Wazirabad','وزیرآباد'),
 ('sindh','Badin','بدین'),('sindh','Dadu','دادو'),('sindh','Ghotki','گھوٹکی'),('sindh','Hyderabad','حیدرآباد'),('sindh','Jacobabad','جیکب آباد'),
 ('sindh','Jamshoro','جامشورو'),('sindh','Karachi Central','کراچی سینٹرل'),('sindh','Karachi East','کراچی ایسٹ'),('sindh','Karachi West','کراچی ویسٹ'),
 ('sindh','Keamari','کیماڑی'),('sindh','Korangi','کورنگی'),('sindh','Kashmore','کشمور'),('sindh','Khairpur','خیرپور'),('sindh','Larkana','لاڑکانہ'),
 ('sindh','Matiari','مٹیاری'),('sindh','Mirpurkhas','میرپورخاص'),('sindh','Naushahro Feroze','نوشہرو فیروز'),('sindh','Shaheed Benazirabad','شہید بینظیر آباد'),
 ('sindh','Qambar Shahdadkot','قمبر شہدادکوٹ'),('sindh','Sanghar','سانگھڑ'),('sindh','Shikarpur','شکارپور'),('sindh','Sujawal','سجاول'),
 ('sindh','Sukkur','سکھر'),('sindh','Tando Allahyar','ٹنڈو الہ یار'),('sindh','Tando Muhammad Khan','ٹنڈو محمد خان'),('sindh','Tharparkar','تھرپارکر'),
 ('sindh','Thatta','ٹھٹھہ'),('sindh','Umerkot','عمرکوٹ'),
 ('kp','Abbottabad','ایبٹ آباد'),('kp','Bajaur','باجوڑ'),('kp','Bannu','بنوں'),('kp','Batagram','بٹگرام'),('kp','Buner','بونیر'),
 ('kp','Charsadda','چارسدہ'),('kp','Chitral','چترال'),('kp','Dera Ismail Khan','ڈیرہ اسماعیل خان'),('kp','Hangu','ہنگو'),('kp','Haripur','ہری پور'),
 ('kp','Karak','کرک'),('kp','Khyber','خیبر'),('kp','Kohat','کوہاٹ'),('kp','Kohistan','کوہستان'),('kp','Kurram','کرم'),('kp','Lakki Marwat','لکی مروت'),
 ('kp','Lower Dir','لوئر دیر'),('kp','Upper Dir','اپر دیر'),('kp','Malakand','مالاکنڈ'),('kp','Mansehra','مانسہرہ'),('kp','Mardan','مردان'),
 ('kp','Mohmand','مہمند'),('kp','North Waziristan','شمالی وزیرستان'),('kp','South Waziristan','جنوبی وزیرستان'),('kp','Nowshera','نوشہرہ'),
 ('kp','Orakzai','اورکزئی'),('kp','Peshawar','پشاور'),('kp','Shangla','شانگلہ'),('kp','Swabi','صوابی'),('kp','Swat','سوات'),('kp','Tank','ٹانک'),
 ('kp','Torghar','تورغر'),
 ('balochistan','Awaran','آواران'),('balochistan','Barkhan','بارکھان'),('balochistan','Chagai','چاغی'),('balochistan','Chaman','چمن'),
 ('balochistan','Dera Bugti','ڈیرہ بگٹی'),('balochistan','Duki','دکی'),('balochistan','Gwadar','گوادر'),('balochistan','Harnai','ہرنائی'),
 ('balochistan','Hub','حب'),('balochistan','Jafarabad','جعفرآباد'),('balochistan','Jhal Magsi','جھل مگسی'),('balochistan','Kachhi','کچھی'),
 ('balochistan','Kalat','قلات'),('balochistan','Kech','کیچ'),('balochistan','Kharan','خاران'),('balochistan','Khuzdar','خضدار'),
 ('balochistan','Killa Abdullah','قلعہ عبداللہ'),('balochistan','Killa Saifullah','قلعہ سیف اللہ'),('balochistan','Kohlu','کوہلو'),
 ('balochistan','Lasbela','لسبیلہ'),('balochistan','Loralai','لورالائی'),('balochistan','Mastung','مستونگ'),('balochistan','Musakhel','موسیٰ خیل'),
 ('balochistan','Nasirabad','نصیرآباد'),('balochistan','Nushki','نوشکی'),('balochistan','Panjgur','پنجگور'),('balochistan','Pishin','پشین'),
 ('balochistan','Quetta','کوئٹہ'),('balochistan','Sherani','شیرانی'),('balochistan','Sibi','سبی'),('balochistan','Sohbatpur','صحبت پور'),
 ('balochistan','Surab','سوراب'),('balochistan','Usta Muhammad','استا محمد'),('balochistan','Washuk','واشک'),('balochistan','Zhob','ژوب'),
 ('balochistan','Ziarat','زیارت'),
 ('gb','Gilgit','گلگت'),('gb','Skardu','سکردو'),('gb','Hunza','ہنزہ'),('gb','Nagar','نگر'),('gb','Ghizer','غذر'),('gb','Diamer','دیامر'),
 ('gb','Astore','استور'),('gb','Ghanche','گانچھے'),('gb','Shigar','شگر'),('gb','Kharmang','کھرمنگ'),
 ('ajk','Muzaffarabad','مظفرآباد'),('ajk','Mirpur','میرپور'),('ajk','Bhimber','بھمبر'),('ajk','Kotli','کوٹلی'),('ajk','Bagh','باغ'),
 ('ajk','Poonch','پونچھ'),('ajk','Sudhnoti','سدھنوتی'),('ajk','Neelum','نیلم'),('ajk','Hattian Bala','ہٹیاں بالا'),('ajk','Haveli','حویلی')
) as d(prov, en, ur)
on conflict (name_en) do nothing;
