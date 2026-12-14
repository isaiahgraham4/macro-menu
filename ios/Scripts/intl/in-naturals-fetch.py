#!/usr/bin/env python3
"""Naturals Ice Cream (India) -> in-naturals-source.json (normalised format, see SOURCE-FORMAT.md).

Source: the two nutrition sheets linked from naturalicecreams.in/nutritional-info:
- "Naturals" (wp-content/uploads/Naturals-1.pdf, file dated 16 Jan 2023): 92 ice creams and frozen desserts;
- "Naturals Just Sundaes" (wp-content/uploads/2024/07/All-N-values-for-website_Just-Sundae_July-2024_Updated.pdf,
  July 2024): 23 sundaes, a sharbat and two milkshakes.
Each row gives energy (kcal), carbohydrate, total and added sugar, protein, fat, saturated fat, trans fat, cholesterol and
sodium. The sheets say the figures are per 100 g (a scoop is 80 g; a sundae or milkshake about 150 g), so rows are per
100 g with the usual portion in the serving text. Some rows list more sugar than carbohydrate; they are kept as published.

Left out: the third sheet on the page, "Naturals Now" (PDF-all-N-value-for-website_Juhu_July-to-Sept-2025.pdf), which is
the list for one outlet (Juhu) and repeats most of the ice creams with other figures; rows whose energy is far (more than a
third) from 4p + 4c + 9f.
Allergens are not carried: the sheets follow India's FSSAI list (milk, nuts, gluten, soy) with no sesame or egg column.
Naturals doesn't say it is halal certified; the menu has no meat or egg.

Run: python3 ios/Scripts/intl/in-naturals-fetch.py   (needs pymupdf)
"""
import json
import os
import pathlib
import re
import tempfile
import time
import urllib.request
from datetime import date

import pymupdf

HERE = pathlib.Path(__file__).parent
OUT = HERE / 'in-naturals-source.json'
PDF_DIR = pathlib.Path(os.environ.get('PDF_DIR', tempfile.gettempdir()))
PAGE_URL = 'https://naturalicecreams.in/nutritional-info/'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36'
# (url, file, label for the serving text); both sheets use the same column order
SHEETS = [
    ('https://naturalicecreams.in/wp-content/uploads/Naturals-1.pdf', 'naturals-1.pdf', 'scoop'),
    ('https://naturalicecreams.in/wp-content/uploads/2024/07/All-N-values-for-website_Just-Sundae_July-2024_Updated.pdf',
     'naturals-just-sundaes.pdf', 'sundaes'),
]
COLS = ['cal', 'c', 'sugar', 'added', 'p', 'f', 'sat', 'trans', 'chol', 'sodium']
VAL = re.compile(r'^(<\s*)?\d+(\.\d+)?$')
FIXES = {'Cinnemon': 'Cinnamon', 'Foudge': 'Fudge', 'Ice Cream Ice Cream': 'Ice Cream', 'Psg': 'PSG', 'Melonblast': 'Melon Blast',
         'Coffeebite': 'Coffee Bite', 'Pinacolada': 'Pina Colada'}
SMALL = {'and', 'with', 'in', 'a', 'to', 'ka', '&'}


def download(url, name):
    PDF_DIR.mkdir(parents=True, exist_ok=True)
    path = PDF_DIR / name
    req = urllib.request.Request(url, headers={'User-Agent': UA})
    with urllib.request.urlopen(req, timeout=90) as r:
        path.write_bytes(r.read())
    time.sleep(0.3)
    return path


def num(v):
    v = v.replace(' ', '')
    return 0.0 if v.startswith('<') else float(v)


def rows(path):
    """Rows as (name, values): a serial number line, the name (1-3 lines), then the ten figures."""
    toks = []
    for page in pymupdf.open(path):
        toks += [t.strip() for t in page.get_text().split('\n') if t.strip()]
    i, out = 0, []
    while i < len(toks):
        if re.fullmatch(r'\d{1,3}', toks[i]) and i + 1 < len(toks) and not VAL.match(toks[i + 1]):
            j, name = i + 1, []
            while j < len(toks) and not VAL.match(toks[j]):
                name.append(toks[j])
                j += 1
            vals = []
            while j < len(toks) and VAL.match(toks[j]) and len(vals) < 10:
                vals.append(num(toks[j]))
                j += 1
            if len(vals) == 10 and len(name) <= 3:
                out.append((' '.join(name), dict(zip(COLS, vals))))
                i = j
                continue
        i += 1
    return out


def title(name):
    words = re.sub(r'\s+', ' ', name).strip().lower().split(' ')
    name = ' '.join(w if (w in SMALL and k) else w[:1].upper() + w[1:] for k, w in enumerate(words))
    for a, b in FIXES.items():
        name = name.replace(a, b)
    return name


def misprinted(cal, p, c, f):
    est = 4 * p + 4 * c + 9 * f
    if cal >= 60 and abs(est - cal) / cal > 1 / 3:
        return f'{cal:g} kcal vs {est:.0f} from macros'
    if est >= 30 and cal < est / 2:
        return f'{cal:g} kcal vs {est:.0f} from macros'
    return None


def main():
    items, dropped, seen = [], [], set()
    for url, file, kind in SHEETS:
        for raw, v in rows(download(url, file)):
            name = title(raw)
            if kind == 'scoop' and not re.search(r'Ice Cream', name):
                name += ' Frozen Dessert'   # listed under "Proprietary food - dairy based desserts", not as ice cream
            if kind == 'sundaes' and not re.search(r'Sundae|Milkshake|Sharbat', name):
                name += ' Sundae'
            if kind == 'sundaes':
                name += ' (Just Sundaes)' if 'Sundae' in name else ''
            drink = bool(re.search(r'Milkshake|Sharbat', name))
            if kind == 'scoop':
                serve = '100 g (a scoop is 80 g)'
            else:
                serve = '100 g (a ' + ('glass' if drink else 'sundae') + ' is about 150 g)'
            why = misprinted(v['cal'], v['p'], v['c'], v['f'])
            if why:
                dropped.append(f'{name} ({why})')
                continue
            if v['sat'] > v['f'] + 0.5:
                dropped.append(f'{name} ({v["sat"]:g} g saturated fat but {v["f"]:g} g fat)')
                continue
            if name in seen:
                dropped.append(f'{name} (listed twice)')
                continue
            seen.add(name)
            items.append({
                'name': name, 'cat': 'drink' if drink else 'sweet', 'serve': serve,
                'cal': round(v['cal']), 'kj': None, 'p': v['p'], 'c': v['c'], 'f': v['f'],
                'sat': v['sat'], 'sugar': v['sugar'], 'fibre': None, 'sodium': v['sodium'], 'salt': None,
                'contains': None, 'may': None, 'vg': None, 'meat': None,
            })

    src = ("Naturals Ice Cream nutrition sheets linked from naturalicecreams.in/nutritional-info: Naturals (dated Jan 2023) and "
           "Naturals Just Sundaes (July 2024), per 100 g as published (a scoop is 80 g, a sundae or milkshake about 150 g). "
           "Calories as published. Left out the Naturals Now sheet (one outlet's list, Juhu, Jul-Sep 2025). No allergens: the "
           "sheets follow India's FSSAI list without sesame or egg. Not stated to be halal; no meat or egg on the menu. "
           f"Left out {len(dropped)} row(s) whose figures don't add up" + (': ' + '; '.join(dropped) if dropped else '') + '.')
    out = {
        'chain': 'in-naturals', 'name': 'Naturals Ice Cream', 'how': 'Official nutrition sheets (PDF)',
        'url': PAGE_URL, 'src': src, 'checked': date.today().isoformat(),
        'energy': 'cal', 'halal': False, 'appStoreID': 0, 'appName': 'Naturals Ice Cream', 'items': items,
    }
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'Naturals IN: {len(items)} items -> {OUT.name}; left out {len(dropped)}: {dropped}')


if __name__ == '__main__':
    main()
