-- Phase 31: licence disputes. When a new lawyer finds their licence number already used, their request is a
-- complaint to the team. The team sees both accounts, can ask the existing holder for an explanation (their
-- account keeps working and shows the team's question), block a fake account, and approve or reject the claim.
-- Licence numbers stay private: only the lawyer and the app team can see them or search by them.
-- Run after phase30-licence-clerks.sql. Safe to run more than once.

create or replace function public.lawyer_review_decide(p_user uuid, p_decision text, p_reply text) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.has_perm('lawyers') then raise exception 'not allowed'; end if;
  if p_decision not in ('approve', 'pending', 'reject', 'explain', 'clear') then raise exception 'wrong decision'; end if;
  perform set_config('app.guard_off', 'on', true);
  if p_decision in ('explain', 'clear') then
    -- ask an existing account holder to explain (or close the question); the account keeps working
    update profiles set review_state = case p_decision when 'explain' then 'explain' else '' end,
      review_reply = coalesce(p_reply, ''), review_at = now()
    where id = p_user and role = 'lawyer';
  else
    update profiles set
      approved = (p_decision = 'approve'),
      review_state = case p_decision when 'approve' then '' when 'pending' then 'pending' else 'rejected' end,
      review_reply = coalesce(p_reply, ''), review_at = now()
    where id = p_user and role = 'lawyer';
  end if;
  perform set_config('app.guard_off', 'off', true);
end $$;

drop function if exists public.lawyer_reviews();
create or replace function public.lawyer_reviews()
returns table(id uuid, name text, phone text, license text, bar_council text, city text, country text, approved boolean,
              status text, review_state text, review_reason text, review_note text, review_contact text, review_reply text,
              review_at timestamptz, same_licence jsonb)
language sql stable security definer set search_path = public
as $$
  select p.id, p.name, p.phone, p.license, p.bar_council, p.city, p.country, p.approved, p.status,
         p.review_state, p.review_reason, p.review_note, p.review_contact, p.review_reply, p.review_at,
         coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'name', o.name, 'phone', o.phone, 'approved', o.approved,
                                                       'status', o.status, 'review_state', o.review_state,
                                                       'created_at', o.created_at, 'bar_council', o.bar_council))
                   from profiles o where o.role = 'lawyer' and o.id <> p.id and o.country = p.country
                     and public.norm_licence(p.license) <> '' and public.norm_licence(o.license) = public.norm_licence(p.license)), '[]')
  from profiles p
  where public.has_perm('lawyers') and p.role = 'lawyer' and p.review_state <> ''
  order by p.review_state, p.review_at desc
$$;

-- team: every lawyer account on a licence number (search by licence is for the team only)
create or replace function public.lawyers_by_licence(p_license text)
returns table(id uuid, name text, phone text, license text, bar_council text, city text, approved boolean, status text,
              review_state text, created_at timestamptz)
language sql stable security definer set search_path = public
as $$ select p.id, p.name, p.phone, p.license, p.bar_council, p.city, p.approved, p.status, p.review_state, p.created_at
      from profiles p
      where public.has_perm('lawyers') and p.role = 'lawyer' and public.norm_licence(p_license) <> ''
        and public.norm_licence(p.license) = public.norm_licence(p_license)
      order by p.created_at $$;

-- the lawyer answers the team (explanation asked, or own request while waiting)
create or replace function public.lawyer_explain(p_note text, p_contact text) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not exists(select 1 from profiles where id = auth.uid() and role = 'lawyer' and review_state in ('explain', 'pending', 'rejected')) then
    raise exception 'the team has not asked you anything';
  end if;
  perform set_config('app.guard_off', 'on', true);
  update profiles set review_note = left(coalesce(p_note, ''), 1000), review_contact = left(coalesce(p_contact, ''), 200), review_at = now()
  where id = auth.uid();
  perform set_config('app.guard_off', 'off', true);
end $$;

revoke all on function public.lawyer_review_decide(uuid, text, text), public.lawyer_reviews(),
  public.lawyers_by_licence(text), public.lawyer_explain(text, text) from public, anon;
grant execute on function public.lawyer_review_decide(uuid, text, text), public.lawyer_reviews(),
  public.lawyers_by_licence(text), public.lawyer_explain(text, text) to authenticated, service_role;

notify pgrst, 'reload schema';
