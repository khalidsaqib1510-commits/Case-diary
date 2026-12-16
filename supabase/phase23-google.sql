-- Phase 23: Gmail (Google) sign-in. Run after phase22-security.sql. Safe to run more than once.
-- A PIN account's mobile number must match its sign-in number (as before). A Gmail account has no sign-in
-- number, so its mobile number is checked only for being unique (one account per number and per ID card).
create or replace function public.guard_profile() returns trigger language plpgsql security definer set search_path = public
as $$
declare em text := coalesce(auth.jwt()->>'email', '');
begin
  if public.is_admin() or current_setting('app.guard_off', true) = 'on' then return new; end if;
  if tg_op = 'INSERT' then
    if new.role = 'admin' then raise exception 'admin role is set by the app team only'; end if;
    if auth.uid() is not null and em like '%@phone.casediary.app' and new.phone <> split_part(em, '@', 1) then
      raise exception 'phone must match the sign-in number';
    end if;
    if auth.uid() is not null and em not like '%@phone.casediary.app'
       and coalesce(auth.jwt()->'app_metadata'->>'provider', '') <> 'google' then
      raise exception 'sign in with your number or Gmail first';
    end if;
    new.approved := true;
    new.status := 'active'; new.status_note := ''; new.status_until := null;
  else
    new.role := old.role; new.approved := old.approved; new.cnic := old.cnic; new.phone := old.phone;
    new.status := old.status; new.status_note := old.status_note; new.status_until := old.status_until;
  end if;
  return new;
end $$;

notify pgrst, 'reload schema';
