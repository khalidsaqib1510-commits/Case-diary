-- Phase 37: "Forgot password" for accounts that sign in with mobile number or ID card (Gmail accounts use Google).
-- A person who forgot the password sends a request with the mobile number and ID card number. Nothing tells the
-- sender whether such an account exists. The app team checks the person (calls the registered number, compares the
-- ID card photos) and gives a one-time temporary password, which the person must change after signing in.
-- Requests are limited: 3 a day per number and 10 a day per internet address.
-- Run after phase36-bot-guard.sql. Safe to run more than once.

create table if not exists public.password_resets (
  id uuid primary key default gen_random_uuid(),
  phone text not null,
  cnic text not null,
  contact text not null default '',
  note text not null default '',
  user_id uuid references public.profiles(id) on delete cascade,  -- set only when number and ID card match one account
  ip text not null default '',
  status text not null default 'pending' check (status in ('pending', 'done', 'rejected')),
  decided_by uuid,
  created_at timestamptz not null default now(),
  decided_at timestamptz
);
create index if not exists password_resets_pending on public.password_resets(created_at desc) where status = 'pending';
alter table public.password_resets enable row level security;
revoke all on public.password_resets from public, anon, authenticated;

-- signed out: send a request (always answers "received")
create or replace function public.reset_request(p_phone text, p_cnic text, p_contact text, p_note text)
returns text language plpgsql volatile security definer set search_path = public
as $$ declare my_ip text := public.request_ip(); ph text := trim(coalesce(p_phone, '')); ic text := upper(regexp_replace(coalesce(p_cnic, ''), '[^0-9A-Za-z]', '', 'g')); u uuid; begin
  if length(ph) < 7 or length(ph) > 20 or length(ic) < 5 or length(ic) > 20 then raise exception 'wrong details'; end if;
  if (select count(*) from password_resets where phone = ph and created_at > now() - interval '1 day') >= 3
     or (my_ip <> '' and (select count(*) from password_resets r where r.ip = my_ip and created_at > now() - interval '1 day') >= 10) then
    raise exception 'too many requests today, try again tomorrow';
  end if;
  select id into u from profiles where phone = ph and cnic = ic and role <> 'admin' limit 1;
  insert into password_resets(phone, cnic, contact, note, user_id, ip)
    values (ph, ic, left(coalesce(p_contact, ''), 120), left(coalesce(p_note, ''), 500), u, left(my_ip, 60));
  return 'received';
end $$;
revoke execute on function public.reset_request(text, text, text, text) from public;
grant execute on function public.reset_request(text, text, text, text) to anon, authenticated;

-- the app team's list
create or replace function public.reset_requests()
returns table(id uuid, phone text, cnic text, contact text, note text, user_id uuid, name text, role text, status text,
              has_id_photos boolean, created_at timestamptz)
language sql stable security definer set search_path = public
as $$ select r.id, r.phone, r.cnic, r.contact, r.note, r.user_id, coalesce(p.name, ''), coalesce(p.role, ''), r.status,
             coalesce(p.id_front, '') <> '', r.created_at
        from password_resets r left join profiles p on p.id = r.user_id
       where r.status = 'pending' and (public.has_perm('lawyers') or public.has_perm('public'))
       order by r.created_at desc limit 300 $$;
revoke execute on function public.reset_requests() from public, anon;
grant execute on function public.reset_requests() to authenticated;

-- close a request; 'done' is set by the team-reset server function after it gives the temporary password
create or replace function public.reset_decide(p_id uuid, p_status text) returns uuid
language plpgsql volatile security definer set search_path = public
as $$ declare u uuid; begin
  if not (public.has_perm('lawyers') or public.has_perm('public')) then raise exception 'not allowed'; end if;
  if p_status not in ('done', 'rejected') then raise exception 'wrong status'; end if;
  update password_resets set status = p_status, decided_by = auth.uid(), decided_at = now()
    where id = p_id and status = 'pending' returning user_id into u;
  if not found then raise exception 'not found'; end if;
  return u;
end $$;
revoke execute on function public.reset_decide(uuid, text) from public, anon;
grant execute on function public.reset_decide(uuid, text) to authenticated;

notify pgrst, 'reload schema';
