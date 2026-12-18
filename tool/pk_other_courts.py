"""Writes supabase/phase29-pakistan-courts.sql: Sindh, Khyber Pakhtunkhwa, Balochistan and Islamabad courts.

Districts and tehsils/talukas follow Wikipedia's list of tehsils of Pakistan (2026). Every district gets its
district-level courts at its headquarters. Civil Judge / Judicial Magistrate and family courts are added per
tehsil only where tehsil courts are usual (Sindh talukas outside Karachi, KP's settled districts); merged tribal
districts, Karachi towns and Balochistan get district-level courts only. The team adds or hides the rest.
"""
import pathlib
from punjab_courts import TEHSIL_KINDS, q

# province | district | headquarters tehsil | tehsils | tehsil courts? (y/n)
D = """Sindh|Badin|Badin|Badin, Matli, Shaheed Fazil Rahu, Talhar, Tando Bago|y
Sindh|Sujawal|Sujawal|Sujawal, Jati, Kharo Chan, Mirpur Bathoro, Shah Bandar|y
Sindh|Thatta|Thatta|Thatta, Ghorabari, Keti Bunder, Mirpur Sakro|y
Sindh|Dadu|Dadu|Dadu, Johi, Khairpur Nathan Shah, Mehar|y
Sindh|Hyderabad|Hyderabad City|Hyderabad City, Hyderabad Rural, Latifabad, Qasimabad|y
Sindh|Jamshoro|Kotri|Kotri, Sehwan, Manjhand, Thana Bulla Khan|y
Sindh|Matiari|Matiari|Matiari, Hala, Saeedabad|y
Sindh|Tando Allahyar|Tando Allahyar|Tando Allahyar, Chamber, Jhando Mari|y
Sindh|Tando Muhammad Khan|Tando Muhammad Khan|Tando Muhammad Khan, Bulri Shah Karim, Tando Ghulam Hyder|y
Sindh|Karachi Central|Karachi Central|Karachi Central|n
Sindh|Karachi East|Karachi East|Karachi East|n
Sindh|Karachi South|Karachi South|Karachi South|n
Sindh|Karachi West|Karachi West|Karachi West|n
Sindh|Korangi|Korangi|Korangi|n
Sindh|Malir|Malir|Malir|n
Sindh|Keamari|Keamari|Keamari|n
Sindh|Jacobabad|Jacobabad|Jacobabad, Garhi Khairo, Thul|y
Sindh|Kashmore|Kandhkot|Kandhkot, Kashmore, Tangwani|y
Sindh|Larkana|Larkana|Larkana, Bakrani, Dokri, Ratodero|y
Sindh|Qambar Shahdadkot|Qambar|Qambar, Shahdadkot, Mirokhan, Nasirabad, Qubo Saeed Khan, Sijawal Junejo, Warah|y
Sindh|Shikarpur|Shikarpur|Shikarpur, Garhi Yasin, Khanpur, Lakhi|y
Sindh|Ghotki|Ghotki|Ghotki, Daharki, Khan Garh, Mirpur Mathelo, Ubauro|y
Sindh|Khairpur|Khairpur|Khairpur, Faiz Ganj, Gambat, Kingri, Kot Diji, Nara, Sobho Dero, Thari Mirwah|y
Sindh|Sukkur|Sukkur|Sukkur, New Sukkur, Pano Akil, Rohri, Salehpat|y
Sindh|Naushahro Feroze|Naushahro Feroze|Naushahro Feroze, Bhiria, Kandiaro, Mehrabpur, Moro|y
Sindh|Shaheed Benazirabad|Nawabshah|Nawabshah, Kazi Ahmed, Daur, Sakrand|y
Sindh|Sanghar|Sanghar|Sanghar, Jam Nawaz Ali, Khipro, Shahdadpur, Sinjhoro, Tando Adam Khan|y
Sindh|Mirpur Khas|Mirpur Khas|Mirpur Khas, Digri, Hussain Bux Mari, Jhuddo, Kot Ghulam Muhammad, Shujabad (Mirpur Khas), Sindhri|y
Sindh|Tharparkar|Mithi|Mithi, Chachro, Dahli, Diplo, Kaloi, Islamkot, Nagarparkar|y
Sindh|Umerkot|Umerkot|Umerkot, Kunri, Pithoro, Samaro|y
Khyber Pakhtunkhwa|Bannu|Bannu|Bannu, Baka Khel, Domel, Kakki, Miryan, Wazir|y
Khyber Pakhtunkhwa|Lakki Marwat|Lakki Marwat|Lakki Marwat, Bettani, Ghazni Khel, Sari Naurang|y
Khyber Pakhtunkhwa|North Waziristan|Miran Shah|Miran Shah, Mir Ali, Razmak, Datta Khel, Spinwam|n
Khyber Pakhtunkhwa|Dera Ismail Khan|Dera Ismail Khan|Dera Ismail Khan, Daraban, Drazanda, Kulachi, Paharpur, Paniala, Paroa|y
Khyber Pakhtunkhwa|Lower South Waziristan|Wana|Wana, Birmil, Shakai, Toi Khulla|n
Khyber Pakhtunkhwa|Upper South Waziristan|Upper South Waziristan|Upper South Waziristan|n
Khyber Pakhtunkhwa|Tank|Tank|Tank, Jandola|y
Khyber Pakhtunkhwa|Abbottabad|Abbottabad|Abbottabad, Havelian, Lora, Lower Tanawal|y
Khyber Pakhtunkhwa|Allai|Allai|Allai|n
Khyber Pakhtunkhwa|Batagram|Batagram|Batagram|n
Khyber Pakhtunkhwa|Haripur|Haripur|Haripur, Ghazi, Khanpur (Haripur)|y
Khyber Pakhtunkhwa|Kolai-Palas|Palas|Palas, Kolai|n
Khyber Pakhtunkhwa|Lower Kohistan|Pattan|Pattan, Bankad|n
Khyber Pakhtunkhwa|Mansehra|Mansehra|Mansehra, Baffa Pakhal, Balakot, Darband, Oghi, Tanawal|y
Khyber Pakhtunkhwa|Torghar|Judba|Judba, Daur Maira, Khander Hassanzai|n
Khyber Pakhtunkhwa|Upper Kohistan|Dassu|Dassu, Harban Basha, Kandia, Seo|n
Khyber Pakhtunkhwa|Hangu|Hangu|Hangu, Doaba, Tall|y
Khyber Pakhtunkhwa|Karak|Karak|Karak, Banda Daud Shah, Takht-e-Nasrati|y
Khyber Pakhtunkhwa|Kohat|Kohat|Kohat, Dara Adam Khel, Gumbat, Lachi|y
Khyber Pakhtunkhwa|Kurram|Parachinar|Parachinar, Lower Kurram, Central Kurram|n
Khyber Pakhtunkhwa|Orakzai|Orakzai|Orakzai|n
Khyber Pakhtunkhwa|Bajaur|Khar|Khar, Mamund, Nawagai, Salarzai, Utman Khel (Bajaur), Barang, Bar Chamarkand|n
Khyber Pakhtunkhwa|Buner|Daggar|Daggar, Chagharzai, Gadezai, Gagra, Khudu Khel, Mandanr|y
Khyber Pakhtunkhwa|Lower Chitral|Chitral|Chitral, Drosh|y
Khyber Pakhtunkhwa|Lower Dir|Timergara|Timergara, Adenzai, Balambat, Khal, Lal Qilla, Munda, Samar Bagh|y
Khyber Pakhtunkhwa|Malakand|Batkhela|Batkhela, Dargai, Thana Baizai|y
Khyber Pakhtunkhwa|Shangla|Alpuri|Alpuri, Bisham, Chakesar, Martung, Puran|y
Khyber Pakhtunkhwa|Swat|Mingora|Mingora, Barikot, Charbagh, Kabal|y
Khyber Pakhtunkhwa|Upper Swat|Matta|Matta, Behrain, Khwaza Khela|y
Khyber Pakhtunkhwa|Upper Chitral|Booni|Booni, Mastuj, Mulkoh, Torkoh|y
Khyber Pakhtunkhwa|Upper Dir|Dir|Dir, Barawal, Kalkot, Sharingal|y
Khyber Pakhtunkhwa|Central Dir|Wari|Wari, Lar Jam, Sahib Abad|n
Khyber Pakhtunkhwa|Mardan|Mardan|Mardan, Garhi Kapura, Katlang, Rustam, Takht Bhai|y
Khyber Pakhtunkhwa|Swabi|Swabi|Swabi, Lahor, Razar, Topi|y
Khyber Pakhtunkhwa|Charsadda|Charsadda|Charsadda, Shabqadar, Tangi|y
Khyber Pakhtunkhwa|Khyber|Khyber|Khyber, Jamrud, Landi Kotal, Bara|n
Khyber Pakhtunkhwa|Mohmand|Mohmand|Mohmand|n
Khyber Pakhtunkhwa|Nowshera|Nowshera|Nowshera, Jehangira, Pabbi|y
Khyber Pakhtunkhwa|Peshawar|Peshawar City|Peshawar City, Badhber, Chamkani, Hassan Khel, Mathra, Peshtakhara, Shah Alam|n
Balochistan|Awaran|Awaran|Awaran|n
Balochistan|Hub|Hub|Hub, Gadani, Sonmiani, Dureji|n
Balochistan|Kalat|Kalat|Kalat|n
Balochistan|Khuzdar|Khuzdar|Khuzdar, Wadh, Nal, Zehri|n
Balochistan|Lasbela|Uthal|Uthal, Bela|n
Balochistan|Mastung|Mastung|Mastung|n
Balochistan|Surab|Surab|Surab|n
Balochistan|Chagai|Dalbandin|Dalbandin, Nok Kundi, Taftan|n
Balochistan|Kharan|Kharan|Kharan|n
Balochistan|Nushki|Nushki|Nushki|n
Balochistan|Washuk|Washuk|Washuk, Besima, Mashkel|n
Balochistan|Barkhan|Barkhan|Barkhan|n
Balochistan|Duki|Duki|Duki|n
Balochistan|Loralai|Loralai|Loralai|n
Balochistan|Musakhel|Musakhel|Musakhel|n
Balochistan|Chaman|Chaman|Chaman|n
Balochistan|Harnai|Harnai|Harnai|n
Balochistan|Kohlu|Kohlu|Kohlu|n
Balochistan|Sibi|Sibi|Sibi|n
Balochistan|Ziarat|Ziarat|Ziarat|n
Balochistan|Dera Bugti|Dera Bugti|Dera Bugti, Sui|n
Balochistan|Gwadar|Gwadar|Gwadar, Jiwani, Ormara, Pasni|n
Balochistan|Kech|Turbat|Turbat, Tump, Mand|n
Balochistan|Panjgur|Panjgur|Panjgur|n
Balochistan|Jafarabad|Dera Allah Yar|Dera Allah Yar|n
Balochistan|Jhal Magsi|Gandawah|Gandawah, Jhal Magsi|n
Balochistan|Sohbatpur|Sohbatpur|Sohbatpur|n
Balochistan|Nasirabad|Dera Murad Jamali|Dera Murad Jamali|n
Balochistan|Usta Muhammad|Usta Muhammad|Usta Muhammad|n
Balochistan|Kachhi|Dhadar|Dhadar, Bhag|n
Balochistan|Pishin|Pishin|Pishin|n
Balochistan|Quetta|Quetta|Quetta|n
Balochistan|Qilla Abdullah|Qilla Abdullah|Qilla Abdullah|n
Balochistan|Qila Saifullah|Qila Saifullah|Qila Saifullah|n
Balochistan|Zhob|Zhob|Zhob|n
Balochistan|Sherani|Sherani|Sherani|n"""

SPECIAL_AT = {  # district -> special courts there
    'Karachi South': ['atc', 'banking', 'anticorruption', 'consumer'], 'Hyderabad': ['atc', 'banking', 'anticorruption', 'consumer'],
    'Sukkur': ['atc', 'banking', 'anticorruption', 'consumer'], 'Larkana': ['atc', 'anticorruption', 'consumer'],
    'Mirpur Khas': ['atc', 'anticorruption'], 'Shaheed Benazirabad': ['atc', 'anticorruption'],
    'Peshawar': ['atc', 'banking', 'anticorruption', 'consumer'], 'Mardan': ['atc', 'consumer'], 'Abbottabad': ['atc', 'banking', 'consumer'],
    'Kohat': ['atc', 'consumer'], 'Bannu': ['atc', 'consumer'], 'Dera Ismail Khan': ['atc', 'banking', 'consumer'], 'Swat': ['atc', 'consumer'],
    'Quetta': ['atc', 'banking', 'anticorruption', 'consumer'],
}
SPECIAL_NAMES = {'atc': 'Anti-Terrorism Court', 'banking': 'Banking Court', 'anticorruption': 'Special Judge Anti-Corruption',
                 'consumer': 'Consumer Court'}
HIGH = [  # province, district, tehsil, name, kind
    ('Sindh', 'Karachi South', 'Karachi South', 'Sindh High Court, Karachi', 'hc'),
    ('Sindh', 'Hyderabad', 'Hyderabad City', 'Sindh High Court, Hyderabad Circuit Bench', 'hc'),
    ('Sindh', 'Sukkur', 'Sukkur', 'Sindh High Court, Sukkur Bench', 'hc'),
    ('Sindh', 'Larkana', 'Larkana', 'Sindh High Court, Larkana Circuit Bench', 'hc'),
    ('Sindh', 'Mirpur Khas', 'Mirpur Khas', 'Sindh High Court, Mirpur Khas Circuit Bench', 'hc'),
    ('Khyber Pakhtunkhwa', 'Peshawar', 'Peshawar City', 'Peshawar High Court, Peshawar', 'hc'),
    ('Khyber Pakhtunkhwa', 'Abbottabad', 'Abbottabad', 'Peshawar High Court, Abbottabad Bench', 'hc'),
    ('Khyber Pakhtunkhwa', 'Swat', 'Mingora', 'Peshawar High Court, Mingora Bench (Dar-ul-Qaza)', 'hc'),
    ('Khyber Pakhtunkhwa', 'Dera Ismail Khan', 'Dera Ismail Khan', 'Peshawar High Court, D.I. Khan Bench', 'hc'),
    ('Khyber Pakhtunkhwa', 'Bannu', 'Bannu', 'Peshawar High Court, Bannu Bench', 'hc'),
    ('Balochistan', 'Quetta', 'Quetta', 'Balochistan High Court, Quetta', 'hc'),
    ('Balochistan', 'Sibi', 'Sibi', 'Balochistan High Court, Sibi Bench', 'hc'),
    ('Balochistan', 'Kech', 'Turbat', 'Balochistan High Court, Turbat Bench', 'hc'),
    ('Islamabad', 'Islamabad', 'Islamabad', 'Supreme Court of Pakistan', 'sc'),
    ('Islamabad', 'Islamabad', 'Islamabad', 'Federal Shariat Court', 'fsc'),
    ('Islamabad', 'Islamabad', 'Islamabad', 'Islamabad High Court', 'hc'),
]
ISLAMABAD = [
    ('District & Sessions Judge (East), Islamabad', 'district', 'sessions'),
    ('District & Sessions Judge (West), Islamabad', 'district', 'sessions'),
    ('Additional District & Sessions Judges, Islamabad', 'district', 'addl_sessions'),
    ('Senior Civil Judges, Islamabad', 'district', 'scj_civil'),
    ('Civil Judge / Judicial Magistrate Courts, Islamabad', 'tehsil', 'civil'),
    ('Family & Guardian Courts, Islamabad', 'tehsil', 'family'),
    ('Anti-Terrorism Court, Islamabad', 'special', 'atc'),
    ('Banking Court, Islamabad', 'special', 'banking'),
    ('Accountability Courts, Islamabad', 'special', 'accountability'),
    ('Special Judge Central, Islamabad', 'special', 'central'),
    ('Consumer Court, Islamabad', 'special', 'consumer'),
]
DISTRICT_KINDS = [('sessions', 'District & Sessions Judge'), ('addl_sessions', 'Additional District & Sessions Judges'),
               ('scj_civil', 'Senior Civil Judge')]


def rows():
    out = []
    def add(prov, name, district, tehsil, level, kind):
        out.append(dict(province=prov, name=name, district=district, tehsil=tehsil, level=level, kind=kind))
    for prov, dist, te, name, kind in HIGH:
        add(prov, name, dist, te, 'high', kind)
    for name, level, kind in ISLAMABAD:
        add('Islamabad', name, 'Islamabad', 'Islamabad', level, kind)
    for line in D.splitlines():
        prov, dist, hq, ts, tc = line.split('|')
        tehsils = [x.strip() for x in ts.split(',')]
        assert tehsils[0] == hq, line
        for kind, n in DISTRICT_KINDS:
            add(prov, f'{n}, {dist}', dist, hq, 'district', kind)
        for t in (tehsils if tc == 'y' else [hq]):
            for kind, n in TEHSIL_KINDS:
                add(prov, f'{n}, {t}', dist, t, 'tehsil', kind)
        for kind in SPECIAL_AT.get(dist, []):
            add(prov, f'{SPECIAL_NAMES[kind]}, {dist}', dist, hq, 'special', kind)
    return out


def main():
    rs = rows()
    vals = ',\n'.join(f"({q(r['name'])}, {q(r['district'])}, {q(r['tehsil'])}, {q(r['level'])}, {q(r['kind'])}, {q(r['province'])})"
                      for r in rs)
    sql = f"""-- Phase 29: Sindh, Khyber Pakhtunkhwa, Balochistan and Islamabad courts, preloaded the same way as Punjab.
-- {len(rs)} courts (made by tool/pk_other_courts.py). Every district has its district-level courts at its headquarters;
-- tehsil civil and family courts where they are usual. Judge names are filled in by the team or the court's judge.
-- Run after phase28-punjab-courts.sql. Safe to run more than once.
insert into public.courts (name, district, tehsil, level, kind, province, country, preloaded)
select v.name, v.district, v.tehsil, v.level, v.kind, v.province, 'PK', true
from (values
{vals}
) as v(name, district, tehsil, level, kind, province)
where not exists (select 1 from public.courts c where lower(c.name) = lower(v.name) and lower(c.district) = lower(v.district));

notify pgrst, 'reload schema';
"""
    pathlib.Path(__file__).parents[1].joinpath('supabase/phase29-pakistan-courts.sql').write_text(sql)
    print(len(rs), 'courts')


if __name__ == '__main__':
    main()
