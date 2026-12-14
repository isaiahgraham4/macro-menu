#!/usr/bin/env python3
"""Theobroma (India) -> in-theobroma-source.json (normalised format, see SOURCE-FORMAT.md).

Source: "Nutrition and Allergen Guide, June 2026", the PDF behind the Download button on theobroma.in/nutritional-information
(theobroma.in/assets/wla_new/theobroma/downloads/nutrition-guide.pdf). One card per product, two cards across a page, each
with figures per serve and per 100 g: energy (kcal), carbohydrate, total and added sugars, protein, fat, saturated fat, trans
fat, cholesterol and sodium, then an "Allergens :" line. The per-serve column is used. Cards follow each other in reading
order in the text layer, so the PDF is read as text, card by card.

Names: the guide puts a pack or cake size in square brackets ("Dutch Truffle Cake [1kg]", "Multigrain Loaf [400g]") while
the figures are per serve (a 50 g or 100 g slice, a 30 g portion of the loaf). The bracket goes into the serving text, not
the name; where two sizes of one product give the same per-serve figures only one row is kept, and where they differ the
size stays in the name ("(1 kg cake)").

Left out: a card on page 13 titled only "Cake" (its name is cut off); the second copy of a product listed twice with the
same figures; rows whose energy is far (more than a third) from 4p + 4c + 9f; the Cappuccino (250 ml listed at 647 kcal
with 74 g sugar and 33 g fat, which is not a cappuccino).
Allergens are not carried: the guide's "Nut" doesn't say peanut or tree nut, and a few cakes say "None declared".
Theobroma doesn't say it is halal certified. Its chicken items say so in the name.

Run: python3 ios/Scripts/intl/in-theobroma-fetch.py   (needs pymupdf)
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
OUT = HERE / 'in-theobroma-source.json'
PDF_DIR = pathlib.Path(os.environ.get('PDF_DIR', tempfile.gettempdir()))
PDF_URL = 'https://theobroma.in/assets/wla_new/theobroma/downloads/nutrition-guide.pdf'
PAGE_URL = 'https://theobroma.in/nutritional-information'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36'

SECTIONS = {'Croissants & Danishes': 'breakfast', 'Bread': 'side', 'Brownie': 'sweet', 'Cake': 'sweet', 'Dessert': 'sweet',
            'Dry Cake': 'sweet', 'Pastry': 'sweet', 'Savoury': 'main', 'Cookies': 'sweet', 'Gifting': 'sweet',
            'Beverages': 'drink'}
FIELDS = {'Energy (kcal)': 'cal', 'Total Carbohydrates (g)': 'c', 'Total Sugars (g)': 'sugar', 'Protein (g)': 'p',
          'Total Fat (g)': 'f', 'Saturated Fat (g)': 'sat', 'Sodium (mg)': 'sodium'}
IMPLAUSIBLE = {'Cappuccino'}


def download():
    PDF_DIR.mkdir(parents=True, exist_ok=True)
    path = PDF_DIR / 'theobroma-nutrition-guide.pdf'
    req = urllib.request.Request(PDF_URL, headers={'User-Agent': UA})
    with urllib.request.urlopen(req, timeout=90) as r:
        path.write_bytes(r.read())
    time.sleep(0.3)
    return path


def num(v):
    v = (v or '').strip()
    if v.startswith('<'):
        return 0.0
    try:
        return float(v)
    except ValueError:
        return None


def misprinted(cal, p, c, f):
    est = 4 * p + 4 * c + 9 * f
    if cal >= 60 and abs(est - cal) / cal > 1 / 3:
        return f'{cal:g} kcal vs {est:.0f} from macros'
    if est >= 30 and cal < est / 2:
        return f'{cal:g} kcal vs {est:.0f} from macros'
    return None


def cards(path):
    """Yield (section, raw name, serve text, {field: per-serve value}) for every card, in reading order."""
    doc = pymupdf.open(path)
    section = None
    for page in doc:
        toks = [t.strip() for t in page.get_text().split('\n') if t.strip()]
        i = 0
        while i < len(toks):
            if toks[i] != 'Per Serve':
                i += 1
                continue
            # the name sits above "Per Serve", after the previous card's "Allergens :" line (or a section heading)
            j = i - 1
            name_parts = []
            while j >= 0 and not toks[j].startswith('Allergens') and not toks[j].startswith('however, calorie'):
                name_parts.insert(0, toks[j])
                j -= 1
            while name_parts and name_parts[0] in SECTIONS:
                section = name_parts.pop(0)
            serve = toks[i + 1]
            vals = {}
            k = i + 2
            while k < len(toks) and not toks[k].startswith('Allergens'):
                if toks[k] in FIELDS and k + 1 < len(toks):
                    vals[FIELDS[toks[k]]] = num(toks[k + 1])
                k += 1
            yield section, ' '.join(name_parts), serve, vals
            i = k


def main():
    path = download()
    rows, dropped = [], []
    for section, raw, serve, v in cards(path):
        raw = re.sub(r'\s+', ' ', raw).strip()
        m = re.match(r'(.*?)\s*\[(.+?)\]\s*$', raw)
        base, size = (m.group(1), m.group(2)) if m else (raw, None)
        base = base.strip()
        if base in ('', 'Cake'):
            dropped.append(f'"{raw or "?"}" (name cut off)')
            continue
        if base in IMPLAUSIBLE:
            dropped.append(f'{base} ({v.get("cal"):g} kcal, {v.get("sugar"):g} g sugar for {serve.strip()}: not plausible)')
            continue
        if None in (v.get('cal'), v.get('p'), v.get('c'), v.get('f')):
            dropped.append(f'{raw} (figures missing)')
            continue
        why = misprinted(v['cal'], v['p'], v['c'], v['f'])
        if why:
            dropped.append(f'{raw} ({why})')
            continue
        grams = re.sub(r'\s+', ' ', serve).strip()
        pack = re.sub(r'(\d)\s*(k?g)$', r'\1 \2', size.lower().replace('1/2kg', '500g')) if size else None
        if size and re.match(r'^1\s*piece$', size, re.I):
            serve_txt = f'1 piece ({grams})'
        elif size and re.match(r'^\d+\s*pieces$', size, re.I):
            serve_txt = f'1 serving ({grams}, pack of {size.lower()})'
        elif size and size.lower() in ('single', 'slice'):
            serve_txt = f'1 {size.lower()} ({grams})'
        elif size:
            serve_txt = f'1 serving ({grams}, from a {pack} ' + ('cake)' if re.search(r'cake|cheesecake', base, re.I) else 'pack)')
        else:
            serve_txt = f'1 serving ({grams})'
        rows.append({'base': base, 'size': size, 'section': section, 'serve': serve_txt, 'serve_g': grams, 'v': v})

    # one row per product: sizes that only change the pack keep one row; differing figures keep the size in the name
    by_base = {}
    for r in rows:
        by_base.setdefault(r['base'], []).append(r)
    items = []
    for base, group in by_base.items():
        uniq = []
        for r in group:
            key = tuple(r['v'].get(k) for k in ('cal', 'p', 'c', 'f'))
            if any(key == tuple(u['v'].get(k) for k in ('cal', 'p', 'c', 'f')) for u in uniq):
                dropped.append(f'{base} [{r["size"]}] (same figures as another size)')
                continue
            uniq.append(r)
        if len(uniq) > 1:
            # a card with no size in brackets that weighs the same as a sized one can't be told apart from it
            sized_w = {r['serve_g'] for r in uniq if r['size']}
            for r in [r for r in uniq if not r['size'] and r['serve_g'] in sized_w]:
                dropped.append(f'{base} (listed twice at {r["serve_g"]}; kept the one with a size)')
                uniq.remove(r)
        sizes_differ = len({r['size'] for r in uniq}) == len(uniq) and all(r['size'] for r in uniq)
        for r in uniq:
            name = base
            if len(uniq) > 1:
                s = r['size']
                if sizes_differ and re.match(r'^[\d/.]+\s*k?g$', s, re.I):
                    label = re.sub(r'(\d)\s*(k?g)$', r'\1 \2', s.lower().replace('1/2kg', '500g'))
                    name = f'{base} ({label} cake)' if 'cake' in base.lower() else f'{base} ({label})'
                elif sizes_differ and s.lower() in ('slice', 'single'):
                    name = f'{base} ({s.lower()})'
                else:
                    name = f'{base} ({r["serve_g"]})'
            v = r['v']
            cat = SECTIONS.get(r['section'], 'sweet')
            if cat == 'main' and re.search(r'samosa|puff|wada pao', base, re.I):
                cat = 'side'
            if re.search(r'crackers', base, re.I) and not re.search(r'sweet', base, re.I):
                cat = 'side'
            meat = ['chicken'] if re.search(r'chicken', base, re.I) else None
            items.append({
                'name': name, 'cat': cat, 'serve': r['serve'],
                'cal': round(v['cal']), 'kj': None, 'p': v['p'], 'c': v['c'], 'f': v['f'],
                'sat': v.get('sat'), 'sugar': v.get('sugar'), 'fibre': None, 'sodium': v.get('sodium'), 'salt': None,
                'contains': None, 'may': None, 'vg': None, 'meat': meat,
            })

    src = ("Theobroma Nutrition and Allergen Guide, June 2026 (PDF linked from theobroma.in/nutritional-information), per serve "
           "as printed: a slice of cake, one piece, or a 30 g portion of a loaf or pack. Calories as published. No allergens: the "
           "guide's \"Nut\" doesn't split peanut from tree nut and some cakes say \"None declared\". Not stated to be halal. "
           f"Left out {len(dropped)} row(s): " + '; '.join(dropped) + '.')
    out = {
        'chain': 'in-theobroma', 'name': 'Theobroma', 'how': 'Official nutrition and allergen guide (PDF)',
        'url': PAGE_URL, 'src': src, 'checked': date.today().isoformat(),
        'energy': 'cal', 'halal': False, 'appStoreID': 0, 'appName': 'Theobroma', 'items': items,
    }
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'Theobroma IN: {len(items)} items -> {OUT.name}; left out {len(dropped)}: {dropped}')


if __name__ == '__main__':
    main()
