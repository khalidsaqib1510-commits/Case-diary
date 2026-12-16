-- Phase 22: security fixes before friends start testing. Run after the latest phase you have run
-- (works after phase18 or later). Safe to run more than once.

-- 1. Server functions: nobody signed out may call them, except the three the app needs before sign-in.
--    (Supabase lets every new function be called by signed-out visitors unless this is done.)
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
    'public.queue_broadcast(jsonb,text,boolean,boolean,text,uuid)']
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

-- 3. A person cannot mark their own account as an AI Team Service account or change the ID copies
--    record directly (only through the app's own checked steps).
create or replace function public.guard_profile_extra() returns trigger
language plpgsql security definer set search_path = public
as $$ begin
  if public.is_admin() or current_setting('app.guard_off', true) = 'on' then return new; end if;
  if tg_op = 'INSERT' then
    new.is_demo := false; new.id_front := ''; new.id_back := ''; new.id_added_at := null;
  else
    new.is_demo := old.is_demo; new.id_front := old.id_front; new.id_back := old.id_back; new.id_added_at := old.id_added_at;
  end if;
  return new;
end $$;
drop trigger if exists guard_profile_extra on public.profiles;
create trigger guard_profile_extra before insert or update on public.profiles
  for each row execute function public.guard_profile_extra();

notify pgrst, 'reload schema';
