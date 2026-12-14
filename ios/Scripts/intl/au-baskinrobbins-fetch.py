#!/usr/bin/env python3
"""Baskin-Robbins (Australia): the scoop nutrition on baskinrobbins.com.au/nutrition, saved as au-baskinrobbins-source.json.

The nutrition page is a Next.js page whose server-rendered data (the __NEXT_DATA__ script) holds every dessert as a Sanity
document. Ice cream flavours carry `nutritionItems`: one entry per figure and serve, for a 70 g, 114 g and 170 g scoop and
per 100 g. Energy is in kJ; protein, fat, saturated fat, carbs and sugars in g; sodium in mg. A plain request gets the page,
no browser and no key. The scoop figures are the per-100 g figures scaled (e.g. 1.4822 g), so they are rounded here to
whole kJ and mg and to 0.1 g. Some flavours publish only some scoop sizes. The source date is the newest `_updatedAt` of the flavours that carry figures.

One row per flavour and scoop size ("Vanilla (114 g scoop)"); the per-100 g figures are left out because they repeat the
scoops. Left out:
- sundaes, shakes, thickshakes, iced coffee, take-home packs and ice cream cakes: their pages carry no figures (the sundae
  page says they depend on the ice cream and toppings chosen);
- flavours on the site with no `nutritionItems` (named in `src`);
- rows whose kJ is more than a third away from 4p + 4c + 9f, counted in `src`.
Allergens: the per-flavour Yes/No columns cover only milk, soy, wheat, tree nuts, eggs and peanuts (no sesame, fish or
shellfish), so contains/may are null for every item.

Run: python3 ios/Scripts/intl/au-baskinrobbins-fetch.py
"""
import json
import pathlib
import re
import urllib.request
from datetime import date

HERE = pathlib.Path(__file__).parent
OUT = HERE / 'au-baskinrobbins-source.json'
URL = 'https://www.baskinrobbins.com.au/nutrition/'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
SIZES = ['70g Scoop', '114g Scoop', '170g Scoop']          # published serves, smallest first; '100gr' is per 100 g
FIELDS = {'Energy(kj)': 'kj', 'Protein(g)': 'p', 'Fat Total(g)': 'f', 'Fat Saturated(g)': 'sat', 'Carbohydrates(g)': 'c',
          'Sugars(g)': 'sugar', 'Sodium(mg)': 'sodium'}


def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'en-AU,en;q=0.9'})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read().decode('utf-8')


def num(s):
    try:
        v = float(str(s).strip())
    except ValueError:
        return None
    return int(v) if v == int(v) else round(v, 2)


def tidy(t):
    t = re.sub(r'[®™]', '', t).replace('’', "'")
    return re.sub(r'\s+', ' ', t).strip()


def main():
    html = get(URL)
    m = re.search(r'<script id="__NEXT_DATA__"[^>]*>(.*?)</script>', html, re.S)
    if not m:
        raise SystemExit('Baskin-Robbins: no __NEXT_DATA__ on the nutrition page')
    desserts = json.loads(m.group(1))['props']['pageProps']['data']['dessertData']

    items, dropped, no_figures, updated = [], [], [], []
    for d in desserts:
        if d.get('_type') != 'dessertIceCream':
            continue
        name = tidy(d['title'])
        if not d.get('nutritionItems'):
            if d.get('isScoop'):
                no_figures.append(name)
            continue
        updated.append(d['_updatedAt'][:10])
        per = {}
        for n in d['nutritionItems']:
            key = FIELDS.get(n.get('nutritionLabel'))
            v = num(n['nutritionAmount']) if key else None
            if v is not None:              # scoop figures are per-100 g figures scaled, so trimmed to label precision
                v = round(v) if key in ('kj', 'sodium') else round(v, 1)
                per.setdefault(n['nutritionServingSize'], {})[key] = int(v) if v == int(v) else v
        for size in SIZES:
            v = per.get(size)
            if not v or any(v.get(k) is None for k in ('kj', 'p', 'c', 'f')):
                continue
            grams = re.match(r'(\d+)g', size).group(1)
            rname = f'{name} ({grams} g scoop)'
            cal = v['kj'] / 4.184
            est = 4 * v['p'] + 4 * v['c'] + 9 * v['f']
            if abs(est - cal) > cal / 3:
                dropped.append(rname)
                continue
            items.append({
                'name': rname, 'cat': 'sweet', 'serve': f'1 scoop ({grams} g)', 'cal': None, 'kj': v['kj'],
                'p': v['p'], 'c': v['c'], 'f': v['f'], 'sat': v.get('sat'), 'sugar': v.get('sugar'), 'fibre': None,
                'sodium': v.get('sodium'), 'salt': None, 'contains': None, 'may': None, 'vg': None, 'meat': None,
            })
    if not items:
        raise SystemExit('Baskin-Robbins: no flavours with figures found')

    src = (f"Baskin-Robbins Australia nutrition page (baskinrobbins.com.au/nutrition), flavour data last updated "
           f"{max(updated)}; kJ, protein, fat, saturated fat, carbs, sugars and sodium per 70 g, 114 g and 170 g scoop "
           f"(the per-100 g column is left out). Cone or cup not included. Left out: sundaes, shakes, thickshakes, iced "
           f"coffee, take-home packs and cakes (no figures published)")
    if no_figures:
        src += f"; flavours with no figures ({', '.join(no_figures)})"
    if dropped:
        src += f"; {len(dropped)} row(s) whose kJ is more than a third away from their macros ({', '.join(dropped)})"
    src += '. Allergens left out: the Yes/No columns cover only milk, soy, wheat, tree nuts, eggs and peanuts.'
    out = {
        'chain': 'au-baskinrobbins', 'name': 'Baskin-Robbins', 'how': 'Official nutrition page', 'url': URL, 'src': src,
        'checked': date.today().isoformat(), 'energy': 'kj', 'halal': False,
        'appStoreID': 1262975384, 'appName': 'Baskin-Robbins Australia', 'items': items,
    }
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'Baskin-Robbins: {len(items)} items, {len(dropped)} dropped, {len(no_figures)} flavours without figures -> {OUT.name}')


if __name__ == '__main__':
    main()
