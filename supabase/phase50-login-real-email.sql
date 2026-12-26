-- Phase 50: sign-in finds the account's real login address (Irfan, Dec 26 2026). Run after phase49 (or after phase46). Safe to run again.
-- Some accounts do not sign in as <mobile>@phone.casediary.app: one made with Gmail, or a personal account that shares
-- the owner's number. A correct password or a team temporary password was then refused as "wrong mobile number".
-- The login-id server function now asks this for the real addresses behind a mobile number or ID card number and
-- tries them. Only the server key can call it; the app never sees another account's address.
create or replace function public.login_emails(p_by text, p_value text) returns setof text
language sql stable security definer set search_path = public, auth
as $$
  select u.email::text from profiles p join auth.users u on u.id = p.id
  where p.status <> 'blocked' and coalesce(u.email, '') <> ''
    and ((p_by = 'phone' and p.phone = p_value) or (p_by = 'cnic' and p.cnic = p_value))
  order by (p.role = 'admin'), p.created_at
  limit 3
$$;
revoke all on function public.login_emails(text, text) from public, anon, authenticated;
grant execute on function public.login_emails(text, text) to service_role;

-- The team's forgot-password list says when an account was made with Google (Gmail): such a person can simply
-- use the Google button. A temporary password still works for it from this build on (the server finds the address).
drop function if exists public.reset_requests();
create function public.reset_requests()
returns table(id uuid, phone text, cnic text, contact text, note text, user_id uuid, name text, role text, status text,
              has_id_photos boolean, created_at timestamptz, google boolean)
language sql stable security definer set search_path = public, auth
as $$ select r.id, r.phone, r.cnic, r.contact, r.note, r.user_id, coalesce(p.name, ''), coalesce(p.role, ''), r.status,
             coalesce(p.id_front, '') <> '', r.created_at,
             coalesce((select u.email not like '%@phone.casediary.app' from auth.users u where u.id = r.user_id), false)
        from password_resets r left join profiles p on p.id = r.user_id
       where r.status = 'pending' and (public.has_perm('lawyers') or public.has_perm('public'))
       order by r.created_at desc limit 300 $$;
revoke execute on function public.reset_requests() from public, anon;
grant execute on function public.reset_requests() to authenticated;

-- A client's own record can be linked to the case their lawyer shared with them (the lawyer's case had no number,
-- or a different one). Set by the client from the app; their own notes and papers stay as they are.
alter table public.follows add column if not exists linked_case uuid;
