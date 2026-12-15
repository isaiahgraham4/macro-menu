#!/usr/bin/env python3
"""TCBY (US): the per-item nutrition panels on tcby.com/menu-nutrition, saved as us-tcby-source.json.

tcby.com/menu-nutrition/<section>/ lists each section's items, and every item page (tcby.com/menu-item/<slug>/) shows its
nutrition panel as plain HTML: calories, fat, saturated fat, trans fat, cholesterol, sodium, carbs, fibre, sugars, protein.
A plain request gets each page; no browser. The edition date is the newest "modified" date of the menu items in the site's
public WordPress listing (wp-json/wp/v2/menu-item).

Sections read: Soft Serve and Hand Scooped (frozen yogurt, sorbet; per the panel's "1/2 cup [100 gram] serving") and Toppings
(cat "extra"). Every panel carries the same "Based on a 1/2 cup [100 gram] serving size" line, so a topping's serving is the
portion its page states under the name ("1/2 oz scoop", "1 oz ladle"...), or "1 serving" where it states none.

Left out:
- Specialty Beverages and Specialty Treats (chillers, shakes, smoothies, sundaes, parfaits...): their panels give a range
  ("490 - 1230" Cal) across every flavour and size, not one item; Cakes & Pies lists nothing;
- rows whose calories are far from 4p + 4c + 9f (more than a third out), counted in `src`.
Allergens: each page names its allergens in words ("Milk"), but TCBY doesn't say which allergens the list covers (no
sesame), so contains/may are null for every item.

Run: python3 ios/Scripts/intl/us-tcby-fetch.py
"""
import html
import json
import pathlib
import re
import time
import urllib.error
import urllib.request
from datetime import date
import safe_fetch  # https on HOSTS only, redirects too (beside this file)

HERE = pathlib.Path(__file__).parent
OUT = HERE / 'us-tcby-source.json'
SITE = 'https://www.tcby.com'
# Links on these pages are only followed to these https hosts (a leading dot: any subdomain), redirects included.
HOSTS = {'www.tcby.com', 'tcby.com'}
SECTIONS = [('soft-serve', 'sweet'), ('hand-scooped', 'sweet'), ('toppings', 'extra')]
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
LABELS = {'cal': 'Calories', 'f': 'Total Fat (g)', 'sat': 'Saturated Fat (g)', 'sodium': 'Sodium (mg)', 'c': 'Total Carbohydrate (g)',
          'fibre': 'Dietary Fiber (g)', 'sugar': 'Total Sugars (g)', 'p': 'Protein (g)'}
PORTION = re.compile(r'^(?:\d[\d/.]*|one|two)\s*(?:fl\.? )?(?:oz|ounce|tbsp|tablespoon|tsp|cup|scoop|ladle|piece|pump)', re.I)


def get(url):
    """One page, a couple of seconds apart: the site answers 429 to quick runs, so wait as long as it asks and try again."""
    for wait in (0, 30, 90, 180):
        time.sleep(wait or 2)
        req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'en-US,en;q=0.9'})
        try:
            with safe_fetch.urlopen(req, HOSTS, timeout=60) as r:
                return r.read().decode('utf-8', 'replace')
        except urllib.error.HTTPError as e:
            if e.code != 429:
                raise
    raise SystemExit(f'{url}: still 429 after waiting')


def lines(page):
    t = re.sub(r'<script.*?</script>|<style.*?</style>', '', page, flags=re.S)
    t = html.unescape(re.sub(r'<[^>]+>', '\n', t))
    return [l.strip() for l in t.split('\n') if l.strip()]


def num(s):
    s = (s or '').replace(',', '').strip()
    if not re.fullmatch(r'[\d.]+', s):
        return None                          # blank, or a range like "490 - 1230"
    x = float(s)
    return int(x) if x == int(x) else x


def item(url):
    ls = lines(get(url))
    i = ls.index('Nutrition') if 'Nutrition' in ls else -1
    if i < 0:
        return None
    name = ls[i - 1]
    # the name heading, then a description (or "Product Ingredients"), then the panel
    top = max(j for j in range(i) if ls[j] == 'Cakes & Pies')      # the last menu link before the item
    title, desc = ls[top + 1], ls[top + 2] if top + 2 < i else ''
    vals = {}
    for k, label in LABELS.items():
        j = ls.index(label, i) if label in ls[i:] else -1
        vals[k] = num(ls[j + 1]) if j > 0 and j + 1 < len(ls) else None
    return title, desc, vals


def main():
    items, seen, dropped, ranged = [], set(), [], []
    for sect, cat in SECTIONS:
        page = get(f'{SITE}/menu-nutrition/{sect}/')
        urls = list(dict.fromkeys(re.findall(r"class='oxy-post-title' href='([^']+)'", page)))
        for url in urls:
            got = item(url)
            if not got:
                continue
            title, desc, v = got
            name = re.sub(r'[®™]', '', title).strip()
            if any(v[k] is None for k in ('cal', 'p', 'c', 'f')):
                ranged.append(name)
                continue
            if cat == 'extra':
                serve = desc.rstrip('.').lower() if PORTION.match(desc) else '1 serving'
            else:
                serve = '1/2 cup (100 g)'
                name = name if re.search(r'sorbet|yogurt|froyo', name, re.I) else f'{name} Frozen Yogurt'
            key = name.lower()
            if key in seen:
                continue
            est = 4 * v['p'] + 4 * v['c'] + 9 * v['f']
            if abs(est - v['cal']) > v['cal'] / 3 and abs(est - v['cal']) > 15:
                dropped.append(name)
                continue
            seen.add(key)
            items.append({'name': name if cat != 'sweet' else name.replace(' (No Sugar Added) Frozen Yogurt', ' Frozen Yogurt (No Sugar Added)'),
                          'cat': cat, 'serve': serve, 'cal': int(round(v['cal'])), 'kj': None, 'p': v['p'], 'c': v['c'], 'f': v['f'],
                          'sat': v['sat'], 'sugar': v['sugar'], 'fibre': v['fibre'], 'sodium': v['sodium'], 'salt': None,
                          'contains': None, 'may': None, 'vg': None, 'meat': None})
    mods, n = [], 1
    while True:
        try:
            batch = json.loads(get(f'{SITE}/wp-json/wp/v2/menu-item?per_page=100&page={n}&_fields=modified'))
        except Exception:
            break
        if not batch:
            break
        mods += [b['modified'][:10] for b in batch]
        n += 1
    edition = max(mods) if mods else 'undated'
    src = (f"TCBY menu & nutrition pages (US), tcby.com/menu-nutrition, one panel per item; menu items last changed {edition}. Frozen "
           "yogurt and sorbet per 1/2 cup (100 g); toppings per the portion each page states. Left out: Specialty Beverages and Specialty "
           "Treats, whose panels give ranges across flavours and sizes, not one item. Allergens are not used (no stated coverage)")
    if ranged:
        src += f"; {len(ranged)} item(s) with no single figures ({', '.join(ranged)})"
    if dropped:
        src += f"; {len(dropped)} row(s) whose calories don't match their macros ({', '.join(dropped)})"
    out = {'chain': 'us-tcby', 'name': 'TCBY', 'how': 'Official nutrition pages', 'url': f'{SITE}/menu-nutrition/', 'src': src + '.',
           'checked': date.today().isoformat(), 'energy': 'cal', 'halal': False, 'items': items}
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'TCBY: {len(items)} items, {len(dropped)} dropped {dropped}, {len(ranged)} without figures {ranged} (edition {edition})')


if __name__ == '__main__':
    main()
