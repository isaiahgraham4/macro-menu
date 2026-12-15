#!/usr/bin/env python3
"""Kolache Factory (US): the full nutrition table on kolachefactory.com/nutrition, saved as us-kolache-source.json.

kolachefactory.com/nutrition builds its table in the browser from a Google Sheet the page names in KF_NUTRITION_CSV_URL
(published as CSV; "Squarespace = menu CMS, Google Sheet = nutrition facts only", per its nutrition-data.js v3, which
kolfac.s3.amazonaws.com last changed 10 Sep 2026). A plain request gets the page, then that CSV; no browser.

The sheet has one row per item: calories, fat, saturated fat, trans fat, cholesterol, sodium, carbs, fibre, sugar and protein,
plus pork / beef / spicy flags. Kolaches, croissants and pastries are one per serving; drinks are one row per size
(Small / Large, 16 / 24 oz). Rows are named for what they are: fruit and savory kolaches get "Kolache", the second
"Ham & Cheese" and "Ham, Egg, & Cheese" rows (the croissants section) get "Croissant", as do the other croissant flavours
kolachefactory.com/food-items lists as croissants.

The table covers flavours the current menu pages don't (stores vary), so every row is kept. Left out:
- "Chorizo, Egg, & Cheese": its figures are the Chocolate Cream Cheese row's, figure for figure (a copy slip in the sheet);
- rows whose calories are far from 4p + 4c + 9f (more than a third out), counted in `src`.
Allergens: the sheet has none (only pork / beef / tomato / spicy icons), so contains/may are null for every item.

Run: python3 ios/Scripts/intl/us-kolache-fetch.py
"""
import csv
import io
import json
import pathlib
import re
import urllib.request
from datetime import date
import safe_fetch  # https on HOSTS only, redirects too (beside this file)

HERE = pathlib.Path(__file__).parent
OUT = HERE / 'us-kolache-source.json'
PAGE = 'https://www.kolachefactory.com/nutrition'
# Links on these pages are only followed to these https hosts (a leading dot: any subdomain), redirects included.
HOSTS = {'www.kolachefactory.com', 'kolachefactory.com', 'docs.google.com', '.googleusercontent.com'}
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
CROISSANTS = {'chicken-florentine', 'ham-egg-cheese-croissant', 'korean-beef', 'the-texas-apple'}
SWEET_KOLACHE = re.compile(r'^(apple|apricot|blueberry|caramel apple|cherry|chocolate cream cheese|cream cheese|heavenly walnut|lemon|peach|'
                           r'pecan pie|pumpkin pie|raspberry|strawberry)$', re.I)
SWEET = re.compile(r'cinnamon|strudel|muffin', re.I)
EGG = re.compile(r'\begg|omelet|breakfast|ranchero$|sunshine', re.I)
DRINK_IDS = re.compile(r'macchiato|chocolate|latte|frappe|smoothie')
SKIP = {'chorizo-egg-cheese'}


def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'en-US,en;q=0.9'})
    with safe_fetch.urlopen(req, HOSTS, timeout=60) as r:
        return r.read().decode('utf-8')


def num(v):
    v = (v or '').strip()
    if not v or v == '-':
        return None
    x = float(v)
    return int(x) if x == int(x) else round(x, 1)


def main():
    page = get(PAGE)
    csv_url = re.search(r'KF_NUTRITION_CSV_URL\s*=\s*"([^"]+)"', page).group(1)
    rows = list(csv.DictReader(io.StringIO(get(csv_url))))
    items, seen, dropped, croissant = [], set(), [], False
    for r in rows:
        nid, name, size = r['nutrition_id'].strip(), r['item_name'].strip(), r['serving_size'].strip()
        if not nid:
            continue                     # a section divider row
        if nid in SKIP:
            continue
        if nid == 'chicken-florentine':
            croissant = True             # the croissants follow the kolaches in the sheet
        if nid.startswith('cinnamon'):
            croissant = False
        drink = bool(size) and bool(DRINK_IDS.search(nid))
        if drink:
            sz = size.rstrip('.').lower().replace('oz', 'fl oz')
            rname, serve, cat = f'{name} ({sz})', sz, 'drink'
        elif nid in CROISSANTS or croissant:
            rname, serve = re.sub(r',? & ', ' & ', name.replace(', &', ' &')) + ' Croissant', '1 croissant'
            cat = 'breakfast' if EGG.search(name) else 'main'
        elif SWEET.search(name):
            rname = re.sub(r'^Muffin-(.*)$', r'\1 Muffin', name)
            serve, cat = '1 serving', 'sweet'
        else:
            m = re.match(r'^(.*?) \((.*)\)$', name)
            rname, serve = (f'{m.group(1)} Kolache ({m.group(2).lower()})' if m else f'{name} Kolache'), '1 kolache'
            cat = 'sweet' if SWEET_KOLACHE.match(name) else 'breakfast' if EGG.search(name) else 'main'
        v = {k: num(r[c]) for k, c in (('cal', 'calories'), ('p', 'protein'), ('c', 'carbohydrates'), ('f', 'total_fat'),
                                       ('sat', 'saturated_fat'), ('sugar', 'sugar'), ('fibre', 'fiber'), ('sodium', 'sodium'))}
        if any(v[k] is None for k in ('cal', 'p', 'c', 'f')) or rname.lower() in seen:
            continue
        est = 4 * v['p'] + 4 * v['c'] + 9 * v['f']
        if abs(est - v['cal']) > v['cal'] / 3 and abs(est - v['cal']) > 15:
            dropped.append(rname)
            continue
        seen.add(rname.lower())
        meat = [m for m, flag in (('pork', 'pork'), ('beef', 'beef')) if r[flag].strip().upper() == 'TRUE']
        if re.search(r'steak', name, re.I) and 'beef' not in meat:
            meat.append('beef')
        if re.search(r'chicken', name, re.I):
            meat.append('chicken')
        if re.search(r'turkey', name, re.I):
            meat.append('turkey')
        items.append({'name': rname, 'cat': cat, 'serve': serve, 'cal': int(round(v['cal'])), 'kj': None,
                      'p': v['p'], 'c': v['c'], 'f': v['f'], 'sat': v['sat'], 'sugar': v['sugar'], 'fibre': v['fibre'],
                      'sodium': None if v['sodium'] is None else int(round(v['sodium'])), 'salt': None,
                      'contains': None, 'may': None, 'vg': None, 'meat': meat or None})
    src = ("Kolache Factory nutrition table (kolachefactory.com/nutrition), read from the Google Sheet the page loads; the page's "
           "nutrition-data.js v3 is dated 10 Sep 2026 and the sheet itself carries no date. Every row of the table is kept (some flavours "
           "are not on every store's menu). Left out: Chorizo, Egg & Cheese, whose figures are a copy of the Chocolate Cream Cheese row. "
           "No allergen list is given")
    if dropped:
        src += f"; {len(dropped)} row(s) whose calories don't match their macros ({', '.join(dropped)})"
    out = {'chain': 'us-kolache', 'name': 'Kolache Factory', 'how': 'Official nutrition table', 'url': PAGE, 'src': src + '.',
           'checked': date.today().isoformat(), 'energy': 'cal', 'halal': False, 'items': items}
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'Kolache Factory: {len(items)} items, {len(dropped)} dropped')


if __name__ == '__main__':
    main()
