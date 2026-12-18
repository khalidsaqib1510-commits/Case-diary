-- Phase 34: security check of everything added since phase22 (Gmail sign-in, public profiles, hidden owner,
-- courts and judge names, licence reviews and disputes, clerks, judge lists, wide notices).
-- Found and fixed here:
--   1. Some newer functions could be called by signed-out visitors (people search, person card, suggestions,
--      public profile save, licence helper). Only the three the app needs before sign-in stay open.
--   2. The new notice helpers are server-only.
--   3. A clerk account could send link requests to lawyers without limit: now 5 a day.
--   4. Trigger functions cannot be called directly by anyone.
-- Run after phase33-wide-notices.sql. Safe to run more than once.

revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated, service_role;

-- helpers used inside table rules keep working for signed-out visitors (they simply answer "no")
do $$ declare f text; begin
  foreach f in array array['public.is_admin()', 'public.has_perm(text)', 'public.is_team()', 'public.team_sees_profile(text)',
    'public.can_post()', 'public.has_case_share(uuid,boolean)', 'public.in_case_thread(uuid,uuid)', 'public.is_demo_user(uuid)',
    'public.account_exists(text,text)', 'public.public_lawyers()', 'public.public_post(uuid)']
  loop
    if to_regprocedure(f) is not null then execute format('grant execute on function %s to anon', f); end if;
  end loop;
end $$;

-- 2. Jobs that only the server itself runs: a signed-in user must not call them.
--    due_reminders lists every client's name and phone, so this one matters most.
do $$ declare f text; begin
  foreach f in array array['public.due_reminders()', 'public.cron_secret_ok(text)', 'public.login_email_for_id(text)',
    'public.login_try(text,boolean)', 'public.audience_phones(jsonb)', 'public.court_day_phones(uuid,date)',
    'public.broadcast_counts(uuid)', 'public.team_note(text,text,jsonb)',
    'public.queue_broadcast(jsonb,text,boolean,boolean,text,uuid)',
    'public.audience_phones_base(jsonb)', 'public.phone_in_region(text,text,text)']
  loop
    if to_regprocedure(f) is not null then
      execute format('revoke execute on function %s from public, anon, authenticated', f);
      execute format('grant execute on function %s to service_role', f);
    end if;
  end loop;
end $$;

-- functions added later are not open to signed-out visitors by default
alter default privileges in schema public revoke execute on functions from public, anon;
do $$ begin
  execute 'alter default privileges for role postgres in schema public revoke execute on functions from anon';
exception when others then null; end $$;


-- trigger functions are only run by the database itself
do $$ declare f record; begin
  for f in select p.oid::regprocedure as sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname = 'public' and p.prorettype = 'trigger'::regtype
  loop
    execute format('revoke execute on function %s from public, anon, authenticated', f.sig);
  end loop;
end $$;

-- 3. clerk link requests: at most 5 a day
create or replace function public.clerk_request(p_lawyer text) returns text
language plpgsql volatile security definer set search_path = public
as $$ declare l uuid; n text; begin
  if (select role from profiles where id = auth.uid()) <> 'clerk' then raise exception 'make your account a clerk account first'; end if;
  if (select count(*) from clerk_links where clerk_id = auth.uid() and created_at > now() - interval '1 day') >= 5 then
    raise exception 'too many requests today, try again tomorrow';
  end if;
  select id, name into l, n from profiles
    where role = 'lawyer' and approved and status = 'active'
      and (phone = trim(p_lawyer) or upper(coalesce(share_code, '')) = upper(trim(p_lawyer)))
    limit 1;
  if l is null then raise exception 'no lawyer found with this number or code'; end if;
  update clerk_links set status = 'removed', decided_at = now() where clerk_id = auth.uid() and status in ('pending', 'active');
  insert into clerk_links(lawyer_id, clerk_id) values (l, auth.uid());
  return n;
end $$;
revoke execute on function public.clerk_request(text) from public, anon;
grant execute on function public.clerk_request(text) to authenticated;

notify pgrst, 'reload schema';
