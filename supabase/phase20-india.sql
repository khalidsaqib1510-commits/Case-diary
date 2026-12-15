-- Phase 20: India and international phone / ID numbers. Run after phase19-country.sql. Safe to run more than once.

-- 1. ID numbers: Pakistan keeps the 13 digit CNIC; other countries 5 to 20 letters/digits (Aadhaar is 12 digits).
do $$ declare c text; begin
  for c in select conname from pg_constraint
    where conrelid = 'public.profiles'::regclass and contype = 'c' and pg_get_constraintdef(oid) ilike '%cnic%'
  loop execute format('alter table public.profiles drop constraint %I', c); end loop;
end $$;
alter table public.profiles add constraint profiles_cnic_format check (cnic ~ '^[0-9A-Z]{5,20}$');

-- 2. Phone numbers: Pakistan 03XXXXXXXXX as before, other countries 00 + country code + number (e.g. 00919876543210).
--    Server calls/SMS still go only to Pakistani numbers; elsewhere lawyers use the reminder list from their own phone.

-- 3. Bars of India (country IN). Name in Urdu = English name until translated.
insert into public.bars (name_en, name_ur, district, province, kind, approved, country)
select v.n, v.n, v.d, v.p, v.k, true, 'IN' from (values
  ('Supreme Court Bar Association (India)', 'New Delhi', 'Delhi', 'supreme'),
  ('Bar Council of India', 'New Delhi', 'Delhi', 'other'),
  ('Bar Council of Andhra Pradesh', '', 'Andhra Pradesh', 'other'),
  ('Bar Council of Assam, Nagaland, Mizoram, Arunachal Pradesh & Sikkim', '', 'Assam', 'other'),
  ('Bar Council of Bihar', '', 'Bihar', 'other'),
  ('Bar Council of Chhattisgarh', '', 'Chhattisgarh', 'other'),
  ('Bar Council of Delhi', '', 'Delhi', 'other'),
  ('Bar Council of Gujarat', '', 'Gujarat', 'other'),
  ('Bar Council of Himachal Pradesh', '', 'Himachal Pradesh', 'other'),
  ('Bar Council of Jammu & Kashmir and Ladakh', '', 'Jammu & Kashmir', 'other'),
  ('Bar Council of Jharkhand', '', 'Jharkhand', 'other'),
  ('Bar Council of Karnataka', '', 'Karnataka', 'other'),
  ('Bar Council of Kerala', '', 'Kerala', 'other'),
  ('Bar Council of Madhya Pradesh', '', 'Madhya Pradesh', 'other'),
  ('Bar Council of Maharashtra & Goa', '', 'Maharashtra', 'other'),
  ('Bar Council of Manipur', '', 'Manipur', 'other'),
  ('Bar Council of Meghalaya', '', 'Meghalaya', 'other'),
  ('Bar Council of Odisha', '', 'Odisha', 'other'),
  ('Bar Council of Punjab & Haryana', '', 'Chandigarh', 'other'),
  ('Bar Council of Rajasthan', '', 'Rajasthan', 'other'),
  ('Bar Council of Tamil Nadu & Puducherry', '', 'Tamil Nadu', 'other'),
  ('Bar Council of Telangana', '', 'Telangana', 'other'),
  ('Bar Council of Tripura', '', 'Tripura', 'other'),
  ('Bar Council of Uttar Pradesh', '', 'Uttar Pradesh', 'other'),
  ('Bar Council of Uttarakhand', '', 'Uttarakhand', 'other'),
  ('Bar Council of West Bengal', '', 'West Bengal', 'other'),
  ('Allahabad High Court Bar Association', '', 'Uttar Pradesh', 'high_court'),
  ('Andhra Pradesh High Court Bar Association', '', 'Andhra Pradesh', 'high_court'),
  ('Bombay High Court Bar Association', '', 'Maharashtra', 'high_court'),
  ('Calcutta High Court Bar Association', '', 'West Bengal', 'high_court'),
  ('Chhattisgarh High Court Bar Association', '', 'Chhattisgarh', 'high_court'),
  ('Delhi High Court Bar Association', '', 'Delhi', 'high_court'),
  ('Gauhati High Court Bar Association', '', 'Assam', 'high_court'),
  ('Gujarat High Court Bar Association', '', 'Gujarat', 'high_court'),
  ('Himachal Pradesh High Court Bar Association', '', 'Himachal Pradesh', 'high_court'),
  ('Jammu & Kashmir and Ladakh High Court Bar Association', '', 'Jammu & Kashmir', 'high_court'),
  ('Jharkhand High Court Bar Association', '', 'Jharkhand', 'high_court'),
  ('Karnataka High Court Bar Association', '', 'Karnataka', 'high_court'),
  ('Kerala High Court Bar Association', '', 'Kerala', 'high_court'),
  ('Madhya Pradesh High Court Bar Association', '', 'Madhya Pradesh', 'high_court'),
  ('Madras High Court Bar Association', '', 'Tamil Nadu', 'high_court'),
  ('Manipur High Court Bar Association', '', 'Manipur', 'high_court'),
  ('Meghalaya High Court Bar Association', '', 'Meghalaya', 'high_court'),
  ('Orissa High Court Bar Association', '', 'Odisha', 'high_court'),
  ('Patna High Court Bar Association', '', 'Bihar', 'high_court'),
  ('Punjab & Haryana High Court Bar Association', '', 'Chandigarh', 'high_court'),
  ('Rajasthan High Court Bar Association', '', 'Rajasthan', 'high_court'),
  ('Sikkim High Court Bar Association', '', 'Sikkim', 'high_court'),
  ('Telangana High Court Bar Association', '', 'Telangana', 'high_court'),
  ('Tripura High Court Bar Association', '', 'Tripura', 'high_court'),
  ('Uttarakhand High Court Bar Association', '', 'Uttarakhand', 'high_court'),
  ('Tis Hazari Courts Bar Association', 'Delhi', 'Delhi', 'district'),
  ('Saket Bar Association', 'Delhi', 'Delhi', 'district'),
  ('Karkardooma Bar Association', 'Delhi', 'Delhi', 'district'),
  ('Patiala House Courts Bar Association', 'Delhi', 'Delhi', 'district'),
  ('Rohini Courts Bar Association', 'Delhi', 'Delhi', 'district'),
  ('Dwarka Courts Bar Association', 'Delhi', 'Delhi', 'district'),
  ('Bombay Bar Association', 'Mumbai', 'Maharashtra', 'district'),
  ('Pune District Bar Association', 'Pune', 'Maharashtra', 'district'),
  ('Lucknow Bar Association', 'Lucknow', 'Uttar Pradesh', 'district'),
  ('Bangalore Advocates Association', 'Bengaluru', 'Karnataka', 'district'),
  ('Hyderabad Bar Association', 'Hyderabad', 'Telangana', 'district'),
  ('Ahmedabad Bar Association', 'Ahmedabad', 'Gujarat', 'district'),
  ('Jaipur Bar Association', 'Jaipur', 'Rajasthan', 'district'),
  ('Chennai Bar Association', 'Chennai', 'Tamil Nadu', 'district'),
  ('Kolkata Bar Association', 'Kolkata', 'West Bengal', 'district'),
  ('Patna Civil Court Bar Association', 'Patna', 'Bihar', 'district')
) as v(n, d, p, k)
on conflict (name_en) do nothing;

notify pgrst, 'reload schema';
