#!/usr/bin/env python3
"""Wetzel's Pretzels (US): the "Nutrition Info" and limited-time "LTO Nutrition" PDFs linked from wetzels.com/nutrition,
saved as us-wetzels-source.json.

Both are plain tables (Nutrition Info Reference v.061325, i.e. 13 Jun 2025; the LTO sheet Reference v.100826, 8 Oct 2026,
Cat in the Hat promotion): item, serving weight (g), size, then calories, fat, saturated fat, trans fat, cholesterol, sodium,
carbs, fibre, sugars, added sugars and protein. Each table row is one line of text on the page, so rows are read by position:
words on the same line are grouped, and a line whose last eleven cells are numbers is an item. Lines with no numbers are the
section headings (Pretzels, Bitz, Loaded Bitz, Dogs & Bites, Stickz, Twistz, Dips, Beverages...).

Pretzels with and without butter or salt stay as the guide gives them; drink sizes (Regular 22 oz, Large 32 oz, X-Large
44 oz) are rows of their own. Dips are cat "extra".

Left out: rows whose calories are far from 4p + 4c + 9f (more than a third out), counted in `src`.
Allergens: these sheets have no allergen columns (allergens are in a separate "Food Allergies and Sensitivities" sheet), so
contains/may are null for every item.

Run: python3 ios/Scripts/intl/us-wetzels-fetch.py
"""
import json
import os
import pathlib
import re
import tempfile
import urllib.request
from datetime import date

import pymupdf

HERE = pathlib.Path(__file__).parent
OUT = HERE / 'us-wetzels-source.json'
PDF_DIR = pathlib.Path(os.environ.get('PDF_DIR') or tempfile.gettempdir()) / 'us-wetzels'
PAGE = 'https://www.wetzels.com/nutrition'
PDFS = ['https://www.wetzels.com/assets/pdf/Nutrition-Info.pdf', 'https://www.wetzels.com/assets/pdf/LTO-Nutrition.pdf']
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
NUM = re.compile(r'^\d+(\.\d+)?$')
KEYS = ['cal', 'f', 'sat', 'trans', 'chol', 'sodium', 'c', 'fibre', 'sugar', 'added', 'p']
MEAT = {'Bacon Ranch Loaded Bitz': ['pork'], 'Jalaroni': ['pork'], 'Pepperoni Twist': ['pork']}   # the guide doesn't say what its hot dogs are


def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'en-US,en;q=0.9'})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def lines(path, tol=3):
    """Each text line of the PDF as a list of (x, text) cells, words less than 4 pt apart joined."""
    for page in pymupdf.open(path):
        rows = {}
        for x0, y0, x1, y1, t, *_ in page.get_text('words'):
            yc = (y0 + y1) / 2
            key = next((k for k in rows if abs(k - yc) < tol), yc)
            rows.setdefault(key, []).append((x0, x1, t))
        for k in sorted(rows):
            cells = []
            for x0, x1, t in sorted(rows[k]):
                if cells and x0 - cells[-1][1] < 4:
                    cells[-1] = [cells[-1][0], x1, cells[-1][2] + ' ' + t]
                else:
                    cells.append([x0, x1, t])
            yield [(c[0], c[2].strip()) for c in cells if c[2].strip()]


def num(s):
    v = float(s)
    return int(v) if v == int(v) else v


def cat_of(sect, name):
    if sect.startswith('Dips'):
        return 'extra'
    if sect.startswith('Beverages') or 'Freeze' in name or 'Lemonade' in name:
        return 'drink'
    if re.search(r'Almond Crunch|Cin-A-Bitz|Cinnamon|Churro|S.mores', name):
        return 'sweet'
    return 'main'


def name_of(n, sect, size):
    n = re.sub(r'\s+', ' ', n).strip()
    if sect.startswith('Dips'):
        return f'{n} Dip' if not re.search(r'sauce|glaze|dip', n, re.I) else n
    if sect.startswith('Loaded Bitz') and 'Bitz' not in n:
        n += ' Loaded Bitz'
    n = n.replace('Dr.Coco', 'Dr. Coco').replace('Dr.Pepper', 'Dr Pepper').replace('Mt.Dew', 'Mountain Dew')
    m = re.match(r'^(.*?) - (.*?)(?: \((Regular|Large|X-Large)\))?$', n)
    if m and re.match(r'^(Frozen Granita|Frozen Lemonade|Lemonade|ICEE)$', m.group(1)):
        what = {'Lemonade': 'Lemonade', 'ICEE': 'ICEE'}.get(m.group(1), m.group(1))
        n = f'{m.group(2)} {what}' if m.group(1) in ('Lemonade', 'ICEE') else f'{m.group(1)} - {m.group(2)}'
        if m.group(1) == 'Lemonade' and m.group(2) == 'Original':
            n = 'Lemonade'
        if m.group(1) == 'Frozen Lemonade':
            n = 'Frozen Lemonade' if m.group(2) == 'Original' else f'{m.group(2)} Frozen Lemonade'
        if m.group(1) == 'Frozen Granita':
            n = f'{m.group(2)} Frozen Granita'
        if m.group(3):
            n += f' ({m.group(3).lower()}, {size})'
        return n
    m = re.match(r'^(.*) \((Regular|Large|X-Large)\)$', n)
    if m:
        return f'{m.group(1)} ({m.group(2).lower()}, {size})'
    return n


def main():
    PDF_DIR.mkdir(parents=True, exist_ok=True)
    items, dropped, seen, editions = [], [], set(), []
    for url in PDFS:
        path = PDF_DIR / url.rsplit('/', 1)[1]
        path.write_bytes(get(url))
        sect = ''
        for cells in lines(path):
            text = ' '.join(t for _, t in cells)
            m = re.search(r'Reference v\.(\d{6})', text)
            if m and m.group(1) not in editions:
                editions.append(m.group(1))
            nums = [t for _, t in cells[-11:]]
            if len(cells) >= 13 and all(NUM.match(t) for t in nums) and not NUM.match(cells[0][1]):
                v = dict(zip(KEYS, (num(t) for t in nums)))
                mid = [t for x, t in cells[1:-11]]
                size = next((re.sub(r'fl\.\s*oz', 'fl oz', t) for t in mid if re.search(r'oz|each|bag|serving', t)), '1 serving')
                grams = next((t.replace(' g', '') for t in mid if re.match(r'^\d+( g)?$', t)), None)
                name = name_of(cells[0][1], sect, size)
                if name.lower() in seen:
                    continue
                est = 4 * v['p'] + 4 * v['c'] + 9 * v['f']
                if abs(est - v['cal']) > v['cal'] / 3 and abs(est - v['cal']) > 15:
                    dropped.append(name)
                    continue
                seen.add(name.lower())
                cat = cat_of(sect, name)
                serve = size if cat in ('drink', 'extra') else f"{size}{f' ({grams} g)' if grams else ''}"
                items.append({'name': name, 'cat': cat, 'serve': serve, 'cal': v['cal'], 'kj': None, 'p': v['p'], 'c': v['c'],
                              'f': v['f'], 'sat': v['sat'], 'sugar': v['sugar'], 'fibre': v['fibre'], 'sodium': v['sodium'],
                              'salt': None, 'contains': None, 'may': None, 'vg': None, 'meat': MEAT.get(name)})
            elif len(cells) == 1 and not re.search(r'\d', text) and len(text) < 50:
                sect = text
    ed = [f'20{e[4:]}-{e[:2]}-{e[2:4]}' for e in editions]
    src = (f"Wetzel's Pretzels Nutrition Info (reference {ed[0] if ed else '?'}) and LTO Nutrition sheet ({ed[1] if len(ed) > 1 else '?'}), "
           "the PDFs linked from wetzels.com/nutrition. Allergens left out: they are in a separate sheet without nutrition figures")
    if dropped:
        src += f"; {len(dropped)} row(s) whose calories don't match their macros left out ({', '.join(dropped[:6])})"
    out = {'chain': 'us-wetzels', 'name': "Wetzel's Pretzels", 'how': 'Official nutrition guide (PDF)', 'url': PAGE, 'src': src + '.',
           'checked': date.today().isoformat(), 'energy': 'cal', 'halal': False, 'items': items}
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f"Wetzel's Pretzels: {len(items)} items, {len(dropped)} dropped (editions {', '.join(ed)})")


if __name__ == '__main__':
    main()
