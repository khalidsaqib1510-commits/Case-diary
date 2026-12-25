-- Phase 46: a lawyer's own named classes for cases (Irfan, Dec 25 2026). Run after phase45. Safe to run again.
--
-- A class is only a name on a case (a label). A case can have several. Making a class copies nothing, and
-- deleting a class only takes the name off the cases: the cases themselves always stay.

alter table public.cases add column if not exists labels text[] not null default '{}';
do $$ begin
  alter table public.cases add constraint cases_labels_size check (cardinality(labels) <= 20);
exception when duplicate_object then null; end $$;
create index if not exists cases_labels_idx on public.cases using gin (labels);
