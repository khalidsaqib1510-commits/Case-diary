-- Phase 45: several clients on one case (Irfan, Dec 25 2026). Run after phase44. Safe to run again.
--
-- A lawyer can add more clients to the same case (name, mobile, CNIC). Every client allowed by CNIC sees the case
-- and its updates in the app, and the server's hearing reminders go to every client's number, not only the first.

alter table public.cases add column if not exists more_clients jsonb not null default '[]'::jsonb;
do $$ begin
  alter table public.cases add constraint cases_more_clients_list check (jsonb_typeof(more_clients) = 'array' and jsonb_array_length(more_clients) <= 30);
exception when duplicate_object then null; end $$;

-- reminders: one row per client number of the case (same columns as before)
create or replace function public.due_reminders()
returns table(case_id uuid, lawyer_id uuid, lawyer_name text, lawyer_phone text, client_name text, client_phone text,
              hearing_date text, court_name text, judge text, case_no text, case_year text, title text)
language sql stable security definer set search_path = public
as $$
  with d as (select (now() at time zone 'Asia/Karachi')::date as today)
  select distinct on (c.id, k.phone) c.id, p.id, p.name, p.phone, k.name, k.phone, c.next_date, c.court_name,
         coalesce(c.history -> -1 ->> 'judge', ''), c.case_no, c.case_year, c.title
  from cases c join profiles p on p.id = c.lawyer_id, d,
    lateral (select c.client_name as name, c.client_phone as phone
             union all
             select coalesce(e ->> 'name', ''), coalesce(e ->> 'phone', '') from jsonb_array_elements(c.more_clients) e) k
  where not c.closed and c.remind_client and k.phone <> '' and c.next_date ~ '^\d{4}-\d{2}-\d{2}$'
    and p.role = 'lawyer' and p.approved and p.reminders_on
    and ((p.remind_days in (1, 12) and c.next_date::date = d.today + 1)
      or (p.remind_days in (2, 12) and c.next_date::date = d.today + 2))
$$;
revoke execute on function public.due_reminders() from public, anon, authenticated;
grant execute on function public.due_reminders() to service_role;
