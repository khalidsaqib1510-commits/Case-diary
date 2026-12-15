-- Phase 10 part 4: a client whose lawyer is not on the app keeps their own case record.
-- Run after phase12-messages.sql. Safe to run again.
--
-- A client's case is the existing "follow" row, now with the client's own details: title, court, lawyer's
-- name and number, next date, stage, notes and their own hearing notes. When the case's lawyer later enters
-- the same case (same court type, number and year) and allows the client, the client sees the lawyer's record
-- instead, as before. A lawyer whose mobile number a client wrote down sees that client's request, so the
-- lawyer can add the case with one tap. If the client picks a court that uses the app, the court's own cause
-- list fills in the next date.

alter table public.follows add column if not exists title text not null default '';
alter table public.follows add column if not exists court_name text not null default '';
alter table public.follows add column if not exists district text not null default '';
alter table public.follows add column if not exists court_id uuid references public.courts(id) on delete set null;
alter table public.follows add column if not exists lawyer_name text not null default '';
alter table public.follows add column if not exists lawyer_phone text not null default '';
alter table public.follows add column if not exists next_date text not null default '';
alter table public.follows add column if not exists stage text not null default '';
alter table public.follows add column if not exists notes text not null default '';
alter table public.follows add column if not exists history jsonb not null default '[]'::jsonb;
alter table public.follows add column if not exists invited_at timestamptz;
alter table public.follows add column if not exists updated_at timestamptz not null default now();
create index if not exists follows_lawyer_phone on public.follows(lawyer_phone) where lawyer_phone <> '';

-- the client edits their own rows (policy "client follows" from schema.sql already covers this)
grant update on public.follows to authenticated;

-- next hearings from the cause lists of courts that use the app, for the signed-in client's cases
create or replace function public.follow_court_dates() returns table(follow_id uuid, day date, stage text, court text)
language sql stable security definer set search_path = public
as $$ select distinct on (f.id) f.id, e.day, e.stage, co.name
  from follows f join court_entries e on e.court_id = f.court_id join courts co on co.id = f.court_id
  where f.client_id = auth.uid() and f.court_id is not null and e.day >= current_date and f.case_no <> ''
    and regexp_replace(lower(e.case_no), '[^a-z0-9]', '', 'g') like
        '%' || regexp_replace(lower(f.case_no), '[^a-z0-9]', '', 'g') || '%'
    and (f.case_year = '' or e.case_no like '%' || f.case_year || '%')
  order by f.id, e.day $$;

-- clients who named this lawyer's mobile number on a case the lawyer has not entered yet
create or replace function public.clients_waiting_for_me() returns table(follow_id uuid, client_name text, client_phone text,
  court_type text, court_name text, case_no text, case_year text, title text, created_at timestamptz)
language sql stable security definer set search_path = public
as $$ select f.id, p.name, p.phone, f.court_type, f.court_name, f.case_no, f.case_year, f.title, f.created_at
  from follows f join profiles p on p.id = f.client_id join profiles me on me.id = auth.uid()
  where me.role = 'lawyer' and f.lawyer_phone <> '' and regexp_replace(f.lawyer_phone, '\D', '', 'g') = me.phone
    and not exists(select 1 from cases c where c.lawyer_id = me.id and c.court_type = f.court_type
      and lower(replace(c.case_no, ' ', '')) = lower(replace(f.case_no, ' ', '')) and c.case_year = f.case_year)
  order by f.created_at desc $$;

grant execute on function public.follow_court_dates(), public.clients_waiting_for_me() to authenticated;

-- the lawyer takes on such a case with one tap: it is created in the lawyer's diary with the client's
-- details and hearings, and the client is allowed to see it (they named this lawyer themselves)
create or replace function public.adopt_follow(p_follow uuid) returns uuid
language plpgsql volatile security definer set search_path = public
as $$ declare f follows; cl profiles; me profiles; nid uuid; begin
  select * into me from profiles where id = auth.uid();
  if not public.is_approved_lawyer() then raise exception 'only lawyers'; end if;
  select * into f from follows where id = p_follow and regexp_replace(lawyer_phone, '\D', '', 'g') = me.phone;
  if f.id is null then raise exception 'not found'; end if;
  select * into cl from profiles where id = f.client_id;
  insert into cases (lawyer_id, title, case_no, case_year, court_type, district, court_name, client_name, client_phone,
    client_cnic, next_date, stage, history, allowed_cnics, court_id)
  values (me.id, coalesce(nullif(f.title, ''), cl.name), f.case_no, f.case_year, f.court_type, f.district, f.court_name,
    cl.name, cl.phone, cl.cnic, f.next_date, f.stage, f.history, array[cl.cnic], f.court_id)
  returning id into nid;
  return nid;
end $$;
grant execute on function public.adopt_follow(uuid) to authenticated;
