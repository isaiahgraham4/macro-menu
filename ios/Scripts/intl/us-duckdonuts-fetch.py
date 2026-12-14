#!/usr/bin/env python3
"""Duck Donuts (US): the "Nutrition & Allergy" PDF linked in the footer of duckdonuts.com, saved as us-duckdonuts-source.json.

The PDF (on Duck Donuts' Storyblok asset bucket) is a landscape table, "Updated Sept 10, 2024": item, menu section, serving
size, serving weight, calories, fat, saturated fat, trans fat, cholesterol, sodium, carbs, fibre, sugars, protein, then a
"Contains" allergen statement, a "May also contain" statement and attributes (Vegan, Vegetarian). Its text layer lists each row
in that order, so rows are read as text: a row is the lines between the item name and the next name, with the ten figures after
the serving weight.

Duck Donuts donuts are made to order: a bare vanilla cake donut plus a coating, a topping and a drizzle. The guide gives the
bare (and cinnamon sugar, glazed, powdered sugar) donuts and the vegan cake donut as rows of their own, and each coating,
topping and drizzle as a part; those parts are cat "extra", with a "(half portion)" row for each where the guide gives the
half-donut amount ("- 1/2"). Sundaes, breakfast sandwiches, coffee drinks, frappes, milkshakes and refreshers are rows as
listed; sizes are separate rows.

Left out: rows whose calories are far from 4p + 4c + 9f (more than a third out), counted in `src`.
Allergens: the statements name what each item contains, but the guide never says which allergens it checks for (no sesame,
fish or shellfish anywhere), so contains/may are null for every item. "Vegan" from the attributes column is kept.

Run: python3 ios/Scripts/intl/us-duckdonuts-fetch.py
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
OUT = HERE / 'us-duckdonuts-source.json'
PDF_DIR = pathlib.Path(os.environ.get('PDF_DIR') or tempfile.gettempdir()) / 'us-duckdonuts'
PAGE = 'https://www.duckdonuts.com/nutrition/'
PDF = 'https://a.storyblok.com/f/307743/x/40e02ec6d1/duck-donuts-nutrition-data-sept-10-2024-new-branding.pdf'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
NUM = re.compile(r'^(<\s*)?\d+(\.\d+)?$')
ATTR = re.compile(r'^((Vegan|Vegetarian|Gluten Free)(, )?)+$')
KEYS = ['cal', 'f', 'sat', 'trans', 'chol', 'sodium', 'c', 'fibre', 'sugar', 'p']
CAT = {'Donuts': 'sweet', 'Coatings (Icings)': 'extra', 'Toppings': 'extra', 'Drizzles': 'extra', 'Sundaes': 'sweet',
       'Sandwiches': 'breakfast', 'Coffee Drinks': 'drink', 'Frappes': 'drink', 'Milkshakes': 'drink', 'Refreshers': 'drink'}
TYPOS = {'Cappaccino': 'Cappuccino', 'Millkshake': 'Milkshake', 'Lavendar': 'Lavender'}
SIZES = r'Small|Medium|Large|Regular'


def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'en-US,en;q=0.9'})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def num(s):
    v = float(s.replace('<', '').strip())
    return int(v) if v == int(v) else v


def name_of(n, sect):
    """The guide's "Donut - Glazed (1/2)", "Hot Latte - Large / Syrup" -> "Glazed Donut (half)", "Hot Latte with Syrup (large)"."""
    n = raw = re.sub(r'\s+', ' ', n).strip()
    for wrong, right in TYPOS.items():
        n = n.replace(wrong, right)
    n = re.sub(r'\s*-\s*$', '', n)
    if sect in ('Coatings (Icings)', 'Toppings', 'Drizzles'):
        half = re.search(r'\s*-\s*1/2$', n)
        n = re.sub(r'\s*-\s*1/2$', '', n).replace('Cinnamon Sugar Topping', 'Cinnamon Sugar')
        n = re.sub(r'\b([a-z])', lambda m: m.group(1).upper(), n)
        if sect.startswith('Coatings') and not re.search(r'Icing|Coating|Glaze', n):
            n += ' Coating'
        return n + (' (half portion)' if half else '')
    if sect == 'Donuts':
        m = re.match(r'^Donut - (.*?)( \(1/2\))?$', n)
        if m:
            return f"{m.group(1)} Donut{' (half)' if m.group(2) else ''}"
        return n
    if sect == 'Sandwiches':
        n = re.sub(r'\s*-\s*English muffin$', ' English Muffin', n)
        n = re.sub(r'^(Bacon|Sausage),? Egg', r'\1, Egg', n).replace('Egg and Cheese', 'Egg & Cheese')
        n = re.sub(r'with (cream cheese|jelly)$', lambda m: 'with ' + m.group(1).title(), n)
    m = re.match(r'^Optional Sandwich Topping\s*-\s*(.*)$', n)
    if m:
        return f'{m.group(1)} (sandwich add-on)'
    n = re.sub(r'\bw/ Optional Donut$', 'with Donut', n)
    n = n.replace('Hot flavored', 'Hot Flavored').replace('(Non- Espresso Stores)', '').replace('Non- Espresso', 'Non-Espresso')
    shop = 'non-espresso shops' if 'Non- Espresso' in raw else None
    n = re.sub(r'\s*w/\s*Boba', ' with Boba', n)
    m = re.match(r'^Lemonade Refresher - (.*?)( with Boba)?( - .*)?$', n)
    if m:
        n = f"{m.group(1)} Lemonade Refresher{m.group(2) or ''}{m.group(3) or ''}"
    iced = bool(re.search(r'-\s*Iced\b', n))
    n = re.sub(r'\s*-\s*Iced\b', '', n)
    extra, size = [], None
    m = re.search(rf'\b({SIZES})\b', n)
    if m:
        size = m.group(1).lower()
        n = (n[:m.start()] + n[m.end():])
    for rx, word in ((r'(w/|/|Add)\s*White Chocolate Sauce', 'with White Chocolate Sauce'), (r'(w/|/|- Add)\s*Sauce', 'with Sauce'),
                     (r'(w/|/|- Add)\s*Syrup', 'with Syrup')):
        if re.search(rx, n):
            n = re.sub(rx, '', n)
            extra.append(word)
    m = re.search(r'\((no flavoring|unflavored)\)', n)
    if m:
        n = n.replace(m.group(0), '')
        extra.insert(0, 'unflavored')
    m = re.search(r'\s*-\s*(\d+) oz$', n)
    if m:
        size = f'{m.group(1)} oz'
        n = n[:m.start()]
    n = re.sub(r'\s*-\s*(?=\s*-|\s*$)', '', n)
    base = ('Iced ' if iced else '') + re.sub(r'\s+', ' ', n).strip(' -')
    words = [w for w in extra if w == 'unflavored']
    withs = [w for w in extra if w != 'unflavored']
    full = ' '.join([base] + withs)
    parts = words + ([shop] if shop else []) + ([size] if size else [])
    return f"{full} ({', '.join(parts)})" if parts else full


def rows_of(text):
    lines = [l.strip() for l in text.split('\n')]
    out = []
    for i in range(len(lines) - 13):
        if lines[i] not in CAT or not re.match(r'^[\d.]+\s*(g|grams?|ml)$', lines[i + 2], re.I):
            continue
        if not all(NUM.match(lines[i + 3 + k]) for k in range(10)):
            continue
        j, name = i - 1, []
        while j >= 0 and lines[j] and not NUM.match(lines[j]) and not lines[j].endswith('.') \
                and not ATTR.match(lines[j]) and not re.match(r'^(Attributes|Statement|=== PAGE)', lines[j]):
            name.insert(0, lines[j])
            j -= 1
        k, tail = i + 13, []
        while k < len(lines) and (lines[k].startswith(('Contains', 'May also')) or ATTR.match(lines[k])
                                  or lines[k].endswith('.') and len(lines[k]) < 40):
            tail.append(lines[k])
            k += 1
        out.append({'name': ' '.join(name), 'sect': lines[i], 'serve': re.sub(r'\s+', ' ', lines[i + 1]),
                    'g': lines[i + 2].replace(' ', ''), 'v': dict(zip(KEYS, (num(lines[i + 3 + x]) for x in range(10)))),
                    'attr': ' '.join(t for t in tail if ATTR.match(t))})
    return out


def main():
    PDF_DIR.mkdir(parents=True, exist_ok=True)
    path = PDF_DIR / 'duck-donuts-nutrition.pdf'
    path.write_bytes(get(PDF))
    text = '\n'.join('=== PAGE\n' + p.get_text() for p in pymupdf.open(path))
    m = re.search(r'Updated ([A-Z][a-z]+\.? \d+, \d{4})', text)
    edition = m.group(1) if m else 'unknown'
    items, dropped, seen = [], [], set()
    for r in rows_of(text):
        n = name_of(r['name'], r['sect'])
        v = r['v']
        if n.lower() in seen:
            continue
        est = 4 * v['p'] + 4 * v['c'] + 9 * v['f']
        if abs(est - v['cal']) > v['cal'] / 3 and abs(est - v['cal']) > 15:
            dropped.append(n)
            continue
        seen.add(n.lower())
        cat = 'sweet' if n == 'Vanilla Ice Cream' else 'extra' if 'add-on' in n else CAT[r['sect']]
        serve = re.sub(r'(\d) grams?$', r'\1 g', r['serve'])
        if re.match(r'^1/2\s+Donut$', serve):
            serve = '1/2 donut'
        elif re.match(r'^1 (Donut|Sundae|Sandwich|Each|Serving)$', serve):
            serve = serve.lower()
        unit = 'ml' if r['g'].endswith('ml') else 'g'
        g = r['g'].rstrip('mlg').rstrip()
        if not re.search(r'g$|grams', serve) and cat != 'drink':
            serve = f'{serve} ({g} {unit})'
        items.append({'name': n, 'cat': cat, 'serve': serve, 'cal': v['cal'], 'kj': None, 'p': v['p'], 'c': v['c'], 'f': v['f'],
                      'sat': v['sat'], 'sugar': v['sugar'], 'fibre': v['fibre'], 'sodium': v['sodium'], 'salt': None,
                      'contains': None, 'may': None, 'vg': 'vegan' if 'Vegan' in r['attr'] else None, 'meat': None})
    src = (f"Duck Donuts Nutrition & Allergy guide (US), updated {edition}, the PDF linked as \"Nutrition & Allergy\" on duckdonuts.com. "
           "Donuts are built to order: the bare, cinnamon sugar, glazed and powdered sugar donuts are rows, and each coating, topping "
           "and drizzle is an extra (with its half-donut portion). Allergens left out: the guide's statements don't say which "
           "allergens it covers")
    if dropped:
        src += f"; {len(dropped)} row(s) whose calories don't match their macros left out ({', '.join(dropped[:5])})"
    out = {'chain': 'us-duckdonuts', 'name': 'Duck Donuts', 'how': 'Official nutrition guide (PDF)', 'url': PDF, 'src': src + '.',
           'checked': date.today().isoformat(), 'energy': 'cal', 'halal': False, 'items': items}
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'Duck Donuts: {len(items)} items, {len(dropped)} dropped (edition {edition})')


if __name__ == '__main__':
    main()
