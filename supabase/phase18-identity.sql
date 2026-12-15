-- Phase 18: identity and suggestions. Run after phase17-demo.sql. Safe to run again.
--
-- ID card copies: a person may add their ID card number and front/back photos to their account, kept for
-- the later face / selfie / ID verification. These are sensitive, so (unlike case files, which stay on the
-- phone) they go to a PRIVATE bucket "id-docs" that only the owner and the app team (permission "lawyers"
-- or "public") can open. The person can delete them any time.
-- Login by ID card: the "login-id" server function finds the account of an ID card number and signs in
-- with the PIN, without showing the phone number. 5 wrong tries in 15 minutes lock that ID for 15 minutes.
-- Suggestions: lawyers and others send ideas for their own country; the app team reads them.

-- 1. ID card copies ---------------------------------------------------------------------------------------
alter table public.profiles add column if not exists id_front text not null default '';
alter table public.profiles add column if not exists id_back text not null default '';
alter table public.profiles add column if not exists id_added_at timestamptz;
alter table public.profiles add column if not exists country text not null default 'PK';

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('id-docs', 'id-docs', false, 3 * 1024 * 1024, array['image/jpeg', 'image/png'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "own id docs upload" on storage.objects;
create policy "own id docs upload" on storage.objects for insert to authenticated
  with check (bucket_id = 'id-docs' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "own and team read id docs" on storage.objects;
create policy "own and team read id docs" on storage.objects for select to authenticated
  using (bucket_id = 'id-docs' and ((storage.foldername(name))[1] = auth.uid()::text
    or public.has_perm('lawyers') or public.has_perm('public')));
drop policy if exists "own id docs delete" on storage.objects;
create policy "own id docs delete" on storage.objects for delete to authenticated
  using (bucket_id = 'id-docs' and (storage.foldername(name))[1] = auth.uid()::text);

create or replace function public.set_my_id_docs(p_front text, p_back text) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if (coalesce(p_front, '') <> '' and split_part(p_front, '/', 1) <> auth.uid()::text)
    or (coalesce(p_back, '') <> '' and split_part(p_back, '/', 1) <> auth.uid()::text) then
    raise exception 'not allowed';
  end if;
  perform set_config('app.guard_off', 'on', true);
  update profiles set id_front = coalesce(p_front, ''), id_back = coalesce(p_back, ''),
    id_added_at = case when coalesce(p_front, '') <> '' or coalesce(p_back, '') <> '' then now() end
  where id = auth.uid();
  perform set_config('app.guard_off', 'off', true);
end $$;

create or replace function public.set_my_country(p_country text) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  perform set_config('app.guard_off', 'on', true);
  update profiles set country = upper(left(coalesce(nullif(trim(p_country), ''), 'PK'), 2)) where id = auth.uid();
  perform set_config('app.guard_off', 'off', true);
end $$;

-- the team sees who added ID copies
create or replace function public.id_docs_of(p_user uuid) returns table(front text, back text, added_at timestamptz)
language sql stable security definer set search_path = public
as $$ select id_front, id_back, id_added_at from profiles
  where id = p_user and (p_user = auth.uid() or public.has_perm('lawyers') or public.has_perm('public')) $$;

-- 2. Login by ID card number (used only by the login-id server function) ----------------------------------
create table if not exists public.login_tries (
  id bigserial primary key,
  cnic text not null,
  ok boolean not null,
  at timestamptz not null default now()
);
create index if not exists login_tries_cnic on public.login_tries(cnic, at desc);
alter table public.login_tries enable row level security;
revoke all on public.login_tries from anon, authenticated;

-- returns the login email for an ID number unless that ID is locked; never callable from the app
create or replace function public.login_email_for_id(p_cnic text) returns text
language plpgsql volatile security definer set search_path = public
as $$ declare ph text; begin
  delete from login_tries where at < now() - interval '1 day';
  if (select count(*) from login_tries where cnic = p_cnic and not ok and at > now() - interval '15 minutes') >= 5 then
    return 'locked';
  end if;
  select phone into ph from profiles where cnic = p_cnic and status <> 'blocked';
  if ph is null then return ''; end if;
  return ph || '@phone.casediary.app';
end $$;
revoke execute on function public.login_email_for_id(text) from public, anon, authenticated;

create or replace function public.login_try(p_cnic text, p_ok boolean) returns void
language sql volatile security definer set search_path = public
as $$ insert into login_tries (cnic, ok) values (p_cnic, p_ok) $$;
revoke execute on function public.login_try(text, boolean) from public, anon, authenticated;

-- 3. Suggestions for each country ---------------------------------------------------------------------
create table if not exists public.suggestions (
  id uuid primary key default gen_random_uuid(),
  author uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  country text not null default 'PK',
  topic text not null default 'other',
  body text not null check (length(trim(body)) between 5 and 4000),
  status text not null default 'open' check (status in ('open', 'read', 'planned', 'done')),
  created_at timestamptz not null default now()
);
alter table public.suggestions enable row level security;
grant select, insert on public.suggestions to authenticated;
drop policy if exists "send own suggestion" on public.suggestions;
create policy "send own suggestion" on public.suggestions for insert with check (author = auth.uid()
  and (select count(*) from public.suggestions s where s.author = auth.uid() and s.created_at > now() - interval '1 day') < 10);
drop policy if exists "own and team read suggestions" on public.suggestions;
create policy "own and team read suggestions" on public.suggestions for select
  using (author = auth.uid() or public.has_perm('report'));

create or replace function public.suggestion_list(p_country text) returns table(id uuid, country text, topic text, body text,
  status text, created_at timestamptz, name text, role text, phone text, city text)
language sql stable security definer set search_path = public
as $$ select s.id, s.country, s.topic, s.body, s.status, s.created_at, p.name, p.role, p.phone, p.city
  from suggestions s join profiles p on p.id = s.author
  where public.has_perm('report') and (coalesce(p_country, '') = '' or s.country = p_country)
  order by s.created_at desc limit 500 $$;

create or replace function public.set_suggestion_status(p_id uuid, p_status text) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.has_perm('report') then raise exception 'not allowed'; end if;
  update suggestions set status = p_status where id = p_id;
end $$;

grant execute on function public.set_my_id_docs(text, text), public.set_my_country(text), public.id_docs_of(uuid),
  public.suggestion_list(text), public.set_suggestion_status(uuid, text) to authenticated;
