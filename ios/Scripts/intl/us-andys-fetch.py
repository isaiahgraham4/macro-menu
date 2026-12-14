#!/usr/bin/env python3
"""Andy's Frozen Custard (US): the Nutrition & Allergens table on eatandys.com/nutritional-information/, saved as
us-andys-source.json.

The page is server-rendered HTML (a plain request gets it; no browser): one table of the full menu with calories, fat, carbs,
sugar and protein, then Dairy / Nuts / Gluten / Egg ticks, each item linked to its menu page (/menu/<section>/<item>). That is all
Andy's publishes: one figure per item, no size, no saturated fat, sodium or fibre, so those are null. The menu section in each
link sets the category (drinks, shakes, malts and freezes are drinks; the rest are sweets). A "–" in a figure column is read
as 0 where the row's calories still match its macros (the bottled sodas list fat and protein as "–").

Left out:
- rows carrying the table's stand-in figures, 500 Cal / 10 g protein / 50 g carbs / 20 g fat, which it gives to unrelated
  items alike (Fresh Brewed Iced Tea, Soft Drinks, Quarts and Pints, Pick 6, Key Lime Pie Quart...);
- rows whose figures are another row's, figure for figure, for a different thing: The Jackhammer and The Jackhammer
  (Custom) carry the Old-Fashioned Freezes figures, Mixed Up Cup and Yummy Latte the Vanilla Cup figures (COPIES);
- rows whose calories are far from 4p + 4c + 9f (more than a third out), counted in `src`.
Allergens: the table's ticks cover only dairy, nuts (tree nuts and peanuts together), gluten and egg, with no sesame, soy,
fish or shellfish column, so contains/may are null for every item.

Run: python3 ios/Scripts/intl/us-andys-fetch.py
"""
import html
import json
import pathlib
import re
import urllib.request
from datetime import date

HERE = pathlib.Path(__file__).parent
OUT = HERE / 'us-andys-source.json'
URL = 'https://www.eatandys.com/nutritional-information/'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
PLACEHOLDER = (500, 10, 50, 20)          # cal, protein, carbs, fat
COPIES = {'The Jackhammer', 'The Jackhammer (Custom)', 'Mixed Up Cup', 'Yummy Latte'}
DRINK_SECTIONS = re.compile(r'drink|shake|malt|freeze|soda|latte', re.I)


def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'en-US,en;q=0.9'})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read().decode('utf-8', 'replace')


def text(cell):
    return re.sub(r'\s+', ' ', html.unescape(re.sub(r'<[^>]+>|<!--.*?-->', ' ', cell))).replace('™', '').replace('®', '').strip()


def num(s):
    s = s.replace(',', '')
    return float(s) if re.fullmatch(r'[\d.]+', s) else None


def main():
    page = get(URL)
    table = re.search(r'<table>.*?</table>', page, re.S).group(0)
    heads = [text(h) for h in re.findall(r'<th scope="col"[^>]*>(.*?)</th>', table, re.S)]
    if heads[:6] != ['Item', 'Cal', 'Fat', 'Carbs', 'Sugar', 'Protein']:
        raise SystemExit(f'table columns changed: {heads}')
    items, seen, dropped, left = [], set(), [], []
    for tr in re.findall(r'<tr>(.*?)</tr>', table, re.S)[1:]:
        th = re.search(r'<th scope="row"[^>]*>(.*?)</th>', tr, re.S)
        if not th:
            continue
        link = re.search(r'href="/menu/([^/"]+)/', th.group(1))
        name = re.sub(r'\b(Shake|Malt|Soda|Freeze)s$', r'\1', text(th.group(1)))     # "Shakes" -> "Shake"
        cells = [text(c) for c in re.findall(r'<td[^>]*>(.*?)</td>', tr, re.S)]
        cal, f, c, sugar, p = (num(x) for x in cells[:5])
        if cal is None or c is None:
            continue
        f, p = f or 0, p or 0                    # "–": none listed
        if (cal, p, c, f) == PLACEHOLDER or name in COPIES:
            left.append(name)
            continue
        if name.lower() in seen:
            continue
        est = 4 * p + 4 * c + 9 * f
        if abs(est - cal) > cal / 3 and abs(est - cal) > 15:
            dropped.append(name)
            continue
        seen.add(name.lower())
        sect = link.group(1) if link else ''
        drink = DRINK_SECTIONS.search(sect) or re.search(r'\b(shakes?|malts?|freeze|soda|latte|root beer|float)\b', name, re.I)
        items.append({'name': name, 'cat': 'drink' if drink else 'sweet', 'serve': '1 serving', 'cal': int(cal), 'kj': None,
                      'p': int(p) if p == int(p) else p, 'c': int(c) if c == int(c) else c, 'f': int(f) if f == int(f) else f,
                      'sat': None, 'sugar': None if sugar is None else int(sugar), 'fibre': None, 'sodium': None, 'salt': None,
                      'contains': None, 'may': None, 'vg': None, 'meat': None})
    src = ("Andy's Frozen Custard Nutrition & Allergens table (US), eatandys.com/nutritional-information (undated; checked on the date "
           "below). One figure per item as the table gives it, with no size; saturated fat, sodium and fibre are not published. "
           "Allergen ticks cover only dairy, nuts, gluten and egg, so they are not used. "
           f"Left out: {len(left)} rows with the table's stand-in figures (500 Cal / 10 / 50 / 20 g) or another row's figures copied "
           f"({', '.join(left)})")
    if dropped:
        src += f"; {len(dropped)} row(s) whose calories don't match their macros ({', '.join(dropped)})"
    out = {'chain': 'us-andys', 'name': "Andy's Frozen Custard", 'how': 'Official nutrition table', 'url': URL, 'src': src + '.',
           'checked': date.today().isoformat(), 'energy': 'cal', 'halal': False, 'items': items}
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f"Andy's Frozen Custard: {len(items)} items, {len(dropped)} dropped {dropped}, {len(left)} left out {left}")


if __name__ == '__main__':
    main()
