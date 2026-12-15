-- Phase 14: lawyer directory, win/loss counted only from the lawyer's own judgment scans, and a limited
-- legal posts and questions page. Run after phase13-own-cases.sql. Safe to run again.
--
-- Directory: a lawyer writes a short bio and picks their fields (civil, criminal, family ...). The public
-- searches by name, field, bar and city. A lawyer can hide themselves and choose whether their number shows.
-- Win/loss: zero unless the lawyer scans the judgment of a decided case and presses "count". Each case counts
-- once. The app team (permission "lawyers") can see the scan and remove a wrong entry.
-- Posts: lawyers write legal articles, anyone signed in asks questions; everyone signed in can comment and
-- like or dislike. People report bad content; the team (new permission "posts") hides it. Each post has a
-- public link so lawyers can share it on Facebook, TikTok or WhatsApp. Not a social network: no follows,
-- no friends, at most 5 posts and 50 comments a day per account.

-- 1. Lawyer's public profile ----------------------------------------------------------------------------
alter table public.profiles add column if not exists bio text not null default '';
alter table public.profiles add column if not exists fields text[] not null default '{}';
alter table public.profiles add column if not exists practice_since int;
alter table public.profiles add column if not exists listed boolean not null default true;
alter table public.profiles add column if not exists show_phone boolean not null default false;

create or replace function public.save_my_profile(p_bio text, p_fields text[], p_since int, p_listed boolean, p_show_phone boolean, p_city text)
returns void language plpgsql volatile security definer set search_path = public
as $$ begin
  perform set_config('app.guard_off', 'on', true);
  update profiles set bio = left(coalesce(p_bio, ''), 1500),
    fields = coalesce((select array_agg(distinct f) from unnest(p_fields) f where f in
      ('civil','criminal','family','revenue','rent','banking','tax','labour','service','constitutional','corporate','cyber','property','other')), '{}'),
    practice_since = case when p_since between 1950 and extract(year from now())::int then p_since end,
    listed = coalesce(p_listed, true), show_phone = coalesce(p_show_phone, false), city = left(coalesce(p_city, city), 80)
  where id = auth.uid();
  perform set_config('app.guard_off', 'off', true);
end $$;

-- 2. Results counted from judgment scans ----------------------------------------------------------------
create table if not exists public.lawyer_results (
  id uuid primary key default gen_random_uuid(),
  lawyer_id uuid not null references public.profiles(id) on delete cascade,
  case_id uuid not null unique references public.cases(id) on delete cascade,
  file_id uuid not null references public.case_files(id) on delete cascade,
  result text not null check (result in ('won', 'lost')),
  created_at timestamptz not null default now()
);
create index if not exists lawyer_results_lawyer on public.lawyer_results(lawyer_id);
alter table public.lawyer_results enable row level security;
grant select on public.lawyer_results to authenticated;
drop policy if exists "own and team read results" on public.lawyer_results;
create policy "own and team read results" on public.lawyer_results for select using (lawyer_id = auth.uid() or public.has_perm('lawyers'));

create or replace function public.count_result(p_case uuid, p_file uuid, p_result text) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.is_approved_lawyer() then raise exception 'only lawyers'; end if;
  if p_result not in ('won', 'lost') then raise exception 'wrong result'; end if;
  if not exists(select 1 from cases where id = p_case and lawyer_id = auth.uid()) then raise exception 'not your case'; end if;
  if not exists(select 1 from case_files where id = p_file and case_id = p_case and owner = auth.uid()) then raise exception 'scan the judgment first'; end if;
  insert into lawyer_results (lawyer_id, case_id, file_id, result) values (auth.uid(), p_case, p_file, p_result)
  on conflict (case_id) do update set file_id = excluded.file_id, result = excluded.result, created_at = now();
end $$;

create or replace function public.uncount_result(p_id uuid) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  delete from lawyer_results where id = p_id and (lawyer_id = auth.uid() or public.has_perm('lawyers'));
end $$;

-- the team sees the judgment scans behind results
drop policy if exists "team reads judgment scans" on storage.objects;
create policy "team reads judgment scans" on storage.objects for select to authenticated
  using (bucket_id = 'case-files' and public.has_perm('lawyers')
    and name in (select f.path from case_files f join lawyer_results r on r.file_id = f.id));

create or replace function public.team_results(p_lawyer uuid) returns table(id uuid, case_title text, result text, path text, created_at timestamptz)
language sql stable security definer set search_path = public
as $$ select r.id, c.title, r.result, f.path, r.created_at from lawyer_results r join cases c on c.id = r.case_id
  join case_files f on f.id = r.file_id where r.lawyer_id = p_lawyer and public.has_perm('lawyers') order by r.created_at desc $$;

-- 3. Directory search ------------------------------------------------------------------------------------
create or replace function public.directory(p_q text, p_field text, p_bar uuid, p_city text)
returns table(id uuid, name text, bar text, city text, bio text, fields text[], since int, phone text, won bigint, lost bigint, code text)
language sql stable security definer set search_path = public
as $$ select p.id, p.name, coalesce(nullif(b.name_ur, ''), p.bar_council, ''), p.city, p.bio, p.fields, p.practice_since,
    case when p.show_phone then p.phone else '' end,
    (select count(*) from lawyer_results r where r.lawyer_id = p.id and r.result = 'won'),
    (select count(*) from lawyer_results r where r.lawyer_id = p.id and r.result = 'lost'),
    p.share_code
  from profiles p left join bars b on b.id = p.bar_id
  where auth.uid() is not null and p.role = 'lawyer' and p.status = 'active' and p.listed
    and (coalesce(p_q, '') = '' or p.name ilike '%' || p_q || '%' or p.bio ilike '%' || p_q || '%')
    and (coalesce(p_field, '') = '' or p_field = any(p.fields))
    and (p_bar is null or p.bar_id = p_bar)
    and (coalesce(p_city, '') = '' or p.city ilike '%' || p_city || '%' or coalesce(b.district, '') ilike '%' || p_city || '%')
  order by (select count(*) from lawyer_results r where r.lawyer_id = p.id) desc, (p.bio <> '') desc, p.name
  limit 100 $$;

-- 4. Posts, comments, votes ---------------------------------------------------------------------------------
create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  author uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('article', 'question')),
  field text not null default 'other',
  title text not null check (length(trim(title)) between 3 and 200),
  body text not null check (length(trim(body)) between 3 and 8000),
  hidden boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists posts_time on public.posts(created_at desc) where not hidden;
alter table public.posts enable row level security;
grant select, insert, delete on public.posts to authenticated;

create table if not exists public.post_comments (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.posts(id) on delete cascade,
  author uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  body text not null check (length(trim(body)) between 1 and 3000),
  hidden boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists post_comments_post on public.post_comments(post_id, created_at);
alter table public.post_comments enable row level security;
grant select, insert, delete on public.post_comments to authenticated;

create table if not exists public.post_votes (
  post_id uuid not null references public.posts(id) on delete cascade,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  value int not null check (value in (-1, 1)),
  primary key (post_id, user_id)
);
alter table public.post_votes enable row level security;
grant select, insert, update, delete on public.post_votes to authenticated;

create or replace function public.can_post() returns boolean language sql stable security definer set search_path = public
as $$ select exists(select 1 from profiles where id = auth.uid() and status = 'active') $$;

drop policy if exists "read visible posts" on public.posts;
create policy "read visible posts" on public.posts for select using (not hidden or author = auth.uid() or public.has_perm('posts'));
drop policy if exists "write own posts" on public.posts;
create policy "write own posts" on public.posts for insert with check (author = auth.uid() and public.can_post()
  and (kind = 'question' or public.my_role() = 'lawyer'));
drop policy if exists "delete own posts" on public.posts;
create policy "delete own posts" on public.posts for delete using (author = auth.uid());

drop policy if exists "read visible comments" on public.post_comments;
create policy "read visible comments" on public.post_comments for select using (not hidden or author = auth.uid() or public.has_perm('posts'));
drop policy if exists "write own comments" on public.post_comments;
create policy "write own comments" on public.post_comments for insert with check (author = auth.uid() and public.can_post()
  and exists(select 1 from posts p where p.id = post_id and not p.hidden));
drop policy if exists "delete own comments" on public.post_comments;
create policy "delete own comments" on public.post_comments for delete using (author = auth.uid());

drop policy if exists "own votes" on public.post_votes;
create policy "own votes" on public.post_votes for all using (user_id = auth.uid()) with check (user_id = auth.uid() and public.can_post());

-- daily limits keep it a legal help page, not a feed
create or replace function public.post_limits() returns trigger language plpgsql security definer set search_path = public
as $$ begin
  if tg_table_name = 'posts' and (select count(*) from posts where author = new.author and created_at > now() - interval '1 day') >= 5 then
    raise exception 'daily post limit';
  end if;
  if tg_table_name = 'post_comments' and (select count(*) from post_comments where author = new.author and created_at > now() - interval '1 day') >= 50 then
    raise exception 'daily comment limit';
  end if;
  return new;
end $$;
drop trigger if exists post_limits on public.posts;
create trigger post_limits before insert on public.posts for each row execute function public.post_limits();
drop trigger if exists post_limits on public.post_comments;
create trigger post_limits before insert on public.post_comments for each row execute function public.post_limits();

-- the feed with author, counts and my vote
create or replace function public.post_feed(p_kind text, p_field text, p_q text, p_before timestamptz)
returns table(id uuid, kind text, field text, title text, body text, created_at timestamptz, author uuid, author_name text,
  author_role text, likes bigint, dislikes bigint, comments bigint, my_vote int, hidden boolean)
language sql stable security definer set search_path = public
as $$ select p.id, p.kind, p.field, p.title, p.body, p.created_at, p.author, a.name, a.role,
    (select count(*) from post_votes v where v.post_id = p.id and v.value = 1),
    (select count(*) from post_votes v where v.post_id = p.id and v.value = -1),
    (select count(*) from post_comments c where c.post_id = p.id and not c.hidden),
    (select v.value from post_votes v where v.post_id = p.id and v.user_id = auth.uid()),
    p.hidden
  from posts p join profiles a on a.id = p.author
  where auth.uid() is not null and (not p.hidden or p.author = auth.uid() or public.has_perm('posts'))
    and (coalesce(p_kind, '') = '' or p.kind = p_kind) and (coalesce(p_field, '') = '' or p.field = p_field)
    and (coalesce(p_q, '') = '' or p.title ilike '%' || p_q || '%' or p.body ilike '%' || p_q || '%')
    and (p_before is null or p.created_at < p_before)
  order by p.created_at desc limit 30 $$;

create or replace function public.post_comments_of(p_post uuid) returns table(id uuid, body text, created_at timestamptz,
  author uuid, author_name text, author_role text, hidden boolean)
language sql stable security definer set search_path = public
as $$ select c.id, c.body, c.created_at, c.author, a.name, a.role, c.hidden
  from post_comments c join profiles a on a.id = c.author
  where auth.uid() is not null and c.post_id = p_post and (not c.hidden or c.author = auth.uid() or public.has_perm('posts'))
  order by c.created_at $$;

-- a shared link opens the post for anyone, even without an account (only visible posts, no comments' authors' numbers)
create or replace function public.public_post(p_id uuid) returns table(title text, body text, kind text, author_name text,
  created_at timestamptz, likes bigint, comments bigint)
language sql stable security definer set search_path = public
as $$ select p.title, p.body, p.kind, a.name, p.created_at,
    (select count(*) from post_votes v where v.post_id = p.id and v.value = 1),
    (select count(*) from post_comments c where c.post_id = p.id and not c.hidden)
  from posts p join profiles a on a.id = p.author where p.id = p_id and not p.hidden $$;

-- reports and hiding: the team permission "posts"
alter table public.message_reports add column if not exists kind text not null default 'message';
create or replace function public.report_content(p_kind text, p_id uuid, p_reason text) returns void
language plpgsql volatile security definer set search_path = public
as $$ declare u uuid; b text; begin
  if p_kind = 'post' then select author, title || E'\n' || body into u, b from posts where id = p_id;
  elsif p_kind = 'comment' then select author, body into u, b from post_comments where id = p_id;
  else raise exception 'wrong kind'; end if;
  if u is null then raise exception 'not found'; end if;
  insert into message_reports (user_id, message_id, body, reason, kind) values (u, p_id, left(b, 4000), left(coalesce(p_reason, ''), 500), p_kind);
end $$;

create or replace function public.hide_content(p_kind text, p_id uuid, p_hidden boolean) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.has_perm('posts') then raise exception 'not allowed'; end if;
  if p_kind = 'post' then update posts set hidden = p_hidden where id = p_id;
  else update post_comments set hidden = p_hidden where id = p_id; end if;
end $$;

-- reports list now says what kind of thing was reported; posts/comments reports go to "posts" members
drop function if exists public.open_message_reports();
create or replace function public.open_message_reports() returns table(id uuid, user_id uuid, name text, phone text,
  reporter text, body text, reason text, created_at timestamptz, kind text, message_id uuid)
language sql stable security definer set search_path = public
as $$ select r.id, r.user_id, u.name, u.phone, rp.name, r.body, r.reason, r.created_at, r.kind, r.message_id
  from message_reports r join profiles u on u.id = r.user_id join profiles rp on rp.id = r.reported_by
  where r.status = 'open' and (public.has_perm('bars') or (r.kind in ('post', 'comment') and public.has_perm('posts')))
  order by r.created_at $$;

create or replace function public.close_message_report(p_id uuid) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not (public.has_perm('bars') or public.has_perm('posts')) then raise exception 'not allowed'; end if;
  update message_reports set status = 'closed' where id = p_id;
end $$;

-- 5. New team permission "posts" ----------------------------------------------------------------------------
create or replace function public.clean_perms(p text[]) returns text[] language sql immutable
as $$ select coalesce(array_agg(distinct x order by x), '{}') from unnest(p) x
  where x in ('lawyers','public','search','report','bars','courts','broadcast','posts') $$;

create or replace function public.my_team() returns jsonb language sql stable security definer set search_path = public
as $$ select case
  when public.is_admin() then jsonb_build_object('owner', true, 'status', 'active',
    'perms', to_jsonb(array['lawyers','public','search','report','bars','courts','broadcast','posts']))
  else (select jsonb_build_object('owner', false, 'status', t.status, 'title', t.title, 'preset', t.preset,
          'perms', case when t.status = 'active' then to_jsonb(t.perms) else '[]'::jsonb end)
        from team_members t where t.user_id = auth.uid())
  end $$;

grant execute on function public.save_my_profile(text, text[], int, boolean, boolean, text), public.count_result(uuid, uuid, text),
  public.uncount_result(uuid), public.team_results(uuid), public.directory(text, text, uuid, text),
  public.post_feed(text, text, text, timestamptz), public.post_comments_of(uuid), public.report_content(text, uuid, text),
  public.hide_content(text, uuid, boolean), public.open_message_reports(), public.close_message_report(uuid) to authenticated;
grant execute on function public.public_post(uuid) to anon, authenticated;
