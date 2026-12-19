"""Writes supabase/phase28-punjab-courts.sql: Punjab's districts, tehsils and court list, preloaded.

Districts and tehsils follow the Punjab government's administrative list (Wikipedia, Dec 2026).
Court types follow the Punjab district judiciary structure. Judge names are not included: they
change with transfers, so the team or the court's own judge fills them in the app.
"""
import json, pathlib

D = """Bahawalpur|Bahawalnagar|Bahawalnagar|Bahawalnagar, Chishtian, Haroonabad, Minchinabad, Fort Abbas
Bahawalpur|Bahawalpur|Bahawalpur|Bahawalpur, Bahawalpur Saddar, Ahmadpur East, Yazman, Hasilpur, Khairpur Tamewali
Bahawalpur|Rahim Yar Khan|Rahim Yar Khan|Rahim Yar Khan, Sadiqabad, Liaqatpur, Khanpur
Dera Ghazi Khan|Dera Ghazi Khan|Dera Ghazi Khan|Dera Ghazi Khan, Kot Chutta
Dera Ghazi Khan|Jampur|Jampur|Jampur, Muhammadpur, Dajal, Jampur Tribal Area
Dera Ghazi Khan|Kot Addu|Kot Addu|Kot Addu, Chowk Sarwar Shaheed
Dera Ghazi Khan|Layyah|Layyah|Layyah, Karor Lal Esan, Chaubara
Dera Ghazi Khan|Muzaffargarh|Muzaffargarh|Muzaffargarh, Jatoi, Alipur
Dera Ghazi Khan|Rajanpur|Rajanpur|Rajanpur, Rojhan, De-Excluded Area Rajanpur
Dera Ghazi Khan|Taunsa|Taunsa|Taunsa, Koh-e-Suleman, Wahova
Faisalabad|Chiniot|Chiniot|Chiniot, Bhawana, Lalian
Faisalabad|Faisalabad|Faisalabad City|Faisalabad City, Faisalabad Saddar, Chak Jhumra, Jaranwala, Samundri, Tandlianwala
Faisalabad|Jhang|Jhang|Jhang, Shorkot, Ahmadpur Sial, Athara Hazari, Mandi Shah Jeewna
Faisalabad|Toba Tek Singh|Toba Tek Singh|Toba Tek Singh, Kamalia, Gojra, Pirmahal
Gujrat|Gujrat|Gujrat|Gujrat, Kharian, Sarai Alamgir, Jalalpur Jattan, Kunjah
Gujrat|Hafizabad|Hafizabad|Hafizabad, Pindi Bhattian
Gujrat|Mandi Bahauddin|Mandi Bahauddin|Mandi Bahauddin, Malakwal, Phalia
Gujrat|Wazirabad|Wazirabad|Wazirabad, Ali Pur Chatta
Gujranwala|Gujranwala|Gujranwala City|Gujranwala City, Gujranwala Saddar, Kamoke, Nowshera Virkan
Gujranwala|Narowal|Narowal|Narowal, Shakargarh, Zafarwal
Gujranwala|Sialkot|Sialkot|Sialkot, Pasrur, Daska, Sambrial
Lahore|Kasur|Kasur|Kasur, Chunian, Kot Radha Kishan, Pattoki
Lahore|Lahore|Lahore City|Lahore City, Lahore Cantt, Model Town, Raiwind, Shalimar, Allama Iqbal Town, Nishtar, Saddar (Lahore), Wagah, Ravi
Lahore|Nankana Sahib|Nankana Sahib|Nankana Sahib, Sangla Hill, Shah Kot
Lahore|Sheikhupura|Sheikhupura|Sheikhupura, Muridke, Ferozewala, Safdarabad, Sharak Pur
Multan|Khanewal|Khanewal|Khanewal, Jahanian, Kabirwala, Mian Channu
Multan|Lodhran|Lodhran|Lodhran, Dunyapur, Kahror Pacca
Multan|Multan|Multan City|Multan City, Multan Saddar, Jalalpur Pirwala, Shujabad
Multan|Vehari|Vehari|Vehari, Burewala, Mailsi, Jallah Jeem
Rawalpindi|Attock|Attock|Attock, Fateh Jang, Hassan Abdal, Hazro, Jand, Pindi Gheb
Rawalpindi|Chakwal|Chakwal|Chakwal, Choa Saidan Shah, Kallar Kahar
Rawalpindi|Jhelum|Jhelum|Jhelum, Dina, Pind Dadan Khan, Sohawa
Rawalpindi|Rawalpindi|Rawalpindi|Rawalpindi, Gujar Khan, Kahuta, Kallar Syedan, Taxila, Daultala
Rawalpindi|Murree|Murree|Murree, Kotli Sattian
Rawalpindi|Talagang|Talagang|Talagang, Lawa, Multan Khurd
Sahiwal|Okara|Okara|Okara, Depalpur, Renala Khurd
Sahiwal|Pakpattan|Pakpattan|Pakpattan, Arifwala
Sahiwal|Sahiwal|Sahiwal|Sahiwal, Chichawatni
Sargodha|Khushab|Khushab|Khushab, Noorpur Thal, Quaidabad, Naushera
Sargodha|Sargodha|Sargodha|Sargodha, Bhalwal, Bhera, Kot Momin, Sahiwal (Sargodha), Shahpur, Sillanwali
Sargodha|Bhakkar|Bhakkar|Bhakkar, Darya Khan, Kaloorkot, Mankera
Sargodha|Mianwali|Mianwali|Mianwali, Isakhel, Piplan"""

# Older tehsils where an Additional Sessions Judge usually sits (outstation court of the district).
ASJ_TEHSILS = set(x.strip() for x in """Chishtian, Haroonabad, Minchinabad, Fort Abbas, Ahmadpur East, Yazman, Hasilpur, Khairpur Tamewali,
Sadiqabad, Liaqatpur, Khanpur, Jatoi, Alipur, Karor Lal Esan, Chaubara, Rojhan, Bhawana, Lalian, Jaranwala, Samundri,
Tandlianwala, Chak Jhumra, Shorkot, Ahmadpur Sial, Kamalia, Gojra, Pirmahal, Kharian, Sarai Alamgir, Jalalpur Jattan,
Pindi Bhattian, Malakwal, Phalia, Kamoke, Nowshera Virkan, Shakargarh, Zafarwal, Pasrur, Daska, Sambrial, Chunian,
Kot Radha Kishan, Pattoki, Model Town, Lahore Cantt, Sangla Hill, Shah Kot, Muridke, Ferozewala, Safdarabad, Sharak Pur,
Jahanian, Kabirwala, Mian Channu, Dunyapur, Kahror Pacca, Jalalpur Pirwala, Shujabad, Burewala, Mailsi, Fateh Jang,
Hassan Abdal, Hazro, Jand, Pindi Gheb, Choa Saidan Shah, Dina, Pind Dadan Khan, Sohawa, Gujar Khan, Kahuta, Taxila,
Depalpur, Renala Khurd, Arifwala, Chichawatni, Noorpur Thal, Bhalwal, Kot Momin, Shahpur, Sillanwali, Darya Khan,
Kaloorkot, Isakhel, Piplan""".split(','))

DIVISION_HQ = {'Lahore', 'Rawalpindi', 'Gujranwala', 'Faisalabad', 'Multan', 'Sargodha', 'Bahawalpur', 'Dera Ghazi Khan', 'Sahiwal'}

# kind -> English name pattern (the app shows its own Urdu/English label from the kind)
DISTRICT_KINDS = [
    ('sessions', 'District & Sessions Judge'),
    ('addl_sessions', 'Additional District & Sessions Judges'),
    ('scj_civil', 'Senior Civil Judge (Civil Division)'),
    ('scj_family', 'Senior Civil Judge (Family Division)'),
    ('scj_criminal', 'Senior Civil Judge (Criminal Division)'),
]
TEHSIL_KINDS = [
    ('civil', 'Civil Judge / Judicial Magistrate Courts'),
    ('family', 'Family & Guardian Courts'),
]
SPECIAL_KINDS = [
    ('atc', 'Anti-Terrorism Court'),
    ('banking', 'Banking Court'),
    ('anticorruption', 'Special Judge Anti-Corruption'),
    ('consumer', 'Consumer Court'),
]
HIGH = [('Lahore', 'Lahore City', 'Lahore High Court, Principal Seat'),
        ('Rawalpindi', 'Rawalpindi', 'Lahore High Court, Rawalpindi Bench'),
        ('Multan', 'Multan City', 'Lahore High Court, Multan Bench'),
        ('Bahawalpur', 'Bahawalpur', 'Lahore High Court, Bahawalpur Bench')]


def rows():
    out = []
    def add(name, district, tehsil, level, kind, serves=()):
        out.append(dict(name=name, district=district, tehsil=tehsil, level=level, kind=kind, serves=list(serves)))
    for d, dist, hq in HIGH:
        add(hq, d, dist, 'high', 'hc')
    for line in D.splitlines():
        div, dist, hq, ts = line.split('|')
        tehsils = [x.strip() for x in ts.split(',')]
        for kind, n in DISTRICT_KINDS:
            add(f'{n}, {dist}', dist, hq, 'district', kind)
        for t in tehsils:
            for kind, n in TEHSIL_KINDS:
                add(f'{n}, {t}', dist, t, 'tehsil', kind)
            if t != hq and t in ASJ_TEHSILS:
                # a district-level court that sits at the tehsil: shown under that tehsil too
                add(f'Additional Sessions Judge, {t}', dist, t, 'district', 'addl_sessions', [t])
        if dist in DIVISION_HQ:
            for kind, n in SPECIAL_KINDS:
                add(f'{n}, {dist}', dist, hq, 'special', kind)
    unknown = ASJ_TEHSILS - {r['tehsil'] for r in out}
    assert not unknown, unknown
    return out


def q(s):
    return "'" + s.replace("'", "''") + "'"


def main():
    rs = rows()
    vals = ',\n'.join(
        f"({q(r['name'])}, {q(r['district'])}, {q(r['tehsil'])}, {q(r['level'])}, {q(r['kind'])}, "
        f"array[{', '.join(q(s) for s in r['serves'])}]::text[])" for r in rs)
    sql = pathlib.Path(__file__).with_name('phase28_head.sql').read_text() + f"""
-- {len(rs)} Punjab courts (made by tool/punjab_courts.py)
insert into public.courts (name, district, tehsil, level, kind, serves, province, country, preloaded)
select v.name, v.district, v.tehsil, v.level, v.kind, v.serves, 'Punjab', 'PK', true
from (values
{vals}
) as v(name, district, tehsil, level, kind, serves)
where not exists (select 1 from public.courts c where lower(c.name) = lower(v.name) and lower(c.district) = lower(v.district));

-- courts that people added before this list: put them under their tehsil when the district field holds a tehsil name
update public.courts c set tehsil = c.district
where c.tehsil = '' and not c.preloaded and exists (select 1 from public.courts p where p.preloaded and lower(p.tehsil) = lower(c.district));

notify pgrst, 'reload schema';
"""
    pathlib.Path(__file__).parents[1].joinpath('supabase/phase28-punjab-courts.sql').write_text(sql)
    # phase39 adds what is new since phase28 (same rows; existing courts are skipped by name)
    body = sql.split('-- ' + str(len(rs)) + ' Punjab courts', 1)[1]
    head39 = pathlib.Path(__file__).with_name('phase39_head.sql').read_text()
    pathlib.Path(__file__).parents[1].joinpath('supabase/phase39-tehsils-case-types.sql').write_text(
        head39 + '\n-- ' + str(len(rs)) + ' Punjab courts' + body)
    print(len(rs), 'courts')


if __name__ == '__main__':
    main()
