#!/usr/bin/env python3
"""Shipley Do-Nuts (US): the "Nutritional Information" PDF linked from shipleydonuts.com (the 2022 guide, its only one, still
linked from the home page and menu in Dec 2026), saved as us-shipley-source.json.

The PDF (/2022-Nutritional-Website.pdf, created 14 Sep 2022) is a two-page table under centred section headings (Kolaches,
Do-Nuts, Assorted, Cake Do-Nuts, Drinks). Within a section, a line with no figures names a group ("Filled", "Iced",
"Blueberry", "Coffee - Regular") and the indented lines under it are the items, or the sizes of a drink. Each row is: name,
serving size, calories, calories from fat, fat, saturated fat, trans fat, cholesterol, sodium, carbs, fibre, sugars, protein.
Rows are read by position: words on the same text line are grouped, and a line ending in eleven numbers is an item.

Names are built from the group and the item: "Do-Nut Holes" / "Glazed" -> "Glazed Do-Nut Holes (1 dozen)", "Cake" / "Chocolate
Iced" -> "Chocolate Iced Cake Do-Nut", "Hot Chocolate" / "12 Fl. Oz." -> "Hot Chocolate (12 fl oz)". A few drink rows are
given unrounded (5.25 g protein); they are rounded to whole grams (one decimal for fat under 5 g).

Left out: rows whose calories are far from 4p + 4c + 9f (more than a third out), counted in `src`.
Allergens: the guide only says "Products may contain wheat, soy, milk, eggs and walnuts", so contains/may are null.

Run: python3 ios/Scripts/intl/us-shipley-fetch.py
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
OUT = HERE / 'us-shipley-source.json'
PDF_DIR = pathlib.Path(os.environ.get('PDF_DIR') or tempfile.gettempdir()) / 'us-shipley'
SITE = 'https://shipleydonuts.com/'
PDF = 'https://shipleydonuts.com/2022-Nutritional-Website.pdf'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
NUM = re.compile(r'^\d+(\.\d+)?$')
KEYS = ['cal', 'fatcal', 'f', 'sat', 'trans', 'chol', 'sodium', 'c', 'fibre', 'sugar', 'p']
SECTIONS = ('Kolaches', 'Do-Nuts', 'Assorted', 'Cake Do-Nuts', 'Drinks')
TYPOS = {'Chery': 'Cherry', 'Cocoanut': 'Coconut', 'Carmel': 'Caramel', 'Cinn.': 'Cinnamon', ' w/ ': ' with ', ' - ': ' ',
         ' (Devil Food)': ''}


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


def fix(s):
    for wrong, right in TYPOS.items():
        s = s.replace(wrong, right)
    return s


def rnd(k, v):
    if k in ('f', 'sat', 'trans') and v < 5:
        v = round(v * 2) / 2
        return int(v) if v == int(v) else v
    return int(round(v))


def singular(n):
    return re.sub(r'(Fritter|Claw|Beignet|Roll|Bar)s$', r'\1', n)


def name_of(sect, group, item, size):
    oz = re.sub(r'(?i)(\d+)\s*oz', r'\1 oz', size)
    if sect == 'Kolaches':
        return f'{item} Kolache'
    if sect == 'Do-Nuts':
        if group == 'Do-Nut Holes':
            return f'{item} Do-Nut Holes (1 dozen)'
        return f'{item} Do-Nut'
    if sect == 'Assorted':
        return singular(item)
    if sect == 'Cake Do-Nuts':
        return f'{item} {group} Cake Do-Nut' if group != 'Cake' else f'{item} Cake Do-Nut'
    # Drinks
    if group in ('Coffee Regular', 'Cold Brew Bold Black', 'Cold Brew Salted Caramel'):
        what = 'Coffee' if group.startswith('Coffee') else group
        return f'{what} ({item.lower()}, {oz})'
    if group == 'Hot Chocolate':
        return f'Hot Chocolate ({oz})'
    if group == 'Smoothie':
        return f'{item} Smoothie ({oz})'
    if group == 'Milk':
        return f"{item.replace(' Mix', ' Milk')} ({oz})"
    return f'{item} ({oz})'


def main():
    PDF_DIR.mkdir(parents=True, exist_ok=True)
    path = PDF_DIR / '2022-Nutritional-Website.pdf'
    path.write_bytes(get(PDF))
    meta = pymupdf.open(path).metadata.get('creationDate') or ''
    edition = f'{meta[2:6]}-{meta[6:8]}-{meta[8:10]}' if meta.startswith('D:') else '2022'
    items, dropped, seen = [], [], set()
    sect = group = ''
    for cells in lines(path):
        text = ' '.join(t for _, t in cells)
        if len(cells) == 1 and fix(text) in SECTIONS:
            sect, group = fix(text), ''
            continue
        nums = [t for _, t in cells[-11:]]
        if len(cells) == 13 and all(NUM.match(t) for t in nums):
            raw = {k: float(t) for k, t in zip(KEYS, nums)}
            v = {k: rnd(k, x) for k, x in raw.items()}
            item, size = fix(cells[0][1]), cells[1][1]
            if cells[0][0] < 57:
                group = ''           # an item at the group's indent: no group
            name = name_of(sect, group, item, size)
            if name.lower() in seen:
                continue
            est = 4 * v['p'] + 4 * v['c'] + 9 * v['f']
            if abs(est - v['cal']) > v['cal'] / 3 and abs(est - v['cal']) > 15:
                dropped.append(name)
                continue
            seen.add(name.lower())
            cat = 'drink' if sect == 'Drinks' else 'breakfast' if sect == 'Kolaches' else 'sweet'
            serve = {'1 Ea.': '1 each', '1 Dz.': '1 dozen'}.get(size, re.sub(r'(?i)(\d+)\s*oz', r'\1 fl oz', size))
            meat = ['pork'] if re.search(r'Sausage|Ham', item) else None
            items.append({'name': name, 'cat': cat, 'serve': serve, 'cal': v['cal'], 'kj': None, 'p': v['p'], 'c': v['c'], 'f': v['f'],
                          'sat': v['sat'], 'sugar': v['sugar'], 'fibre': v['fibre'], 'sodium': v['sodium'], 'salt': None,
                          'contains': None, 'may': None, 'vg': None, 'meat': meat})
        elif len(cells) == 1 and sect and not re.search(r'\d|\(', text) and cells[0][0] < 70:
            group = fix(text)
    src = (f"Shipley Do-Nuts Nutritional Information (the 2022 guide, PDF created {edition}), linked from the shipleydonuts.com home page "
           "as its current guide; newer menu items aren't in it. Allergens left out: the guide only gives a general may-contain line")
    if dropped:
        src += f"; {len(dropped)} row(s) whose calories don't match their macros left out ({', '.join(dropped[:6])})"
    out = {'chain': 'us-shipley', 'name': 'Shipley Do-Nuts', 'how': 'Official nutrition guide (PDF)', 'url': PDF, 'src': src + '.',
           'checked': date.today().isoformat(), 'energy': 'cal', 'halal': False, 'items': items}
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'Shipley Do-Nuts: {len(items)} items, {len(dropped)} dropped (edition {edition})')


if __name__ == '__main__':
    main()
