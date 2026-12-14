#!/usr/bin/env python3
"""Baskin-Robbins (US): the Nutrition Guide that baskinrobbins.com/en/nutrition serves, saved as us-baskin-source.json.

That address answers a plain request with the guide itself, a 17-page PDF printed from Baskin-Robbins' own nutrition page
("Printed on 11-17-2026. Information can change frequently..."). It is in two parts, Limited Time Products and Permanent
Products, each a run of tables (Flavors, Sundaes, Milkshakes, Cones, Handmade Novelties...) with the serving size, then
calories, fat, saturated fat, trans fat, cholesterol, sodium, carbs, fibre, total and added sugars, sugar alcohol, protein,
vitamin D, calcium, iron and potassium. The column titles are printed sideways, so figures are read by position: a row is
the band between the table's cell edges (the PDF's shaded / bordered cell boxes), and its 16 figures are the numbers on the
Calories line, left to right.

Rows as the guide gives them: each ice cream flavour twice (2.5 oz kids scoop and 4 oz regular scoop), each drink once per
size (small 16 / medium 24 / large 32 fl oz), sundaes, cakes (1/10 cake), Polar Pizza (1/8 pie), novelties and bars one each.
Cones are cat "extra": the guide lists them on their own, without the ice cream.
Names drop ® / ™ and the "(520 CAL)" menu-board notes; spelling slips in the guide are fixed ("Chese", "wth").

Left out:
- Pre-Packed Quarts (take-home quarts, per 2/3 cup; the same flavours are listed by the scoop);
- a flavour listed twice (Limited Time and Permanent) keeps its first row;
- rows whose calories are far from 4p + 4c + 9f (more than a third out), counted in `src`.
Saturated fat is left blank where the guide gives more of it than total fat (the Mangonadas: 0 g fat, 1 g saturated).
Allergens: the guide has none, so contains/may are null for every item.

Run: python3 ios/Scripts/intl/us-baskin-fetch.py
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
OUT = HERE / 'us-baskin-source.json'
# The PDF is a download, kept out of the repo: $PDF_DIR, or the system temp folder
PDF_DIR = pathlib.Path(os.environ.get('PDF_DIR') or tempfile.gettempdir()) / 'us-baskin'
URL = 'https://www.baskinrobbins.com/en/nutrition'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
COLS = ['cal', 'f', 'sat', 'trans', 'chol', 'sodium', 'c', 'fibre', 'sugar', 'added', 'alc', 'p', 'vitd', 'calcium', 'iron', 'potassium']
NAME_X, SERVE_X = 135, 135          # name column ends / serving column starts here (points)
SKIP_SECTION = re.compile(r'Pre-Packed Quarts', re.I)
TYPOS = {'Chese': 'Cheese', ' wth ': ' with ', '(895g)': '(89g)'}
SIZES = {'16': 'small', '24': 'medium', '32': 'large'}


def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'en-US,en;q=0.9'})
    with urllib.request.urlopen(req, timeout=120) as r:
        return r.read()


def table_rows(doc):
    """Every table row: section, name, serving and the 16 figures."""
    out = []
    for p in doc:
        words = p.get_text('words')
        spans = [s for b in p.get_text('dict')['blocks'] for l in b.get('lines', []) for s in l['spans']]
        heads = [s for s in spans if s['text'] == 'Calories' and 'Bold' in s['font']]
        if not heads:
            continue
        calx = heads[0]['bbox'][0] - 4
        hdr = []                                        # (top, bottom, section) of each table's header row
        for h in heads:
            cy = (h['bbox'][1] + h['bbox'][3]) / 2
            near = [s for s in spans if 'Bold' in s['font'] and s['size'] < 10 and abs((s['bbox'][1] + s['bbox'][3]) / 2 - cy) < 30]
            sect = ' '.join(s['text'] for s in near if s['bbox'][2] < calx - 30 and s['text'] != 'Serving Size')
            hdr.append((min(s['bbox'][1] for s in near) - 2, max(s['bbox'][3] for s in near), sect))
        edges = sorted({v for r in p.get_drawings() if r.get('fill') and r['rect'].x0 < 40
                        and (125 < r['rect'].x1 < 145 or r['rect'].width < 1) for v in (r['rect'].y0, r['rect'].y1)})
        foot = min([w[1] for w in words if w[4].startswith('file:')] + [p.rect.y1])
        anchors = sorted({w[1] for w in words if calx <= w[0] < calx + 25 and re.fullmatch(r'[\d,.]+|-|None', w[4])})
        for y in anchors:
            above = [h for h in hdr if h[1] <= y]
            if not above:
                continue
            h, cy = above[-1], y + 3
            top = max([e for e in edges if e <= cy] + [h[1]])
            bottom = min([e for e in edges if e > cy] + [hh[0] for hh in hdr if hh[0] > y] + [foot])
            row = sorted([w for w in words if top <= (w[1] + w[3]) / 2 < bottom], key=lambda w: (round(w[1]), w[0]))
            out.append({'sect': h[2],
                        'name': ' '.join(w[4] for w in row if w[2] < NAME_X),
                        'serve': ' '.join(w[4] for w in row if SERVE_X <= w[0] < calx),
                        'nums': [w[4] for w in sorted([w for w in row if w[0] >= calx and abs(w[1] - y) < 3], key=lambda w: w[0])]})
    return out


def num(v):
    if not re.fullmatch(r'[\d,.]+', v):
        return None                  # "-" or "None": not given
    x = float(v.replace(',', ''))
    return int(x) if x == int(x) else x


def tidy(s):
    s = re.sub(r'[®™]|(?<=[a-z])TM\b', '', s)
    for wrong, right in TYPOS.items():
        s = s.replace(wrong, right)
    s = re.sub(r'\s*\([\d,–-]+ CAL\)', '', s)
    s = re.sub(r'(\w)- (\w)', r'\1-\2', s)          # "Pre- Packed" split across lines
    return re.sub(r'\s+', ' ', s).strip()


def serving(s):
    """"1 - 4 oz Scoop (113 grams)" -> "1 scoop, 4 oz (113 g)"; "1 Bar (60g)" -> "1 bar (60 g)"."""
    s = tidy(s)
    g = re.search(r'\((\d+)\s*g(?:rams?)?\)|\((\d+)\s*$', s)
    grams = (g.group(1) or g.group(2)) if g else None
    s = re.sub(r'\s*\(\d+\s*g(?:rams?)?\)|\s*\(\d+\s*$|\s*grams\)', '', s).strip()
    m = re.match(r'^(?:1 - )?([\d.]+) oz(?: Scoop)?$', s) or re.match(r'^(?:1 - )?([\d.]+) oz Scoop', s)
    if m:
        s = f'1 scoop, {m.group(1)} oz'
    s = s.replace('Serving', 'serving').replace('Sundae', 'sundae').replace('Bar', 'bar').replace('Cone', 'cone') \
         .replace('Cake Slice', 'slice').replace('Cake', 'cake').replace('Pie', 'pie').replace('Banana Pop', 'banana pop') \
         .replace('Brownie', 'brownie').replace('Scoop', 'scoop')
    return s + (f' ({grams} g)' if grams else '')


def name_for(sect, name, serve):
    name = tidy(name)
    m = re.match(r'^(.*?) - (Large|Medium|Small)$', name)
    oz = re.match(r'^(\d+) fl oz', serve)
    if m:
        size = m.group(2).lower()
        return f'{m.group(1)} ({size}, {oz.group(1)} fl oz)' if oz else f'{m.group(1)} ({size})'
    if oz and re.search(r'shake|beverage|cappy|float|freeze', f'{sect} {name}', re.I) and 'Bottled' not in sect:
        return f'{name} ({SIZES.get(oz.group(1), "")}, {oz.group(1)} fl oz)'.replace('(, ', '(')
    sc = re.search(r'scoop, ([\d.]+) oz', serve)
    if sc and re.search(r'flavors', sect, re.I):
        return f'{name} ({sc.group(1)} oz scoop)'
    return name


def category(sect, name):
    if re.search(r'^cones$', sect, re.I):
        return 'extra'
    if re.search(r'beverage|milkshake', sect, re.I) or re.search(r'shake|cappy|smoothie|mangonada|colada|float|freeze', name, re.I) \
            and not re.search(r'\bbar$', name, re.I):
        return 'drink'
    return 'sweet'


def main():
    PDF_DIR.mkdir(parents=True, exist_ok=True)
    pdf = PDF_DIR / 'nutrition.pdf'
    data = get(URL)
    if not data.startswith(b'%PDF'):
        raise SystemExit(f'{URL} did not send a PDF')
    pdf.write_bytes(data)
    doc = pymupdf.open(pdf)
    first = doc[0].get_text()
    printed = re.search(r'Printed on (\d+)-(\d+)-(\d{4})', first)
    edition = f'{printed.group(3)}-{printed.group(1)}-{printed.group(2)}' if printed else 'undated'
    items, seen, dropped, odd = [], set(), [], []
    for r in table_rows(doc):
        if SKIP_SECTION.search(r['sect']):
            continue
        if len(r['nums']) != len(COLS) or not r['name']:
            odd.append(r['name'] or '(blank row)')
            continue
        v = dict(zip(COLS, (num(x) for x in r['nums'])))
        serve = serving(r['serve'])
        rname = name_for(r['sect'], r['name'], serve)
        key = re.sub(r'[^a-z0-9]+', ' ', rname.lower()).strip()
        if key in seen:
            continue
        if any(v[k] is None for k in ('cal', 'p', 'c', 'f')):
            odd.append(rname)
            continue
        est = 4 * v['p'] + 4 * v['c'] + 9 * v['f']
        if abs(est - v['cal']) > v['cal'] / 3 and abs(est - v['cal']) > 15:
            dropped.append(rname)
            continue
        seen.add(key)
        if v['sat'] is not None and v['sat'] > v['f']:
            v['sat'] = None              # Mangonada: 0 g fat but 0.5-1 g saturated fat, a rounding slip; fat kept, saturated left blank
        items.append({'name': rname, 'cat': category(r['sect'], rname), 'serve': serve, 'cal': v['cal'], 'kj': None,
                      'p': v['p'], 'c': v['c'], 'f': v['f'], 'sat': v['sat'], 'sugar': v['sugar'], 'fibre': v['fibre'],
                      'sodium': v['sodium'], 'salt': None, 'contains': None, 'may': None, 'vg': None, 'meat': None})
    src = (f"Baskin-Robbins Nutrition Guide (US), the PDF baskinrobbins.com/en/nutrition serves, printed {edition}. "
           "Flavours are per 2.5 oz (kids) and 4 oz (regular) scoop; drinks per size; cones on their own. Left out: Pre-Packed Quarts "
           "(take-home, per 2/3 cup). No allergen list is given")
    if dropped:
        src += f"; {len(dropped)} row(s) whose calories don't match their macros ({', '.join(dropped)})"
    if odd:
        src += f"; {len(odd)} row(s) the guide leaves incomplete"
    out = {'chain': 'us-baskin', 'name': 'Baskin-Robbins', 'how': 'Official nutrition guide (PDF)', 'url': URL, 'src': src + '.',
           'checked': date.today().isoformat(), 'energy': 'cal', 'halal': False, 'items': items}
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'Baskin-Robbins: {len(items)} items, {len(dropped)} dropped, {len(odd)} incomplete {odd} (printed {edition})')


if __name__ == '__main__':
    main()
