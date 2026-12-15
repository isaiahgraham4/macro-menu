#!/usr/bin/env python3
"""Marble Slab Creamery (US): the "Allergen, Ingredient & Nutrition" PDF linked from marbleslab.com/nutritionals,
saved as us-marbleslab-source.json.

marbleslab.com/nutritionals links MSC_Allergen_Ingred_Nutri_<date>.pdf (FAT Brands' wp-content uploads; plain request, no browser).
The edition used is dated June 2026 (MSC_Allergen_Ingred_Nutri_6.15.26.pdf). Pages 1-2 are an allergen grid (egg, milk,
peanut, tree nut, soy, wheat, fish, shellfish, sesame and food colours), the middle pages are ingredient statements, and the
last six pages are the nutrition table: serving size (oz, g), servings, fl oz, calories, calories from fat, fat, saturated
fat, trans fat, cholesterol, sodium, carbs, fibre, sugars, protein.

The table is read by position: each number goes to the column it sits under, and a number printed a line off (the PDF
sometimes nudges the calories half a row up or down) goes to the nearest row that is missing that column. Ice creams,
sorbets and the Unlimited Combinations (signature creations) are listed per size: Child (3 oz), Small (6 oz), Regular (9 oz)
and Best Value (12 oz) for ice cream; shakes are Small (12 fl oz) and Regular (20 fl oz); ice cream cakes are per slice
of a 6" cake, an 8" cake or a 1/4 sheet. Mix-ins are 0.5 oz each (cat extra), as are cones and bowls.

Left out:
- the pint and quart rows: their figures are per 1/2-cup serving of the pack, not what is sold;
- cone and bowl rows "dipped & rolled": the PDF cuts the name before the topping (Heath, nuts, Butterfinger or sprinkles),
  so the four rows can't be told apart; and two Unlimited Combinations whose names are cut short ("Butter Pecan Port of",
  "Vanilla Cookie Dough Yo-");
- rows with no calories, and rows whose calories are far from 4p + 4c + 9f (more than a third out), counted in `src`.
Allergens: the grid covers egg, milk, peanut, tree nut, soy, wheat, fish, shellfish and sesame. Rows are matched to the grid by
name within the same section (mix-ins, ice creams, sorbets, cones, shakes, sundaes, cakes, cupcakes); a row with no match gets
contains null. The PDF says every product is made on equipment used for ice cream with milk, peanuts and tree nuts, so those
three are "may" for every row that doesn't already contain them.

Run: python3 ios/Scripts/intl/us-marbleslab-fetch.py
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
OUT = HERE / 'us-marbleslab-source.json'
# The PDF is a download, kept out of the repo: $PDF_DIR, or the system temp folder
PDF_DIR = pathlib.Path(os.environ.get('PDF_DIR') or tempfile.gettempdir()) / 'us-marbleslab'
PAGE = 'https://www.marbleslab.com/nutritionals/'
# Links on these pages are only followed to these https hosts (a leading dot: any subdomain), redirects included.
HOSTS = {'www.marbleslab.com', 'marbleslab.com'}
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
COLS = {'oz': 222, 'g': 244, 'serv': 268, 'floz': 290, 'cal': 313, 'calfat': 336, 'f': 360, 'sat': 383, 'trans': 406,
        'chol': 429, 'sodium': 452, 'c': 475, 'fibre': 499, 'sugar': 522, 'p': 546}
GRID = {'egg': 185, 'milk': 204, 'peanut': 224, 'treenut': 243, 'soy': 262, 'wheat': 281, 'fish': 300, 'shellfish': 319, 'sesame': 338}
MAY = ['milk', 'peanut', 'treenut']
NUM = re.compile(r'^\d+(\.\d+)?$')
SIZE = {'Child': ('child', 'oz'), 'Small': ('small', 'oz'), 'Regular': ('regular', 'oz'), 'Best Value': ('best value', 'oz')}
CAKE = {'6" CAKE': '6" cake', '8" CAKE': '8" cake', '1/4 SHEET CAKE': '1/4 sheet cake'}
# nutrition table section -> allergen grid section
GRID_SECT = {"MIX-IN'S": 'MIX-INS', 'ICE CREAM FLAVORS': 'ICE CREAM', 'SORBET': 'SORBET', 'CONES': 'CONE', 'BOWLS': 'BOWL',
             'SHAKES, HAND-SCOOPED': 'SHAKES', 'SUNDAES': 'SUNDAE', 'ICE CREAM CAKES': 'CAKE', 'OREO COOKIE': 'OREO COOKIE',
             'CUPCAKES': 'CUPCAKE'}
FILLER = {'CHUNKS', 'CHUNK', 'TOPPING', 'IQF', 'FRESH', 'FLAKES', 'CAKE', 'SHAKE', 'CUPCAKE', 'CUPCAKES', 'REGULAR', 'CHILD', 'SUNDAE',
          'CHOCOLATE', 'SYRAWBERRY', 'STRAWBERRY', 'SHORT', 'SHORTCAKE', 'N', 'AND', 'THE', 'MINI', 'CRUSHED', 'BAR'}


def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'en-US,en;q=0.9'})
    with safe_fetch.urlopen(req, HOSTS, timeout=60) as r:
        return r.read()


def download():
    html = get(PAGE).decode('utf-8', 'replace')
    links = re.findall(r'https://[^"\'\s>]*MSC_Allergen_Ingred_Nutri_[^"\'\s>]*\.pdf', html)
    links = [u for u in links if safe_fetch.allowed(u, HOSTS)]    # the chain's own host only, so a foreign link can't win the date sort
    if not links:
        raise SystemExit(f'No MSC_Allergen_Ingred_Nutri PDF linked from {PAGE}')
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
    return re.sub(r'\s+', ' ', re.sub(r'[®™©]', '', t).replace('’', "'")).strip()


def nice(t):
    """"REESE'S® PEANUT BUTTER CUPS" -> "Reese's Peanut Butter Cups"."""
    t = re.sub(r'\bIQF\b', '', clean(t)).title()
    t = re.sub(r"'S\b", "'s", t).replace("M&Ms", "M&M's").replace("M&M'S", "M&M's")
    t = re.sub(r"(?<=\s)'?N'(?=\s)", "'n'", t)               # "COOKIES 'N' CREAM", "COOKIE'S N' CREAM" -> 'n'
    return re.sub(r'\bOf\b', 'of', t)


def key(name):
    words = re.findall(r"[A-Z0-9]+", clean(name).upper().replace("'S", '').replace("’S", ''))
    return frozenset(w[:-1] if len(w) > 3 and w.endswith('S') else w for w in words if w not in FILLER)


def squash(name):
    """"BUBBLE GUM, PINK" and "BUBBLEGUM, PINK" alike."""
    return re.sub(r'[^A-Z]', '', clean(name).upper())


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
            if ln['y'] < 95 or ln['y'] > 742:          # column headings above, page footer below
                continue
            label = [w for w in ln['w'] if w[0] < 215]
            vals = {}
            for w in ln['w']:
                if w[0] >= 215 and NUM.match(w[4]):
                    col = min(COLS, key=lambda k: abs(COLS[k] - w[0]))
                    if abs(COLS[col] - w[0]) < 10:
                        vals[col] = float(w[4])
            lns.append({'y': ln['y'], 'x': label[0][0] if label else None, 'label': clean(' '.join(w[4] for w in label)), 'v': vals})
        # a figure printed off its row goes to the nearest labelled row missing that column
        for ln in [l for l in lns if not l['label'] and l['v']]:
            near = [l for l in lns if l['label'] and abs(l['y'] - ln['y']) <= 7 and not (set(l['v']) & set(ln['v']))
                    and l['x'] is not None and l['x'] > 150 and (l['v'] or len(ln['v']) >= 5)]
            if near:
                min(near, key=lambda l: abs(l['y'] - ln['y']))['v'].update(ln['v'])
        rows += [(l['x'], l['label'], l['v']) for l in lns if l['label']]
    return rows


def grid(doc):
    """The allergen grid: {(section, name key): [allergens]}."""
    out, sect = {}, ''
    for page in list(doc)[:2]:
        for ln in lines(page):
            if ln['y'] < 100:
                continue
            name = clean(' '.join(w[4] for w in ln['w'] if w[0] < 180))
            marks = [w[0] for w in ln['w'] if w[4] == 'X' and w[0] >= 180]
            if not name:
                continue
            if not marks and (name.isupper() and not any(w[0] > 180 for w in ln['w'])) and len(name.split()) <= 4 \
                    and re.match(r'^(MIX-INS|ICE CREAM|SORBET|CONE|BOWL|SHAKES|SUNDAE|CAKE|OREO COOKIE|CUPCAKE)\b', name):
                sect = re.sub(r'\s*\(.*$', '', name)
                continue
            got = sorted({k for x in marks for k, gx in GRID.items() if abs(gx - x) < 8})
            out.setdefault((sect, key(name)), got)
            out.setdefault((sect, squash(name)), got)
    return out


def rows_from(table_rows):
    items, sect, head, dropped = [], '', None, []

    def add(name, cat, serve, v, gname):
        if 'cal' not in v or not all(k in v for k in ('p', 'c', 'f')):
            dropped.append(name)
            return
        items.append({'name': name, 'cat': cat, 'serve': serve, 'cal': num(v['cal']), 'kj': None, 'p': num(v['p']), 'c': num(v['c']),
                      'f': num(v['f']), 'sat': num(v.get('sat')), 'sugar': num(v.get('sugar')), 'fibre': num(v.get('fibre')),
                      'sodium': num(v.get('sodium')), 'salt': None, '_grid': (GRID_SECT.get(sect, ''), gname), 'vg': None, 'meat': None})

    for x, label, v in table_rows:
        if x < 100:                                     # a section heading
            sect = label
            head = None
            continue
        if sect == 'NUTRITIONAL INFORMATION':
            break
        if x < 175 and not v:                           # an item with sizes below it
            head = label
            continue
        if x < 175:                                     # an item on its own row
            name = re.sub(r'\s*\(([^)-]*?)\s*(-[^)]*)?$', lambda m: f' ({m.group(1).strip().lower()})', label)   # "(Fudge - 12" cut off
            if re.search(r'&$|& ROLLED$', name):
                continue
            g = num(v.get('g'))
            if sect == "MIX-IN'S":
                add(f'{nice(name)} (mix-in)', 'extra', f"{num(v.get('floz') or v.get('oz'))} oz", v, name)
            elif sect in ('CONES', 'BOWLS'):
                add(nice(name), 'extra', f'1 {sect[:-1].lower()} ({g} g)', v, name)
            elif sect == 'CUPCAKES':
                add(re.sub(r'(?i)\bcupcakes?\b', '', nice(name)).strip() + ' Cupcake', 'sweet', f'1 cupcake ({g} g)', v, name)
            elif sect == 'OREO COOKIE':
                add(f'Oreo Cookie {nice(name)}', 'sweet', f'1 serving ({g} g)', v, name)
            else:
                add(nice(name), 'sweet', f'1 serving ({g} g)', v, name)
            continue
        if not head:
            continue
        if re.search(r'(\bOF|-|&)$', head):             # name cut short in the PDF
            continue
        if label in ('Pint', 'Quart'):
            continue
        hn = nice(head)
        if sect == 'ICE CREAM FLAVORS':
            hn += ' Ice Cream'
        if sect == 'SHAKES, HAND-SCOOPED':
            add(f'{hn} ({label.lower()})', 'drink', f"{label.lower()} ({num(v.get('floz'))} fl oz)", v, head)
        elif label in SIZE:
            size = SIZE[label][0]
            add(f'{hn} ({size})', 'sweet', f"{size} ({num(v.get('oz'))} oz, {num(v.get('g'))} g)", v, head)
        elif label in CAKE:
            add(f'{hn} ({CAKE[label]}, 1 slice)', 'sweet', f"1 slice ({num(v.get('g'))} g), {num(v.get('serv'))} per cake", v, head)
        else:
            print(f'  unknown size row {label!r} under {head!r}')
    return items, dropped


def main():
    url, path = download()
    doc = pymupdf.open(path)
    edition = re.search(r'(January|February|March|April|May|June|July|August|September|October|November|December) \d{4}', doc[0].get_text())
    allergens = grid(doc)
    items, dropped = rows_from(table(doc))
    kept, seen, matched = [], set(), 0
    for r in items:
        est = 4 * r['p'] + 4 * r['c'] + 9 * r['f']
        if r['name'].lower() in seen:
            continue                  # listed twice in the table
        if not r['cal'] or abs(est - r['cal']) > r['cal'] / 3 and abs(est - r['cal']) > 15:
            dropped.append(r['name'])
            continue
        seen.add(r['name'].lower())
        gsect, gname = r.pop('_grid')
        k = key(gname)
        got = allergens.get((gsect, k), allergens.get((gsect, squash(gname))))
        if got is None and gsect in ('CONE', 'BOWL'):
            got = allergens.get((gsect, key(re.sub(r"^(REGULAR|CHILD'S) ", '', gname) + (' CHOCOLATE' if re.search(r'(WHITE|DARK)$', gname) else ''))))
        matched += got is not None
        r['contains'] = got
        r['may'] = [a for a in MAY if a not in (got or [])]
        kept.append(r)
    src = (f"Marble Slab Creamery Allergen, Ingredient & Nutrition guide (US), {edition.group(0) if edition else 'undated'} edition "
           f"({url.rsplit('/', 1)[1]}). Ice creams, sorbets and signature creations per cup size; shakes small and regular; cakes per slice. "
           "Left out: pint and quart (per-serving figures for packs), 'dipped & rolled' cones and bowls and two creations whose names "
           "the PDF cuts short. Allergens from the guide's grid where the name matches it (others not stated); every item may contain "
           "milk, peanuts and tree nuts (shared equipment)")
    if dropped:
        src += f"; {len(dropped)} row(s) with no calories or calories that don't match their macros ({', '.join(dropped[:4])})"
    out = {'chain': 'us-marbleslab', 'name': 'Marble Slab Creamery', 'how': 'Official nutrition guide (PDF)', 'url': PAGE,
           'src': src + '.', 'checked': date.today().isoformat(), 'energy': 'cal', 'halal': False, 'covers': sorted(GRID), 'items': kept}
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'Marble Slab: {len(kept)} items ({matched} with allergens), {len(dropped)} dropped {dropped}')


if __name__ == '__main__':
    main()
