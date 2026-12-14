-- Phase 8b: announcements inside the app. Run once in Supabase > SQL Editor after phase8.sql. Safe to run again.
-- The app team's announcement can now also show in the app of everyone it is meant for (free), with or
-- without SMS and calls. Bar messages from a president or GS also show in the app of the bar's lawyers.

alter table public.notices add column if not exists audience jsonb;
alter table public.notices drop constraint if exists notices_kind_check;
alter table public.notices add constraint notices_kind_check
  check (kind in ('court_off', 'judge_leave', 'transfer', 'bar_notice', 'other', 'announcement'));
create index if not exists notices_announcements on public.notices(created_at desc) where kind = 'announcement';

drop function if exists public.send_broadcast(jsonb, text, boolean, boolean, text);
create or replace function public.send_broadcast(aud jsonb, msg text, want_sms boolean, want_call boolean,
  notice_kind text default 'announcement', want_app boolean default false)
returns uuid language plpgsql volatile security definer set search_path = public
as $$ declare b uuid; begin
  if not public.is_admin() then raise exception 'not allowed'; end if;
  if not (want_sms or want_call or want_app) then raise exception 'choose app, SMS or call'; end if;
  if want_app then
    insert into notices(kind, audience, message) values ('announcement', aud, left(trim(msg), 6000));
  end if;
  if want_sms or want_call then
    b := public.queue_broadcast(aud, msg, want_sms, want_call, notice_kind, null);
  end if;
  return b;
end $$;

-- a bar message now also shows in the app of the bar's lawyers
create or replace function public.bar_send(p_bar uuid, msg text, want_sms boolean, want_call boolean) returns uuid
language plpgsql volatile security definer set search_path = public
as $$ declare aud jsonb := jsonb_build_object('to', 'bar', 'value', p_bar); need int; begin
  if not public.is_bar_head(p_bar) then raise exception 'not allowed'; end if;
  insert into notices(kind, bar_id, message) values ('announcement', p_bar, left(trim(msg), 6000));
  if not (want_sms or want_call) then return null; end if;
  need := (select count(*) from public.audience_phones(aud)) * ((want_sms)::int + (want_call)::int);
  if public.bar_month_used(p_bar) + need > (select monthly_free from bars where id = p_bar) then
    raise exception 'monthly free limit reached: contact the app team for a bar package';
  end if;
  return public.queue_broadcast(aud, msg, want_sms, want_call, 'announcement', p_bar);
end $$;

-- notices a person should see: app-team announcements meant for them, their courts, their bar, their bar's strikes
create or replace function public.my_notices() returns table(id uuid, kind text, day date, message text, place text, created_at timestamptz)
language sql stable security definer set search_path = public
as $$
  with me as (select id, phone, bar_id, cnic from profiles where id = auth.uid())
  select n.id, n.kind, n.day, n.message, coalesce(ct.name, br.name_ur, 'کیس ڈائری'), n.created_at
    from notices n left join courts ct on ct.id = n.court_id left join bars br on br.id = n.bar_id, me
    where n.created_at > now() - interval '30 days' and (
      (n.audience is not null and exists(select 1 from public.audience_phones(n.audience) a where a.phone = me.phone))
      or (n.bar_id is not null and n.bar_id = me.bar_id)
      or (n.court_id is not null and n.kind <> 'bar_notice' and n.court_id in (select c.court_id from cases c
            where c.court_id is not null and (c.lawyer_id = me.id or me.cnic = any(c.allowed_cnics)))))
  union all
  select s.id, case when s.cancelled then 'strike_cancel' else 'strike' end, s.day, s.message, br.name_ur, s.created_at
    from strikes s join bars br on br.id = s.bar_id, me
    where s.day >= current_date - 7 and s.bar_id = me.bar_id
  order by created_at desc limit 100
$$;

-- the app team sees every notice; signed-in users read theirs through my_notices()
revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;
grant execute on function public.account_exists(text, text) to anon;
revoke execute on function public.audience_phones(jsonb) from authenticated;
revoke execute on function public.queue_broadcast(jsonb, text, boolean, boolean, text, uuid) from authenticated;
revoke execute on function public.court_day_phones(uuid, date) from authenticated;
revoke execute on function public.broadcast_counts(uuid) from authenticated;
grant execute on function public.broadcast_counts(uuid) to service_role;
grant execute on function public.due_reminders() to service_role;
