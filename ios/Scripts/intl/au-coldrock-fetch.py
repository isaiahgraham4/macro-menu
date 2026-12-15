#!/usr/bin/env python3
"""Cold Rock Ice Creamery (Australia): the "Nutritional Information" PDF linked in the footer of coldrock.com.au, saved as
au-coldrock-source.json.

The PDF (wp-content/uploads/2023/02/Updated-2023-nutritional-info.pdf) is the nutrition-panel section of Cold Rock's
Franchise Operations Manual, dated November 2022 and uploaded February 2023. Every page is one table, "calculated per
100g": flavour, energy (kJ), protein, fat, saturated fat, carbs, sugars, sodium and an ingredients cell that ends in an
"ALLERGENS:" statement. The tables are read with pymupdf's find_tables().

Cold Rock publishes ice cream per 100 g only (no scoop, cup or cone weights, and no figures for mix-ins), so each flavour
is one 100 g row, the way Yo-Chi's frozen yogurt is; a serve's weight can be typed in.

The PDF holds two sets of panels: section 3.31a (2 pages) for the "Everest" base with 13 core flavours, and section 3.31c
(the "Bulla base", 7 pages) with the full range, the same core flavours included. Only the Bulla base pages are used, so a
flavour doesn't appear twice with two sets of figures.

Allergens: each flavour's statement follows the Australian labelling list (gluten cereals named, peanuts, tree nuts, milk,
egg, soy, sesame, fish, crustacea, lupin, sulphites), so contains covers all twelve keys. "Tree nuts (processing)" means
shared processing, so it's may contain (treenut), not contains. The PDF has no per-flavour may-contain list (only a
generic note that small amounts of allergens may be present in any flavour, naming none; the app shows its own shared-
kitchen warning). "Gluten" with no cereal named leaves wheat not stated (unk).
Left out: rows whose kJ is more than a third away from 4p + 4c + 9f (counted in `src`).

Run: python3 ios/Scripts/intl/au-coldrock-fetch.py   (the PDF is saved under $PDF_DIR or the system temp folder)
"""
import json
import os
import pathlib
import re
import tempfile
import urllib.request
from datetime import date

import pymupdf
import safe_fetch  # https on HOSTS only, redirects too (beside this file)

HERE = pathlib.Path(__file__).parent
OUT = HERE / 'au-coldrock-source.json'
PDF_DIR = pathlib.Path(os.environ.get('PDF_DIR') or tempfile.gettempdir()) / 'au-coldrock'
SITE = 'https://coldrock.com.au/'
# Links on these pages are only followed to these https hosts (a leading dot: any subdomain), redirects included.
HOSTS = {'coldrock.com.au', 'www.coldrock.com.au'}
FALLBACK_PDF = SITE + 'wp-content/uploads/2023/02/Updated-2023-nutritional-info.pdf'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
COLS = ['kj', 'p', 'f', 'sat', 'c', 'sugar', 'sodium']    # table order after the flavour name
ALLERGENS = [
    (r'wheat|spelt', ['gluten', 'wheat']), (r'gluten|barley|\brye\b|\boats?\b', ['gluten']), (r'milk|dairy', ['milk']),
    (r'\beggs?\b', ['egg']), (r'\bsoy|soya', ['soy']), (r'sesame', ['sesame']), (r'peanut', ['peanut']),
    (r'tree ?nut|almond|hazelnut|macadamia|pistachio|cashew|walnut|pecan', ['treenut']), (r'\bfish\b', ['fish']),
    (r'crustacea|shellfish|mollusc', ['shellfish']), (r'lupin', ['lupin']), (r'sulphite|sulfite', ['sulphites']),
]
KEYS = ['gluten', 'wheat', 'milk', 'egg', 'soy', 'sesame', 'peanut', 'treenut', 'fish', 'shellfish', 'lupin', 'sulphites']


def get(url):
    req = urllib.request.Request(url.replace(' ', '%20'), headers={'User-Agent': UA, 'Accept-Language': 'en-AU,en;q=0.9'})
    with safe_fetch.urlopen(req, HOSTS, timeout=90) as r:
        return r.read()


def num(s):
    s = (s or '').strip()
    if s.startswith('<'):
        return 0                       # "<0.1"
    try:
        v = float(s)
    except ValueError:
        return None
    return int(v) if v == int(v) else v


def small_words(n):
    return re.sub(r'(?<=\s)(Of|The|And|N)(?=\s)', lambda m: m.group(1).lower(), n)


def name_of(cell):
    n = re.sub(r'\s+', ' ', cell).strip()
    n = re.sub(r'^COLD ROCK ', '', n, flags=re.I)
    m = re.match(r'(?i)sorbet\s*-\s*(.+)', n)
    if m:
        return small_words(f'{m.group(1).strip().title()} Sorbet')
    n = n.title() if n.isupper() else n
    return small_words(f'{n.replace(" And ", " & ")} Ice Cream')


def keys_in(text):
    found = set()
    for pat, keys in ALLERGENS:
        if re.search(pat, text, re.I):
            found.update(keys)
    return [k for k in KEYS if k in found]


def allergens(cell):
    """(contains, may, unk) from a flavour's ALLERGENS statement; (None, None, None) when it has none."""
    m = re.search(r'ALLERGENS?:\s*(.*)$', re.sub(r'\s+', ' ', cell), re.I)
    if not m:
        return None, None, None
    text = m.group(1)
    processing = re.search(r'(?i)tree nuts \(processing\)', text)
    text = re.sub(r'(?i)(other )?tree nuts \(processing\)', '', text)     # shared processing: may contain, below
    text = re.sub(r'(?i)contains \d[\d.]*\s*ml alcohol.*', '', text)
    contains = [] if re.fullmatch(r'(?i)\s*nil\.?\s*', text) else keys_in(text)
    may = ['treenut'] if processing and 'treenut' not in contains else []
    unk = ['wheat'] if 'gluten' in contains and 'wheat' not in contains and \
        not re.search(r'barley|\brye\b|\boats?\b|spelt', text, re.I) else []     # which cereal isn't said
    return contains, may, unk


def main():
    home = get(SITE).decode('utf-8', 'replace')
    m = re.search(r'href="(https?://[^"]+\.pdf)"[^>]*>\s*Nutritional Information', home, re.I) or \
        re.search(r'href="(https?://coldrock\.com\.au/wp-content/uploads/[^"]*nutritional[^"]*\.pdf)"', home, re.I)
    pdf_url = m.group(1) if m else FALLBACK_PDF
    PDF_DIR.mkdir(parents=True, exist_ok=True)
    path = PDF_DIR / pathlib.Path(pdf_url).name
    path.write_bytes(get(pdf_url))
    doc = pymupdf.open(path)
    edition = re.search(r'(January|February|March|April|May|June|July|August|September|October|November|December)\s+(\d{4})',
                        doc[0].get_text())

    items, dropped, names = [], [], set()
    for page in doc:
        if '3.31a' in page.get_text():         # the Everest-base panels; the Bulla-base pages cover the same flavours
            continue
        for table in page.find_tables().tables:
            rows = table.extract()
            if not rows or 'FLAVOUR' not in (rows[0][0] or '').upper():
                continue
            for r in rows[1:]:
                if not r[0] or len(r) < 9:
                    continue
                v = dict(zip(COLS, (num(c) for c in r[1:8])))
                if any(v.get(k) is None for k in ('kj', 'p', 'c', 'f')):
                    continue
                name = name_of(r[0])
                if name in names:
                    continue
                cal = v['kj'] / 4.184
                if abs(4 * v['p'] + 4 * v['c'] + 9 * v['f'] - cal) > cal / 3:
                    dropped.append(name)
                    continue
                names.add(name)
                contains, may, unk = allergens(r[8] or '')
                items.append({
                    'name': name, 'cat': 'sweet', 'serve': "100 g · Cold Rock publishes per 100 g only",
                    'cal': None, 'kj': v['kj'], 'p': v['p'], 'c': v['c'], 'f': v['f'], 'sat': v['sat'], 'sugar': v['sugar'],
                    'fibre': None, 'sodium': v['sodium'], 'salt': None, 'contains': contains, 'may': may or None,
                    'vg': None, 'meat': None, **({'unk': unk} if unk else {}),
                })
    if not items:
        raise SystemExit('Cold Rock: no rows read from the nutrition PDF')

    ed = f'{edition.group(1)} {edition.group(2)}' if edition else 'undated'
    src = (f"Cold Rock nutritional information PDF linked from coldrock.com.au (Franchise Operations Manual nutrition panels, "
           f"{ed}, uploaded Feb 2023), per 100 g of ice cream or sorbet; no scoop/cup/cone weights or mix-in figures are "
           f"published. Bulla-base panels (full range) used; the 13-flavour Everest-base panels in the same PDF left out. "
           f"Allergens from each flavour's ALLERGENS statement; 'tree nuts (processing)' is may contain, and the PDF "
           f"has only a generic may-contain note naming no allergen")
    if dropped:
        src += f"; {len(dropped)} row(s) whose kJ is more than a third away from their macros ({', '.join(dropped)})"
    out = {
        'chain': 'au-coldrock', 'name': 'Cold Rock', 'how': 'Official nutrition PDF', 'url': pdf_url, 'src': src + '.',
        'checked': date.today().isoformat(), 'energy': 'kj', 'halal': False, 'covers': KEYS,
        'allergens_v2': True,       # processing tree nuts as may, bare gluten leaves wheat unk (au-chains.py reads older files conservatively)
        'appStoreID': 1529234494, 'appName': 'Cold Rock Ice Creamery', 'items': items,
    }
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'Cold Rock: {len(items)} items, {len(dropped)} dropped -> {OUT.name}')


if __name__ == '__main__':
    main()
