-- Phase 17: AI Team Service accounts (demo / training characters) for training and showing the app. Run after phase16-office-status.sql. Safe to run again.
--
-- The owner makes them from the app (Team page > Demo accounts): a demo lawyer, a second demo lawyer, a demo
-- public account, a demo judge and a demo bar president, all with made-up names ending in "(تربیتی)" and phone
-- numbers starting 0399 (not a real network). seed_demo() then fills them with example cases, hearings, a
-- court cause list, posts, a question, comments and statuses. Pressing it again resets the demo data.
-- Rules (Irfan, Dec 15 2026): these accounts show an "AI Team Service" badge, never appear on Google pages, get no
-- reminder calls or SMS, and nobody can contact them: no connect requests, case sending, case sharing or
-- messages between a real and a demo account. Announcements come only from the team's official notice board.

-- 1. Marking ----------------------------------------------------------------------------------------------
alter table public.profiles add column if not exists is_demo boolean not null default false;

create table if not exists public.demo_accounts (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  label text not null unique check (label in ('lawyer', 'lawyer2', 'client', 'judge', 'president')),
  phone text not null,
  pin text not null,
  created_at timestamptz not null default now()
);
alter table public.demo_accounts enable row level security;
revoke all on public.demo_accounts from anon, authenticated;

create or replace function public.is_demo_user(p uuid) returns boolean language sql stable security definer set search_path = public
as $$ select coalesce((select is_demo from profiles where id = p), false) $$;

-- the owner registers an account they just made as a demo account
create or replace function public.register_demo(p_user uuid, p_label text, p_phone text, p_pin text) returns void
language plpgsql volatile security definer set search_path = public
as $$ begin
  if not public.is_admin() then raise exception 'owner only'; end if;
  if not exists(select 1 from profiles where id = p_user and phone like '0399%') then raise exception 'not a demo number'; end if;
  perform set_config('app.guard_off', 'on', true);
  update profiles set is_demo = true, approved = true, reminders_on = false, web_listed = false where id = p_user;
  perform set_config('app.guard_off', 'off', true);
  insert into demo_accounts (user_id, label, phone, pin) values (p_user, p_label, p_phone, p_pin)
  on conflict (label) do update set user_id = excluded.user_id, phone = excluded.phone, pin = excluded.pin;
end $$;

create or replace function public.demo_list() returns table(user_id uuid, label text, name text, phone text, pin text, role text)
language sql stable security definer set search_path = public
as $$ select d.user_id, d.label, p.name, d.phone, d.pin, p.role from demo_accounts d join profiles p on p.id = d.user_id
  where public.is_admin() order by d.created_at $$;

-- 2. Nobody contacts a demo account ----------------------------------------------------------------------
create or replace function public.no_demo_contact() returns trigger language plpgsql security definer set search_path = public
as $$ declare a uuid; b uuid; begin
  if tg_table_name = 'lawyer_requests' then a := new.client_id; b := new.lawyer_id;
  elsif tg_table_name = 'lawyer_links' then a := new.from_id; b := new.to_id;
  elsif tg_table_name = 'case_shares' then a := new.lawyer_id; select lawyer_id into b from cases where id = new.case_id;
  elsif tg_table_name = 'follows' then a := new.client_id; b := new.sent_to;
  end if;
  if a is not null and b is not null and public.is_demo_user(a) <> public.is_demo_user(b) then
    raise exception 'demo account: no contact';
  end if;
  return new;
end $$;

drop trigger if exists no_demo_contact on public.lawyer_requests;
create trigger no_demo_contact before insert or update on public.lawyer_requests for each row execute function public.no_demo_contact();
drop trigger if exists no_demo_contact on public.lawyer_links;
create trigger no_demo_contact before insert or update on public.lawyer_links for each row execute function public.no_demo_contact();
drop trigger if exists no_demo_contact on public.case_shares;
create trigger no_demo_contact before insert or update on public.case_shares for each row execute function public.no_demo_contact();
drop trigger if exists no_demo_contact on public.follows;
create trigger no_demo_contact before insert or update of sent_to on public.follows for each row execute function public.no_demo_contact();

-- 3. Directory shows the badge; Google pages never show demo lawyers ------------------------------------------
drop function if exists public.directory(text, text, uuid, text, text);
create or replace function public.directory(p_q text, p_field text, p_bar uuid, p_city text, p_court text default '')
returns table(id uuid, name text, bar text, city text, bio text, fields text[], since int, phone text, won bigint, lost bigint,
  code text, photo text, pinned text, courts text[], office_address text, office_photos text[], is_demo boolean)
language sql stable security definer set search_path = public
as $$ select p.id, p.name, coalesce(nullif(b.name_ur, ''), p.bar_council, ''), p.city, p.bio, p.fields, p.practice_since,
    case when p.show_phone and not p.is_demo then p.phone else '' end,
    (select count(*) from lawyer_results r where r.lawyer_id = p.id and r.result = 'won'),
    (select count(*) from lawyer_results r where r.lawyer_id = p.id and r.result = 'lost'),
    case when p.is_demo and not public.is_demo_user(auth.uid()) then '' else p.share_code end,
    p.photo_path, p.pinned, p.courts, p.office_address, p.office_photos, p.is_demo
  from profiles p left join bars b on b.id = p.bar_id
  where auth.uid() is not null and p.role = 'lawyer' and p.status = 'active' and p.listed
    and (coalesce(p_q, '') = '' or p.name ilike '%' || p_q || '%' or p.bio ilike '%' || p_q || '%'
      or p.office_address ilike '%' || p_q || '%'
      or (length(regexp_replace(p_q, '\D', '', 'g')) >= 10 and p.phone = regexp_replace(p_q, '\D', '', 'g')))
    and (coalesce(p_field, '') = '' or p_field = any(p.fields))
    and (p_bar is null or p.bar_id = p_bar)
    and (coalesce(p_city, '') = '' or p.city ilike '%' || p_city || '%' or coalesce(b.district, '') ilike '%' || p_city || '%')
    and (coalesce(p_court, '') = '' or exists(select 1 from unnest(p.courts) c where c ilike '%' || p_court || '%'))
  order by p.is_demo, (select count(*) from lawyer_results r where r.lawyer_id = p.id) desc, (p.photo_path <> '') desc, (p.bio <> '') desc, p.name
  limit 100 $$;
grant execute on function public.directory(text, text, uuid, text, text) to authenticated;

create or replace function public.public_lawyers() returns table(id uuid, code text, name text, bar text, city text,
  fields text[], since int, bio text, pinned text, courts text[], photo text, phone text, won bigint, lost bigint,
  office_address text, office_photos text[])
language sql stable security definer set search_path = public
as $$ select p.id, p.share_code, p.name, coalesce(nullif(b.name_ur, ''), p.bar_council, ''), p.city, p.fields, p.practice_since,
    p.bio, p.pinned, p.courts, p.photo_path, case when p.show_phone then p.phone else '' end,
    (select count(*) from lawyer_results r where r.lawyer_id = p.id and r.result = 'won'),
    (select count(*) from lawyer_results r where r.lawyer_id = p.id and r.result = 'lost'),
    p.office_address, p.office_photos
  from profiles p left join bars b on b.id = p.bar_id
  where p.role = 'lawyer' and p.status = 'active' and p.listed and p.web_listed and not p.is_demo
  order by p.city, p.name limit 5000 $$;

-- 4. Example data -------------------------------------------------------------------------------------------
create or replace function public.seed_demo() returns text
language plpgsql volatile security definer set search_path = public
as $$
declare
  l uuid; l2 uuid; cl uuid; j uuid; pr uuid; bar uuid; crt uuid; c1 uuid; c2 uuid; c3 uuid; p1 uuid; q1 uuid;
  cl_cnic text; cl_phone text; d date := (now() at time zone 'Asia/Karachi')::date;
begin
  if not public.is_admin() then raise exception 'owner only'; end if;
  select user_id into l from demo_accounts where label = 'lawyer';
  select user_id into l2 from demo_accounts where label = 'lawyer2';
  select user_id into cl from demo_accounts where label = 'client';
  select user_id into j from demo_accounts where label = 'judge';
  select user_id into pr from demo_accounts where label = 'president';
  if l is null or cl is null then raise exception 'make the demo accounts first'; end if;
  select cnic, phone into cl_cnic, cl_phone from profiles where id = cl;

  -- a demo bar and a demo court, so no real bar or court is touched
  insert into bars (name_en, name_ur, province, district, kind, approved)
  values ('Demo Bar Association', 'تربیتی بار ایسوسی ایشن (AI Team Service)', 'Punjab', 'تربیتی', 'district', true)
  on conflict (name_en) do update set name_ur = excluded.name_ur returning id into bar;
  select id into crt from courts where name = 'تربیتی عدالت، سول جج (AI Team Service)' and district = 'تربیتی';
  if crt is null then
    insert into courts (name, district, province, bar_id) values ('تربیتی عدالت، سول جج (AI Team Service)', 'تربیتی', 'Punjab', bar) returning id into crt;
  end if;

  -- names of the AI Team Service characters
  perform set_config('app.guard_off', 'on', true);
  update profiles p set name = case d.label
      when 'lawyer' then 'اے آئی وکیل رہبر'
      when 'lawyer2' then 'اے آئی وکیلہ (فوجداری)'
      when 'client' then 'اے آئی عوامی رہبر'
      when 'judge' then 'اے آئی جج'
      when 'president' then 'اے آئی بار صدر' end
    from demo_accounts d where d.user_id = p.id;
  perform set_config('app.guard_off', 'off', true);
  -- the first version used other names for the court
  delete from courts where district = 'نمو' || 'نہ';

  -- clear old demo data
  delete from cases where lawyer_id in (l, l2);
  delete from follows where client_id = cl;
  delete from posts where author in (select user_id from demo_accounts);
  delete from statuses where author in (select user_id from demo_accounts);
  delete from court_entries where court_id = crt;
  delete from lawyer_requests where client_id = cl;
  delete from lawyer_links where from_id in (l, l2) or to_id in (l, l2);

  perform set_config('app.guard_off', 'on', true);
  update profiles set bar_id = bar, bar_council = 'Demo Bar Association', city = 'تربیتی شہر',
    bio = 'AI Team Service کا تربیتی وکیل رہبر۔ دیوانی اور عائلی مقدمات میں 15 سال کا تجربہ۔ وراثت، جائیداد، خلع اور نان نفقہ کے مقدمات۔',
    fields = array['civil', 'family', 'property'], practice_since = 2010,
    pinned = 'AI Team Service: یہاں کا مواد تعلیم اور تربیت کے لیے ہے، کسی خاص مقدمے کے لیے قانونی مشورہ نہیں۔',
    courts = array['تربیتی عدالت، سول جج', 'تربیتی عدالت، فیملی جج'],
    office_address = 'چیمبر نمبر 7، تربیتی کچہری روڈ', listed = true, web_listed = false, reminders_on = false
  where id = l;
  update profiles set bar_id = bar, bar_council = 'Demo Bar Association', city = 'تربیتی شہر',
    bio = 'AI Team Service کا تربیتی وکیل رہبر۔ فوجداری مقدمات، ضمانت اور اپیل۔', fields = array['criminal'], practice_since = 2015,
    pinned = 'AI Team Service: فوجداری مقدمات کی تربیت۔ کسی خاص مقدمے کے لیے قانونی مشورہ نہیں۔', courts = array['تربیتی عدالت، سیشن جج'],
    listed = true, web_listed = false, reminders_on = false
  where id = l2;
  update profiles set city = 'تربیتی شہر', address = 'گلی 3، تربیتی ٹاؤن', show_address = true where id = cl;
  if pr is not null then update profiles set bar_id = bar, bar_council = 'Demo Bar Association', listed = false, reminders_on = false where id = pr; end if;
  perform set_config('app.guard_off', 'off', true);

  -- cases of the demo lawyer, one shared with the demo public account
  insert into cases (lawyer_id, title, case_no, case_year, case_category, court_type, district, court_name, party_a, party_b,
    client_name, client_phone, client_cnic, next_date, stage, notes, history, allowed_cnics, remind_client)
  values (l, 'وراثت کا دعویٰ (تربیتی)', '1234', '2025', 'دعویٰ', 'dist', 'تربیتی', 'تربیتی عدالت، سول جج', 'احمد علی (تربیتی)', 'محمد اسلم (تربیتی)',
    (select name from profiles where id = cl), cl_phone, cl_cnic, to_char(d + 2, 'YYYY-MM-DD'), 'شہادت', 'دو گواہ پیش ہونے ہیں',
    jsonb_build_array(
      jsonb_build_object('date', to_char(d - 30, 'YYYY-MM-DD'), 'proc', 'جواب دعویٰ داخل ہوا', 'stage', 'جواب دعویٰ', 'next', to_char(d - 10, 'YYYY-MM-DD'), 'judge', 'تربیتی سول جج'),
      jsonb_build_object('date', to_char(d - 10, 'YYYY-MM-DD'), 'proc', 'تنقیحات وضع ہوئیں', 'stage', 'تنقیحات', 'next', to_char(d + 2, 'YYYY-MM-DD'), 'judge', 'تربیتی سول جج')),
    array[cl_cnic], false) returning id into c1;
  insert into cases (lawyer_id, title, case_no, case_year, case_category, court_type, district, court_name, party_a, party_b,
    client_name, next_date, stage, history, remind_client)
  values (l, 'نان نفقہ (تربیتی)', '88', '2026', 'فیملی', 'dist', 'تربیتی', 'تربیتی عدالت، فیملی جج', 'سائرہ بی بی (تربیتی)', 'کامران (تربیتی)',
    'سائرہ بی بی (تربیتی)', to_char(d + 1, 'YYYY-MM-DD'), 'مصالحت', '[]'::jsonb, false) returning id into c2;
  if l2 is not null then
    insert into cases (lawyer_id, title, case_no, case_year, case_category, court_type, district, court_name, party_a, party_b,
      client_name, fir_no, fir_year, police_station, next_date, stage, history, remind_client)
    values (l2, 'ضمانت بعد از گرفتاری (تربیتی)', '412', '2026', 'ضمانت', 'dist', 'تربیتی', 'تربیتی عدالت، سیشن جج', 'سرکار', 'ندیم (تربیتی)',
      'ندیم (تربیتی)', '219', '2026', 'تربیتی تھانہ', to_char(d + 5, 'YYYY-MM-DD'), 'بحث', '[]'::jsonb, false) returning id into c3;
  end if;

  -- the public account follows the shared case and keeps one of its own
  insert into follows (client_id, court_type, case_no, case_year) values (cl, 'dist', '1234', '2025') on conflict do nothing;
  insert into follows (client_id, court_type, case_no, case_year, title, court_name, district, lawyer_name, next_date, stage)
  values (cl, 'dist', '77', '2026', 'کرایہ داری کا مقدمہ (تربیتی)', 'تربیتی عدالت، رینٹ کنٹرولر', 'تربیتی', 'وکیل کا نام (تربیتی)',
    to_char(d + 7, 'YYYY-MM-DD'), 'جواب') on conflict do nothing;
  insert into lawyer_requests (client_id, lawyer_id, status, decided_at) values (cl, l, 'accepted', now()) on conflict do nothing;
  if l2 is not null then insert into lawyer_links (from_id, to_id, status) values (l, l2, 'accepted'); end if;

  -- court: judge, cause list
  if j is not null then
    insert into court_members (court_id, user_id, post, title, status, verified)
    select crt, j, 'judge', 'سول جج (تربیتی)', 'approved', true
    where not exists(select 1 from court_members where court_id = crt and user_id = j and status in ('pending', 'approved'));
    insert into court_entries (court_id, day, case_no, title, parties, stage, created_by) values
      (crt, d + 2, '1234/2025', 'وراثت کا دعویٰ (تربیتی)', 'احمد علی بنام محمد اسلم', 'شہادت', j),
      (crt, d + 2, '561/2024', 'حکم امتناعی (تربیتی)', 'زاہد بنام بلدیہ', 'بحث', j),
      (crt, d + 3, '90/2026', 'تقسیم جائیداد (تربیتی)', 'فاطمہ بنام ناصر', 'جواب دعویٰ', j);
  end if;

  -- bar president
  if pr is not null then
    update bar_roles set status = 'removed' where bar_id = bar and role = 'president' and status = 'approved' and user_id <> pr;
    insert into bar_roles (bar_id, user_id, role, title, status, decided_at)
    select bar, pr, 'president', 'صدر (تربیتی)', 'approved', now()
    where not exists(select 1 from bar_roles where bar_id = bar and user_id = pr and status in ('pending', 'approved'));
  end if;

  -- posts, a question, comments, statuses
  insert into posts (author, kind, field, title, body) values (l, 'article', 'family',
    'خلع کا طریقہ کار', 'خلع کے لیے فیملی کورٹ میں دعویٰ دائر کیا جاتا ہے۔ پہلی پیشی پر مصالحت کی کوشش ہوتی ہے، ناکامی پر عدالت فیصلہ کرتی ہے۔ اپنے مقدمے کے لیے کسی مستند وکیل سے مشورہ کریں۔')
    returning id into p1;
  insert into posts (author, kind, field, title, body) values (cl, 'question', 'property',
    'وراثتی جائیداد کا انتقال کیسے ہوتا ہے؟', 'والد کی وفات کے بعد زمین کا انتقال بہن بھائیوں کے نام کیسے ہوگا؟')
    returning id into q1;
  insert into post_comments (post_id, author, body) values
    (p1, cl, 'بہت مفید معلومات، شکریہ'),
    (q1, l, 'پہلے وراثتی سرٹیفکیٹ بنوائیں، پھر پٹوار خانے میں انتقال درج کروائیں۔');
  insert into post_votes (post_id, user_id, value) select p1, cl, 1 on conflict do nothing;
  insert into statuses (author, body) values (l, 'آج دوپہر 2 بجے تک کچہری میں ہوں');
  insert into statuses (author, body) values (cl, 'کل میری پیشی ہے');
  return 'ok';
end $$;

grant execute on function public.register_demo(uuid, text, text, text), public.demo_list(), public.seed_demo(),
  public.is_demo_user(uuid) to authenticated;
