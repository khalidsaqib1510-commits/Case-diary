-- Phase 26: the owner can keep a separate personal account (public, for his own cases) with the same
-- ID card number and mobile number. The owner (admin) account does not count toward "one account per ID card /
-- per number"; for everyone else the rule stays strict. Run after phase25-hide-admin.sql. Safe to run more than once.

alter table public.profiles drop constraint if exists profiles_cnic_key;
alter table public.profiles drop constraint if exists profiles_phone_key;
drop index if exists public.profiles_cnic_key;
drop index if exists public.profiles_phone_key;
create unique index if not exists profiles_cnic_one on public.profiles(cnic) where role <> 'admin';
create unique index if not exists profiles_phone_one on public.profiles(phone) where role <> 'admin';

create or replace function public.account_exists(p_cnic text, p_phone text) returns text
language sql stable security definer set search_path = public
as $$ select case when exists(select 1 from profiles where cnic = p_cnic and role <> 'admin') then 'cnic'
                  when exists(select 1 from profiles where phone = p_phone and role <> 'admin') then 'phone' end $$;
grant execute on function public.account_exists(text, text) to anon, authenticated;

-- ID card sign-in opens the person's normal account, never the owner account
create or replace function public.login_email_for_id(p_cnic text) returns text
language plpgsql volatile security definer set search_path = public
as $$ declare ph text; begin
  delete from login_tries where at < now() - interval '1 day';
  if (select count(*) from login_tries where cnic = p_cnic and not ok and at > now() - interval '15 minutes') >= 5 then
    return 'locked';
  end if;
  select phone into ph from profiles where cnic = p_cnic and status <> 'blocked' order by (role = 'admin') limit 1;
  if ph is null then return ''; end if;
  return ph || '@phone.casediary.app';
end $$;
revoke execute on function public.login_email_for_id(text) from public, anon, authenticated;
grant execute on function public.login_email_for_id(text) to service_role;

notify pgrst, 'reload schema';
