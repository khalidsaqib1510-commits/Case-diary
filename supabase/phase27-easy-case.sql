-- Phase 27: the public can add a case without knowing everything: case type and province are kept with it.
-- Run after phase26-owner-personal.sql. Safe to run more than once.
alter table public.follows add column if not exists case_kind text not null default '';
alter table public.follows add column if not exists province text not null default '';
notify pgrst, 'reload schema';
