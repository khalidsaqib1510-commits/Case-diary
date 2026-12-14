-- Phase 8: court login. Run once in Supabase > SQL Editor after phase7.sql. Safe to run again.
-- Judges and court staff make a "court" account and join their court. A judge's account works at once
-- with an "unverified" mark until the app team checks it outside the app. Staff join with the judge's
-- approval (or the app team's); the judge sets how many staff (up to 10). Members see the court's cause
-- list (cases lawyers linked to the court plus the office's own entries), write remarks and drafts
-- (the judge approves drafts), talk in the court office, swap small files, and post notices.

-- 1. Account type ------------------------------------------------------------------------------------
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check check (role in ('lawyer', 'client', 'admin', 'court'));

-- 2. Courts and members --------------------------------------------------------------------------------
create table if not exists public.courts (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  district text not null default '',
  province text not null default '',
  bar_id uuid references public.bars(id) on delete set null,
  judge_seats int not null default 1 check (judge_seats between 1 and 20),
  staff_cap int not null default 3 check (staff_cap between 0 and 10),
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create unique index if not exists courts_name_district on public.courts(lower(name), lower(district));
alter table public.courts enable row level security;
grant select, update on public.courts to authenticated;
drop policy if exists "signed-in users read courts" on public.courts;
create policy "signed-in users read courts" on public.courts for select using (auth.uid() is not null);
drop policy if exists "admin edits courts" on public.courts;
create policy "admin edits courts" on public.courts for update using (public.is_admin()) with check (public.is_admin());

create table if not exists public.court_members (
  id uuid primary key default gen_random_uuid(),
  court_id uuid not null references public.courts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  post text not null check (post in ('judge', 'reader', 'ahlmad', 'staff')),
  title text not null default '',
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'removed')),
  verified boolean not null default false,
  doc_path text not null default '',
  decided_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create unique index if not exists court_members_live on public.court_members(court_id, user_id) where status in ('pending', 'approved');
alter table public.court_members enable row level security;
grant select on public.court_members to authenticated;

create or replace function public.court_post(p_court uuid) returns text language sql stable security definer set search_path = public
as $$ select m.post from court_members m join profiles p on p.id = m.user_id
  where m.court_id = p_court and m.user_id = auth.uid() and m.status = 'approved' and p.status = 'active' limit 1 $$;
create or replace function public.is_court_member(p_court uuid) returns boolean language sql stable security definer set search_path = public
as $$ select public.court_post(p_court) is not null $$;
create or replace function public.is_court_judge(p_court uuid) returns boolean language sql stable security definer set search_path = public
as $$ select coalesce(public.court_post(p_court) = 'judge', false) $$;

drop policy if exists "members see their court" on public.court_members;
create policy "members see their court" on public.court_members for select
  using (user_id = auth.uid() or public.is_admin() or public.is_court_member(court_id));

-- names of a court's members (members and the app team)
create or replace function public.court_people(p_court uuid) returns table(id uuid, member_id uuid, name text, phone text, post text, title text, status text, verified boolean)
language plpgsql stable security definer set search_path = public
as $$ begin
  if not (public.is_admin() or public.is_court_member(p_court)) then raise exception 'not allowed'; end if;
  return query select p.id, m.id, p.name, p.phone, m.post, m.title, m.status, m.verified
    from court_members m join profiles p on p.id = m.user_id
    where m.court_id = p_court and m.status in ('pending', 'approved') order by m.post = 'judge' desc, p.name;
end $$;

-- a court account adds its court when it is not in the list yet
create or replace function public.create_court(p_name text, p_district text, p_province text, p_bar uuid) returns uuid
language plpgsql volatile security definer set search_path = public
as $$ declare c uuid; begin
  if not (public.my_role() in ('court', 'admin')) then raise exception 'only court accounts can add a court'; end if;
  if length(trim(p_name)) < 3 then raise exception 'court name is too short'; end if;
  select id into c from courts where lower(name) = lower(trim(p_name)) and lower(district) = lower(trim(p_district));
  if c is not null then return c; end if;
  insert into courts(name, district, province, bar_id, created_by) values (trim(p_name), trim(p_district), trim(p_province), p_bar, auth.uid())
    returning id into c;
  return c;
end $$;

-- join a court. A judge works at once (unverified); staff wait for the judge or the app team.
create or replace function public.join_court(p_court uuid, p_post text, p_title text, p_doc text) returns uuid
language plpgsql volatile security definer set search_path = public
as $$ declare r uuid; seats int; begin
  if public.my_role() <> 'court' then raise exception 'only court accounts can join a court'; end if;
  if p_post not in ('judge', 'reader', 'ahlmad', 'staff') then raise exception 'wrong post'; end if;
  if exists(select 1 from court_members where user_id = auth.uid() and status in ('pending', 'approved')) then
    raise exception 'you already belong to a court: leave it first';
  end if;
  if p_post = 'judge' then
    select judge_seats into seats from courts where id = p_court;
    if (select count(*) from court_members where court_id = p_court and post = 'judge' and status = 'approved') >= seats then
      raise exception 'all judge seats of this court are taken: ask the app team';
    end if;
  end if;
  insert into court_members(court_id, user_id, post, title, status, doc_path)
    values (p_court, auth.uid(), p_post, coalesce(nullif(trim(p_title), ''), case p_post when 'judge' then 'جج' when 'reader' then 'ریڈر'
            when 'ahlmad' then 'اہلمد' else 'عملہ' end), case when p_post = 'judge' then 'approved' else 'pending' end, coalesce(p_doc, ''))
    returning id into r;
  return r;
end $$;

create or replace function public.decide_court_member(p_id uuid, p_ok boolean) returns void
language plpgsql volatile security definer set search_path = public
as $$ declare x court_members; begin
  select * into x from court_members where id = p_id;
  if x.id is null or x.status <> 'pending' then raise exception 'request not found'; end if;
  if not (public.is_admin() or public.is_court_judge(x.court_id)) then raise exception 'not allowed'; end if;
  if p_ok and (select count(*) from court_members where court_id = x.court_id and post <> 'judge' and status = 'approved')
       >= (select staff_cap from courts where id = x.court_id) then
    raise exception 'staff limit reached: raise the limit first';
  end if;
  update court_members set status = case when p_ok then 'approved' else 'rejected' end, decided_by = auth.uid() where id = p_id;
end $$;

create or replace function public.remove_court_member(p_id uuid) returns void
language plpgsql volatile security definer set search_path = public
as $$ declare x court_members; begin
  select * into x from court_members where id = p_id;
  if x.id is null then raise exception 'not found'; end if;
  if not (public.is_admin() or x.user_id = auth.uid() or (x.post <> 'judge' and public.is_court_judge(x.court_id))) then
    raise exception 'not allowed';
  end if;
  update court_members set status = 'removed', decided_by = auth.uid() where id = p_id;
end $$;

-- the judge sets the staff limit (up to 10); the app team sets judge seats and verifies members
create or replace function public.set_court_staff_cap(p_court uuid, p_cap int) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not (public.is_admin() or public.is_court_judge(p_court)) then raise exception 'not allowed'; end if;
  update courts set staff_cap = greatest(0, least(10, p_cap)) where id = p_court;
end $$;

create or replace function public.set_judge_seats(p_court uuid, p_seats int) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  update courts set judge_seats = greatest(1, least(20, p_seats)) where id = p_court;
end $$;

create or replace function public.verify_court_member(p_id uuid, p_ok boolean) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  update court_members set verified = p_ok where id = p_id;
end $$;

-- posting orders and court letters: private files, only the uploader and the app team read them
insert into storage.buckets (id, name, public) values ('court-docs', 'court-docs', false) on conflict (id) do nothing;
drop policy if exists "upload own court doc" on storage.objects;
create policy "upload own court doc" on storage.objects for insert to authenticated
  with check (bucket_id = 'court-docs' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "app team reads court docs" on storage.objects;
create policy "app team reads court docs" on storage.objects for select to authenticated
  using (bucket_id = 'court-docs' and (public.is_admin() or (storage.foldername(name))[1] = auth.uid()::text));

-- 3. Cause list ----------------------------------------------------------------------------------------
alter table public.cases add column if not exists court_id uuid references public.courts(id) on delete set null;
create index if not exists cases_court_idx on public.cases(court_id, next_date) where not closed;

-- the office's own record of the court's cause list
create table if not exists public.court_entries (
  id uuid primary key default gen_random_uuid(),
  court_id uuid not null references public.courts(id) on delete cascade,
  day date not null,
  case_no text not null default '',
  title text not null default '',
  parties text not null default '',
  stage text not null default '',
  created_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now()
);
create index if not exists court_entries_day on public.court_entries(court_id, day);
alter table public.court_entries enable row level security;
grant select, insert, update, delete on public.court_entries to authenticated;
drop policy if exists "members manage entries" on public.court_entries;
create policy "members manage entries" on public.court_entries for all
  using (public.is_court_member(court_id)) with check (public.is_court_member(court_id));

-- cases on a court's list between two dates: lawyers' cases (no client details) and office entries
create or replace function public.court_cause_list(p_court uuid, p_from date, p_to date)
returns table(key text, source text, day date, case_no text, title text, parties text, stage text, lawyer text, lawyer_phone text)
language plpgsql stable security definer set search_path = public
as $$ begin
  if not (public.is_admin() or public.is_court_member(p_court)) then raise exception 'not allowed'; end if;
  return query
    select 'c:' || c.id, 'lawyer', c.next_date::date,
           concat_ws(' / ', nullif(c.case_category, ''), nullif(c.case_no, ''), nullif(c.case_year, '')),
           c.title, concat_ws(' بنام ', nullif(c.party_a, ''), nullif(c.party_b, '')), c.stage, p.name, p.phone
      from cases c join profiles p on p.id = c.lawyer_id
      where c.court_id = p_court and not c.closed and c.next_date ~ '^\d{4}-\d{2}-\d{2}$'
        and c.next_date::date between p_from and p_to
    union all
    select 'e:' || e.id, 'office', e.day, e.case_no, e.title, e.parties, e.stage, '', ''
      from court_entries e where e.court_id = p_court and e.day between p_from and p_to
    order by 3, 4;
end $$;

-- 4. Remarks and drafts (only the court's own members see them) -----------------------------------------
create table if not exists public.court_remarks (
  id uuid primary key default gen_random_uuid(),
  court_id uuid not null references public.courts(id) on delete cascade,
  case_key text not null,
  body text not null check (length(body) between 1 and 4000),
  done boolean not null default false,
  done_by uuid references public.profiles(id) on delete set null,
  created_by uuid references public.profiles(id) on delete set null default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists court_remarks_key on public.court_remarks(court_id, case_key);
alter table public.court_remarks enable row level security;
grant select, insert, update on public.court_remarks to authenticated;
drop policy if exists "members read remarks" on public.court_remarks;
create policy "members read remarks" on public.court_remarks for select using (public.is_court_member(court_id));
drop policy if exists "judge writes remarks" on public.court_remarks;
create policy "judge writes remarks" on public.court_remarks for insert
  with check (public.is_court_judge(court_id) and created_by = auth.uid());
drop policy if exists "members mark remarks done" on public.court_remarks;
create policy "members mark remarks done" on public.court_remarks for update
  using (public.is_court_member(court_id)) with check (public.is_court_member(court_id));

create table if not exists public.court_drafts (
  id uuid primary key default gen_random_uuid(),
  court_id uuid not null references public.courts(id) on delete cascade,
  case_key text not null,
  body text not null check (length(body) between 1 and 20000),
  status text not null default 'draft' check (status in ('draft', 'approved', 'returned')),
  history jsonb not null default '[]'::jsonb,
  created_by uuid references public.profiles(id) on delete set null,
  decided_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists court_drafts_key on public.court_drafts(court_id, case_key);
alter table public.court_drafts enable row level security;
grant select on public.court_drafts to authenticated;
drop policy if exists "members read drafts" on public.court_drafts;
create policy "members read drafts" on public.court_drafts for select using (public.is_court_member(court_id));

-- write or edit a draft; every change is kept in its history
create or replace function public.save_draft(p_id uuid, p_court uuid, p_key text, p_body text) returns uuid
language plpgsql volatile security definer set search_path = public
as $$ declare d court_drafts; begin
  if p_id is null then
    if not public.is_court_member(p_court) then raise exception 'not allowed'; end if;
    insert into court_drafts(court_id, case_key, body, created_by, history)
      values (p_court, p_key, trim(p_body), auth.uid(), jsonb_build_array(jsonb_build_object('by', auth.uid(), 'at', now(), 'what', 'written')))
      returning * into d;
    return d.id;
  end if;
  select * into d from court_drafts where id = p_id;
  if d.id is null or not public.is_court_member(d.court_id) then raise exception 'not allowed'; end if;
  if d.status = 'approved' and not public.is_court_judge(d.court_id) then raise exception 'an approved draft can be changed by the judge only'; end if;
  update court_drafts set body = trim(p_body), updated_at = now(), status = case when public.is_court_judge(court_id) then status else 'draft' end,
    history = history || jsonb_build_object('by', auth.uid(), 'at', now(), 'what', 'edited', 'before', d.body)
    where id = p_id;
  return p_id;
end $$;

-- the judge approves or returns a draft
create or replace function public.decide_draft(p_id uuid, p_status text) returns void
language plpgsql volatile security definer set search_path = public
as $$ declare d court_drafts; begin
  select * into d from court_drafts where id = p_id;
  if d.id is null or not public.is_court_judge(d.court_id) then raise exception 'only the judge can approve'; end if;
  if p_status not in ('approved', 'returned', 'draft') then raise exception 'wrong status'; end if;
  update court_drafts set status = p_status, decided_by = auth.uid(), updated_at = now(),
    history = history || jsonb_build_object('by', auth.uid(), 'at', now(), 'what', p_status) where id = p_id;
end $$;

-- 5. Court office messages and files ---------------------------------------------------------------------
create table if not exists public.court_messages (
  id uuid primary key default gen_random_uuid(),
  court_id uuid not null references public.courts(id) on delete cascade,
  user_id uuid references public.profiles(id) on delete set null default auth.uid(),
  body text not null default '',
  file_path text not null default '',
  file_name text not null default '',
  created_at timestamptz not null default now()
);
create index if not exists court_messages_court on public.court_messages(court_id, created_at desc);
alter table public.court_messages enable row level security;
grant select, insert on public.court_messages to authenticated;
drop policy if exists "members read messages" on public.court_messages;
create policy "members read messages" on public.court_messages for select using (public.is_court_member(court_id));
drop policy if exists "members write messages" on public.court_messages;
create policy "members write messages" on public.court_messages for insert
  with check (public.is_court_member(court_id) and user_id = auth.uid() and (length(body) between 1 and 4000 or file_path <> ''));

-- files sent in the court office stay on the server for 7 days only (cleaned by the clean-files function)
insert into storage.buckets (id, name, public, file_size_limit) values ('court-files', 'court-files', false, 10485760)
  on conflict (id) do update set file_size_limit = 10485760;
drop policy if exists "members upload court files" on storage.objects;
create policy "members upload court files" on storage.objects for insert to authenticated
  with check (bucket_id = 'court-files' and public.is_court_member(((storage.foldername(name))[1])::uuid));
drop policy if exists "members read court files" on storage.objects;
create policy "members read court files" on storage.objects for select to authenticated
  using (bucket_id = 'court-files' and public.is_court_member(((storage.foldername(name))[1])::uuid));

-- 6. Notices ----------------------------------------------------------------------------------------------
create table if not exists public.notices (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('court_off', 'judge_leave', 'transfer', 'bar_notice', 'other')),
  court_id uuid references public.courts(id) on delete cascade,
  bar_id uuid references public.bars(id) on delete cascade,
  day date,
  message text not null check (length(message) between 2 and 6000),
  created_by uuid references public.profiles(id) on delete set null default auth.uid(),
  created_at timestamptz not null default now()
);
create index if not exists notices_court on public.notices(court_id, created_at desc);
create index if not exists notices_bar on public.notices(bar_id, created_at desc);
alter table public.notices enable row level security;
grant select on public.notices to authenticated;
drop policy if exists "relevant people read notices" on public.notices;
create policy "relevant people read notices" on public.notices for select using (
  public.is_admin()
  or (court_id is not null and public.is_court_member(court_id))
  or (bar_id is not null and exists(select 1 from profiles p where p.id = auth.uid() and p.bar_id = notices.bar_id))
  or (court_id is not null and kind <> 'bar_notice' and exists(select 1 from cases c where c.court_id = notices.court_id
        and (c.lawyer_id = auth.uid() or exists(select 1 from profiles p where p.id = auth.uid() and p.cnic = any(c.allowed_cnics))))));

-- audiences for court notices: {"to":"court_day","value":"<court id>","date":"YYYY-MM-DD"}
create or replace function public.court_day_phones(p_court uuid, p_day date) returns table(phone text)
language sql stable security definer set search_path = public
as $$ select distinct x.phone from cases c join profiles pr on pr.id = c.lawyer_id,
  lateral (values (pr.phone), (c.client_phone)) x(phone)
  where c.court_id = p_court and not c.closed and c.next_date = p_day::text and x.phone ~ '^03[0-9]{9}$' $$;
revoke execute on function public.court_day_phones(uuid, date) from public, anon, authenticated;

-- a court member posts a notice. Court off, judge on leave and transfer go to that day's lawyers and
-- clients (in the app, and by SMS when chosen). A bar notice goes to every lawyer of the court's own bar, in the app.
create or replace function public.court_notice(p_court uuid, p_kind text, p_day date, p_msg text, want_sms boolean default false) returns uuid
language plpgsql volatile security definer set search_path = public
as $$ declare n uuid; b uuid; bar uuid; cnt int; begin
  if not public.is_court_member(p_court) then raise exception 'not allowed'; end if;
  if p_kind not in ('court_off', 'judge_leave', 'transfer', 'bar_notice', 'other') then raise exception 'wrong kind'; end if;
  select bar_id into bar from courts where id = p_court;
  if p_kind = 'bar_notice' and bar is null then raise exception 'this court has no bar set: ask the app team'; end if;
  insert into notices(kind, court_id, bar_id, day, message)
    values (p_kind, p_court, case when p_kind = 'bar_notice' then bar end, p_day, trim(p_msg)) returning id into n;
  if want_sms and p_kind in ('court_off', 'judge_leave', 'transfer') and p_day is not null then
    insert into broadcasts(created_by, kind, audience, message, send_sms, send_call)
      values (auth.uid(), case p_kind when 'other' then 'announcement' else p_kind end,
              jsonb_build_object('to', 'court_day', 'value', p_court, 'date', p_day), left(trim(p_msg), 600), true, false)
      returning id into b;
    insert into outbox(broadcast_id, to_phone, kind) select b, phone, 'sms' from public.court_day_phones(p_court, p_day) on conflict do nothing;
    get diagnostics cnt = row_count;
    update broadcasts set total = cnt where id = b;
  end if;
  return n;
end $$;

-- notices a lawyer or client should see: their courts, their bar, their bar's strikes (last 7 days and ahead)
create or replace function public.my_notices() returns table(id uuid, kind text, day date, message text, place text, created_at timestamptz)
language sql stable security definer set search_path = public
as $$
  select n.id, n.kind, n.day, n.message, coalesce(ct.name, br.name_ur, ''), n.created_at
    from notices n left join courts ct on ct.id = n.court_id left join bars br on br.id = n.bar_id
    where n.created_at > now() - interval '30 days' and (
      (n.bar_id is not null and n.bar_id = (select bar_id from profiles where id = auth.uid()))
      or (n.kind <> 'bar_notice' and n.court_id in (select c.court_id from cases c where c.court_id is not null and (c.lawyer_id = auth.uid()
            or exists(select 1 from profiles p where p.id = auth.uid() and p.cnic = any(c.allowed_cnics))))))
  union all
  select s.id, case when s.cancelled then 'strike_cancel' else 'strike' end, s.day, s.message, br.name_ur, s.created_at
    from strikes s join bars br on br.id = s.bar_id
    where s.day >= current_date - 7 and s.bar_id = (select bar_id from profiles where id = auth.uid())
  order by created_at desc limit 100
$$;

-- 7. Permissions ------------------------------------------------------------------------------------------
revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;
grant execute on function public.account_exists(text, text) to anon;
revoke execute on function public.audience_phones(jsonb) from authenticated;
revoke execute on function public.queue_broadcast(jsonb, text, boolean, boolean, text, uuid) from authenticated;
revoke execute on function public.court_day_phones(uuid, date) from authenticated;
revoke execute on function public.broadcast_counts(uuid) from authenticated;
grant execute on function public.broadcast_counts(uuid) to service_role;
grant execute on function public.due_reminders() to service_role;

-- daily clean-up of court office files older than 7 days (the clean-files function)
select cron.unschedule('case-diary-clean-files') where exists (select 1 from cron.job where jobname = 'case-diary-clean-files');
select cron.schedule('case-diary-clean-files', '30 21 * * *', $job$
  select net.http_post(
    url := 'https://lrcsfrynwmrbnaxanmdq.supabase.co/functions/v1/clean-files',
    headers := jsonb_build_object('Content-Type', 'application/json',
      'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'cron_secret')),
    body := '{}'::jsonb)
$job$);
