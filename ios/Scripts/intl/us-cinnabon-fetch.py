#!/usr/bin/env python3
"""Cinnabon (US): the "Nutritional Guide" PDF linked in the footer of every page on cinnabon.com, saved as
us-cinnabon-source.json.

The footer's "Nutrition" link is a PDF on Cinnabon's Contentful asset host (assets.ctfassets.net); its address changes with
each edition, so the script reads it from the home page. The current one is "Nutritional_Guide_DOMESTIC_W3_2026.pdf"
(menu window 3 of 2026, PDF made 8 Oct 2026): four landscape pages of tables, one row per item, in this order: name, serving
size, calories, fat, saturated fat, trans fat, cholesterol, sodium, carbs, fibre, total sugars, added sugars, protein, then
an allergen code (E, F, M, P, S, SE, TN, W; "NONE" when it has none of them). The text layer lists each row's cells in that
order, so the rows are read straight from the text.

- Sizes are separate rows: "MochaLatta Chill (small, 16 oz)", "BonBites (4)". MegaBon figures are for 1/6 of the roll, as printed.
- The frozen drinks made "at Carvel co-branded locations" (with Carvel soft serve) are their own rows, marked "(Carvel shop ...)".
- Topping cups, the frosting (per fl oz) and maple syrup are extras; the breakfast and panini sandwiches are breakfast/main.
- Allergens: the guide's own code column, which covers egg, fish, milk, peanut, soy, sesame, tree nut and wheat ("covers");
  shellfish isn't in its key. There is no may-contain list. The Strawberry Puree topping cup has no code, so it gets none.
Left out: rows whose calories are far from 4p + 4c + 9f (more than a third out), counted in `src` (none in the W3 2026 edition).

Run: python3 ios/Scripts/intl/us-cinnabon-fetch.py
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
OUT = HERE / 'us-cinnabon-source.json'
# The PDF is a download, kept out of the repo: $PDF_DIR, or the system temp folder
PDF_DIR = pathlib.Path(os.environ.get('PDF_DIR') or tempfile.gettempdir()) / 'us-cinnabon'
SITE = 'https://www.cinnabon.com/'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'
KEYS = ['cal', 'f', 'sat', 'trans', 'chol', 'sodium', 'c', 'fibre', 'sugar', 'added', 'p']
CODES = {'E': 'egg', 'F': 'fish', 'M': 'milk', 'P': 'peanut', 'S': 'soy', 'SE': 'sesame', 'TN': 'treenut', 'W': 'wheat'}
COVERS = sorted(CODES.values())
HEADER = re.compile(r'^(Serving Size|Calories|Fat \(gm\)|Saturated|Fat \(gr\)|Trans Fat|\(gr\)|Cholesterol|\(mg\)|Sodium|Carb\.|'
                    r'\(grams\)|Fiber|Total|Sugars|Added|Protein|Allergen|ALLERGEN KEY.*|SE=SESAME.*)$')
NUM = re.compile(r'^\d+(\.\d+)?$')
CODE = re.compile(r'^(NONE|(?:SE|TN|[EFMPSW])(?:[.,](?:SE|TN|[EFMPSW]))*)$')
SIZES = {'small': 'small', 'reg': 'regular', 'large': 'large'}


def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'en-US,en;q=0.9'})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def guide_url():
    page = get(SITE).decode('utf-8', 'replace')
    found = re.findall(r'https://assets\.ctfassets\.net/[^"\\\s]*Nutritional_Guide[^"\\\s]*\.pdf', page)
    if not found:
        raise SystemExit('no Nutritional_Guide PDF linked on cinnabon.com')
    return found[0]


def tidy(s):
    s = re.sub(r'[®™]', '', s)
    s = s.replace('Chilllattas', 'Chillattas')
    s = re.sub(r'(?i)\boreo\s*bon\b', 'OREO Bon', s)
    return re.sub(r'\s+', ' ', s).strip(' ,-')


def row_name(name, serve, section):
    """The guide's item name as a person would say it, with its size or count in brackets."""
    n = tidy(name)
    carvel = 'carvel' in section.lower()
    m = re.match(r'^(.*?),? (\d+) ?ct$', n)                              # "BonBites, 4ct", "CinnaSweeties 5 ct"
    if m:
        what = re.sub(r'^(.*?), (\w+)$', r'\1 (\2)', m.group(1))      # "Churro Stick, unfilled" -> "Churro Stick (unfilled)"
        return what if m.group(2) == '1' else f'{what} ({m.group(2)})'
    m = re.match(r'^(.*?), (\d+) oz( with .*)?$', n)                     # "Mocha, 12 oz", "Hot Cocoa, 12 oz with Whipped Cream"
    if m:
        size = re.search(r'\((Small|Reg|Large)\)', serve)
        size = SIZES[size.group(1).lower()] if size else ''
        what = m.group(1) + (m.group(3) or '')
        where = 'Carvel shop, ' if carvel else ''
        return f"{what} ({where}{size + ', ' if size else ''}{m.group(2)} oz)"
    m = re.match(r'^Center of the Roll - (.*)$', n)
    if m:
        return f'{m.group(1)} Center of the Roll'
    m = re.match(r'^Topping Cup ?, ?(.*)$', n)
    if m:
        return f'{m.group(1)} (topping cup)'
    if n == 'Frosting pint':
        return 'Cream Cheese Frosting (1 fl oz, from the pint)'
    m = re.match(r'^(.*?) ?-(?:with|on|On) (.*)$', n)                     # "Egg & Cheese Sandwich-with Cheese Roll"
    if m:
        return f'{m.group(1)} on {m.group(2)}'
    if '1/6th' in serve:
        return f'{n} (1/6 roll)'
    if n == 'Maple Syrup':
        return 'Maple Syrup (1.5 fl oz)'
    return n


def category(name, section):
    s, n = section.lower(), name.lower()
    if 'add ons' in s or re.search(r'topping|syrup|frosting', n):
        return 'extra'
    if 'beverage' in s:
        return 'drink'
    if 'savory' in s:
        return 'breakfast' if re.search(r'egg|sausage bites', n) else 'main'
    return 'sweet'


def meat(name):
    n = name.lower()
    out = [m for w, m in (('sausage', 'pork'), ('bacon', 'pork'), ('ham', 'pork'), ('turkey', 'turkey')) if re.search(rf'\b{w}\b', n)]
    return sorted(set(out)) or None


def parse(pdf):
    lines = []
    for page in pymupdf.open(pdf):
        lines += [l.strip() for l in page.get_text().split('\n') if l.strip()]
    rows, section, text, i = [], '', [], 0
    while i < len(lines):
        l = lines[i]
        if HEADER.match(l):
            if l == 'Serving Size' and text:
                section, text = ' '.join(text), []      # the words before a header are the table's title
            i += 1
            continue
        if NUM.match(l) and len(text) >= 2 and all(NUM.match(x) for x in lines[i:i + 11]):
            figs = dict(zip(KEYS, (float(x) for x in lines[i:i + 11])))
            i += 11
            code = lines[i] if i < len(lines) and CODE.match(lines[i]) else None
            if code:
                i += 1
            *name, serve = text
            rows.append((section, ' '.join(name), serve, figs, code))
            text = []
            continue
        text.append(l)
        i += 1
    return rows


def num(v):
    return int(v) if v == int(v) else v


def main():
    url = guide_url()
    PDF_DIR.mkdir(parents=True, exist_ok=True)
    pdf = PDF_DIR / url.rsplit('/', 1)[1]
    pdf.write_bytes(get(url))
    edition = re.sub(r'(?i)^domestic ', '', re.search(r'Nutritional_Guide_(.*)\.pdf', url).group(1).replace('_', ' '))
    made = (pymupdf.open(pdf).metadata.get('creationDate') or '')[2:10]
    items, dropped, seen = [], [], set()
    for section, name, serve, v, code in parse(pdf):
        rname = row_name(name, serve, section)
        if rname.lower() in seen:
            continue
        est = 4 * v['p'] + 4 * v['c'] + 9 * v['f']
        if abs(est - v['cal']) > v['cal'] / 3 and abs(est - v['cal']) > 15 or v['sat'] > v['f']:
            dropped.append(rname)
            continue
        seen.add(rname.lower())
        contains = None
        if code:
            contains = [] if code == 'NONE' else sorted({CODES[c] for c in re.split(r'[.,]', code)})
        serving = re.sub(r'fl\. oz\.?', 'fl oz', serve).strip().replace('1/6th', '1/6')
        size = re.match(r'^([\d.]+ fl oz) \((Small|Reg|Large)\)$', serving)
        serving = f'{SIZES[size.group(2).lower()]} ({size.group(1)})' if size else serving.lower()
        items.append({'name': rname, 'cat': category(rname, section), 'serve': serving, 'cal': num(v['cal']), 'kj': None,
                      'p': num(v['p']), 'c': num(v['c']), 'f': num(v['f']), 'sat': num(v['sat']), 'sugar': num(v['sugar']),
                      'fibre': num(v['fibre']), 'sodium': num(v['sodium']), 'salt': None, 'contains': contains, 'may': None,
                      'vg': None, 'meat': meat(rname)})
    src = (f"Cinnabon Nutritional Guide, US domestic edition {edition} (PDF made {made[:4]}-{made[4:6]}-{made[6:]}), linked as "
           f"\"Nutrition\" on cinnabon.com. Figures as printed. Frozen drinks made at Carvel co-branded shops are their own rows. "
           f"Allergens are the guide's code column (no may-contain list; shellfish not in its key)")
    if dropped:
        src += f"; left out {len(dropped)} row(s) whose calories don't match their macros ({', '.join(dropped)})"
    out = {'chain': 'us-cinnabon', 'name': 'Cinnabon', 'how': 'Official nutrition guide (PDF)', 'url': url, 'src': src + '.',
           'checked': date.today().isoformat(), 'energy': 'cal', 'halal': False, 'covers': COVERS, 'items': items}
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'Cinnabon: {len(items)} items, {len(dropped)} dropped (edition {edition})')


if __name__ == '__main__':
    main()
