#!/usr/bin/env python3
"""Nothing Bundt Cakes (US): the nutrition tables on nothingbundtcakes.com/nutrition/, saved as us-nothingbundt-source.json.

The page is plain HTML (a plain request gets it; no browser): a Standard Flavor Nutritional Guide ("Revised 5/2025"), a Seasonal
Flavor Nutritional Guide and a Pop-Up Flavor guide ("Revised 11/2026"), each "Information includes standard frosting". Every
guide has one table per size (Bundtinis, Bundtlets, Bundt Cakes, Big Bundt Cakes) with servings per cake, serving size in grams,
calories per serving, fat, saturated fat, trans fat, cholesterol, sodium, carbs, fibre, total sugar and protein.

Figures are per serving, as the tables give them, and the row name says which share of the cake that is:
a Bundtini is one serving ("Lemon Bundtini"); a Bundtlet is two or three (the table says which), so its rows are
"Lemon Bundtlet (1/2)"; Bundt Cakes (12-20 servings) and Big Bundt Cakes (24-36) are a slice ("Lemon Bundt Cake (1 slice, 1/14 cake)").
Seasonal rows the table names without the size ("Strawberry Cheesecake Swirl", "Peppermint Bark Made With GHIRARDELLI")
get the size of the table they are in. "<1g" is read as 1 g, as other US guides here do.

Left out: sizes the table marks NOT AVAILABLE (the gluten-free Big Bundt Cakes), and rows whose calories are far from
4p + 4c + 9f (more than a third out), counted in `src`.
Allergens: the nutrition tables have none (ingredients and allergens are on a separate page, as prose per flavour), so
contains/may are null for every item.

Run: python3 ios/Scripts/intl/us-nothingbundt-fetch.py
"""
import html
import json
import pathlib
import re
import urllib.request
from datetime import date
from fractions import Fraction

HERE = pathlib.Path(__file__).parent
OUT = HERE / 'us-nothingbundt-source.json'
URL = 'https://www.nothingbundtcakes.com/nutrition/'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
SIZES = [('Big Bundt Cake', r'Big Bundt'), ('Bundt Cake', r'Bundt Cakes'), ('Bundtlet', r'Bundtlets'), ('Bundtini', r'Bundtinis')]
COLS = ['servings', 'serve', 'cal', 'f', 'sat', 'trans', 'chol', 'sodium', 'c', 'fibre', 'sugar', 'p']


def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'en-US,en;q=0.9'})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read().decode('utf-8', 'replace')


def text(cell):
    t = html.unescape(re.sub(r'<[^>]+>', ' ', cell))
    return re.sub(r'\s+', ' ', t.replace('®', '').replace('™', '')).strip()


def num(s):
    s = s.replace('<', '').strip()
    m = re.match(r'^([\d.]+)\s*(g|mg)?$', s)
    if not m:
        return None
    x = float(m.group(1))
    return int(x) if x == int(x) else x


def main():
    page = get(URL)
    # the page in order: guide titles (with their "Revised" dates), table titles, tables
    parts = re.findall(r'<h1>(.*?)</h1>|<h6>(Revised[^<]*)</h6>|<h2>(.*?)</h2>|(<table.*?</table>)', page, re.S)
    items, seen, dropped, editions = [], set(), [], []
    size, guide = None, ''
    for h1, rev, h2, table in parts:
        if h1:
            guide = text(h1)
        elif rev:
            editions.append(f'{guide.replace(" Nutritional Guide", "")}: {rev.strip()}')
        elif h2:
            title = text(h2)
            size = next((s for s, rx in SIZES if re.search(rx, title)), None)
        elif table and size:
            for tr in re.findall(r'<tr[^>]*>(.*?)</tr>', table, re.S):
                cells = [text(c) for c in re.findall(r'<td[^>]*>(.*?)</td>', tr, re.S)]
                if len(cells) != len(COLS) + 1 or 'NOT AVAILABLE' in ' '.join(cells).upper():
                    continue
                name, vals = cells[0], dict(zip(COLS, cells[1:]))
                name = re.sub(r'\bCakes\b', 'Cake', name)
                if not re.search(re.escape(size) + r'$', name, re.I):
                    if size != 'Bundt Cake' or not name.endswith('Big Bundt Cake'):
                        name = re.sub(r'\s+(Bundtini|Bundtlet|Big Bundt Cake|Bundt Cake)$', '', name) + ' ' + size
                if re.match(r'^GF Lemon Raspberry$', cells[0]):
                    name = 'GF Lemon Raspberry ' + size
                name = re.sub(r'^GF ', 'Gluten-Free ', name)
                n = int(num(vals['servings']) or 1)
                share = '' if n == 1 else f' ({Fraction(1, n)})' if size == 'Bundtlet' else f' (1 slice, 1/{n} cake)'
                rname = name + share
                g = re.search(r'(\d+)\s*g', vals['serve'])
                what = {'Bundtini': '1 Bundtini', 'Bundtlet': f'{Fraction(1, n)} Bundtlet' if n > 1 else '1 Bundtlet'}.get(size, f'1 slice, 1/{n} cake')
                serve = what + (f' ({g.group(1)} g)' if g else '')
                v = {k: num(vals[k]) for k in ('cal', 'p', 'c', 'f', 'sat', 'sugar', 'fibre', 'sodium')}
                key = rname.lower()
                if any(v[k] is None for k in ('cal', 'p', 'c', 'f')) or key in seen:
                    continue
                est = 4 * v['p'] + 4 * v['c'] + 9 * v['f']
                if abs(est - v['cal']) > v['cal'] / 3 and abs(est - v['cal']) > 15:
                    dropped.append(rname)
                    continue
                seen.add(key)
                items.append({'name': rname, 'cat': 'sweet', 'serve': serve, 'cal': v['cal'], 'kj': None,
                              'p': v['p'], 'c': v['c'], 'f': v['f'], 'sat': v['sat'], 'sugar': v['sugar'], 'fibre': v['fibre'],
                              'sodium': v['sodium'], 'salt': None, 'contains': None, 'may': None, 'vg': None, 'meat': None})
    src = (f"Nothing Bundt Cakes nutrition tables (US), nothingbundtcakes.com/nutrition ({'; '.join(editions)}). Figures include the "
           "standard frosting and are per serving: a whole Bundtini, half or a third of a Bundtlet, one slice of a Bundt Cake. "
           "No allergen list is given in the tables")
    if dropped:
        src += f"; {len(dropped)} row(s) whose calories don't match their macros ({', '.join(dropped)})"
    out = {'chain': 'us-nothingbundt', 'name': 'Nothing Bundt Cakes', 'how': 'Official nutrition tables', 'url': URL, 'src': src + '.',
           'checked': date.today().isoformat(), 'energy': 'cal', 'halal': False, 'items': items}
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'Nothing Bundt Cakes: {len(items)} items, {len(dropped)} dropped ({"; ".join(editions)})')


if __name__ == '__main__':
    main()
