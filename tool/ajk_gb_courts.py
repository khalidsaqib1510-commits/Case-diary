"""Writes supabase/phase54-ajk-gb-courts.sql: Azad Jammu & Kashmir and Gilgit-Baltistan courts, the same way as phase29.

Districts and tehsils follow Wikipedia's district lists (AJK 10 districts; GB 14 districts after the 2019 split).
AJK: district courts at each headquarters and civil + family courts per tehsil. GB: district-level courts at each
headquarters only (tehsil courts are not usual there). Superior courts: AJK Supreme Court, AJK High Court with its
circuit benches, GB Supreme Appellate Court and GB Chief Court. The team adds, renames or hides the rest.
"""
import pathlib
from punjab_courts import TEHSIL_KINDS, q
from pk_other_courts import DISTRICT_KINDS

D = """Azad Kashmir|Muzaffarabad|Muzaffarabad|Muzaffarabad, Pattika|y
Azad Kashmir|Hattian Bala|Hattian Bala|Hattian Bala, Chakar, Leepa|y
Azad Kashmir|Neelum|Athmuqam|Athmuqam, Sharda|y
Azad Kashmir|Bagh|Bagh|Bagh, Dhirkot, Harighel|y
Azad Kashmir|Haveli|Forward Kahuta|Forward Kahuta, Khurshidabad|y
Azad Kashmir|Poonch|Rawalakot|Rawalakot, Hajira, Abbaspur, Thorar|y
Azad Kashmir|Sudhnoti|Pallandri|Pallandri, Trarkhal, Mang, Baloch|y
Azad Kashmir|Kotli|Kotli|Kotli, Sehnsa, Fatehpur Thakiala, Khuiratta, Charhoi|y
Azad Kashmir|Mirpur|Mirpur|Mirpur, Dadyal, Islamgarh|y
Azad Kashmir|Bhimber|Bhimber|Bhimber, Barnala, Samahni|y
Gilgit-Baltistan|Gilgit|Gilgit|Gilgit, Danyor, Juglot|n
Gilgit-Baltistan|Hunza|Aliabad|Aliabad, Gojal|n
Gilgit-Baltistan|Nagar|Nagar|Nagar|n
Gilgit-Baltistan|Ghizer|Gahkuch|Gahkuch, Punial, Ishkoman|n
Gilgit-Baltistan|Gupis-Yasin|Gupis|Gupis, Yasin, Phander|n
Gilgit-Baltistan|Skardu|Skardu|Skardu, Gamba, Gultari|n
Gilgit-Baltistan|Roundu|Roundu|Roundu|n
Gilgit-Baltistan|Shigar|Shigar|Shigar|n
Gilgit-Baltistan|Kharmang|Tolti|Tolti, Mehdiabad|n
Gilgit-Baltistan|Ghanche|Khaplu|Khaplu, Mashabrum, Chorbat|n
Gilgit-Baltistan|Astore|Eidgah|Eidgah, Shonter|n
Gilgit-Baltistan|Diamer|Chilas|Chilas|n
Gilgit-Baltistan|Darel|Darel|Darel|n
Gilgit-Baltistan|Tangir|Tangir|Tangir|n"""

HIGH = [
    ('Azad Kashmir', 'Muzaffarabad', 'Muzaffarabad', 'Supreme Court of Azad Jammu & Kashmir, Muzaffarabad', 'sc'),
    ('Azad Kashmir', 'Muzaffarabad', 'Muzaffarabad', 'AJK High Court, Muzaffarabad', 'hc'),
    ('Azad Kashmir', 'Mirpur', 'Mirpur', 'AJK High Court, Mirpur Circuit Bench', 'hc'),
    ('Azad Kashmir', 'Kotli', 'Kotli', 'AJK High Court, Kotli Circuit Bench', 'hc'),
    ('Azad Kashmir', 'Poonch', 'Rawalakot', 'AJK High Court, Rawalakot Circuit Bench', 'hc'),
    ('Azad Kashmir', 'Muzaffarabad', 'Muzaffarabad', 'AJK Shariat Appellate Bench, Muzaffarabad', 'hc'),
    ('Gilgit-Baltistan', 'Gilgit', 'Gilgit', 'Supreme Appellate Court Gilgit-Baltistan, Gilgit', 'sc'),
    ('Gilgit-Baltistan', 'Gilgit', 'Gilgit', 'Chief Court Gilgit-Baltistan, Gilgit', 'hc'),
    ('Gilgit-Baltistan', 'Skardu', 'Skardu', 'Chief Court Gilgit-Baltistan, Skardu Bench', 'hc'),
]
SPECIAL = [  # province, district, hq, name, kind
    ('Azad Kashmir', 'Muzaffarabad', 'Muzaffarabad', 'Anti-Terrorism Court, Muzaffarabad', 'atc'),
    ('Azad Kashmir', 'Mirpur', 'Mirpur', 'Anti-Terrorism Court, Mirpur', 'atc'),
    ('Azad Kashmir', 'Muzaffarabad', 'Muzaffarabad', 'Accountability Court, Muzaffarabad', 'accountability'),
    ('Gilgit-Baltistan', 'Gilgit', 'Gilgit', 'Anti-Terrorism Court, Gilgit', 'atc'),
    ('Gilgit-Baltistan', 'Skardu', 'Skardu', 'Anti-Terrorism Court, Skardu', 'atc'),
]


def rows():
    out = []
    def add(prov, name, district, tehsil, level, kind):
        out.append(dict(province=prov, name=name, district=district, tehsil=tehsil, level=level, kind=kind))
    for prov, dist, te, name, kind in HIGH:
        add(prov, name, dist, te, 'high', kind)
    for line in D.splitlines():
        prov, dist, hq, ts, tc = line.split('|')
        tehsils = [x.strip() for x in ts.split(',')]
        assert tehsils[0] == hq, line
        for kind, n in DISTRICT_KINDS:
            add(prov, f'{n}, {dist}', dist, hq, 'district', kind)
        for t in (tehsils if tc == 'y' else [hq]):
            for kind, n in TEHSIL_KINDS:
                add(prov, f'{n}, {t}', dist, t, 'tehsil', kind)
    for prov, dist, hq, name, kind in SPECIAL:
        add(prov, name, dist, hq, 'special', kind)
    return out


def main():
    rs = rows()
    vals = ',\n'.join(f"({q(r['name'])}, {q(r['district'])}, {q(r['tehsil'])}, {q(r['level'])}, {q(r['kind'])}, {q(r['province'])})"
                      for r in rs)
    sql = f"""-- Phase 54: Azad Jammu & Kashmir and Gilgit-Baltistan courts, preloaded like the rest of Pakistan.
-- {len(rs)} courts (made by tool/ajk_gb_courts.py). Run after phase29-pakistan-courts.sql. Safe to run more than once.
insert into public.courts (name, district, tehsil, level, kind, province, country, preloaded)
select v.name, v.district, v.tehsil, v.level, v.kind, v.province, 'PK', true
from (values
{vals}
) as v(name, district, tehsil, level, kind, province)
where not exists (select 1 from public.courts c where lower(c.name) = lower(v.name) and lower(c.district) = lower(v.district));

notify pgrst, 'reload schema';
"""
    pathlib.Path(__file__).parents[1].joinpath('supabase/phase54-ajk-gb-courts.sql').write_text(sql)
    print(len(rs), 'courts')


if __name__ == '__main__':
    main()
