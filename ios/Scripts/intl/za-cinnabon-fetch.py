#!/usr/bin/env python3
"""Cinnabon (South Africa) -> za-cinnabon-source.json (normalised format, see SOURCE-FORMAT.md).

Source: the PDF behind "Nutrition" in the menu bar of cinnabon.co.za
(cinnabon.co.za/_files/ugd/ffb6db_88cfb929b8af4357876f3a1d4d8d8a3d.pdf, uploaded 17 Mar 2025). Its document title is
"Cinnabon Nutritional Guide USA 2024": the South African site links Cinnabon's US guide rather than a local one, so
servings are in US units (fl oz) and a few items may not be sold in South Africa. Per item: serving size, calories, fat,
saturated fat, trans fat, cholesterol, sodium, carbohydrate, fibre, total and added sugars, protein, and allergen codes.

Allergens: the guide's key is E eggs, F fish, M milk, P peanuts, S soybeans, SE sesame, TN tree nuts, W wheat, so `covers`
is those eight (no shellfish). Wheat also marks gluten.
Kept: rolls, MiniBons, BonBites, Center of the Roll, Quick Bites, the topping cups (as extras), CinnaPacks and drinks.
Left out: repeated rows (the Quick Bites Variety Pack lists some items again); rows whose energy is far (more than a third)
from 4p + 4c + 9f. Cinnabon South Africa doesn't say it is halal certified.

Run: python3 ios/Scripts/intl/za-cinnabon-fetch.py   (needs pymupdf)
"""
import json
import os
import pathlib
import re
import tempfile
import time
import urllib.request
from datetime import date

import pymupdf

HERE = pathlib.Path(__file__).parent
OUT = HERE / 'za-cinnabon-source.json'
PDF_DIR = pathlib.Path(os.environ.get('PDF_DIR', tempfile.gettempdir()))
PDF_URL = 'https://www.cinnabon.co.za/_files/ugd/ffb6db_88cfb929b8af4357876f3a1d4d8d8a3d.pdf'
PAGE_URL = 'https://www.cinnabon.co.za/'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36'

COLS = ['cal', 'f', 'sat', 'trans', 'chol', 'sodium', 'c', 'fibre', 'sugar', 'added', 'p']
CODES = {'E': 'egg', 'F': 'fish', 'M': 'milk', 'P': 'peanut', 'S': 'soy', 'SE': 'sesame', 'TN': 'treenut', 'W': 'wheat'}
COVERS = sorted(CODES.values())
NUM = re.compile(r'^\d+(\.\d+)?$')
SERVE = re.compile(r'^(\d+ (?:Rolls? )?\(\d+g\)|\d+ fl\. oz)$')
SECTIONS = {'Cinnamon Rolls': 'sweet', 'Quick Bites': 'sweet', 'Add Ons': 'extra',
            'Cinnapack™: Pre-Packed & Ready to Heat': 'sweet', 'Quick Bites Variety Pack': 'sweet',
            'Beverages (Over Ice)': 'drink', 'Beverages (Frozen)': 'drink', 'Beverages (Hot)': 'drink'}


def download():
    PDF_DIR.mkdir(parents=True, exist_ok=True)
    path = PDF_DIR / 'cinnabon-za-nutrition.pdf'
    req = urllib.request.Request(PDF_URL, headers={'User-Agent': UA})
    with urllib.request.urlopen(req, timeout=90) as r:
        path.write_bytes(r.read())
    time.sleep(0.3)
    return path


def misprinted(cal, p, c, f):
    est = 4 * p + 4 * c + 9 * f
    if cal >= 60 and abs(est - cal) / cal > 1 / 3:
        return f'{cal:g} Cal vs {est:.0f} from macros'
    if est >= 30 and cal < est / 2:
        return f'{cal:g} Cal vs {est:.0f} from macros'
    return None


def rows(path):
    toks = []
    for page in pymupdf.open(path):
        toks += [t.strip() for t in page.get_text().split('\n') if t.strip()]
    section = None
    i = 0
    while i < len(toks):
        if toks[i] in SECTIONS and i + 1 < len(toks) and toks[i + 1] == 'Serving Size':
            section = toks[i]
        if SERVE.match(toks[i]) and i > 0:
            name, serve, j = toks[i - 1], toks[i], i + 1
            if serve.endswith('fl. oz') and j < len(toks) and re.match(r'^\(\d+g\)$', toks[j]):
                serve += ' ' + toks[j]
                j += 1
            vals = []
            while j < len(toks) and NUM.match(toks[j]) and len(vals) < len(COLS):
                vals.append(float(toks[j]))
                j += 1
            if len(vals) == len(COLS) and j < len(toks):
                yield section, name, serve, dict(zip(COLS, vals)), toks[j]
                i = j + 1
                continue
        i += 1


def allergens(code):
    if code.upper() == 'NONE':
        return []
    out = set()
    for c in re.split(r'[,.]\s*', code.strip().upper()):
        if c not in CODES:
            raise SystemExit(f'Cinnabon ZA: unknown allergen code {c!r} in {code!r}')
        out.add(CODES[c])
    if 'wheat' in out:
        out.add('gluten')
    return sorted(out)


def clean(name):
    name = name.replace('®', '').replace('™', '').replace('Chilllattas', 'Chillattas')
    name = re.sub(r'O[Rr][Ee][Oo]\s*Bon', 'OREOBon', name)
    name = re.sub(r'\s+,', ',', name)
    name = re.sub(r'\s+', ' ', name).strip()
    m = re.match(r'Topping Cup ?, ?(?:Cinnabon )?(.+)$', name)
    if m:
        return f'{m.group(1)} (topping cup)'
    m = re.match(r'(.+?), (\d+) ?oz( with .+)?$', name)
    if m:
        return f'{m.group(1)}{m.group(3) or ""} ({m.group(2)} oz)'
    m = re.match(r'(.+?), unfilled, 1 ct$', name)
    if m:
        return f'{m.group(1)} (unfilled)'
    m = re.match(r'(.+?),? (\d+) ?ct$', name)
    if m:
        base, n = m.group(1).replace('Bonbite', 'BonBite'), int(m.group(2))
        return f'{base} ({n} pack)' if n > 1 else re.sub(r'(Bites|Sweeties)$', lambda x: x.group(1)[:-1] if x.group(1) == 'Bites' else 'Sweetie', base) + ' (single)'
    return name


def main():
    path = download()
    items, dropped, seen = [], [], set()
    for section, raw, serve, v, code in rows(path):
        name = clean(raw)
        if section and section.startswith('Cinnapack') and 'CinnaPack' not in name:
            name += ' CinnaPack'
        cat = SECTIONS.get(section, 'sweet')
        if name in seen:
            continue
        seen.add(name)
        why = misprinted(v['cal'], v['p'], v['c'], v['f'])
        if why:
            dropped.append(f'{name} ({why})')
            continue
        serve = serve.replace('fl. oz', 'fl oz').replace('g)', ' g)').replace('Rolls', 'rolls').replace('1 Roll', '1 roll')
        serve = re.sub(r'^1 \(', '1 serving (', serve)
        al = allergens(code)
        items.append({
            'name': name, 'cat': cat, 'serve': serve,
            'cal': round(v['cal']), 'kj': None, 'p': v['p'], 'c': v['c'], 'f': v['f'],
            'sat': v['sat'], 'sugar': v['sugar'], 'fibre': v['fibre'], 'sodium': v['sodium'], 'salt': None,
            'contains': al, 'may': None, 'vg': None, 'meat': None,
        })

    src = ("Cinnabon nutrition guide linked as \"Nutrition\" on cinnabon.co.za (the PDF is titled \"Cinnabon Nutritional Guide USA "
           "2024\", uploaded Mar 2025): US recipes and serving sizes, which the South African site uses as its own. Calories as "
           "published. Allergens from the guide's codes (eggs, fish, milk, peanuts, soy, sesame, tree nuts, wheat; no shellfish). "
           "Not stated to be halal. Repeated rows kept once. "
           f"Left out {len(dropped)} row(s) whose figures don't add up" + (': ' + '; '.join(dropped) if dropped else '') + '.')
    out = {
        'chain': 'za-cinnabon', 'name': 'Cinnabon', 'how': 'Official nutrition guide (PDF)',
        'url': PAGE_URL, 'src': src, 'checked': date.today().isoformat(),
        'energy': 'cal', 'halal': False, 'covers': COVERS, 'appStoreID': 0, 'appName': 'Cinnabon', 'items': items,
    }
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'Cinnabon ZA: {len(items)} items -> {OUT.name}; left out {len(dropped)}: {dropped}')


if __name__ == '__main__':
    main()
