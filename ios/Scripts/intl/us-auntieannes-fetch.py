#!/usr/bin/env python3
"""Auntie Anne's (US): the "Nutritional Guide" PDF linked in the footer of every page on auntieannes.com, saved as
us-auntieannes-source.json.

The footer's "Nutrition" link is a PDF on the brand's Contentful asset host (assets.ctfassets.net); its address changes with
each edition, so the script reads it from the home page. The current one is "AA_..._NutritionAllergenGuide_W2andW3_2026"
(menu windows 2 and 3 of 2026, PDF made 11 Aug 2026, last changed 3 Sep 2026): eight pages of tables (name, serving size,
calories, fat, saturated fat, trans fat, cholesterol, sodium, carbs, fibre, total sugars, added sugars, protein) and two pages
of allergen grid. Names wrap onto a second line and the nugget sizes sit under the name, so cells are read by position: a
row is the eleven figures on one line, its name the text in the name column from that line down to the next row.

- Sizes are separate rows: "Original Nuggets (small)", "Peach Lemonade Mixer (medium, 20 fl oz)". Flavoured drinks are named
  flavour first, as the allergen grid names them ("Lemonade Mixer, Peach" -> "Peach Lemonade Mixer").
- Dips are extras. Savoury pretzels, nuggets and pretzel dogs are mains; the sweet pretzels and nuggets are sweets.
- Allergens: the guide's own grid (milk, egg, fish, shellfish, wheat, soy, peanuts, tree nuts, sesame), matched to each row by
  name; a drink with no marks gets []. There is no may-contain list (the guide only says anything may come into contact).
Left out:
- the "bucket" rows (nuggets, mini dogs): their figures are per serving, the same as the small cup, not the bucket;
- rows whose calories are far from 4p + 4c + 9f (more than a third out), counted in `src`.

Run: python3 ios/Scripts/intl/us-auntieannes-fetch.py
"""
import json
import os
import pathlib
import re
import tempfile
import unicodedata
import urllib.request
from datetime import date

import pymupdf

HERE = pathlib.Path(__file__).parent
OUT = HERE / 'us-auntieannes-source.json'
# The PDF is a download, kept out of the repo: $PDF_DIR, or the system temp folder
PDF_DIR = pathlib.Path(os.environ.get('PDF_DIR') or tempfile.gettempdir()) / 'us-auntieannes'
SITE = 'https://www.auntieannes.com/'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
KEYS = ['cal', 'f', 'sat', 'trans', 'chol', 'sodium', 'c', 'fibre', 'sugar', 'added', 'p']
GRID = {'Milk': 'milk', 'Egg': 'egg', 'Fish': 'fish', 'Shell Fish': 'shellfish', 'Wheat': 'wheat', 'Soy': 'soy',
        'Peanuts': 'peanut', 'Tree Nuts': 'treenut', 'Sesame': 'sesame'}
COVERS = sorted(GRID.values())
NUM = re.compile(r'^\d+(\.\d+)?$')
FIGS_X = 225          # the figure columns start right of this
SERVE_X = 150         # the serving column starts right of this; the name column is left of it
SIZE_WORD = {'small': 'small', 'med': 'medium', 'medium': 'medium', 'large': 'large', 'regular': 'regular'}


def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'en-US,en;q=0.9'})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def guide_url():
    page = get(SITE).decode('utf-8', 'replace')
    found = re.findall(r'https://assets\.ctfassets\.net/[^"\\\s]*Nutrition[^"\\\s]*\.pdf', page)
    if not found:
        raise SystemExit("no nutrition guide PDF linked on auntieannes.com")
    return found[0]


def lines(page):
    out = []
    for b in page.get_text('dict')['blocks']:
        for l in b.get('lines', []):
            t = re.sub(r'\s+', ' ', ''.join(s['text'] for s in l['spans'])).strip()
            if t:
                x0, y0, x1, _ = l['bbox']
                out.append({'t': t, 'x': x0, 'x1': x1, 'y': y0, 'size': l['spans'][0]['size']})
    return out


def table_rows(page):
    """(section, name lines, serving lines, figures) for each row on a nutrition page."""
    ls = lines(page)
    anchors = sorted({round(l['y']) for l in ls if FIGS_X <= l['x'] < 260 and NUM.match(l['t'])})
    rows, section = [], ''
    for i, y in enumerate(anchors):
        nxt = anchors[i + 1] if i + 1 < len(anchors) else 1e9
        figs = sorted((l for l in ls if l['x'] >= FIGS_X and abs(l['y'] - y) < 3 and NUM.match(l['t'])), key=lambda l: l['x'])
        if len(figs) != len(KEYS):
            raise SystemExit(f'page {page.number + 1}: {len(figs)} figures on the row at y={y}')
        band = [l for l in ls if y - 3 <= l['y'] < min(nxt - 3, y + 22) and l['size'] < 12]
        titles = [l['t'] for l in ls if l['x'] < SERVE_X and l['size'] >= 12 and l['y'] < y]
        section = ' '.join(titles[-3:]) if titles else section
        name = [l['t'] for l in sorted(band, key=lambda l: l['y']) if l['x'] < SERVE_X]
        serve = [l['t'] for l in sorted(band, key=lambda l: l['y']) if SERVE_X <= l['x'] < FIGS_X]
        rows.append((section, name, serve, dict(zip(KEYS, (float(l['t']) for l in figs)))))
    return rows


def allergen_grid(doc):
    """Allergen grid name -> set of allergen keys marked X."""
    out = {}
    for page in doc:
        ls = lines(page)
        heads = [(l['x'] + l['x1']) / 2 for l in ls if l['t'] in GRID]
        names = [l['t'] for l in ls if l['t'] in GRID]
        if len(heads) < len(GRID):
            continue
        cols = dict(zip(heads, names))
        for l in ls:
            if abs(l['size'] - 8) > 0.5 or l['t'] == 'X' or l['x'] > 260:
                continue
            marks = [m for m in ls if m['t'] == 'X' and abs(m['y'] - l['y']) < 4]
            out[l['t']] = {GRID[cols[min(cols, key=lambda h: abs(h - (m['x'] + m['x1']) / 2))]] for m in marks}
    return out


def words(name):
    n = unicodedata.normalize('NFKD', name).encode('ascii', 'ignore').decode().lower().replace('&', 'and')
    return tuple(sorted(re.findall(r'[a-z0-9]+', n)))


def tidy(s):
    return re.sub(r'\s+', ' ', re.sub(r'[®™]', '', s)).strip(' ,')


def base_name(name):
    """The item as the allergen grid names it: flavour first, no size."""
    n = tidy(re.sub(r'(?<=\w)\s*\([^)]*\)$', '', name))                              # "Crispy Cheesy Mini Dogs (small)"
    m = re.match(r'^((?:Frozen )?Lemonade(?: Mixer| Spritz)?), (.*)$', n)           # "Lemonade Mixer, Peach"
    if m:
        return f'{m.group(2)} {m.group(1)}'
    m = re.match(r'^\((Coke|Diet Coke|Sprite)\) (.*)$', n)                            # "(Coke) Twisted Sip Mixer, Strawberry"
    if m:
        return f'{m.group(1)} {m.group(2)}'.replace(' Mixer, ', ' Mixer ')
    return n


def shown_name(name):
    """base_name, with a Twisted Sip's flavour after a comma: "Coke Twisted Sip, Strawberry Mixer"."""
    n = base_name(name)
    m = re.match(r'^(.*Sip) Mixer (\w+)$', n)
    return f'{m.group(1)}, {m.group(2)} Mixer' if m else n


def row(section, name_lines, serve_lines):
    """Row name and serving text, or None for a row that is left out."""
    size_line = next((l for l in name_lines[1:] if re.match(r'^(Small|Regular|Bucket)\b', l)), None)
    name = tidy(' '.join(l for l in name_lines if l is not size_line))
    serve = tidy(' '.join(serve_lines))
    m = re.search(r'\((small|regular|bucket)\)$', name, re.I)
    size = (m.group(1) if m else re.match(r'^(\w+)', size_line).group(1) if size_line else '').lower()
    if size == 'bucket':
        return None
    shown = shown_name(name)
    if size:                                                       # nuggets, mini dogs: "(small)", serving "small 16 oz cup (approx 19)"
        cup = re.search(r'(\d+) ?oz cup', size_line or '')
        return f'{shown} ({size})', f"{size}{f' {cup.group(1)} oz cup' if cup else ''} ({serve.lower()})", base_name(name)
    m = re.match(r'^(Small|Med|Medium|Large) \(([\d.]+) (?:fl )?oz\)$', serve)
    if m:
        word = SIZE_WORD[m.group(1).lower()]
        return f'{shown} ({word}, {m.group(2)} fl oz)', f'{word} ({m.group(2)} fl oz)', base_name(name)
    return shown, serve.lower(), base_name(name)


def category(name, section):
    s, n = section.lower(), name.lower()
    if re.search(r'\bdip\b', n):
        return 'extra'
    if re.search(r'lemonade|sip|smoothie|fountain|drink', s) or re.search(r'lemonade|smoothie|coca-cola|coke|dr\.? pepper|fanta|root beer|sprite', n):
        return 'drink'
    if 'breakfast' in s:
        return 'breakfast'
    if re.search(r'cinnamon|sweet|almond', n):
        return 'sweet'
    return 'main'


def meat(name):
    n = name.lower()
    out = {m for w, m in (('pepperoni', 'pork'), ('sausage', 'pork'), ('bacon', 'pork')) if re.search(rf'\b{w}\b', n)}
    return sorted(out) or None


def num(v):
    return int(v) if v == int(v) else v


def main():
    url = guide_url()
    PDF_DIR.mkdir(parents=True, exist_ok=True)
    pdf = PDF_DIR / url.rsplit('/', 1)[1]
    pdf.write_bytes(get(url))
    doc = pymupdf.open(pdf)
    made = (doc.metadata.get('modDate') or doc.metadata.get('creationDate') or '')[2:10]
    edition = re.search(r'Guide_(.*?)(?:_HIGHRES.*)?\.pdf', url)
    edition = edition.group(1).replace('_', ' ').replace('and', ' and ') if edition else 'current'
    grid = {words(k): v for k, v in allergen_grid(doc).items()}
    items, dropped, seen, unmatched = [], [], set(), []
    for page in doc:
        for section, name_lines, serve_lines, v in table_rows(page):
            got = row(section, name_lines, serve_lines)
            if not got:
                continue
            rname, serve, key = got
            if rname.lower() in seen:
                continue
            est = 4 * v['p'] + 4 * v['c'] + 9 * v['f']
            if abs(est - v['cal']) > v['cal'] / 3 and abs(est - v['cal']) > 15 or v['sat'] > v['f']:
                dropped.append(rname)
                continue
            seen.add(rname.lower())
            al = grid.get(words(key))
            if al is None:
                unmatched.append(rname)
            items.append({'name': rname, 'cat': category(rname, section), 'serve': serve, 'cal': num(v['cal']), 'kj': None,
                          'p': num(v['p']), 'c': num(v['c']), 'f': num(v['f']), 'sat': num(v['sat']), 'sugar': num(v['sugar']),
                          'fibre': num(v['fibre']), 'sodium': num(v['sodium']), 'salt': None,
                          'contains': sorted(al) if al is not None else None, 'may': None, 'vg': None, 'meat': meat(rname)})
    src = (f"Auntie Anne's Nutritional Guide, US edition {edition} (PDF last changed {made[:4]}-{made[4:6]}-{made[6:]}), linked as "
           f"\"Nutrition\" on auntieannes.com. Figures as printed; bucket rows left out (their figures are per serving, the same as "
           f"the small cup). Allergens are the guide's own grid (no may-contain list)")
    if unmatched:
        src += f"; {len(unmatched)} row(s) not in the grid have none"
    if dropped:
        src += f"; left out {len(dropped)} row(s) whose calories don't match their macros ({', '.join(dropped)})"
    out = {'chain': 'us-auntieannes', 'name': "Auntie Anne's", 'how': 'Official nutrition guide (PDF)', 'url': url,
           'src': src + '.', 'checked': date.today().isoformat(), 'energy': 'cal', 'halal': False, 'covers': COVERS, 'items': items}
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f"Auntie Anne's: {len(items)} items, {len(dropped)} dropped, {len(unmatched)} without allergens "
          f"({', '.join(unmatched)}) (edition {edition})")


if __name__ == '__main__':
    main()
