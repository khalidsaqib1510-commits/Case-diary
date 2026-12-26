-- Phase 53: several lawyers on one case (Irfan, Dec 26 2026). Run after phase51. Safe to run again.
-- A client can link more than one lawyer to the same case of theirs, each by its own two-sided yes, and end any one
-- of them without touching the others. Each lawyer keeps their own diary entry and sees nothing of the others.
-- A lawyer's case could already have several clients. The official record stays one for all.

create or replace function public.link_activate(p_id uuid) returns void language plpgsql security definer set search_path = public
as $$
declare l case_links; c cases; o official_cases; cl profiles; fid uuid;
begin
  select * into l from case_links where id = p_id;
  select * into c from cases where id = l.case_id;
  if c.id is null then raise exception 'the lawyer''s case is not there any more'; end if;
  select * into cl from profiles where id = l.client_id;
  if c.official_case_id is not null then select * into o from official_cases where id = c.official_case_id; end if;
  fid := l.follow_id;
  if fid is null or not exists(select 1 from follows where id = fid and client_id = l.client_id) then
    insert into follows(client_id, court_type, case_no, case_year, title, court_name, district, court_id, next_date, stage, history, linked_case)
    values (l.client_id, c.court_type,
      coalesce(nullif(o.case_no, ''), nullif(c.case_no, ''), '?' || to_hex((extract(epoch from now()) * 1000)::bigint)),
      coalesce(nullif(o.case_year, ''), c.case_year),
      coalesce(nullif(o.title, ''), c.title), coalesce(nullif(o.court_name, ''), c.court_name), coalesce(nullif(o.district, ''), c.district),
      coalesce(o.court_id, c.court_id), coalesce(o.next_date, ''), coalesce(o.stage, ''), coalesce(o.history, '[]'::jsonb), c.id)
    returning id into fid;
  else
    -- the official record corrects what was typed by hand; the person's own notes and history stay
    update follows set linked_case = coalesce(linked_case, c.id),
      case_no = case when o.id is not null and o.case_no <> '' then o.case_no else case_no end,
      case_year = case when o.id is not null and o.case_year <> '' then o.case_year else case_year end,
      court_name = case when o.id is not null and o.court_name <> '' then o.court_name else court_name end,
      district = case when o.id is not null and o.district <> '' then o.district else district end,
      court_id = case when o.id is not null and o.court_id is not null then o.court_id else court_id end,
      title = case when o.id is not null and o.title <> '' then o.title else title end,
      next_date = case when o.id is not null and o.next_date <> '' and (next_date = '' or next_date < o.next_date) then o.next_date else next_date end
    where id = fid;
  end if;
  update case_links set status = 'active', follow_id = fid, answered_at = now() where id = p_id;
  perform set_config('app.links_ok', '1', true);
  update cases set allowed_cnics = array_append(array_remove(allowed_cnics, cl.cnic), cl.cnic) where id = c.id and cl.cnic <> '';
  perform set_config('app.links_ok', '0', true);
end $$;
revoke all on function public.link_activate(uuid) from public, anon, authenticated;

create or replace function public.link_accept(p_id uuid, p_target uuid) returns void language plpgsql security definer set search_path = public
as $$
declare l case_links; f follows; cl profiles; nid uuid;
begin
  select * into l from case_links where id = p_id and status = 'pending';
  if l.id is null then raise exception 'not found'; end if;
  if l.started_by = 'lawyer' then
    if l.client_id <> auth.uid() then raise exception 'not allowed'; end if;
    if p_target is not null then
      if not exists(select 1 from follows where id = p_target and client_id = auth.uid()) then raise exception 'not your case'; end if;
      -- several lawyers may be linked to one case of the client, but each lawyer only once
      if exists(select 1 from case_links where follow_id = p_target and lawyer_id = l.lawyer_id and status = 'active' and id <> p_id) then
        raise exception 'this lawyer is already linked to that case';
      end if;
      update case_links set follow_id = p_target where id = p_id;
    end if;
  else
    if l.lawyer_id <> auth.uid() then raise exception 'not allowed'; end if;
    if p_target is not null then
      if not exists(select 1 from cases where id = p_target and lawyer_id = auth.uid()) then raise exception 'not your case'; end if;
      nid := p_target;
    else
      select * into f from follows where id = l.follow_id;
      select * into cl from profiles where id = l.client_id;
      insert into cases(lawyer_id, title, case_no, case_year, court_type, district, court_name, court_id, client_name, client_phone, client_cnic)
      values (auth.uid(), coalesce(nullif(f.title, ''), cl.name), case when f.case_no like '?%' then '' else f.case_no end, f.case_year,
        f.court_type, f.district, f.court_name, f.court_id, cl.name, cl.phone, cl.cnic)
      returning id into nid;
    end if;
    if exists(select 1 from case_links where follow_id = l.follow_id and lawyer_id = l.lawyer_id and status = 'active' and id <> p_id) then
      raise exception 'this lawyer is already linked to that case';
    end if;
    update case_links set case_id = nid where id = p_id;
  end if;
  perform public.link_activate(p_id);
end $$;

create or replace function public.link_end(p_id uuid) returns void language plpgsql security definer set search_path = public
as $$
declare l case_links; cn text;
begin
  select * into l from case_links where id = p_id and status in ('pending', 'active')
    and (client_id = auth.uid() or lawyer_id = auth.uid() or lawyer_id = public.clerk_lawyer());
  if l.id is null then raise exception 'not found'; end if;
  update case_links set status = 'ended', ended_at = now(), ended_by = auth.uid() where id = p_id;
  if l.status = 'active' then
    select cnic into cn from profiles where id = l.client_id;
    perform set_config('app.links_ok', '1', true);
    update cases set allowed_cnics = array_remove(allowed_cnics, cn) where id = l.case_id;
    perform set_config('app.links_ok', '0', true);
    -- the record keeps pointing at another lawyer still linked, if any
    update follows set linked_case = (select x.case_id from case_links x where x.follow_id = l.follow_id and x.status = 'active' limit 1)
      where id = l.follow_id and linked_case = l.case_id;
  end if;
end $$;

-- my_case_links for the client: which lawyer each link is (already returns other_name per link)
revoke all on function public.link_accept(uuid, uuid), public.link_end(uuid) from public, anon;
grant execute on function public.link_accept(uuid, uuid), public.link_end(uuid) to authenticated, service_role;
