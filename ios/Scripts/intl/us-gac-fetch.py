#!/usr/bin/env python3
"""Great American Cookies (US): the "Allergen, Ingredient & Nutrition" PDF linked as "Nutritionals" in the greatamericancookies.com
menu, saved as us-gac-source.json.

The site menu's "Nutritionals" link is GAC-Allergen_Ingred_Nutri_<date>.pdf (FAT Brands' wp-content uploads; plain request,
no browser). The edition used is dated June 2026 (GAC-Allergen_Ingred_Nutri_6.15.26.pdf). Pages 1-2 are an allergen grid
(egg, milk, peanuts, tree nut, soy, wheat, fish, shellfish, sesame and food colours), then ingredient statements, then three
pages of nutrition table: serving size (lb, oz, g), servings, calories, calories from fat, fat, saturated fat, trans fat,
cholesterol, sodium, carbs, fibre, sugars, protein.

The table is read by position (each number goes to the column it sits under); where a row's figures are printed half a line
off its name, they go to the nearest name with no figures of its own.

Rows: cookies in each size the guide lists (Big Bites, regular, Colossal, and the Double Doozie sandwich in regular and Big
Bites); cookie cups, the frosted cookie, brownies; cookie cakes by the slice, cookie cards (sold whole), and one slice of a
12" round cookie cake (for each dough, plain, with M&M's and Double Doozie); blended drinks and fountain drinks (20 fl oz).
Left out:
- the 14" heart, 16" round, 16" square and pan cookie cakes: a slice of them is nearly always within about 30 Cal of a
  12" round slice of the same dough, so one row per dough and topping is kept;
- the icing table (figures for a 109 g tub of each icing, not a portion);
- rows whose calories are far from 4p + 4c + 9f (more than a third out), counted in `src`.
Allergens: the grid covers egg, milk, peanut, tree nut, soy, wheat, fish, shellfish and sesame. Rows are matched to the grid by
name within the same section; cookies of every size share their flavour's row. Rows the grid doesn't name (most Double
Doozies, non-Original cookie cakes) get contains null. The guide says items may include nuts, tree nuts, milk, egg, soy and
wheat (shared equipment), so those are "may" for every row that doesn't already contain them.

Run: python3 ios/Scripts/intl/us-gac-fetch.py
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
OUT = HERE / 'us-gac-source.json'
# The PDF is a download, kept out of the repo: $PDF_DIR, or the system temp folder
PDF_DIR = pathlib.Path(os.environ.get('PDF_DIR') or tempfile.gettempdir()) / 'us-gac'
PAGE = 'https://www.greatamericancookies.com/'          # its menu links the PDF ("Nutritionals")
# Links on these pages are only followed to these https hosts (a leading dot: any subdomain), redirects included.
HOSTS = {'www.greatamericancookies.com', 'greatamericancookies.com'}
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
COLS = {'lb': 308, 'oz': 326, 'g': 343, 'serv': 361, 'cal': 378, 'calfat': 396, 'f': 413, 'sat': 429, 'trans': 449,
        'chol': 467, 'sodium': 482, 'c': 499, 'fibre': 519, 'sugar': 533, 'p': 550}
GRID = {'egg': 228, 'milk': 245, 'peanut': 262, 'treenut': 279, 'soy': 296, 'wheat': 313, 'fish': 330, 'shellfish': 347, 'sesame': 364}
MAY = ['egg', 'milk', 'peanut', 'soy', 'treenut', 'wheat']
NUM = re.compile(r'^\d+(\.\d+)?$')
# cookie table sub-sections -> (size in the row name, Double Doozie?)
COOKIE_SIZES = {'BIG BITES': ('big bite', False), 'REGULAR COOKIES': ('regular', False), 'COLOSSAL COOKIES': ('colossal', False),
                'REGULAR DOUBLE DOOZIE': ('regular', True), 'BIG BITES DOUBLE DOOZIE': ('big bite', True)}
DOUGHS = ['ORIGINAL', 'DOUBLE FUDGE', 'OATMEAL RAISIN', 'BIRTHDAY CAKE', 'SUGAR']
FILLER = {'WITH', 'W', 'REGULAR', 'COOKIE', 'COOKIES', 'BROWNIE', 'BROWNIES', 'AND', 'THE'}


def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'en-US,en;q=0.9'})
    with safe_fetch.urlopen(req, HOSTS, timeout=60) as r:
        return r.read()


def download():
    html = get(PAGE).decode('utf-8', 'replace')
    links = re.findall(r'https://[^"\'\s>]*GAC-Allergen_Ingred_Nutri_[^"\'\s>]*\.pdf', html)
    links = [u for u in links if safe_fetch.allowed(u, HOSTS)]    # the chain's own host only, so a foreign link can't win the date sort
    if not links:
        raise SystemExit(f'No GAC-Allergen_Ingred_Nutri PDF linked from {PAGE}')
    url = sorted(set(links), key=lambda u: re.findall(r'/(\d{4})/(\d{2})/', u) or [('0', '0')])[-1]
    PDF_DIR.mkdir(parents=True, exist_ok=True)
    path = safe_fetch.pdf_path(PDF_DIR, url)      # one plain .pdf name inside PDF_DIR, never a decoded path
    path.write_bytes(get(url))                    # get() opens https on HOSTS only
    return url, path


def lines(page):
    ws = sorted(page.get_text('words'), key=lambda w: (w[1] + w[3]) / 2)
    out = []
    for w in ws:
        y = (w[1] + w[3]) / 2
        if out and y - out[-1]['y'] < 2:
            out[-1]['w'].append(w)
        else:
            out.append({'y': y, 'w': [w]})
    for ln in out:
        ln['w'].sort(key=lambda w: w[0])
    return out


def clean(t):
    t = re.sub(r'[®™©]', '', t).replace('’', "'").replace('CHOCOLTE', 'CHOCOLATE')
    t = re.sub(r'(RAISIN|FUDGE)(COOKIE|\d)', r'\1 \2', t).replace('SQUAREWITH', 'SQUARE WITH')
    return re.sub(r'\s+', ' ', t).strip()


def nice(t):
    t = clean(t).title()
    t = re.sub(r"'S\b", "'s", t).replace("M&M'S", "M&M's").replace("M&M'S", "M&M's").replace("M&Ms", "M&M's")
    return re.sub(r'\b(With|And|Of)\b', lambda m: m.group(1).lower(), t)


def key(name):
    words = re.findall(r"[A-Z0-9&]+", clean(name).upper().replace("'S", ''))
    return frozenset(w for w in words if w not in FILLER)


def grams(v):
    """The serving weight, unless it can't be right (more than 9 Cal a gram: a copy slip in the table)."""
    g = v.get('g')
    return f' ({num(g)} g)' if g and g * 9 >= v.get('cal', 0) else ''


def num(x):
    return None if x is None else int(x) if x == int(x) else x


def table(doc):
    """The nutrition pages as rows: (x of the label, label, {column: value})."""
    rows = []
    for page in doc:
        if 'CALORIES (kcal)' not in page.get_text():
            continue
        lns = []
        for ln in lines(page):
            if ln['y'] < 105:
                continue
            label = [w for w in ln['w'] if w[0] < 300]
            vals = {}
            for w in ln['w']:
                if w[0] >= 300 and NUM.match(w[4]):
                    col = min(COLS, key=lambda k: abs(COLS[k] - w[0]))
                    if abs(COLS[col] - w[0]) < 9:
                        vals[col] = float(w[4])
            lns.append({'y': ln['y'], 'x': label[0][0] if label else None, 'label': clean(' '.join(w[4] for w in label)), 'v': vals})
        for ln in [l for l in lns if not l['label'] and l['v']]:
            near = [l for l in lns if l['label'] and abs(l['y'] - ln['y']) <= 7 and not (set(l['v']) & set(ln['v']))
                    and l['x'] is not None and l['x'] > 120]
            if near:
                min(near, key=lambda l: abs(l['y'] - ln['y']))['v'].update(ln['v'])
        rows += [(l['x'], l['label'], l['v']) for l in lns if l['label']]
    return rows


def grid(doc):
    """The allergen grid: {(section, name key): [allergens]}."""
    out, sect = {}, ''
    for page in list(doc)[:2]:
        for ln in lines(page):
            if ln['y'] < 105:
                continue
            first = ln['w'][0]
            name = clean(' '.join(w[4] for w in ln['w'] if w[0] < 225))
            if first[0] < 90:
                sect = name
                continue
            marks = [w[0] for w in ln['w'] if w[4] == 'X']
            out.setdefault((sect, key(name)), sorted({k for x in marks for k, gx in GRID.items() if abs(gx - x) < 8}))
    return out


def cookie_cake(label, dough, v):
    """A cookie-cake row: (name, serve) or None for the shapes left out."""
    rest = label[len(dough):].strip() if label.startswith(dough) else label
    mm, dd = "M&M" in rest.upper(), 'DOUBLE DOOZIE' in rest
    base = f"{nice(dough)} {'Double Doozie ' if dd else ''}Cookie"
    g = grams(v)
    if 'BY-THE-SLICE' in rest:
        name, serve = f'{base} Cake (by the slice)', f'1 slice{g}'
    elif 'CARD' in rest:
        name, serve = f'{base} Card', f'1 cookie card{g}'
    elif '12"' in rest:
        name, serve = f'{base} Cake (12" round, 1 slice)', f'1 slice{g}'
    else:
        return None
    if mm:
        name = re.sub(r'^(.*?)( \(.*\))?$', lambda m: f"{m.group(1)} with M&M's{m.group(2) or ''}", name)
    return name, serve


def rows_from(table_rows):
    items, sect, sub, pending, dropped, shapes = [], '', '', None, [], 0

    def add(name, cat, serve, v, gsects, gname):
        if not all(k in v for k in ('cal', 'p', 'c', 'f')):
            dropped.append(name)
            return
        items.append({'name': name, 'cat': cat, 'serve': serve, 'cal': num(v['cal']), 'kj': None, 'p': num(v['p']), 'c': num(v['c']),
                      'f': num(v['f']), 'sat': num(v.get('sat')), 'sugar': num(v.get('sugar')), 'fibre': num(v.get('fibre')),
                      'sodium': num(v.get('sodium')), 'salt': None, '_grid': (gsects, gname), 'vg': None, 'meat': None})

    for x, label, v in table_rows:
        if x < 56:
            if label.startswith('This information'):
                break
            sect, sub = label, ''
            continue
        if x < 100:
            sub = label
            continue
        if not v:
            continue
        g = grams(v)
        if sect == 'COOKIES' and sub in COOKIE_SIZES:
            size, dd = COOKIE_SIZES[sub]
            n = nice(label)
            if dd:
                add(f'{n} Double Doozie ({size})', 'sweet', f'1 cookie sandwich{g}', v, ['OTHER'], f'{label} COOKIE DOUBLE DOOZIE')
            else:
                add(f"{n}{'' if re.search(r'Cookie\b', n) else ' Cookie'} ({size})", 'sweet', f'1 cookie{g}', v, ['COOKIES'], label)
        elif sect == 'COOKIES':                         # cookie cups, frosted cookie
            n = re.sub(r'(?i) (white|fudge|chocolate) icing$', lambda m: f' ({m.group(1).lower()} icing)', nice(label))
            n = re.sub(r'(?i) regular$', ' (regular)', n)
            add(n, 'sweet', f'1 serving{g}', v, ['OTHER'], label)
        elif sect == 'BROWNIES':
            add(f'{nice(label)} Brownie', 'sweet', f'1 brownie{g}', v, ['BROWNIES'], label)
        elif sect == 'COOKIE CAKES':
            dough = next((d for d in DOUGHS if sub.startswith(d)), sub)
            got = cookie_cake(label, dough, v)
            if not got:
                shapes += 1
                continue
            add(got[0], 'sweet', got[1], v, ['COOKIE CAKES'], label)
        elif sect == 'BLENDED DRINKS':
            add(f'{nice(label)} Blended Drink', 'drink', f"{num(v.get('oz'))} fl oz", v, ['BLENDED DRINKS'], label)
        elif sect == 'BEVERAGES':
            n = re.sub(r'(?i),? fountain$', '', nice(label))
            add(n, 'drink', f"{num(v.get('oz'))} fl oz", v, [], label)
        # ICING: a tub's figures, left out
    return items, dropped, shapes


def main():
    url, path = download()
    doc = pymupdf.open(path)
    edition = re.search(r'(January|February|March|April|May|June|July|August|September|October|November|December) \d{4}',
                        ' '.join(p.get_text() for p in doc))
    allergens = grid(doc)
    items, dropped, shapes = rows_from(table(doc))
    kept, seen, matched = [], set(), 0
    for r in items:
        gsects, gname = r.pop('_grid')
        if r['name'].lower() in seen:
            continue
        est = 4 * r['p'] + 4 * r['c'] + 9 * r['f']
        if (not r['cal'] and r['cat'] != 'drink') or r['cal'] and abs(est - r['cal']) > r['cal'] / 3 and abs(est - r['cal']) > 15:
            dropped.append(r['name'])
            continue
        seen.add(r['name'].lower())
        got = next((allergens[(s, key(gname))] for s in gsects if (s, key(gname)) in allergens), None)
        matched += got is not None
        r['contains'] = got
        r['may'] = [a for a in MAY if a not in (got or [])] if r['cat'] != 'drink' or got is not None else None
        kept.append(r)
    src = (f"Great American Cookies Allergen, Ingredient & Nutrition guide (US), {edition.group(0) if edition else 'undated'} edition "
           f"({url.rsplit('/', 1)[1]}). Cookies in each size, Double Doozies, cookie cups, brownies, cookie cakes by the slice, cookie "
           f"cards and a slice of a 12\" round cookie cake; blended and fountain drinks. Left out: {shapes} other cookie-cake shapes "
           "(14\" heart, 16\" round and square, pan: a slice is close to a 12\" round slice) and the icing tubs. Allergens from the "
           "guide's grid where it names the item (others not stated); items may include nuts, tree nuts, milk, egg, soy and wheat "
           "(shared equipment)")
    if dropped:
        src += f"; {len(dropped)} row(s) whose calories don't match their macros ({', '.join(dropped[:4])})"
    out = {'chain': 'us-gac', 'name': 'Great American Cookies', 'how': 'Official nutrition guide (PDF)', 'url': url,
           'src': src + '.', 'checked': date.today().isoformat(), 'energy': 'cal', 'halal': False, 'covers': sorted(GRID), 'items': kept}
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'Great American Cookies: {len(kept)} items ({matched} with allergens), {len(dropped)} dropped {dropped}, {shapes} cake shapes left out')


if __name__ == '__main__':
    main()
