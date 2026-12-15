-- Phase 10 part 1: scanned documents and files attached to a case.
-- Run after phase9.sql. Safe to run again.
--
-- Files live in the private bucket "case-files" under <lawyer id>/<case id>/<file>.
-- Only the lawyer who owns the case can add, open or delete its files.
-- Each account has a storage allowance (file_quota_mb in app_settings, default 50 MB) so the
-- free server space (1 GB) is not filled by a few accounts.

create table if not exists public.app_settings (
  key text primary key,
  value jsonb not null,
  updated_at timestamptz not null default now()
);
alter table public.app_settings enable row level security;
grant select on public.app_settings to authenticated;
drop policy if exists "signed-in users read settings" on public.app_settings;
create policy "signed-in users read settings" on public.app_settings for select using (auth.uid() is not null);
drop policy if exists "owner edits settings" on public.app_settings;
create policy "owner edits settings" on public.app_settings for all using (public.is_admin()) with check (public.is_admin());
grant insert, update, delete on public.app_settings to authenticated;
insert into public.app_settings (key, value) values ('file_quota_mb', '50') on conflict (key) do nothing;

create table if not exists public.case_files (
  id uuid primary key default gen_random_uuid(),
  case_id uuid not null references public.cases(id) on delete cascade,
  owner uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  name text not null check (length(name) between 1 and 200),
  path text not null unique,
  size bigint not null check (size > 0 and size <= 20 * 1024 * 1024),
  pages int not null default 0,
  kind text not null default 'scan' check (kind in ('scan', 'upload')),
  created_at timestamptz not null default now()
);
create index if not exists case_files_case on public.case_files(case_id, created_at desc);
create index if not exists case_files_owner on public.case_files(owner);
alter table public.case_files enable row level security;
grant select, insert, update, delete on public.case_files to authenticated;

drop policy if exists "lawyer reads own case files" on public.case_files;
create policy "lawyer reads own case files" on public.case_files for select using (owner = auth.uid());
drop policy if exists "lawyer adds files to own cases" on public.case_files;
create policy "lawyer adds files to own cases" on public.case_files for insert with check (
  owner = auth.uid()
  and exists(select 1 from cases c where c.id = case_id and c.lawyer_id = auth.uid())
  and split_part(path, '/', 1) = auth.uid()::text
  and split_part(path, '/', 2) = case_id::text);
drop policy if exists "lawyer renames own files" on public.case_files;
create policy "lawyer renames own files" on public.case_files for update using (owner = auth.uid()) with check (owner = auth.uid());
drop policy if exists "lawyer deletes own files" on public.case_files;
create policy "lawyer deletes own files" on public.case_files for delete using (owner = auth.uid());

-- only the name can be changed after upload
create or replace function public.guard_case_file() returns trigger language plpgsql as $$
begin
  new.id := old.id; new.case_id := old.case_id; new.owner := old.owner; new.path := old.path;
  new.size := old.size; new.pages := old.pages; new.kind := old.kind; new.created_at := old.created_at;
  return new;
end $$;
drop trigger if exists guard_case_file on public.case_files;
create trigger guard_case_file before update on public.case_files for each row execute function public.guard_case_file();

-- storage allowance per account
create or replace function public.file_quota() returns jsonb language sql stable security definer set search_path = public
as $$ select jsonb_build_object(
  'used', coalesce((select sum(size) from case_files where owner = auth.uid()), 0),
  'cap', coalesce((select (value #>> '{}')::bigint from app_settings where key = 'file_quota_mb'), 50) * 1024 * 1024) $$;
grant execute on function public.file_quota() to authenticated;

create or replace function public.check_file_quota() returns trigger language plpgsql security definer set search_path = public
as $$
declare cap bigint := coalesce((select (value #>> '{}')::bigint from app_settings where key = 'file_quota_mb'), 50) * 1024 * 1024;
begin
  if coalesce((select sum(size) from case_files where owner = new.owner), 0) + new.size > cap then
    raise exception 'file quota full';
  end if;
  return new;
end $$;
drop trigger if exists check_file_quota on public.case_files;
create trigger check_file_quota before insert on public.case_files for each row execute function public.check_file_quota();

-- the private bucket: PDF and pictures up to 20 MB, each lawyer only in their own folder
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('case-files', 'case-files', false, 20 * 1024 * 1024, array['application/pdf', 'image/jpeg', 'image/png'])
on conflict (id) do update set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "lawyer uploads case files" on storage.objects;
create policy "lawyer uploads case files" on storage.objects for insert to authenticated
  with check (bucket_id = 'case-files' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "lawyer reads case files" on storage.objects;
create policy "lawyer reads case files" on storage.objects for select to authenticated
  using (bucket_id = 'case-files' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "lawyer deletes case files" on storage.objects;
create policy "lawyer deletes case files" on storage.objects for delete to authenticated
  using (bucket_id = 'case-files' and (storage.foldername(name))[1] = auth.uid()::text);
