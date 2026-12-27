-- Phase 55: Malaysia, Singapore and Gulf bars and law societies. Run after phase21-south-asia.sql. Safe to run more than once.
insert into public.bars (name_en, name_ur, district, province, kind, approved, country)
select v.n, v.n, v.d, v.p, v.k, true, v.c from (values
  ('Malaysian Bar (Bar Council Malaysia)', 'Kuala Lumpur', 'Kuala Lumpur', 'other', 'MY'),
  ('Kuala Lumpur Bar', 'Kuala Lumpur', 'Kuala Lumpur', 'district', 'MY'),
  ('Selangor Bar', 'Shah Alam', 'Selangor', 'district', 'MY'),
  ('Penang Bar', 'George Town', 'Penang', 'district', 'MY'),
  ('Johor Bar', 'Johor Bahru', 'Johor', 'district', 'MY'),
  ('Perak Bar', 'Ipoh', 'Perak', 'district', 'MY'),
  ('Kedah Bar', 'Alor Setar', 'Kedah', 'district', 'MY'),
  ('Negeri Sembilan Bar', 'Seremban', 'Negeri Sembilan', 'district', 'MY'),
  ('Melaka Bar', 'Melaka', 'Melaka', 'district', 'MY'),
  ('Pahang Bar', 'Kuantan', 'Pahang', 'district', 'MY'),
  ('Kelantan Bar', 'Kota Bharu', 'Kelantan', 'district', 'MY'),
  ('Terengganu Bar', 'Kuala Terengganu', 'Terengganu', 'district', 'MY'),
  ('Perlis Bar', 'Kangar', 'Perlis', 'district', 'MY'),
  ('Sabah Law Society', 'Kota Kinabalu', 'Sabah', 'other', 'MY'),
  ('Advocates Association of Sarawak', 'Kuching', 'Sarawak', 'other', 'MY'),
  ('Law Society of Singapore', 'Singapore', 'Central', 'other', 'SG'),
  ('Singapore Academy of Law', 'Singapore', 'Central', 'other', 'SG'),
  ('Emirates Lawyers and Legal Advisers Association', 'Dubai', 'Dubai', 'other', 'AE'),
  ('Saudi Bar Association', 'Riyadh', 'Riyadh', 'other', 'SA'),
  ('Qatar Lawyers Association', 'Doha', 'Doha', 'other', 'QA'),
  ('Kuwait Bar Association', 'Kuwait City', 'Capital', 'other', 'KW'),
  ('Bahrain Bar Society', 'Manama', 'Capital', 'other', 'BH'),
  ('Oman Lawyers Association', 'Muscat', 'Muscat', 'other', 'OM')
) as v(n, d, p, k, c)
on conflict (name_en) do nothing;

notify pgrst, 'reload schema';
