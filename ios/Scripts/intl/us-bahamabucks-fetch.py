#!/usr/bin/env python3
"""Bahama Buck's (US): the "Nutrition Guide" PDF linked from the bahamabucks.com menu, saved as us-bahamabucks-source.json.

The site's Nutrition menu links three PDFs: "Nutrition Guide" (2024_FullNuritionGuide.pdf, created 15 Jan 2024), and the
2025 "Allergens" and "Ingredients" guides, which have no nutrition figures. The Nutrition Guide is a 63-page phone-sized
PDF, one product per page: a section heading (Bahama Soda, Frozen Café Favorites, Red Bull Infusions, Shaved Ice (Sno)
Flavors, Tropical Toppings, Island Smoothie Fruit Blend / Lite / Dairy-Free, Island Smoothie Cream Blend, Açaí Bowl), the
product name, its ingredients, then a column per size ("Small 16 oz.") with calories, calories from fat, fat, saturated fat,
trans fat, cholesterol, sodium, carbs, fibre, sugars, sugar alcohol, protein and vitamins down the page. Figures are read by
position: each number goes to the size heading above it and the label row beside it.

Shaved ice is one row per size for any regular flavour (the guide gives one set of figures for all Sno flavours), one for the
sugar-free Thin Ice flavours and one for pickle juice. Toppings are cat "extra", per shaved-ice size where the guide's amount
changes with the size, or one row where it's the same for every size. Smoothies are one row per size and blend
("Mango Tango Smoothie (lite, small, 16 oz)").

Left out:
- Strawberry Bliss: its page repeats the Kokomoko page's figures exactly in every size, so they aren't its own;
- rows whose calories are far from 4p + 4c + 9f (more than a third out) or whose saturated fat is above total fat; the guide
  has a number of copy errors (a Tropic Creme small at 7 Cal, pickle juice with 5 g fat at 0 Cal), counted in `src`.
Allergens: in the separate 2025 Allergens guide, not read here, so contains/may are null.

Run: python3 ios/Scripts/intl/us-bahamabucks-fetch.py
"""
import json
import os
import pathlib
import re
import tempfile
import urllib.request
from datetime import date

import pymupdf
import safe_fetch  # https on HOSTS only, redirects too (beside this file)

HERE = pathlib.Path(__file__).parent
OUT = HERE / 'us-bahamabucks-source.json'
PDF_DIR = pathlib.Path(os.environ.get('PDF_DIR') or tempfile.gettempdir()) / 'us-bahamabucks'
MENU = 'https://bahamabucks.com/menu/'
# Links on these pages are only followed to these https hosts (a leading dot: any subdomain), redirects included.
HOSTS = {'bahamabucks.com', 'www.bahamabucks.com'}
FALLBACK = 'https://bahamabucks.com/wp-content/uploads/2024/03/2024_FullNuritionGuide.pdf'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
NUM = re.compile(r'^\d+(\.\d+)?$')
LABELS = [('fatcal', r'^FAT CALORIES'), ('cal', r'^CALORIES$'), ('f', r'^TOTAL FAT'), ('sat', r'^SAT\.? FAT'), ('trans', r'^TRANS'),
          ('chol', r'^CHOLEST'), ('sodium', r'^SODIUM'), ('c', r'^TOTAL CARB'), ('fibre', r'^DIETARY'), ('alc', r'^SUGAR ALCOHOL'),
          ('sugar', r'^SUGARS'), ('p', r'^PROTEIN')]
SIZE_WORDS = {'Baby', 'Small', 'Regular', 'Large', 'Avalanche', 'Everest'}
SNO_SIZE = {8: 'baby', 12: 'small', 16: 'regular', 20: 'large', 32: 'avalanche', 44: 'everest'}
SKIP = {'Strawberry Bliss'}


def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'en-US,en;q=0.9'})
    with safe_fetch.urlopen(req, HOSTS, timeout=60) as r:
        return r.read()


def page_lines(page, tol=3):
    """The page's text lines as (y, [(x, text)...]), words less than 4 pt apart joined."""
    rows = {}
    for x0, y0, x1, y1, t, *_ in page.get_text('words'):
        yc = (y0 + y1) / 2
        key = next((k for k in rows if abs(k - yc) < tol), yc)
        rows.setdefault(key, []).append((x0, x1, t))
    out = []
    for k in sorted(rows):
        cells = []
        for x0, x1, t in sorted(rows[k]):
            if cells and x0 - cells[-1][1] < 4:
                cells[-1] = [cells[-1][0], x1, cells[-1][2] + ' ' + t]
            else:
                cells.append([x0, x1, t])
        out.append((k, [(c[0], c[2].strip()) for c in cells if c[2].strip()]))
    return out


def guide_url():
    html = get(MENU).decode('utf-8', 'ignore')
    for href, label in re.findall(r'<a[^>]*href="([^"]+\.pdf)"[^>]*>(.*?)</a>', html, re.S):
        if re.sub(r'<[^>]+>', '', label).strip().lower() == 'nutrition guide':
            return href
    return FALLBACK


def title(s):
    s = re.sub(r'[®™]', '', s).strip()
    t = s.title().replace("'S", "'s")
    return t.replace('Extreme Toppings', 'Extreme Topping')


def read_page(page):
    lines = page_lines(page)
    caps = [' '.join(t for _, t in cells) for y, cells in lines if 180 < y < 420]
    caps = [c for c in caps if re.search(r'[A-Z]{2}', c) and c == c.upper() and re.sub(r'[®™\s]', '', c)]
    if not caps:
        return None
    section, name = (caps[0], ' '.join(caps[1:])) if len(caps) > 1 else (caps[0], caps[0])
    cells = [(y, x, t) for y, cl in lines for x, t in cl]
    labels = {}
    for y, cl in lines:
        txt = ' '.join(t for x, t in cl if not NUM.match(t) and not t.endswith('%'))
        for k, rx in LABELS:
            if re.match(rx, txt) and k not in labels:
                labels[k] = y
                break
    if 'cal' not in labels or 'p' not in labels:
        return None
    caly = labels['cal']
    vals = [(y, x, t) for y, x, t in cells if NUM.match(t) and caly - 15 < y < labels['p'] + 15]
    cols = sorted(x for y, x, t in vals if abs(y - caly) < 9)
    head = [(y, x, t) for y, x, t in cells if 420 < y < caly - 10 and ',' not in t]
    sizes = []
    for cx in cols:
        words = [t for y, x, t in sorted(head) if abs(x - cx) < 40]
        oz = next((int(t) for t in words if t.isdigit()), None)
        word = next((t for t in words if t in SIZE_WORDS), None)
        other = [t for t in words if t not in SIZE_WORDS and not t.isdigit() and t != 'oz.']
        v = {}
        for k, ly in labels.items():
            got = [t for y, x, t in vals if abs(y - ly) < 9 and abs(x - cx) < 25]
            v[k] = float(got[0]) if got else None
        sizes.append({'oz': oz, 'word': word, 'other': ' '.join(other), 'v': v})
    return {'section': section, 'name': name, 'sizes': sizes}


def main():
    PDF_DIR.mkdir(parents=True, exist_ok=True)
    url = guide_url()
    path = PDF_DIR / url.rsplit('/', 1)[1]
    path.write_bytes(get(url))
    doc = pymupdf.open(path)
    meta = doc.metadata.get('creationDate') or ''
    edition = f'{meta[2:6]}-{meta[6:8]}-{meta[8:10]}' if meta.startswith('D:') else '?'
    items, dropped, seen = [], [], set()

    def add(name, cat, serve, v):
        g = {k: (int(round(x)) if x is not None and x == int(x) else x) for k, x in v.items()}
        if any(g.get(k) is None for k in ('cal', 'p', 'c', 'f')) or name.lower() in seen:
            return
        est = 4 * g['p'] + 4 * g['c'] + 9 * g['f']
        if abs(est - g['cal']) > g['cal'] / 3 and abs(est - g['cal']) > 15 or (g.get('sat') or 0) > g['f']:
            dropped.append(name)
            return
        seen.add(name.lower())
        items.append({'name': name, 'cat': cat, 'serve': serve, 'cal': g['cal'], 'kj': None, 'p': g['p'], 'c': g['c'], 'f': g['f'],
                      'sat': g.get('sat'), 'sugar': g.get('sugar'), 'fibre': g.get('fibre'), 'sodium': g.get('sodium'), 'salt': None,
                      'contains': None, 'may': None, 'vg': None, 'meat': None})

    for page in doc:
        r = read_page(page)
        if not r:
            continue
        sect, name = r['section'], title(r['name'])
        if name in SKIP:
            continue
        sno = all(s['oz'] in SNO_SIZE for s in r['sizes'] if s['oz'])

        def size_of(s):
            word = (s['word'] or (SNO_SIZE.get(s['oz']) if sno else '') or '').lower()
            return ', '.join(x for x in (word, f"{s['oz']} oz" if s['oz'] else '') if x)

        if 'TOPPINGS' in sect:
            same = len({json.dumps(s['v'], sort_keys=True) for s in r['sizes']}) == 1
            for s in r['sizes']:
                if s['other'] and not s['oz']:              # Sprinkles & Powders: one teaspoon of each
                    what = title(s['other'].replace('TSP', '').strip()) or name
                    add(f'{what} (topping, 1 tsp)', 'extra', '1 tsp', s['v'])
                elif same or not s['oz']:
                    add(f'{name} (topping)', 'extra', '1 straw' if 'Straw' in name else '1 serving', s['v'])
                else:
                    add(f'{name} (topping, {size_of(s)} shaved ice)', 'extra', '1 serving', s['v'])
            continue
        for s in r['sizes']:
            size = size_of(s)
            serve = f"{s['oz']} fl oz" if s['oz'] else '1 serving'
            if 'BAHAMA SODA' in sect:
                add(f'{name} Bahama Soda ({size})', 'drink', serve, s['v'])
            elif 'RED BULL' in sect:
                add(f'{name} Red Bull Infusion ({size})', 'drink', serve, s['v'])
            elif 'FROZEN CAF' in sect:
                add(f'{name} ({size})', 'drink', serve, s['v'])
            elif 'SMOOTHIE' in sect:
                m = re.match(r'^(.*?),? (Lite|Dairy[- ]Free)$', name)
                base, kind = (m.group(1), m.group(2).lower().replace('dairy free', 'dairy-free')) if m else (name, '')
                base = base if base.endswith('Smoothie') else base + ' Smoothie'
                add(f"{base} ({', '.join(x for x in (kind, size) if x)})", 'drink', serve, s['v'])
            elif 'SHAVED ICE' in sect or 'PICKLE' in name.upper() or 'THIN ICE' in name.upper():
                if 'Pickle' in name:
                    what = 'Shaved Ice, Pickle Juice flavor'
                elif 'Thin Ice' in name:
                    what = 'Shaved Ice, Sugar-Free Thin Ice flavor'
                else:
                    what = 'Shaved Ice (Sno), any flavor'
                add(f'{what} ({size})', 'sweet', f"{s['oz']} oz cup" if s['oz'] else '1 serving', s['v'])
            elif 'BOWL' in sect:
                add(f'{name} ({size})', 'sweet', serve, s['v'])
            else:
                add(f'{name} ({size})', 'sweet', serve, s['v'])
    src = (f"Bahama Buck's Nutrition Guide (PDF created {edition}), the \"Nutrition Guide\" linked from bahamabucks.com/menu. Shaved ice "
           "figures are for any regular flavour; toppings are extras, per shaved-ice size where the amount changes. Left out: "
           "Strawberry Bliss (its page repeats Kokomoko's figures). Allergens are in a separate guide, not read here")
    if dropped:
        src += f"; {len(dropped)} row(s) whose figures don't add up (calories vs macros, or saturated above total fat) left out"
    out = {'chain': 'us-bahamabucks', 'name': "Bahama Buck's", 'how': 'Official nutrition guide (PDF)', 'url': url, 'src': src + '.',
           'checked': date.today().isoformat(), 'energy': 'cal', 'halal': False, 'items': items}
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f"Bahama Buck's: {len(items)} items, {len(dropped)} dropped (edition {edition}): {', '.join(dropped)}")


if __name__ == '__main__':
    main()
