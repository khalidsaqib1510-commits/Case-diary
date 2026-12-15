-- Phase 15b: lawyers' open web pages are on by default (Irfan, Dec 15 2026). Run once, after phase15-profile.sql.
-- Every lawyer can still turn their page off in "My public profile".
alter table public.profiles alter column web_listed set default true;
update public.profiles set web_listed = true where role = 'lawyer' and not web_listed;
