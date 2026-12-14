#!/usr/bin/env python3
"""Huddle House (US): the "Nutrition" PDF linked in the huddlehouse.com navigation, saved as us-huddlehouse-source.json.

The PDF (Huddle House Nutrition Guide - August 2025, on Huddle House's Storyblok asset bucket) is a five-page table under
section headings (Appetizers, Beverages - Kid's 12 oz, Bowls..., 2 Egg Breakfast Platters - No Sides, Golden Waffles &
Sweet Cakes, Smashed Burgers, Desserts, Dinner Platters, Value Combos, Dressings And Sauces, Kid's menus, Sandwiches, Sides):
item, calories, calories from fat, fat, saturated fat, trans fat, poly- and monounsaturated fat, cholesterol, sodium,
potassium, carbs, fibre, sugars, added sugars, protein. Rows are read by position: words on the same text line are grouped,
each figure goes to the column whose heading it sits under, and an item name that wraps onto a line above or below its
figures (within 12 pt) is joined to it. A blank cell is a zero in this guide (Pepsi has no fat or protein figures).

Drinks come in three sizes, each its own section (Kid's 12 oz, Large 16 oz dine-in, Large 20 oz to go), so each is a row:
"Pepsi (kids, 12 oz)", "Pepsi (large, 16 oz, dine-in)", "Pepsi (large, 20 oz, to go)". After the 20 oz drinks the guide
starts the list again with no heading, at the kid's 12 oz figures; those rows are kept only where they add a drink the kid's
list doesn't have (coffee, peach tea), as "(12 oz)". Platters, burgers, omelets, waffles
and sandwiches under a "- No Sides" heading are without their sides, as the guide gives them (said in `src`).
Dressings and sauces, and "Add -" rows, are cat "extra".

Left out: the catering guide (jan-2024_nutritional_guide_ez-cater.pdf), and rows whose calories are far from 4p + 4c + 9f
(more than a third out), counted in `src`.
Allergens: the guide has none, so contains/may are null.

Run: python3 ios/Scripts/intl/us-huddlehouse-fetch.py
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
OUT = HERE / 'us-huddlehouse-source.json'
PDF_DIR = pathlib.Path(os.environ.get('PDF_DIR') or tempfile.gettempdir()) / 'us-huddlehouse'
SITE = 'https://www.huddlehouse.com/'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
NUM = re.compile(r'^\d+(\.\d+)?$')
# column heading positions on the page (x of each heading's left edge)
COLS = [(241, 'cal'), (294, 'fatcal'), (325, 'f'), (354, 'sat'), (380, 'trans'), (417, 'poly'), (468, 'mono'), (518, 'chol'),
        (578, 'sodium'), (620, 'potassium'), (674, 'c'), (712, 'fibre'), (754, 'sugar'), (792, 'added'), (837, 'p')]
SIZE = {r"Kid.s 12 oz": 'kids, 12 oz', r'^12 oz$': '12 oz', r'Large 16 oz \(DI\)': 'large, 16 oz, dine-in', r'Large 20 oz \(TO\)': 'large, 20 oz, to go'}


def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'en-US,en;q=0.9'})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def lines(path, tol=3):
    """Each text line of the PDF as (page, y, [(x, text)...]), words less than 4 pt apart joined."""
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
            yield page.number, k, [(c[0], c[2].strip()) for c in cells if c[2].strip()]


def guide_pdf():
    html = get(SITE).decode('utf-8', 'ignore')
    links = sorted(set(re.findall(r'https://a\.storyblok\.com/f/\d+/x/[0-9a-f]+/[^"\'\s]*nutritional-guide[^"\'\s]*\.pdf', html)))
    links = [u for u in links if 'cater' not in u]
    if not links:
        raise SystemExit('no nutrition guide link on huddlehouse.com')
    return links[-1]


def cat_of(sect, name):
    s = sect.lower()
    if 'dressings' in s or name.startswith('Add '):
        return 'extra'
    if s.startswith('beverages'):
        return 'drink'
    if 'dessert' in s:
        return 'sweet'
    if re.search(r'sides', s) and 'no sides' not in s or 'appetizers' in s:
        return 'side'
    if re.search(r'breakfast|bowls|omelet|waffle|hashbrowns all|platters - no sides', s) and 'dinner' not in s:
        return 'breakfast'
    if re.search(r'\bEggs?\b|Biscuit|Waffle|Pancake|Breakfast Bowl', name) and 'Smash' not in name:
        return 'breakfast'
    return 'main'


def tidy(name):
    """The guide's "Chicken Wings BBQ Large", "Ham & Cheese Omelet w/ Swiss" -> "BBQ Chicken Wings (large)", "Ham & Cheese Omelet with Swiss"."""
    n = re.sub(r'\s+', ' ', name.replace('®', '')).strip()
    n = re.sub(r'-\s+', '- ', n).replace('Medly', 'Medley').replace(' w/ ', ' with ').replace(' (Side Or Sub)', ' (side)')
    n = re.sub(r"^(.*) \(Kid's\)$", r'Kids \1', n).replace('(No Meat)', '(no meat)')
    n = n.replace('Stuffed Hashbrowns Bacon/ Sausage/Sausage Gravy', 'Stuffed Hashbrowns (bacon, sausage & sausage gravy)')
    n = re.sub(r'^Chicken Wings (BBQ|Buffalo)', r'\1 Chicken Wings', n)
    n = re.sub(r'- No Meat$', ' (no meat)', n).replace(' - Slice', ' (slice)').replace(' To-go', ' (to go)')
    n = re.sub(r'^(Value Smash Burger Combo) (American|Cheddar|Swiss)$', r'\1 (\2)', n)
    n = re.sub(r'^(Big House Breakfast Ranch Platter) (.*)$', r'\1 with \2', n)
    n = re.sub(r' (Large|Small)$', lambda m: f' ({m.group(1).lower()})', n)
    n = re.sub(r'^Add - (.*?) \((\d+)oz\)$', r'\1 (\2 oz, add-on)', n)
    return n


def main():
    PDF_DIR.mkdir(parents=True, exist_ok=True)
    url = guide_pdf()
    path = PDF_DIR / url.rsplit('/', 1)[1]
    path.write_bytes(get(url))
    rows = list(lines(path))
    head = ' '.join(t for pn, y, cells in rows[:6] for _, t in cells)
    m = re.search(r'NUTRITION\s+GUIDE\s+-\s+([A-Z][a-z]+ \d{4})', head)
    edition = m.group(1) if m else '?'
    texts = [(pn, y, cells[0][1]) for pn, y, cells in rows if len(cells) == 1 and cells[0][0] < 50]
    data = [(pn, y, cells) for pn, y, cells in rows if any(x > 230 and NUM.match(t) for x, t in cells)
            and (cells[0][0] < 50 or len(cells) > 3)]
    used = set()
    entries = []
    for pn, y, cells in data:
        name = [cells[0][1]] if cells[0][0] < 50 and not NUM.match(cells[0][1]) else []
        above = [(ty, t) for tp, ty, t in texts if tp == pn and 0 < y - ty <= 12]
        below = [(ty, t) for tp, ty, t in texts if tp == pn and 0 < ty - y <= 12]
        for ty, t in above + below:
            used.add((pn, ty))
        name = [t for _, t in sorted(above)] + name + [t for _, t in sorted(below)]
        v = {}
        for x, t in cells:
            if x > 230 and NUM.match(t):
                col = min(COLS, key=lambda c: abs(c[0] - x))
                if abs(col[0] - x) < 22:
                    v[col[1]] = float(t)
        entries.append((pn, y, ' '.join(name), v))
    # section headings: name-only lines not joined to a row
    heads = [(pn, y, t) for pn, y, t in texts if (pn, y) not in used and not re.match(r'^(The nutrition|resources|based|information|U\.S\.|August)', t)]
    items, dropped, seen, block, last, block12 = [], [], set(), set(), '', False
    for pn, y, name, v in entries:
        sect = max((h for h in heads if (h[0], h[1]) < (pn, y)), default=(0, 0, ''))[2]
        if sect != last:
            block, last = set(), sect
        if sect.startswith('Beverages - Large 20') and block12:
            sect = '12 oz'
        name = tidy(name)
        if not name:
            continue
        if sect.startswith('Beverages - Large 20') and name in block:
            block12, sect = True, '12 oz'    # the guide's last drinks block has no heading; its figures are the 12 oz cup's
        block.add(name)
        g = {k: v.get(k, 0) for k in ('cal', 'p', 'c', 'f', 'sat', 'sugar', 'fibre', 'sodium')}
        g = {k: int(x) if x == int(x) else x for k, x in g.items()}
        size = next((lab for rx, lab in SIZE.items() if re.search(rx, sect)), None)
        if size == '12 oz':
            kid = next((i for i in items if i['name'] == f'{name} (kids, 12 oz)'), None)
            if kid and kid['cal'] == g['cal'] and kid['p'] == g['p']:
                continue                 # the same 12 oz cup as the kid's drink, already a row
        if size:
            name = f'{name} ({size})'
        elif sect.startswith('Kid') and not re.search(r"\bkid", name, re.I):
            name = f'Kids {name}'
        if name.lower() in seen:
            continue
        est = 4 * g['p'] + 4 * g['c'] + 9 * g['f']
        if abs(est - g['cal']) > g['cal'] / 3 and abs(est - g['cal']) > 15:
            dropped.append(name)
            continue
        seen.add(name.lower())
        cat = 'extra' if 'add-on' in name else 'drink' if size else cat_of(sect, name)
        if name.startswith('Open Faced'):
            cat = 'breakfast'
        serve = re.search(r'\d+ oz', size).group(0).replace('oz', 'fl oz') if size else '1 serving'
        items.append({'name': name, 'cat': cat, 'serve': serve, 'cal': g['cal'], 'kj': None, 'p': g['p'], 'c': g['c'], 'f': g['f'],
                      'sat': g['sat'], 'sugar': g['sugar'], 'fibre': g['fibre'], 'sodium': g['sodium'], 'salt': None,
                      'contains': None, 'may': None, 'vg': None, 'meat': None})
    src = (f"Huddle House Nutrition Guide, {edition}, the PDF linked as \"Nutrition\" on huddlehouse.com. Platters, omelets, waffles, "
           "burgers and sandwiches listed under \"No Sides\" headings are without their sides; a blank cell in the guide is read as 0. "
           "No allergens in the guide")
    if dropped:
        src += f"; {len(dropped)} row(s) whose calories don't match their macros left out ({', '.join(dropped[:6])})"
    out = {'chain': 'us-huddlehouse', 'name': 'Huddle House', 'how': 'Official nutrition guide (PDF)', 'url': url, 'src': src + '.',
           'checked': date.today().isoformat(), 'energy': 'cal', 'halal': False, 'items': items}
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'Huddle House: {len(items)} items, {len(dropped)} dropped (edition {edition})')


if __name__ == '__main__':
    main()
