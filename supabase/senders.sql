-- Sender accounts (Pakistani SMS / call companies), managed by the admin from the app.
-- Run once in Supabase > SQL Editor after phase2.sql. Safe to run again.
create table if not exists public.senders (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  kind text not null check (kind in ('sms', 'call')),
  network text not null default 'any' check (network in ('any', 'jazz', 'zong', 'telenor', 'ufone', 'scom')),
  method text not null default 'GET' check (method in ('GET', 'POST')),
  url text not null,
  body text not null default '',
  headers text not null default '{}',
  active boolean not null default true,
  priority int not null default 1,
  created_at timestamptz not null default now()
);
alter table public.senders enable row level security;
grant select, insert, update, delete on public.senders to authenticated;
drop policy if exists "admin manages senders" on public.senders;
create policy "admin manages senders" on public.senders for all using (public.is_admin()) with check (public.is_admin());

alter table public.reminders add column if not exists sender_name text not null default '';
