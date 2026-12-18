-- Phase 25: the owner (admin) account is invisible to every user; people reach the team only through
-- the Suggestion, Complaint and Contact team buttons. Run after phase24-public-profiles.sql. Safe to run more than once.

-- 1. Nobody but the team can open the owner's profile, photo or status
create or replace function public.can_see_person(p_id uuid) returns boolean
language sql stable security definer set search_path = public
as $$ select auth.uid() is not null and (
    p_id = auth.uid() or public.has_perm('public') or public.has_perm('lawyers')
    or (not exists(select 1 from profiles a where a.id = p_id and a.role = 'admin') and (
      public.is_connected_to(p_id)
      or exists(select 1 from profiles p where p.id = p_id and p.status = 'active'
        and (p.role = 'lawyer' or (p.public_profile and not p.is_demo)))))) $$;

create or replace function public.photos_of(p_ids uuid[]) returns table(id uuid, photo text)
language sql stable security definer set search_path = public
as $$ select id, photo_path from profiles where id = any(p_ids) and photo_path <> '' and auth.uid() is not null
  and (role <> 'admin' or id = auth.uid() or public.is_team()) $$;
grant execute on function public.can_see_person(uuid), public.photos_of(uuid[]) to authenticated;

-- 2. The owner account does not post or comment in its own name (official posts go from AI Team Service accounts)
create or replace function public.no_admin_author() returns trigger
language plpgsql security definer set search_path = public
as $$ begin
  if exists(select 1 from profiles where id = new.author and role = 'admin') then
    raise exception 'post from an AI Team Service account instead';
  end if;
  return new;
end $$;
drop trigger if exists posts_no_admin on public.posts;
create trigger posts_no_admin before insert on public.posts for each row execute function public.no_admin_author();
drop trigger if exists comments_no_admin on public.post_comments;
create trigger comments_no_admin before insert on public.post_comments for each row execute function public.no_admin_author();
-- anything the owner posted before is hidden from users
update public.posts set hidden = true where author in (select id from profiles where role = 'admin');
update public.post_comments set hidden = true where author in (select id from profiles where role = 'admin');

-- 3. Suggestion, complaint and contact-the-team messages, with the team's answer
alter table public.suggestions add column if not exists reply text not null default '';
alter table public.suggestions add column if not exists replied_at timestamptz;
create or replace function public.reply_suggestion(p_id uuid, p_reply text) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.has_perm('report') then raise exception 'not allowed'; end if;
  update suggestions set reply = left(coalesce(p_reply, ''), 2000), replied_at = now(),
    status = case when status = 'open' then 'read' else status end where id = p_id;
end $$;
grant execute on function public.reply_suggestion(uuid, text) to authenticated;

drop function if exists public.suggestion_list(text);
create or replace function public.suggestion_list(p_country text) returns table(id uuid, country text, topic text, body text,
  status text, created_at timestamptz, name text, role text, phone text, city text, reply text)
language sql stable security definer set search_path = public
as $$ select s.id, s.country, s.topic, s.body, s.status, s.created_at, p.name, p.role, p.phone, p.city, s.reply
  from suggestions s join profiles p on p.id = s.author
  where public.has_perm('report') and (coalesce(p_country, '') = '' or s.country = p_country)
  order by s.created_at desc limit 500 $$;
grant execute on function public.suggestion_list(text) to authenticated;

notify pgrst, 'reload schema';
