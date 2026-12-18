-- Phase 36: guard against bots and scripts.
--   1. Daily and hourly limits on messages, connection requests and reports per account (the app team is exempt).
--   2. Each new account keeps the internet address it signed up from (seen only by the account and the app team).
--      When many accounts are made from one address within an hour they are flagged "suspicious" for the app team
--      to check. Mobile networks in Pakistan share addresses, so this only flags, it never blocks by itself.
-- Run after phase35-official-courts.sql. Safe to run more than once.

-- 1. rate limits ------------------------------------------------------------------------------------------------
-- trigger args: the column holding the sender, max per hour, max per day
create or replace function public.limit_rate() returns trigger
language plpgsql security definer set search_path = public
as $$ declare who uuid; per_hour int := tg_argv[1]::int; per_day int := tg_argv[2]::int; n_hour int; n_day int; begin
  if public.is_team() or coalesce(current_setting('app.rate_off', true), '') = 'on' then return new; end if;
  execute format('select ($1).%I', tg_argv[0]) into who using new;
  if who is null then return new; end if;
  execute format('select count(*) filter (where created_at > now() - interval ''1 hour''), count(*) from %I.%I
                  where %I = $1 and created_at > now() - interval ''1 day''', tg_table_schema, tg_table_name, tg_argv[0])
    into n_hour, n_day using who;
  if n_hour >= per_hour or n_day >= per_day then
    raise exception 'too many in a short time, please try again later';
  end if;
  return new;
end $$;
revoke execute on function public.limit_rate() from public, anon, authenticated;

do $$ declare r record; begin
  for r in select * from (values
      ('case_messages', 'sender', 60, 300),
      ('direct_messages', 'sender', 60, 300),
      ('court_messages', 'user_id', 120, 600),
      ('lawyer_links', 'from_id', 10, 30),
      ('lawyer_requests', 'client_id', 10, 20),
      ('account_reports', 'reported_by', 10, 20),
      ('message_reports', 'reported_by', 10, 20)) v(tbl, col, ph, pd)
  loop
    if to_regclass('public.' || r.tbl) is not null then
      execute format('drop trigger if exists zz_rate_limit on public.%I', r.tbl);
      execute format('create trigger zz_rate_limit before insert on public.%I for each row execute function public.limit_rate(%L, %L, %L)',
                     r.tbl, r.col, r.ph, r.pd);
    end if;
  end loop;
end $$;

-- 2. signup address and suspicious flag ---------------------------------------------------------------------------
alter table public.profiles add column if not exists signup_ip text not null default '';
alter table public.profiles add column if not exists bot_flag text not null default '';
create index if not exists profiles_signup_ip on public.profiles(signup_ip, created_at) where signup_ip <> '';

create or replace function public.request_ip() returns text
language sql stable set search_path = public
as $$ select coalesce(nullif(trim(split_part(coalesce(
    (nullif(current_setting('request.headers', true), '')::json)->>'cf-connecting-ip',
    (nullif(current_setting('request.headers', true), '')::json)->>'x-real-ip',
    (nullif(current_setting('request.headers', true), '')::json)->>'x-forwarded-for', ''), ',', 1)), ''), '') $$;
revoke execute on function public.request_ip() from public, anon, authenticated;

create or replace function public.guard_profile_bot() returns trigger
language plpgsql security definer set search_path = public
as $$ declare ip text; begin
  if tg_op = 'INSERT' then
    ip := public.request_ip();
    new.signup_ip := left(ip, 60);
    new.bot_flag := '';
    if ip <> '' and (select count(*) from profiles where signup_ip = ip and created_at > now() - interval '1 hour') >= 10 then
      new.bot_flag := 'many_from_one_address';
      update profiles set bot_flag = 'many_from_one_address'
        where signup_ip = ip and created_at > now() - interval '1 hour' and bot_flag = '';
    end if;
  elsif not (public.is_team() or coalesce(current_setting('app.guard_off', true), '') = 'on') then
    new.signup_ip := old.signup_ip; new.bot_flag := old.bot_flag;
  end if;
  return new;
end $$;
revoke execute on function public.guard_profile_bot() from public, anon, authenticated;
drop trigger if exists guard_profile_bot on public.profiles;
create trigger guard_profile_bot before insert or update on public.profiles
  for each row execute function public.guard_profile_bot();

-- the app team's list of flagged accounts, and clearing a flag after checking
create or replace function public.suspicious_accounts()
returns table(id uuid, name text, role text, phone text, city text, status text, signup_ip text, bot_flag text,
              same_address int, created_at timestamptz)
language sql stable security definer set search_path = public
as $$ select p.id, p.name, p.role, p.phone, p.city, p.status, p.signup_ip, p.bot_flag,
             (select count(*)::int from profiles q where q.signup_ip = p.signup_ip and p.signup_ip <> ''), p.created_at
        from profiles p
       where p.bot_flag <> '' and p.role <> 'admin' and (public.has_perm('lawyers') or public.has_perm('public'))
       order by p.created_at desc limit 500 $$;
revoke execute on function public.suspicious_accounts() from public, anon;
grant execute on function public.suspicious_accounts() to authenticated;

create or replace function public.bot_flag_clear(p_id uuid) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not (public.has_perm('lawyers') or public.has_perm('public')) then raise exception 'not allowed'; end if;
  perform set_config('app.guard_off', 'on', true);
  update profiles set bot_flag = '' where id = p_id;
  perform set_config('app.guard_off', 'off', true);
end $$;
revoke execute on function public.bot_flag_clear(uuid) from public, anon;
grant execute on function public.bot_flag_clear(uuid) to authenticated;

notify pgrst, 'reload schema';
