#!/usr/bin/env python3
"""Makes open web pages for lawyers who turned on "show my page on Google".

Run by GitHub Actions after the web build:  python3 tool/lawyer_pages.py build/web
Reads public_lawyers() from Supabase with the public (publishable) key and writes:
  l/<lawyer id>/index.html   one page per lawyer, with Facebook/WhatsApp preview tags
  lawyers/index.html          list of all such lawyers by city
  sitemap.xml                 for Google
If the server function is missing (SQL not run yet) it writes an empty list and does not fail.
"""
import html
import json
import os
import sys
import urllib.request

SITE = 'https://khalidsaqib1510-commits.github.io/Case-diary/'
APK = 'https://github.com/khalidsaqib1510-commits/Case-diary/releases/latest/download/case-diary.apk'
URL = os.environ.get('SUPABASE_URL', '').rstrip('/')
KEY = os.environ.get('SUPABASE_ANON_KEY', '')

FIELDS = {
    'civil': 'دیوانی', 'criminal': 'فوجداری', 'family': 'عائلی (فیملی)', 'property': 'جائیداد', 'revenue': 'ریونیو',
    'rent': 'کرایہ داری', 'banking': 'بینکنگ', 'tax': 'ٹیکس', 'labour': 'لیبر', 'service': 'سروس',
    'constitutional': 'آئینی (رٹ)', 'corporate': 'کارپوریٹ', 'cyber': 'سائبر', 'other': 'دیگر',
}

CSS = """
*{box-sizing:border-box}body{margin:0;font-family:'Noto Nastaliq Urdu','Jameel Noori Nastaleeq',Tahoma,sans-serif;
background:#f4f6f8;color:#1b2430;line-height:1.9}main{max-width:720px;margin:0 auto;padding:16px}
header{background:#1f4e79;color:#fff;padding:12px 16px}header a{color:#fff;text-decoration:none;font-weight:bold}
.card{background:#fff;border-radius:14px;padding:18px;margin:12px 0;box-shadow:0 1px 3px rgba(0,0,0,.08)}
.top{text-align:center}.dp{width:128px;height:128px;border-radius:50%;object-fit:cover;background:#dfe8f1}
.letter{display:inline-flex;align-items:center;justify-content:center;font-size:56px;color:#1f4e79}
h1{margin:8px 0 0;font-size:26px}.muted{color:#5b6773}.pin{background:#eaf2fa;border-radius:10px;padding:10px 14px;font-weight:600}
.tag{display:inline-block;background:#eef1f4;border-radius:20px;padding:2px 12px;margin:3px}
.btn{display:inline-block;margin:6px;padding:10px 18px;border-radius:24px;background:#1f4e79;color:#fff;text-decoration:none}
.btn.o{background:#fff;color:#1f4e79;border:1px solid #1f4e79}.row{display:flex;gap:12px;align-items:center;text-decoration:none;color:inherit}
.office{width:31%;height:110px;object-fit:cover;border-radius:10px;margin:1%}
.row img,.row .letter{width:56px;height:56px;font-size:26px;flex:none}small{font-size:13px}
"""


def fetch():
    if not URL or not KEY:
        print('::warning::SUPABASE_URL or key missing, no lawyer pages')
        return []
    req = urllib.request.Request(f'{URL}/rest/v1/rpc/public_lawyers', data=b'{}', method='POST',
                                 headers={'apikey': KEY, 'Authorization': f'Bearer {KEY}', 'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return json.load(r)
    except Exception as e:  # SQL not run yet, or server down: keep the site building
        print(f'::warning::public_lawyers not available ({e}); run phase15-profile.sql')
        return []


def e(x):
    return html.escape(str(x or ''), quote=True)


def photo_url(p):
    return f'{URL}/storage/v1/object/public/avatars/{p}' if p else ''


def avatar(l, cls='dp'):
    if l.get('photo'):
        return f'<img class="{cls}" src="{e(photo_url(l["photo"]))}" alt="{e(l["name"])}">'
    first = (l.get('name') or '?').strip()[:1] or '?'
    return f'<span class="{cls} letter">{e(first)}</span>'


def page(title, desc, image, url, body, extra_head=''):
    return f"""<!DOCTYPE html>
<html lang="ur" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>{e(title)}</title>
<meta name="description" content="{e(desc)}">
<link rel="canonical" href="{e(url)}">
<meta property="og:type" content="profile"><meta property="og:title" content="{e(title)}">
<meta property="og:description" content="{e(desc)}"><meta property="og:url" content="{e(url)}">
<meta property="og:image" content="{e(image)}"><meta name="twitter:card" content="summary">
<link rel="icon" href="{SITE}favicon.png">{extra_head}
<style>{CSS}</style></head><body>
<header><a href="{SITE}lawyers/">کیس ڈائری · وکلاء کی فہرست</a></header>
<main>{body}
<div class="card top"><b>کیس ڈائری</b> وکیلوں اور عوام کے لیے مقدمات کی تاریخیں، یاد دہانی اور رابطے کی ایپ ہے۔<br>
<a class="btn" href="{APK}">Android ایپ ڈاؤن لوڈ کریں</a><a class="btn o" href="{SITE}">iPhone اور کمپیوٹر پر کھولیں</a></div>
</main></body></html>
"""


def lawyer_page(l):
    url = f'{SITE}l/{l["id"]}/'
    fields = [FIELDS.get(f, f) for f in (l.get('fields') or [])]
    place = ' · '.join(x for x in [l.get('bar'), l.get('city')] if x)
    title = f'{l["name"]} ایڈووکیٹ' + (f' · {l["city"]}' if l.get('city') else '')
    desc_parts = [place]
    if fields:
        desc_parts.append('شعبے: ' + '، '.join(fields))
    desc_parts.append(l.get('pinned') or (l.get('bio') or '')[:160])
    desc = ' | '.join(x for x in desc_parts if x)
    since = f'<div class="muted">{e(l["since"])} سے وکالت</div>' if l.get('since') else ''
    pin = f'<p class="pin">📌 {e(l["pinned"])}</p>' if l.get('pinned') else ''
    bio = f'<div class="card"><b>تعارف</b><p>{e(l["bio"]).replace(chr(10), "<br>")}</p></div>' if l.get('bio') else ''
    tags = ''.join(f'<span class="tag">{e(f)}</span>' for f in fields)
    tags = f'<div class="card"><b>شعبے</b><br>{tags}</div>' if tags else ''
    courts = ''.join(f'<li>{e(c)}</li>' for c in (l.get('courts') or []))
    courts = f'<div class="card"><b>عدالتیں جہاں پیش ہوتے ہیں</b><ul>{courts}</ul></div>' if courts else ''
    office_imgs = ''.join(f'<img class="office" src="{e(photo_url(p))}" alt="دفتر">' for p in (l.get('office_photos') or [])[:3])
    office = ''
    if l.get('office_address') or office_imgs:
        addr = f'<p>📍 {e(l.get("office_address"))}</p>' if l.get('office_address') else ''
        office = f'<div class="card"><b>دفتر</b>{addr}<div>{office_imgs}</div></div>'
    call = f'<a class="btn o" href="tel:{e(l["phone"])}">کال {e(l["phone"])}</a>' if l.get('phone') else ''
    connect = f'<a class="btn" href="{SITE}?lawyer={e(l["code"])}">ایپ میں رابطہ کریں / مقدمہ بھیجیں</a>' if l.get('code') else ''
    results = f'<div class="muted">جیتے {e(l.get("won", 0))} · ہارے {e(l.get("lost", 0))} <small>(صرف وکیل کے اپنے اسکین کیے گئے فیصلے)</small></div>'
    ld = json.dumps({'@context': 'https://schema.org', '@type': 'Person', 'name': l['name'], 'jobTitle': 'Advocate', 'url': url,
                     'image': photo_url(l.get('photo')) or None, 'description': desc,
                     'address': {'@type': 'PostalAddress', 'streetAddress': l.get('office_address') or '', 'addressLocality': l.get('city') or '', 'addressCountry': 'PK'},
                     'knowsAbout': fields}, ensure_ascii=False).replace('</', '<\\/')
    body = f"""<div class="card top">{avatar(l)}<h1>{e(l["name"])}</h1><div class="muted">ایڈووکیٹ · {e(place)}</div>{since}
{pin}{results}<div>{connect}{call}</div></div>{bio}{tags}{courts}{office}"""
    image = photo_url(l.get('photo')) or f'{SITE}icons/Icon-512.png'
    return page(title, desc, image, url, body, f'\n<script type="application/ld+json">{ld}</script>')


def list_page(rows):
    by_city = {}
    for l in rows:
        by_city.setdefault((l.get('city') or 'دیگر').strip() or 'دیگر', []).append(l)
    parts = []
    for city in sorted(by_city):
        items = ''.join(
            f'<a class="row card" href="{SITE}l/{e(l["id"])}/">{avatar(l)}<div><b>{e(l["name"])}</b><br>'
            f'<small class="muted">{e(" · ".join(x for x in [l.get("bar"), "، ".join(FIELDS.get(f, f) for f in (l.get("fields") or []))] if x))}</small></div></a>'
            for l in by_city[city])
        parts.append(f'<h2>{e(city)}</h2>{items}')
    body = '<h1>پاکستان کے وکلاء</h1><p class="muted">شہر، بار اور شعبے کے حساب سے وکیل تلاش کریں اور کیس ڈائری ایپ میں رابطہ کریں۔</p>' + (
        ''.join(parts) or '<div class="card">ابھی کوئی صفحہ موجود نہیں۔</div>')
    return page('پاکستان کے وکلاء · کیس ڈائری', 'شہر، بار اور شعبے کے حساب سے وکیل تلاش کریں: دیوانی، فوجداری، فیملی، جائیداد اور مزید۔',
                f'{SITE}icons/Icon-512.png', f'{SITE}lawyers/', body)


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else 'build/web'
    rows = [l for l in fetch() if l.get('id') and l.get('name')]
    for l in rows:
        d = os.path.join(out, 'l', l['id'])
        os.makedirs(d, exist_ok=True)
        with open(os.path.join(d, 'index.html'), 'w', encoding='utf-8') as f:
            f.write(lawyer_page(l))
    os.makedirs(os.path.join(out, 'lawyers'), exist_ok=True)
    with open(os.path.join(out, 'lawyers', 'index.html'), 'w', encoding='utf-8') as f:
        f.write(list_page(rows))
    urls = [SITE, f'{SITE}lawyers/'] + [f'{SITE}l/{l["id"]}/' for l in rows]
    with open(os.path.join(out, 'sitemap.xml'), 'w', encoding='utf-8') as f:
        f.write('<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n')
        f.writelines(f'  <url><loc>{e(u)}</loc></url>\n' for u in urls)
        f.write('</urlset>\n')
    print(f'{len(rows)} lawyer pages written')


if __name__ == '__main__':
    main()
