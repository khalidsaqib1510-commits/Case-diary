-- Security update 1 (Dec 2026). Safe to run more than once.

-- 1. A new profile must use the phone number of the login it belongs to,
--    and nobody but an admin can later change role, approval, CNIC or phone.
create or replace function public.guard_profile() returns trigger language plpgsql security definer set search_path = public
as $$
begin
  if public.is_admin() then return new; end if;
  if tg_op = 'INSERT' then
    if new.role = 'admin' then raise exception 'admin role is set by the app team only'; end if;
    if auth.uid() is not null and new.phone <> split_part(coalesce(auth.jwt()->>'email',''), '@', 1) then
      raise exception 'phone must match the sign-in number';
    end if;
    new.approved := new.role <> 'lawyer';
  else
    new.role := old.role; new.approved := old.approved; new.cnic := old.cnic; new.phone := old.phone;
  end if;
  return new;
end $$;

-- 2. A lawyer may look up names only for CNICs listed on the lawyer's own cases.
create or replace function public.people_by_cnic(p_cnics text[])
returns table(id uuid, name text, phone text, cnic text)
language sql stable security definer set search_path = public
as $$ select p.id, p.name, p.phone, p.cnic from profiles p
      where p.cnic = any(p_cnics) and public.is_approved_lawyer()
        and exists(select 1 from cases c where c.lawyer_id = auth.uid() and p.cnic = any(c.allowed_cnics)) $$;

-- 3. Signed-out visitors may only call the sign-up check; everything else needs a signed-in user.
revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;
grant execute on function public.account_exists(text, text) to anon;
