-- Phase 38: AI Team Service accounts in their own folder (Irfan, Dec 18-19 2026). Run after phase37. Safe to run again.
--
-- The owner alone makes new AI accounts with a button: a name of his choice, a class (lawyer, public, judge, court
-- staff, clerk) and a sub-class (for example lawyer > civil, public > civil case). The account is made by the
-- ai-account server function, so it skips the normal signup checks (ID card, licence, captcha, password rules).
-- AI accounts have every feature of their account type, so the team can test each feature from the inside.
-- They never show in the real lawyer / public / court lists or counts; the app keeps them in "AI Team Service".
-- Once the owner locks a persona, its name, face (photo), voice and field cannot change; new posts and videos can.
-- Team members the owner gives the 'ai' permission can open the AI accounts to post and delete content.

-- 1. Persona fields --------------------------------------------------------------------------------------------
alter table public.profiles add column if not exists ai_class text not null default '';
alter table public.profiles add column if not exists ai_sub text not null default '';
alter table public.profiles add column if not exists ai_voice text not null default '';
alter table public.profiles add column if not exists profile_locked boolean not null default false;

alter table public.demo_accounts drop constraint if exists demo_accounts_label_check;

-- the first five training accounts: always approved, never in the licence check
do $$ begin
  perform set_config('app.guard_off', 'on', true);
  update public.profiles p set approved = true, review_state = '', review_reason = '', bot_flag = '', signup_ip = '',
      ai_class = case when p.ai_class <> '' then p.ai_class else case d.label
        when 'lawyer' then 'lawyer' when 'lawyer2' then 'lawyer' when 'client' then 'public'
        when 'judge' then 'judge' when 'president' then 'lawyer' else '' end end,
      ai_sub = case when p.ai_sub <> '' then p.ai_sub else case d.label
        when 'lawyer' then 'civil' when 'lawyer2' then 'criminal' when 'client' then 'civil'
        when 'judge' then 'civil_judge' when 'president' then 'bar_president' else '' end end
    from public.demo_accounts d where d.user_id = p.id;
  perform set_config('app.guard_off', 'off', true);
end $$;

-- 2. Locked persona: name, photo, field, voice -------------------------------------------------------------------
create or replace function public.guard_ai_persona() returns trigger language plpgsql security definer set search_path = public
as $$ begin
  if public.is_admin() then return new; end if;   -- the owner may always change them
  if tg_op = 'INSERT' then
    if coalesce(current_setting('app.guard_off', true), '') <> 'on' then
      new.ai_class := ''; new.ai_sub := ''; new.ai_voice := ''; new.profile_locked := false;
    end if;
    return new;
  end if;
  new.ai_class := old.ai_class; new.ai_sub := old.ai_sub; new.ai_voice := old.ai_voice;
  new.profile_locked := old.profile_locked;
  if old.profile_locked and (new.name is distinct from old.name or new.photo_path is distinct from old.photo_path
      or new.fields is distinct from old.fields or new.role is distinct from old.role) then
    raise exception 'AI persona is locked: only the owner can unlock it';
  end if;
  return new;
end $$;
drop trigger if exists guard_ai_persona on public.profiles;
create trigger guard_ai_persona before insert or update on public.profiles for each row execute function public.guard_ai_persona();

-- 3. Making an AI account (called by the ai-account function with the owner's sign-in) ---------------------------
create or replace function public.ai_next_number() returns table(phone text, cnic text)
language plpgsql volatile security definer set search_path = public
as $$ declare n int; begin
  if not public.is_admin() then raise exception 'owner only'; end if;
  n := 1000;
  loop
    n := n + 1;
    exit when not exists(select 1 from profiles p where p.phone = '0399' || lpad(n::text, 7, '0'))
      and not exists(select 1 from profiles p where p.cnic = '9999' || lpad(n::text, 9, '0'));
  end loop;
  return query select '0399' || lpad(n::text, 7, '0'), '9999' || lpad(n::text, 9, '0');
end $$;

create or replace function public.ai_account_make(p_user uuid, p_name text, p_class text, p_sub text, p_voice text,
  p_phone text, p_cnic text) returns void
language plpgsql volatile security definer set search_path = public
as $$
declare r text; crt uuid; bar uuid; c text;
begin
  if not public.is_admin() then raise exception 'owner only'; end if;
  if p_phone not like '0399%' then raise exception 'not an AI number'; end if;
  if coalesce(trim(p_name), '') = '' then raise exception 'name needed'; end if;
  r := case p_class when 'lawyer' then 'lawyer' when 'public' then 'client' when 'judge' then 'court'
    when 'staff' then 'court' when 'clerk' then 'clerk' else null end;
  if r is null then raise exception 'unknown class'; end if;
  select country into c from profiles where id = auth.uid();
  select id into bar from bars where name_en = 'Demo Bar Association';

  perform set_config('app.guard_off', 'on', true);
  insert into profiles (id, role, name, phone, cnic, city, country, approved, status, is_demo, reminders_on, web_listed,
      listed, fields, bar_id, bar_council, ai_class, ai_sub, ai_voice, terms_accepted_at)
  values (p_user, r, trim(p_name), p_phone, p_cnic, 'AI Team Service', coalesce(c, 'PK'), true, 'active', true, false, false,
      r = 'lawyer', case when r = 'lawyer' and coalesce(p_sub, '') <> '' then array[p_sub] else '{}'::text[] end,
      case when r = 'lawyer' then bar end, case when r = 'lawyer' and bar is not null then 'Demo Bar Association' else '' end,
      p_class, coalesce(p_sub, ''), coalesce(p_voice, ''), now());
  update profiles set bot_flag = '', signup_ip = '', review_state = '', review_reason = '' where id = p_user;
  perform set_config('app.guard_off', 'off', true);

  insert into demo_accounts (user_id, label, phone, pin) values (p_user, 'ai-' || p_user::text, p_phone, '-')
  on conflict (user_id) do nothing;

  -- judges and court staff sit in the training court
  if r = 'court' then
    select id into crt from courts where name = 'تربیتی عدالت، سول جج (AI Team Service)' and district = 'تربیتی';
    if crt is null then
      insert into courts (name, district, province, bar_id) values ('تربیتی عدالت، سول جج (AI Team Service)', 'تربیتی', 'Punjab', bar)
      returning id into crt;
    end if;
    insert into court_members (court_id, user_id, post, title, status, verified)
    values (crt, p_user, case when p_class = 'judge' then 'judge'
        when p_sub in ('reader', 'ahlmad') then p_sub else 'staff' end, trim(p_name), 'approved', true);
  end if;
end $$;

-- the owner changes a persona and locks or unlocks it
create or replace function public.ai_account_edit(p_user uuid, p_name text, p_sub text, p_voice text, p_locked boolean)
returns void language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.is_admin() then raise exception 'owner only'; end if;
  if not public.is_demo_user(p_user) then raise exception 'not an AI account'; end if;
  update profiles set name = coalesce(nullif(trim(p_name), ''), name), ai_sub = coalesce(p_sub, ai_sub),
    ai_voice = coalesce(p_voice, ai_voice), profile_locked = coalesce(p_locked, profile_locked),
    fields = case when role = 'lawyer' and coalesce(p_sub, '') <> '' then array[p_sub] else fields end
  where id = p_user;
end $$;

-- who may open an AI account: the owner, or a team member with the 'ai' permission
create or replace function public.ai_can_open(p_user uuid) returns text
language sql stable security definer set search_path = public
as $$ select case when public.is_demo_user(p_user) and public.has_perm('ai') then
  (select phone from profiles where id = p_user) end $$;

drop function if exists public.demo_list();
create or replace function public.demo_list() returns table(user_id uuid, label text, name text, phone text, pin text, role text,
  ai_class text, ai_sub text, ai_voice text, locked boolean, photo text, created_at timestamptz)
language sql stable security definer set search_path = public
as $$ select d.user_id, d.label, p.name, d.phone, case when public.is_admin() then d.pin else '' end, p.role,
    p.ai_class, p.ai_sub, p.ai_voice, p.profile_locked, p.photo_path, d.created_at
  from demo_accounts d join profiles p on p.id = d.user_id
  where public.has_perm('ai') order by p.ai_class, d.created_at $$;

-- 4. AI accounts of any class may write articles (not only lawyers) ----------------------------------------------
drop policy if exists "write own posts" on public.posts;
create policy "write own posts" on public.posts for insert with check (
  author = auth.uid() and public.can_post() and (kind = 'question' or public.my_role() = 'lawyer' or public.is_demo_user(auth.uid())));

-- the team's AI accounts post training content without the daily limit of real accounts
create or replace function public.post_limits() returns trigger language plpgsql security definer set search_path = public
as $$ begin
  if public.is_demo_user(new.author) then return new; end if;
  if tg_table_name = 'posts' and (select count(*) from posts where author = new.author and created_at > now() - interval '1 day') >= 5 then
    raise exception 'daily post limit';
  end if;
  if tg_table_name = 'post_comments' and (select count(*) from post_comments where author = new.author and created_at > now() - interval '1 day') >= 50 then
    raise exception 'daily comment limit';
  end if;
  return new;
end $$;
revoke all on function public.post_limits() from public, anon, authenticated;

-- 5. Access ------------------------------------------------------------------------------------------------------
revoke all on function public.guard_ai_persona() from public, anon, authenticated;
revoke all on function public.ai_next_number(), public.ai_account_make(uuid, text, text, text, text, text, text),
  public.ai_account_edit(uuid, text, text, text, boolean), public.ai_can_open(uuid), public.demo_list() from public, anon;
grant execute on function public.ai_next_number(), public.ai_account_make(uuid, text, text, text, text, text, text),
  public.ai_account_edit(uuid, text, text, text, boolean), public.ai_can_open(uuid), public.demo_list() to authenticated, service_role;
