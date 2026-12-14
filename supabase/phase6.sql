-- Phase 6: notices centre. Announcements and notices go into an outbox; the server sends them
-- as SMS and spoken Urdu calls through the admin's Pakistani sender accounts, many at a time.
-- Run once in Supabase > SQL Editor after senders.sql. Safe to run again.

create table if not exists public.broadcasts (
  id uuid primary key default gen_random_uuid(),
  created_by uuid references public.profiles(id) on delete set null,
  kind text not null default 'announcement'
    check (kind in ('announcement', 'court_off', 'judge_leave', 'transfer', 'strike', 'strike_cancel')),
  audience jsonb not null,
  message text not null check (length(message) between 2 and 600),
  send_sms boolean not null default true,
  send_call boolean not null default false,
  total int not null default 0,
  sent int not null default 0,
  failed int not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists public.outbox (
  id uuid primary key default gen_random_uuid(),
  broadcast_id uuid not null references public.broadcasts(id) on delete cascade,
  to_phone text not null,
  kind text not null check (kind in ('sms', 'call')),
  status text not null default 'pending' check (status in ('pending', 'sent', 'failed', 'skipped')),
  attempts int not null default 0,
  sender_name text not null default '',
  provider_ref text not null default '',
  error text not null default '',
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  unique (broadcast_id, to_phone, kind)
);
create index if not exists outbox_pending_idx on public.outbox(created_at) where status = 'pending';

alter table public.broadcasts enable row level security;
alter table public.outbox enable row level security;
grant select on public.broadcasts, public.outbox to authenticated;
drop policy if exists "admin reads broadcasts" on public.broadcasts;
create policy "admin reads broadcasts" on public.broadcasts for select using (public.is_admin() or created_by = auth.uid());
drop policy if exists "admin reads outbox" on public.outbox;
create policy "admin reads outbox" on public.outbox for select using (public.is_admin());

-- Phone numbers an audience means. audience = {"to": "all" | "lawyers" | "clients" | "city" | "court" | "users",
-- "value": "<city or court words>", "ids": ["<profile id>", ...]}. Clients include client numbers lawyers saved in cases.
create or replace function public.audience_phones(aud jsonb) returns table(phone text)
language sql stable security definer set search_path = public
as $$
  with a as (select coalesce(aud->>'to', '') as t, coalesce(aud->>'value', '') as v,
                    coalesce(array(select jsonb_array_elements_text(coalesce(aud->'ids', '[]'::jsonb))), '{}') as ids),
  p as (
    select pr.phone from profiles pr, a where pr.role <> 'admin' and (
         a.t = 'all'
      or (a.t = 'lawyers' and pr.role = 'lawyer')
      or (a.t = 'clients' and pr.role = 'client')
      or (a.t = 'city' and a.v <> '' and pr.city ilike '%' || a.v || '%')
      or (a.t = 'users' and pr.id::text = any(a.ids)))
    union
    select c.client_phone from cases c, a where c.client_phone <> '' and not c.closed and (
         a.t in ('all', 'clients')
      or (a.t = 'court' and a.v <> '' and (c.court_name ilike '%' || a.v || '%' or c.district ilike '%' || a.v || '%')))
    union
    select pr.phone from cases c join profiles pr on pr.id = c.lawyer_id, a
      where a.t = 'court' and a.v <> '' and not c.closed
        and (c.court_name ilike '%' || a.v || '%' or c.district ilike '%' || a.v || '%')
  )
  select distinct phone from p where phone ~ '^03[0-9]{9}$'
$$;
revoke execute on function public.audience_phones(jsonb) from public, anon, authenticated;

-- how many numbers an audience reaches (admin only), shown before sending
create or replace function public.audience_count(aud jsonb) returns int
language plpgsql stable security definer set search_path = public
as $$ begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  return (select count(*) from public.audience_phones(aud));
end $$;

-- queue an announcement or notice (admin only for now; bar office-bearers and courts in later phases)
create or replace function public.send_broadcast(aud jsonb, msg text, want_sms boolean, want_call boolean, notice_kind text default 'announcement')
returns uuid language plpgsql volatile security definer set search_path = public
as $$
declare b uuid; n int;
begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  if not (want_sms or want_call) then raise exception 'choose SMS or call'; end if;
  insert into broadcasts(created_by, kind, audience, message, send_sms, send_call)
    values (auth.uid(), notice_kind, aud, trim(msg), want_sms, want_call) returning id into b;
  insert into outbox(broadcast_id, to_phone, kind)
    select b, ph.phone, k.kind from public.audience_phones(aud) ph,
      (select 'sms' as kind where want_sms union all select 'call' where want_call) k
    on conflict do nothing;
  get diagnostics n = row_count;
  update broadcasts set total = n where id = b;
  return b;
end $$;

-- keeps each announcement's sent / failed counts up to date (called by the sending function)
create or replace function public.broadcast_counts(b uuid) returns void
language sql volatile security definer set search_path = public
as $$ update broadcasts set
  sent = (select count(*) from outbox where broadcast_id = b and status = 'sent'),
  failed = (select count(*) from outbox where broadcast_id = b and status in ('failed', 'skipped'))
  where id = b $$;

revoke execute on function public.send_broadcast(jsonb, text, boolean, boolean, text) from public, anon;
revoke execute on function public.audience_count(jsonb) from public, anon;
revoke execute on function public.broadcast_counts(uuid) from public, anon, authenticated;
grant execute on function public.send_broadcast(jsonb, text, boolean, boolean, text) to authenticated;
grant execute on function public.audience_count(jsonb) to authenticated;
grant execute on function public.broadcast_counts(uuid) to service_role;

-- send the outbox every minute
select cron.unschedule('case-diary-outbox') where exists (select 1 from cron.job where jobname = 'case-diary-outbox');
select cron.schedule('case-diary-outbox', '* * * * *', $job$
  select net.http_post(
    url := 'https://lrcsfrynwmrbnaxanmdq.supabase.co/functions/v1/send-outbox',
    headers := jsonb_build_object('Content-Type', 'application/json',
      'x-cron-secret', (select decrypted_secret from vault.decrypted_secrets where name = 'cron_secret')),
    body := '{}'::jsonb)
  where exists (select 1 from public.outbox where status = 'pending' and attempts < 3)
$job$);
