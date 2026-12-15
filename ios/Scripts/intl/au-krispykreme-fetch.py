#!/usr/bin/env python3
"""Krispy Kreme (Australia): the "View Nutrition Information" panel on each product page of krispykreme.com.au, saved as
au-krispykreme-source.json.

krispykreme.com.au/products lists the menu in sections (Doughnuts, Bites, Bagels, Beverages, packs, combos ...). Every
single-item product page carries an Australian nutrition panel in its HTML (a popup, but server-rendered): serving size,
then per serving and per 100 g energy (kJ), protein, fat, saturated fat, carbs, sugars and sodium, the ingredients and a
"CONTAINS:" / "MAY BE PRESENT:" (or "MAY CONTAIN:") allergen statement. Drinks sold in sizes have one panel per size
(Small / Regular / Large / Extra Large); the Original Glazed Kreme Shake has one set for drive-thru stores (Carpigiani
machine) and one for other stores. A plain request gets each page; robots.txt asks for 10 s between requests, so a run
takes about ten minutes. Pages are kept for the day under $PDF_DIR (or the system temp folder) so a re-run the same day
doesn't fetch them again. Panels are dated "Updated dd/mm/yyyy" where the page says so.

Rows: one per panel, sizes as "(small)", "(regular)" ... where a page has more than one size; drive-thru Kreme Shakes as "(small, drive-thru)". The bagel with
spreads panel is for the plain bagel, so that row is "Plain Bagel". Per-serve figures printed as "< 1 g" are worked out
from the per-100 g column where the serving weight or volume is given.
Left out:
- packs, dozens, celebration packs and combos (multiples of the single items), pet treats;
- bottled and canned drinks from other brands (Coca-Cola range, Fanta, Sprite, Powerade, Mt Franklin);
- product pages with no panel (named in `src`);
- rows whose kJ is more than a third away from 4p + 4c + 9f (counted in `src`).
Allergens: the statements follow the Australian labelling list (gluten cereals, wheat, milk, egg, soy, sesame, peanut,
tree nuts, fish, crustacea, lupin, sulphites), so contains/may cover all twelve keys. Names marked "(VG)" on the site are the vegan range (vg "vegan"); otherwise
vg is "vegetarian" where the panel says ovo-lacto vegetarian suitable.

Run: python3 ios/Scripts/intl/au-krispykreme-fetch.py
"""
import html as htmllib
import json
import os
import pathlib
import re
import tempfile
import time
import urllib.request
from datetime import date, datetime

HERE = pathlib.Path(__file__).parent
OUT = HERE / 'au-krispykreme-source.json'
CACHE = pathlib.Path(os.environ.get('PDF_DIR') or tempfile.gettempdir()) / 'au-krispykreme'
SITE = 'https://www.krispykreme.com.au'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
DELAY = 10                                  # robots.txt Crawl-delay
SECTIONS = {'Doughnuts': 'sweet', 'Bites': 'sweet', 'Bagels': 'breakfast', 'Beverages': 'drink'}
OTHER_BRANDS = re.compile(r'powerade|fanta|sprite|coke|cola|mt-franklin')
SIZES = {'small': 'small', 'sml': 'small', 'regular': 'regular', 'reg': 'regular', 'medium': 'medium',
         'large': 'large', 'lrg': 'large', 'extra large': 'extra large', 'xlrg': 'extra large'}
ALLERGENS = [
    (r'wheat|spelt', ['gluten', 'wheat']), (r'gluten|barley|\brye\b|\boats?\b', ['gluten']), (r'milk|dairy', ['milk']),
    (r'\beggs?\b', ['egg']), (r'\bsoy|soya', ['soy']), (r'sesame', ['sesame']), (r'peanut', ['peanut']),
    (r'tree ?nut|almond|hazelnut|macadamia|pistachio|cashew|walnut|pecan', ['treenut']), (r'\bfish\b|salmon', ['fish']),
    (r'crustacea|shellfish|mollusc|prawn', ['shellfish']), (r'lupin', ['lupin']), (r'sulphite|sulfite', ['sulphites']),
]
KEYS = ['gluten', 'wheat', 'milk', 'egg', 'soy', 'sesame', 'peanut', 'treenut', 'fish', 'shellfish', 'lupin', 'sulphites']

_last = [0.0]


def get(url):
    wait = DELAY - (time.time() - _last[0])
    if wait > 0:
        time.sleep(wait)
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'en-AU,en;q=0.9'})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            return r.read().decode('utf-8', 'replace')
    finally:
        _last[0] = time.time()


def page(slug):
    """A product page, from today's cache when there is one."""
    f = CACHE / f'{slug}.html'
    if f.exists() and date.fromtimestamp(f.stat().st_mtime) == date.today() and f.stat().st_size > 1000:
        return f.read_text()
    text = get(f'{SITE}/products/{slug}')
    f.write_text(text)
    return text


def section_slugs(menu_html):
    marks = sorted((m.start(), m.group(1)) for m in re.finditer(r'id="([A-Za-z0-9_]+)"', menu_html)
                   if m.group(1) in SECTIONS or re.match(r'\d_Packs|Celebration_Packs|Combos|Doughnut_Packs|Pet_Treats',
                                                         m.group(1)))
    out = []
    for i, (pos, name) in enumerate(marks):
        if name not in SECTIONS:
            continue
        end = marks[i + 1][0] if i + 1 < len(marks) else len(menu_html)
        for slug in dict.fromkeys(re.findall(r'href="https://www\.krispykreme\.com\.au/products/([a-z0-9-]+)"',
                                             menu_html[pos:end])):
            out.append((slug, SECTIONS[name]))
    return out


def tokens(product_html):
    i = product_html.find('nutritional-information-container')
    if i < 0:
        return None
    j = product_html.find('require([', i)
    seg = re.sub(r'<style.*?</style>', '', product_html[i:j if j > 0 else i + 80000], flags=re.S)
    seg = htmllib.unescape(re.sub(r'<[^>]+>', '|', seg)).replace('\xa0', ' ')
    return [t.strip() for t in re.split(r'\s*\|\s*', seg) if t.strip()]


def value(t):
    """(number, less_than) from '764 kJ (183 Cal)', '9.1g', '< 1 g', 'Less Than 1 g'."""
    t = t.strip()
    lt = bool(re.match(r'(<|less than)', t, re.I))
    m = re.search(r'(\d+(?:\.\d+)?)', t.replace(',', ''))
    if not m:
        return None, lt
    v = float(m.group(1))
    return (int(v) if v == int(v) else v), lt


def keys_in(text):
    found = set()
    for pat, keys in ALLERGENS:
        if re.search(pat, text, re.I):
            found.update(keys)
    return [k for k in KEYS if k in found]


def panels(toks):
    """Each nutrition panel on a page: figures, the text before it (title, size, serving) and the text after it."""
    starts = [i for i, t in enumerate(toks) if t == 'Energy']
    out, prev_end = [], 0
    for n, k in enumerate(starts):
        labels = {}
        for lab, pat in (('p', r'^Protein$'), ('f', r'^Fat, Total'), ('c', r'^Carbohydrate'), ('sodium', r'^Sodium$')):
            labels[lab] = next((i for i in range(k + 1, min(k + 30, len(toks))) if re.match(pat, toks[i])), None)
        if None in labels.values():
            continue
        def nums(a, b):
            return [value(t) for t in toks[a:b] if re.match(r'^(<|less than|\d)', t, re.I)]
        e = nums(k + 1, labels['p'])
        p = nums(labels['p'] + 1, labels['f'])
        fs = nums(labels['f'] + 1, labels['c'])
        cs = nums(labels['c'] + 1, labels['sodium'])
        na = nums(labels['sodium'] + 1, labels['sodium'] + 3)
        if len(e) < 2 or len(p) < 2 or len(fs) < 4 or len(cs) < 4 or len(na) < 1:
            continue
        end = labels['sodium'] + 3
        nxt = starts[n + 1] if n + 1 < len(starts) else len(toks)
        out.append({
            'before': toks[prev_end:k], 'after': toks[end:nxt],
            'serve': {'kj': e[0], 'p': p[0], 'f': fs[0], 'sat': fs[1], 'c': cs[0], 'sugar': cs[1], 'sodium': na[0]},
            'per100': {'kj': e[1], 'p': p[1], 'f': fs[2], 'sat': fs[3], 'c': cs[2], 'sugar': cs[3],
                       'sodium': na[1] if len(na) > 1 else (None, False)},
        })
        prev_end = end
    return out


def allergen_text(after):
    text = ' '.join(after)
    con = re.search(r'\bCONTAINS\s*:?(.*?)(?=MAY (?:BE PRESENT|CONTAIN)|HALAL|OVO-LACTO|NON\b|Updated|$)', text, re.I)
    may = re.search(r'MAY (?:BE PRESENT|CONTAIN(?: TRACES OF)?)\s*:?(.*?)(?=HALAL|OVO-LACTO|NON\b|Updated|Nutritional '
                    r'Information Disclaimer|NUTRITION INFORMATION|$)', text, re.I)
    return (keys_in(con.group(1)) if con else None), (keys_in(may.group(1)) if may else None)


def main():
    CACHE.mkdir(parents=True, exist_ok=True)
    menu = get(f'{SITE}/products')
    products = [(s, c) for s, c in section_slugs(menu) if not OTHER_BRANDS.search(s)]
    if not products:
        raise SystemExit('Krispy Kreme AU: no products found on /products')

    items, names, dropped, no_panel, updated = [], set(), [], [], []
    for slug, cat in products:
        html = page(slug)
        nm = re.search(r'itemprop="name"[^>]*>([^<]+)', html)
        pname = re.sub(r'\s*-\s*Limited Edition$', '', htmllib.unescape(nm.group(1)).strip()) if nm else slug
        pname = re.sub(r'[®™]', '', pname).replace('’', "'").strip()
        vegan = bool(re.search(r'\(VG\)\s*$', pname))      # "(VG)" marks the vegan range; "(I)" is an internal tag
        pname = re.sub(r'\s*\((VG|I)\)\s*$', '', pname)
        toks = tokens(html)
        found = panels(toks) if toks else []
        if not found:
            no_panel.append(pname)
            continue
        for d in re.findall(r'Update[d]?\s*(\d{1,2})[./](\d{1,2})[./](\d{4})', ' '.join(toks)):
            updated.append(date(int(d[2]), int(d[1]), int(d[0])))
        for pnl in found:
            before = ' | '.join(pnl['before'])
            size = None
            m = re.search(r' - (Small|Regular|Medium|Large|Extra Large)\b', before) or \
                re.search(r'\bSize \| (Small|Regular|Medium|Large|Extra Large)\b', before) or \
                re.search(r'\((Regular|Small|Large) Size\)', before)
            if m:
                size = SIZES[m.group(1).lower()]
            drive = bool(re.search(r'Drive Thru Store', before)) and 'Non-Drive-Thru' not in before
            sv = re.search(r'Serving [Ss]ize\s*\|?\s*:?\s*\|?\s*:?\s*([\d.]+)\s*(g|mL|ml)', before)
            amount, unit = (float(sv.group(1)), sv.group(2).lower()) if sv else (None, None)
            name = pname
            if re.search(r'\(Plain Bagel\)', before):
                name = 'Plain Bagel'
            tags = [t for t in (size if len(found) > 1 else None, 'drive-thru' if drive else None) if t]
            rname = f"{name} ({', '.join(tags)})" if tags else name
            if rname in names:
                continue
            v = {}
            for key, (x, lt) in pnl['serve'].items():
                y = pnl['per100'].get(key, (None, False))[0]
                if lt and y is not None and amount:
                    x = round(y * amount / 100, 1)
                v[key] = x
            if any(v.get(k) is None for k in ('kj', 'p', 'c', 'f')):
                continue
            cal = v['kj'] / 4.184
            if abs(4 * v['p'] + 4 * v['c'] + 9 * v['f'] - cal) > cal / 3:
                dropped.append(rname)
                continue
            amt = f'{amount:g} {"mL" if unit == "ml" else unit}' if amount else None
            if cat == 'drink':
                serve = f"{size or '1 serve'} ({amt})" if amt else (size or '1 serve')
            elif 'Bites' in pname:
                serve = f'3 bites ({amt})' if amt else '3 bites'
            else:
                unit_word = 'bagel' if cat == 'breakfast' else 'doughnut'
                serve = f'1 {unit_word} ({amt})' if amt else f'1 {unit_word}'
            contains, may = allergen_text(pnl['after'])
            after = ' '.join(pnl['after'])
            if contains is not None and may is not None:
                may = [k for k in may if k not in contains]
            # "Gluten" with no cereal named doesn't say whether it's wheat (diet-info.py, nz-krispykreme-fetch.py): not stated.
            stated = set(contains or []) | set(may or [])
            unk = ['wheat'] if 'gluten' in stated and 'wheat' not in stated and \
                not re.search(r'barley|\brye\b|\boats?\b|spelt', after, re.I) else []
            vg = 'vegan' if vegan else 'vegetarian' if re.search(r'(?<!NON )OVO-LACTO- ?VEGETARIAN SUITABLE', after) and \
                not re.search(r'\bNON\s*OVO', after) else None
            names.add(rname)
            items.append({
                'name': rname, 'cat': cat, 'serve': serve, 'cal': None, 'kj': v['kj'], 'p': v['p'], 'c': v['c'],
                'f': v['f'], 'sat': v.get('sat'), 'sugar': v.get('sugar'), 'fibre': None, 'sodium': v.get('sodium'),
                'salt': None, 'contains': contains, 'may': may if contains is not None else None, 'vg': vg, 'meat': None,
                **({'unk': unk} if unk and contains is not None else {}),
            })
    if not items:
        raise SystemExit('Krispy Kreme AU: no panels read')

    span = f'panels updated {min(updated):%-d %b %Y} to {max(updated):%-d %b %Y} where dated' if updated else 'undated'
    src = (f"Krispy Kreme Australia product pages (krispykreme.com.au/products), the 'View Nutrition Information' panel on "
           f"each, {span}; per serve as published (drinks per size; Kreme Shake for drive-thru and other stores). "
           f"Left out: packs, dozens, combos and pet treats (multiples of single items) and other brands' canned and "
           f"bottled drinks")
    if no_panel:
        src += f"; pages with no panel ({', '.join(no_panel)})"
    if dropped:
        src += f"; {len(dropped)} row(s) whose kJ is more than a third away from their macros ({', '.join(dropped)})"
    out = {
        'chain': 'au-krispykreme', 'name': 'Krispy Kreme', 'how': 'Official product pages', 'url': SITE + '/products',
        'src': src + '.', 'checked': date.today().isoformat(), 'energy': 'kj', 'halal': False, 'covers': KEYS,
        'allergens_v2': True,        # bare "gluten" leaves wheat in unk (au-chains.py reads older files conservatively)
        'appStoreID': 0, 'appName': None, 'items': items,
    }
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'Krispy Kreme AU: {len(items)} items, {len(dropped)} dropped, {len(no_panel)} without a panel -> {OUT.name}')


if __name__ == '__main__':
    main()
