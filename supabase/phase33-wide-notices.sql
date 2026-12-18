-- Phase 33: app-team notices narrowed to a country and/or one province or state (e.g. a public holiday that closes
-- all courts there). Any audience (everyone, lawyers, public, a city, a court...) can be narrowed this way.
-- Same-day notices for one bar (president / GS: strike, bar message) and one court (court account: court off,
-- judge on leave) already exist; this adds the two wider audiences for the app team's announcement page.
-- Run after phase32-judge-rosters.sql. Safe to run more than once.

create or replace function public.audience_phones_base(aud jsonb) returns table(phone text)
language sql stable security definer set search_path = public
as $$
  with a as (select coalesce(aud->>'to', '') as t, coalesce(aud->>'value', '') as v, coalesce(aud->>'date', '') as d,
                    coalesce(array(select jsonb_array_elements_text(coalesce(aud->'ids', '[]'::jsonb))), '{}') as ids),
  p as (
    select pr.phone from profiles pr, a where pr.role <> 'admin' and pr.status = 'active' and (
         a.t = 'all'
      or (a.t = 'lawyers' and pr.role = 'lawyer')
      or (a.t = 'clients' and pr.role = 'client')
      or (a.t = 'city' and a.v <> '' and pr.city ilike '%' || a.v || '%')
      or (a.t = 'users' and pr.id::text = any(a.ids))
      or (a.t = 'bar' and pr.role = 'lawyer' and pr.bar_id::text = a.v)
      or (a.t = 'country' and a.v <> '' and pr.country = upper(a.v))
      or (a.t = 'province' and a.v <> '' and pr.country = 'PK' and (
            exists(select 1 from bars b where b.id = pr.bar_id and lower(b.province) = lower(a.v))
         or exists(select 1 from cases c where c.lawyer_id = pr.id and not c.closed and lower(c.province) = lower(a.v))
         or exists(select 1 from cases c where pr.cnic <> '' and pr.cnic = any(c.allowed_cnics) and not c.closed and lower(c.province) = lower(a.v)))))
    union
    select c.client_phone from cases c, a where c.client_phone <> '' and not c.closed and (
         a.t in ('all', 'clients')
      or (a.t = 'court' and a.v <> '' and (c.court_name ilike '%' || a.v || '%' or c.district ilike '%' || a.v || '%'))
      or (a.t = 'province' and a.v <> '' and lower(c.province) = lower(a.v)))
    union
    select pr.phone from cases c join profiles pr on pr.id = c.lawyer_id, a
      where a.t = 'court' and a.v <> '' and not c.closed
        and (c.court_name ilike '%' || a.v || '%' or c.district ilike '%' || a.v || '%')
    union
    select x.phone from a, cases c join profiles pr on pr.id = c.lawyer_id,
      lateral (values (pr.phone), (c.client_phone)) x(phone)
      where a.t = 'bar_day' and pr.bar_id::text = a.v and not c.closed and c.next_date = a.d and x.phone <> ''
  )
  select distinct phone from p where phone ~ '^03[0-9]{9}$'
$$;
revoke execute on function public.audience_phones_base(jsonb) from public, anon, authenticated;

-- is this phone's person (an account, or a client named on a case) in that country / province or state?
create or replace function public.phone_in_region(p_phone text, p_country text, p_province text) returns boolean
language sql stable security definer set search_path = public
as $$
  select (coalesce(p_country, '') = '' or exists(select 1 from profiles pr where pr.phone = p_phone and pr.country = upper(p_country))
            or exists(select 1 from cases c join profiles l on l.id = c.lawyer_id where c.client_phone = p_phone and l.country = upper(p_country)))
     and (coalesce(p_province, '') = ''
            or exists(select 1 from cases c where c.client_phone = p_phone and not c.closed and lower(c.province) = lower(p_province))
            or exists(select 1 from profiles pr where pr.phone = p_phone and (
                 exists(select 1 from bars b where b.id = pr.bar_id and lower(b.province) = lower(p_province))
              or exists(select 1 from cases c where (c.lawyer_id = pr.id or (pr.cnic <> '' and pr.cnic = any(c.allowed_cnics)))
                          and not c.closed and lower(c.province) = lower(p_province)))))
$$;
revoke execute on function public.phone_in_region(text, text, text) from public, anon, authenticated;

create or replace function public.audience_phones(aud jsonb) returns table(phone text)
language sql stable security definer set search_path = public
as $$
  select b.phone from public.audience_phones_base(aud) b
   where public.phone_in_region(b.phone, coalesce(aud->>'country', ''), coalesce(aud->>'province', ''))
$$;
revoke execute on function public.audience_phones(jsonb) from public, anon, authenticated;

-- notices a person should see; a country notice also reaches people whose phone is from another country
create or replace function public.my_notices() returns table(id uuid, kind text, day date, message text, place text, created_at timestamptz)
language sql stable security definer set search_path = public
as $$
  with me as (select id, phone, bar_id, cnic, country from profiles where id = auth.uid())
  select n.id, n.kind, n.day, n.message, coalesce(ct.name, br.name_ur, 'Case Diary'), n.created_at
    from notices n left join courts ct on ct.id = n.court_id left join bars br on br.id = n.bar_id, me
    where n.created_at > now() - interval '30 days' and (
      (n.audience is not null and n.audience->>'to' = 'all' and coalesce(n.audience->>'province', '') = ''
         and me.country = upper(coalesce(n.audience->>'country', '-')))
      or (n.audience is not null and exists(select 1 from public.audience_phones(n.audience) a where a.phone = me.phone))
      or (n.bar_id is not null and n.bar_id = me.bar_id)
      or (n.court_id is not null and n.kind <> 'bar_notice' and n.court_id in (select c.court_id from cases c
            where c.court_id is not null and (c.lawyer_id = me.id or me.cnic = any(c.allowed_cnics)))))
  union all
  select s.id, case when s.cancelled then 'strike_cancel' else 'strike' end, s.day, s.message, br.name_ur, s.created_at
    from strikes s join bars br on br.id = s.bar_id, me
    where s.day >= current_date - 7 and s.bar_id = me.bar_id
  order by created_at desc limit 100
$$;
revoke execute on function public.my_notices() from public, anon;
grant execute on function public.my_notices() to authenticated;

notify pgrst, 'reload schema';
