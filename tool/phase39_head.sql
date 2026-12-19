-- Phase 39: Punjab tehsils notified since the first court list, and the nature of a case on Add case.
-- Run after phase38-ai-accounts.sql. Safe to run again.
--
-- New tehsils: Lahore (Allama Iqbal Town, Nishtar, Saddar, Wagah, Ravi), Talagang (Multan Khurd), Vehari (Jallah Jeem),
-- each with its civil and family courts. Courts already on the app are left as they are.
-- The app now also shows the tehsils of the newer districts (Taunsa, Jampur, Kot Addu, Murree, Talagang, Wazirabad)
-- under their old district, so a person who picks Dera Ghazi Khan still finds Taunsa.

-- the shape of a case a public user follows, e.g. specific performance suit, execution (family court)
alter table public.follows add column if not exists case_nature text not null default '';
