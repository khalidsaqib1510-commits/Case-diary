-- Admin update: sender accounts (Pakistani SMS / call companies) managed from the app,
-- city and profession on accounts, spoken call reminders, faster daily runs.
-- Run once in Supabase > SQL Editor after phase2.sql. Safe to run again.

alter table public.profiles add column if not exists city text not null default '';
alter table public.profiles add column if not exists profession text not null default '';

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
alter table public.reminders add column if not exists attempts int not null default 0;
-- how many calls or messages one account may send at the same time (a single SIM phone: 1)
alter table public.senders add column if not exists max_parallel int not null default 5 check (max_parallel between 1 and 200);

-- run every 15 minutes from 10:00 to 12:45 Pakistan time, so large days finish and failures are retried (3 tries)
select cron.unschedule('case-diary-reminders') where exists (select 1 from cron.job where jobname = 'case-diary-reminders');
select cron.schedule('case-diary-reminders', '*/15 5-7 * * *', $job$
  select net.http_post(
    url := 'https://lrcsfrynwmrbnaxanmdq.supabase.co/functions/v1/send-reminders',
    headers := jsonb_build_object('Content-Type', 'application/json',
      'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'cron_secret')),
    body := '{}'::jsonb)
$job$);

-- Spoken call reminders: the judge from the latest hearing, and a public folder for the generated audio.
drop function if exists public.due_reminders();
create or replace function public.due_reminders()
returns table(case_id uuid, lawyer_id uuid, lawyer_name text, lawyer_phone text, client_name text, client_phone text,
              hearing_date text, court_name text, judge text, case_no text, case_year text, title text)
language sql stable security definer set search_path = public
as $$
  with d as (select (now() at time zone 'Asia/Karachi')::date as today)
  select c.id, p.id, p.name, p.phone, c.client_name, c.client_phone, c.next_date, c.court_name,
         coalesce(c.history -> -1 ->> 'judge', ''), c.case_no, c.case_year, c.title
  from cases c join profiles p on p.id = c.lawyer_id, d
  where not c.closed and c.remind_client and c.client_phone <> '' and c.next_date ~ '^\d{4}-\d{2}-\d{2}$'
    and p.role = 'lawyer' and p.approved and p.reminders_on
    and ((p.remind_days in (1, 12) and c.next_date::date = d.today + 1)
      or (p.remind_days in (2, 12) and c.next_date::date = d.today + 2))
$$;
revoke execute on function public.due_reminders() from public, anon, authenticated;
grant execute on function public.due_reminders() to service_role;

insert into storage.buckets (id, name, public) values ('call-audio', 'call-audio', true) on conflict (id) do nothing;
