-- Phase 2: automatic hearing reminders (call + SMS) sent by the server.
-- Run once in Supabase > SQL Editor, after schema.sql and security-1.sql. Safe to run again.

-- how many days before a hearing a lawyer's clients are reminded: 1, 2, or 12 (= both 2 days and 1 day before)
alter table public.profiles add column if not exists remind_days int not null default 1 check (remind_days in (1, 2, 12));
alter table public.profiles add column if not exists reminders_on boolean not null default true;
alter table public.cases add column if not exists remind_client boolean not null default true;

-- one row per reminder sent (or tried), so nothing is sent twice
create table if not exists public.reminders (
  id uuid primary key default gen_random_uuid(),
  case_id uuid not null references public.cases(id) on delete cascade,
  lawyer_id uuid not null references public.profiles(id) on delete cascade,
  to_phone text not null,
  kind text not null check (kind in ('sms', 'call')),
  hearing_date text not null,
  status text not null default 'pending' check (status in ('pending', 'sent', 'failed', 'skipped')),
  provider_ref text not null default '',
  error text not null default '',
  created_at timestamptz not null default now(),
  unique (case_id, to_phone, kind, hearing_date)
);
create index if not exists reminders_lawyer_idx on public.reminders(lawyer_id, created_at desc);

alter table public.reminders enable row level security;
grant select on public.reminders to authenticated;
drop policy if exists "lawyer reads own reminders" on public.reminders;
create policy "lawyer reads own reminders" on public.reminders for select
  using (lawyer_id = auth.uid() or public.is_admin());
-- only the server (service role) writes reminders

-- cases whose clients should be reminded today (Pakistan time)
create or replace function public.due_reminders()
returns table(case_id uuid, lawyer_id uuid, lawyer_name text, lawyer_phone text, client_name text, client_phone text,
              hearing_date text, court_name text, case_no text, case_year text, title text)
language sql stable security definer set search_path = public
as $$
  with d as (select (now() at time zone 'Asia/Karachi')::date as today)
  select c.id, p.id, p.name, p.phone, c.client_name, c.client_phone, c.next_date, c.court_name, c.case_no, c.case_year, c.title
  from cases c join profiles p on p.id = c.lawyer_id, d
  where not c.closed and c.remind_client and c.client_phone <> '' and c.next_date ~ '^\d{4}-\d{2}-\d{2}$'
    and p.role = 'lawyer' and p.approved and p.reminders_on
    and ((p.remind_days in (1, 12) and c.next_date::date = d.today + 1)
      or (p.remind_days in (2, 12) and c.next_date::date = d.today + 2))
$$;
revoke execute on function public.due_reminders() from public, anon, authenticated;

-- daily run at 10:00 AM Pakistan time (05:00 UTC) ---------------------------------
-- A random secret is made inside your own database; the job sends it and the function checks it.
create extension if not exists pg_cron;
create extension if not exists pg_net;

do $$ begin
  if not exists (select 1 from vault.secrets where name = 'cron_secret') then
    perform vault.create_secret(encode(gen_random_bytes(24), 'hex'), 'cron_secret');
  end if;
end $$;

create or replace function public.cron_secret_ok(p text) returns boolean
language sql stable security definer set search_path = public
as $$ select exists(select 1 from vault.decrypted_secrets where name = 'cron_secret' and decrypted_secret = p) $$;
revoke execute on function public.cron_secret_ok(text) from public, anon, authenticated;
grant execute on function public.cron_secret_ok(text) to service_role;
grant execute on function public.due_reminders() to service_role;

select cron.unschedule('case-diary-reminders') where exists (select 1 from cron.job where jobname = 'case-diary-reminders');
select cron.schedule('case-diary-reminders', '0 5 * * *', $job$
  select net.http_post(
    url := 'https://lrcsfrynwmrbnaxanmdq.supabase.co/functions/v1/send-reminders',
    headers := jsonb_build_object('Content-Type', 'application/json',
      'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'cron_secret')),
    body := '{}'::jsonb)
$job$);
