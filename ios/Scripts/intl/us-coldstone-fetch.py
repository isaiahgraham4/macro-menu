#!/usr/bin/env python3
"""Cold Stone Creamery (US): the three nutrition PDFs linked from coldstonecreamery.com/nutrition, saved as us-coldstone-source.json.

coldstonecreamery.com/nutrition/index.html links its PDFs from /nutrition/pdf/ (a plain request, no browser):
- "CSC_Nutrition Info-Ice Cream_Sorbet.pdf": every ice cream, sorbet and frozen dessert in the four cup sizes (Kids 85 g,
  Like It 142 g, Love It 227 g, Gotta Have It 340 g), reference v.042826 (28 Apr 2026);
- "CSC_Nutrition Info-Mix-ins_Waffles.pdf": mix-ins, cones, bowls and waffle chips, reference v.042826;
- "CSC_Nutrition Info-Cakes_Pies_Novelties.pdf": ice cream cakes (per slice, each size), pies, cupcakes and cookie
  sandwiches, reference v.080723 (7 Aug 2023; it is still the file the site links).

Each is a table: weight, size, calories, fat, saturated fat, trans fat, cholesterol, sodium, carbs, fibre, sugars, added
sugars, protein. Figures are read by position (each number goes to the column whose x it sits under). In the ice cream table
the flavour name sits beside the middle of its four size rows (and sometimes runs onto a second line), so each flavour is the
four rows from its Kids row on, named after the text beside them.

Rows: ice creams and sorbets as "<flavour> (<size>)"; mix-ins (cat extra, with the guide's portion, e.g. 2 cookies); cones and
bowls (extra); waffle chips (sweet); cakes as one slice of each size, named with the size; pies as one slice of a 9" pie.
The guide has no Signature Creations, shakes or drinks, so there are none here.
Allergens: the nutrition PDFs list none (allergens are in a separate "Food Allergies and Sensitivities" sheet in prose),
so contains/may are null for every item.
Left out: rows whose calories are far from 4p + 4c + 9f (more than a third out), counted in `src`.

Run: python3 ios/Scripts/intl/us-coldstone-fetch.py
"""
import json
import os
import pathlib
import re
import tempfile
import urllib.parse
import urllib.request
from datetime import date

import pymupdf

HERE = pathlib.Path(__file__).parent
OUT = HERE / 'us-coldstone-source.json'
# The PDFs are downloads, kept out of the repo: $PDF_DIR, or the system temp folder
PDF_DIR = pathlib.Path(os.environ.get('PDF_DIR') or tempfile.gettempdir()) / 'us-coldstone'
PAGE = 'https://www.coldstonecreamery.com/nutrition/index.html'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
FILES = {'icecream': 'CSC_Nutrition Info-Ice Cream_Sorbet.pdf', 'mixins': 'CSC_Nutrition Info-Mix-ins_Waffles.pdf',
         'cakes': 'CSC_Nutrition Info-Cakes_Pies_Novelties.pdf'}
# x of each column's numbers (left edge) in each PDF
COLS = {
    'icecream': {'g': 220, 'cal': 303, 'f': 330, 'sat': 356, 'trans': 379, 'chol': 405, 'sodium': 430, 'c': 455, 'fibre': 483,
                 'sugar': 506, 'added': 531, 'p': 558},
    'mixins': {'g': 248, 'cal': 298, 'f': 325, 'sat': 350, 'trans': 376, 'chol': 401, 'sodium': 425, 'c': 452, 'fibre': 478,
               'sugar': 502, 'added': 528, 'p': 554},
    'cakes': {'serv': 213, 'g': 234, 'cal': 314, 'f': 340, 'sat': 364, 'trans': 389, 'chol': 412, 'sodium': 434, 'c': 460,
              'fibre': 486, 'sugar': 508, 'added': 532, 'p': 558},
}
NUM = re.compile(r'^\d+(\.\d+)?$')
SIZES = ['Kids', 'Like It', 'Love It', 'Gotta Have It']
HEADERS = {'Ice Cream', 'Sorbet', 'Frozen Dessert', 'Frozen Yogurt'}
CAKE_SIZE = {'Petite': 'petite cake', 'Sm Round': 'small round cake', 'Lrg Round': 'large round cake',
             'Sm Rectangle': 'small rectangle cake', 'Lrg Rectangle': 'large rectangle cake', '8 Layer': '8 layer cake', '9"': '9" pie'}


def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'en-US,en;q=0.9'})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def download():
    html = get(PAGE).decode('utf-8', 'replace')
    PDF_DIR.mkdir(parents=True, exist_ok=True)
    out = {}
    for key, name in FILES.items():
        if name not in html:
            raise SystemExit(f'{name} is no longer linked from {PAGE}')
        path = PDF_DIR / name
        path.write_bytes(get(urllib.parse.urljoin(PAGE, 'pdf/' + urllib.parse.quote(name))))
        out[key] = path
    return out


def lines(page):
    """The page's words grouped into lines (by the middle of each word), top to bottom."""
    ws = sorted(page.get_text('words'), key=lambda w: (w[1] + w[3]) / 2)
    out = []
    for w in ws:
        y = (w[1] + w[3]) / 2
        if out and y - out[-1]['y'] < 2.5:
            out[-1]['w'].append(w)
        else:
            out.append({'y': y, 'w': [w]})
    for ln in out:
        ln['w'].sort(key=lambda w: w[0])
    return out


def clean(t):
    t = re.sub(r'[®™©]', '', t).replace('’', "'")
    return re.sub(r'\s+', ' ', t).strip()


def values(ln, cols, xmin):
    """{column: number} for the numbers on a line right of xmin."""
    v = {}
    for w in ln['w']:
        if w[0] < xmin or not NUM.match(w[4]):
            continue
        col = min(cols, key=lambda k: abs(cols[k] - w[0]))
        if abs(cols[col] - w[0]) < 16:
            v[col] = float(w[4])
    return v


def text(ln, xmax):
    return clean(' '.join(w[4] for w in ln['w'] if w[0] < xmax))


def num(x):
    return None if x is None else int(x) if x == int(x) else x


def row(name, cat, serve, v):
    return {'name': name, 'cat': cat, 'serve': serve, 'cal': num(v.get('cal')), 'kj': None,
            'p': num(v.get('p')), 'c': num(v.get('c')), 'f': num(v.get('f')), 'sat': num(v.get('sat')),
            'sugar': num(v.get('sugar')), 'fibre': num(v.get('fibre')), 'sodium': num(v.get('sodium')), 'salt': None,
            'contains': None, 'may': None, 'vg': None, 'meat': None}


def ice_creams(path):
    cols = COLS['icecream']
    out, groups = [], []           # groups: [size rows, name parts, y of the last size row]; a flavour can run onto the next page
    for page in pymupdf.open(path):
        for ln in lines(page):
            if ln['y'] < 60 or ln['y'] > 740:      # the page title and footer
                continue
            t = clean(' '.join(w[4] for w in ln['w'] if 236 < w[0] < 300))
            size = next((s for s in SIZES if t.lower() == s.lower()), None)
            if size:
                if size == 'Kids' or not groups:
                    groups.append([[], [], 0])
                groups[-1][0].append((size, values(ln, cols, 210)))
                groups[-1][2] = ln['y']
            nm = text(ln, 210)
            # a name line belongs to the open flavour while it still lacks sizes (or wraps right after its last row)
            if groups and nm and nm not in HEADERS and (len(groups[-1][0]) < 4 or ln['y'] - groups[-1][2] < 12):
                groups[-1][1].append(nm)
    for sizes, parts, _ in groups:
        name = clean(' '.join(parts))
        if name and not re.search(r'(?i)ice cream|sorbet|almondmilk|yogurt', name):
            name += ' Ice Cream'          # "Pumpkin Spice Latte", "Double Chocolate Malt" are ice cream flavours
        if not name or len(sizes) != 4:
            print(f'  ice cream: skipped a group ({name!r}, {len(sizes)} sizes)')
            continue
        for size, v in sizes:
            out.append(row(f'{name} ({size})', 'sweet', f"{size} ({num(v.get('g'))} g)", v))
    return out


def mixins(path):
    cols = COLS['mixins']
    out, sect = [], ''
    for page in pymupdf.open(path):
        for ln in lines(page):
            if ln['y'] < 140 or ln['y'] > 740:
                continue
            nm = text(ln, 230)
            v = values(ln, cols, 230)
            if not v:
                if nm in ('Mix-ins', 'Cone Products', 'Waffle Products'):
                    sect = nm
                continue
            portion = re.search(r'\((\d+ \w+)\)', ' '.join(w[4] for w in ln['w'] if 230 < w[0] < 290))
            serve = f"1 serving ({num(v.get('g'))} g{', ' + portion.group(1) if portion else ''})"
            if sect == 'Mix-ins':
                cat = 'extra'
                name = nm if re.search(r'(?i)mix-?in', nm) else f'{nm} (mix-in)'
            else:
                cat = 'sweet' if re.search(r'(?i)waffle chips', nm) else 'extra'
                name = nm
            out.append(row(name, cat, serve, v))
    return out


def cakes(path):
    cols = COLS['cakes']
    out, sect, pending = [], '', None
    for page in pymupdf.open(path):
        for ln in lines(page):
            if ln['y'] < 140 or ln['y'] > 740:
                continue
            nm = text(ln, 205)
            v = values(ln, cols, 205)
            size = clean(' '.join(w[4] for w in ln['w'] if 250 < w[0] < 300 and not (w[0] < 262 and NUM.match(w[4]))))
            if not v:
                if nm in ('Signature Cakes', 'Pies', 'Cupcakes', 'Cookie Sandwiches'):
                    sect = nm
                elif nm and pending:           # a name printed just below its figures
                    out.append(make_cake(nm, sect, *pending))
                    pending = None
                continue
            if not nm:
                pending = (size, v)
                continue
            out.append(make_cake(nm, sect, size, v))
    return [r for r in out if r]


def make_cake(nm, sect, size, v):
    g, serv = num(v.get('g')), num(v.get('serv'))
    if sect == 'Cupcakes':
        if re.search(r'(?i)cups$', nm):
            return row(re.sub(r'(?i)cups$', 'Cup', nm), 'sweet', f'1 cup ({g} g)', v)
        return row(f'{nm} Cupcake', 'sweet', f'1 cupcake ({g} g)', v)
    if sect == 'Cookie Sandwiches':
        return row(f'{nm} Cookie Sandwich', 'sweet', f'1 sandwich ({g} g)', v)
    what = CAKE_SIZE.get(size)
    if not what:
        print(f'  cakes: unknown size {size!r} for {nm!r}')
        return None
    return row(f'{nm} ({what}, 1 slice)', 'sweet', f'1 slice ({g} g), {serv} per cake', v)


def main():
    pdfs = download()
    items = ice_creams(pdfs['icecream']) + mixins(pdfs['mixins']) + cakes(pdfs['cakes'])
    kept, dropped, seen = [], [], set()
    for r in items:
        if None in (r['cal'], r['p'], r['c'], r['f']) or r['name'].lower() in seen:
            dropped.append(r['name'])
            continue
        if not r['cal']:
            continue                  # a 0-calorie sprinkle (cinnamon, Tajin)
        est = 4 * r['p'] + 4 * r['c'] + 9 * r['f']
        if abs(est - r['cal']) > r['cal'] / 3 and abs(est - r['cal']) > 15:
            dropped.append(r['name'])
            continue
        seen.add(r['name'].lower())
        kept.append(r)
    src = ("Cold Stone Creamery nutrition PDFs linked from coldstonecreamery.com/nutrition: Ice Cream, Sorbet and Frozen Dessert "
           "and Mix-ins and Waffle Products (reference v.042826, 28 Apr 2026), Cakes, Pies and Novelties (v.080723, 7 Aug 2023). "
           "Ice creams and sorbets in the four cup sizes; cakes and pies per slice; no Signature Creations, shakes or drinks "
           "(the guides don't list them). No allergens in these tables")
    if dropped:
        src += f"; left out {len(dropped)} row(s) whose calories don't match their macros ({', '.join(dropped[:4])})"
    out = {'chain': 'us-coldstone', 'name': 'Cold Stone Creamery', 'how': 'Official nutrition guide (PDF)', 'url': PAGE,
           'src': src + '.', 'checked': date.today().isoformat(), 'energy': 'cal', 'halal': False, 'items': kept}
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'Cold Stone: {len(kept)} items, {len(dropped)} dropped {dropped}')


if __name__ == '__main__':
    main()
