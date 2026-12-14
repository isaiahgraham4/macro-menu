#!/usr/bin/env python3
"""Carvel (US): the "Nutrition & Allergen Guide" book linked as "Nutrition" in the footer of carvel.com, saved as
us-carvel-source.json.

The footer link (a PDF on Carvel's Contentful asset host) is in the home page's server-rendered data, so a plain request
finds the current book; no browser. The edition read on 14 Dec 2026 is Nutritional_Book_for_Shoppes_-_Full_-_Oct_-_2026.pdf
("CARV #1879168_35", made 28 Sep 2026). The home page also carries an older 6.15.25 book as a "pdfLink"; that one is ignored.

The book is 114 landscape pages, one table per page: an item's name on its own line, then its rows (one per size for soft
serve, scooped ice cream, sorbet, sundaes, shakes, Carvelanche and Sundae Dasher; one row per item for toppings, add-ons
and take-home treats), then its ingredient statement. Figures are read by position: each number goes to the column whose
(sideways) heading sits above it, so a blank cell stays blank instead of shifting the row. Sizes are separate rows,
"Vanilla Soft Serve (small, 6 oz)". Toppings are per 1 oz, as the book says, and are "extra", like cones and bowls.

Left out:
- cakes (the Lil' Love, squares, rounds, sheets, Game Ball and Klimon cakes): the book gives each whole cake (1,660 to
  11,290 Cal) with no slice or serving count, so there is no portion to log;
- Scooped Pints and Quarts: figures are for the whole pack;
- limited-time pages whose dates have passed (in the Oct 2026 book: Campfire Treats, Aug-Oct 2026; Family Freud and
  Halloween Carvelanche, Sep-Nov 2026). The Chocolate Mint menu (Nov-Dec 2026) is kept;
- rows whose figures can't be right, counted in `src`: calories far from 4p + 4c + 9f (more than a third out), or saturated
  fat above total fat (in the Oct 2026 book: several Carvelite soft serve sizes and Maraschino Cherries);
- a row whose figures sit a column out of line with the headings and miss one (Chocolate Mint Flying Saucer, Oct 2026):
  read by position it has no calories, so it is left out rather than guessed.
Allergens: the book's grid covers only wheat, soy, milk, eggs, peanuts and tree nuts (no sesame, fish or shellfish), so
contains/may are null for every item.

Run: python3 ios/Scripts/intl/us-carvel-fetch.py
"""
import calendar
import json
import os
import pathlib
import re
import tempfile
import urllib.request
from datetime import date

import pymupdf

HERE = pathlib.Path(__file__).parent
OUT = HERE / 'us-carvel-source.json'
# The PDF is a download, kept out of the repo: $PDF_DIR, or the system temp folder
PDF_DIR = pathlib.Path(os.environ.get('PDF_DIR') or tempfile.gettempdir()) / 'us-carvel'
SITE = 'https://www.carvel.com/'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'

# column headings (printed sideways above each column) -> our keys
COLS = [('cal', r'^Total calories'), ('fatcal', r'^Calories from fat'), ('f', r'^Total fat'), ('sat', r'^Saturated fat'),
        ('trans', r'^Trans fat'), ('chol', r'^Cholesterol'), ('sodium', r'^Sodium'), ('c', r'^Total carbohydrate'),
        ('fibre', r'^Dietary fiber'), ('sugar', r'^Sugars'), ('p', r'^Protein')]
SIZE = re.compile(r'^(?:(Kids|Small|Medium|Large) - )?(\d+) ?oz$', re.I)
NUM = re.compile(r'^\d+(?:\.\d+)?$')
SKIP_SECTION = re.compile(r'^(Cakes|Scooped Pints)', re.I)
MONTHS = {m.lower(): i for i, m in enumerate(calendar.month_name) if m}
FIXES = {'Limted': 'Limited', 'Carvelanch®': 'Carvelanche®'}


def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'en-US,en;q=0.9'})
    with urllib.request.urlopen(req, timeout=90) as r:
        return r.read()


def book_url():
    """The footer "Nutrition" link: a CallToAction / href to the Nutritional_Book PDF (not the older "pdfLink")."""
    page = get(SITE).decode('utf-8', 'replace').replace('\\u0026', '&').replace('\\/', '/')
    links = re.findall(r'(?:href="|deeplink\\?":\\?")(https://assets\.ctfassets\.net/[^"\\]*Nutritional_Book[^"\\]*\.pdf)', page)
    if not links:
        raise SystemExit('No Nutritional_Book PDF link on carvel.com')
    return links[0]


def tidy(s):
    s = re.sub(r'[™]|\s+', lambda m: '' if m.group() == '™' else ' ', s).strip()
    for wrong, right in FIXES.items():
        s = s.replace(wrong, right)
    return s


def num(t):
    v = float(t)
    return int(v) if v == int(v) else v


def lto_over(title, today):
    """True when a limited-time page's last date ("November - December 2026", "... - November 2, 2026") has passed."""
    ends = re.findall(r'([A-Z][a-z]+)(?: (\d{1,2}),)? (\d{4})', title)
    if 'Limited Time' not in title or not ends:
        return False
    month, day, year = ends[-1]
    m = MONTHS.get(month.lower())
    if not m:
        return False
    last = date(int(year), m, int(day) if day else calendar.monthrange(int(year), m)[1])
    return last < today


def lines_of(page):
    """Spans grouped into lines by height on the page (a label and its figures can sit a point apart)."""
    spans = []
    for b in page.get_text('dict')['blocks']:
        for ln in b.get('lines', []):
            for s in ln['spans']:
                t = s['text'].strip()
                if t:
                    x0, y0, x1, y1 = s['bbox']
                    spans.append({'t': t, 'x': x0, 'xc': (x0 + x1) / 2, 'y': (y0 + y1) / 2, 'size': s['size']})
    spans.sort(key=lambda s: (s['y'], s['x']))
    out = []
    for s in spans:
        if out and abs(s['y'] - out[-1][0]['y']) <= 4:
            out[-1].append(s)
        else:
            out.append([s])
    return spans, out


def parse(pdf, today):
    doc = pymupdf.open(pdf)
    rows, skipped_lto = [], set()
    for page in doc:
        spans, lines = lines_of(page)
        title = ' / '.join(tidy(s['t']) for s in spans if s['y'] < 45)
        if not title or SKIP_SECTION.search(title) or 'Total calories' not in page.get_text():
            continue
        if lto_over(title, today):
            skipped_lto.add(re.sub(r' - Limited Time.*', '', title.split(' / ')[0]))
            continue
        cols = {}
        for s in spans:
            for key, rx in COLS:
                if key not in cols and re.search(rx, s['t']):
                    cols[key] = s['xc']
        if len(cols) < len(COLS):
            raise SystemExit(f'page {page.number + 1}: column headings not found ({sorted(cols)})')
        first = min(cols.values()) - 12
        last_col = max(cols.values()) + 30
        # The headings are printed sideways and on some pages sit well left of their figures, so the column centres are
        # taken from the page's complete rows (all 11 figures) where there are any.
        full = [sorted((s for s in ln if NUM.match(s['t']) and first <= s['xc'] <= last_col), key=lambda s: s['x']) for ln in lines]
        full = [ln for ln in full if len(ln) == len(COLS)]
        if full:
            order = sorted(cols, key=cols.get)
            cols = {k: sorted(ln[i]['xc'] for ln in full)[len(full) // 2] for i, k in enumerate(order)}
        heading, ingredients = None, False
        for ln in lines:
            if ln[0]['y'] < 160:
                continue
            nums = [s for s in ln if NUM.match(s['t']) and first <= s['xc'] <= last_col]
            label = tidy(' '.join(s['t'] for s in ln if s['x'] < first and s['t'] != 'X'))
            if label.startswith('Ingredients'):
                ingredients = True
                continue
            if len(nums) < 8:
                if label and not ingredients and label != 'Item Name' and not re.match(r'^©', label):
                    heading = label
                elif label and ingredients and len(label) < 60 and not label.endswith(('.', ']', ')', ',')) and label[0].isupper():
                    heading, ingredients = label, False      # a short line after an ingredient statement: the next item's name
                continue
            ingredients = False
            v = {}
            if len(nums) == len(COLS):
                nums.sort(key=lambda s: s['x'])
                v = {k: num(s['t']) for k, s in zip(sorted(cols, key=cols.get), nums)}
                nums = []
            for s in nums:
                key = min(cols, key=lambda k: abs(cols[k] - s['xc']))
                if abs(cols[key] - s['xc']) <= 14:
                    v[key] = num(s['t'])
            rows.append({'page': page.number + 1, 'section': title.split(' / ')[0], 'title': title, 'heading': heading,
                         'label': label, 'v': v})
    return rows, sorted(skipped_lto)


def category(section, name):
    s = section.lower()
    if re.search(r'topping|add-ons', s) or re.search(r'topping|float', name, re.I):
        return 'extra'
    if re.search(r'shake', s) or re.search(r'\bshake\b', name, re.I):
        return 'drink'
    return 'sweet'


def row_name(r):
    """Size rows take the item's name above them; other rows are named by their own label."""
    m = SIZE.match(r['label'])
    if m:
        what = re.sub(r' \(Non-Dairy\)$', '', r['heading'] or '')      # "Guava Sorbet (Non-Dairy)": every sorbet is non-dairy
        kind = {'Shakes': 'Shake', 'Scooped Ice Cream': 'Scooped', 'Soft Serve Ice Cream': 'Soft Serve'}.get(r['section'])
        if 'Non-Dairy Klimon' in r['title'] and kind and 'Non-Dairy' not in what:
            what = re.sub(rf'\s*{kind}$', '', what) + f' Non-Dairy {kind}'     # "Peanut Butter" under Klimon shakes
        if re.search(r'\bScooped$', what) and 'Non-Dairy' not in what:
            what += ' Ice Cream'
        size = f"{m.group(1).lower()}, {m.group(2)} oz" if m.group(1) else f'{m.group(2)} oz'
        return f'{what} ({size})', f'{m.group(2)} fl oz' if re.search(r'shake', r['section'], re.I) else f'{m.group(2)} oz'
    name = re.sub(r' - (\d+(?:\.\d+)?) ?oz$', '', r['label'])
    oz = re.search(r' - (\d+(?:\.\d+)?) ?oz$', r['label'])
    if r['section'] == 'Shakes' and re.search(r'Soft Serve$', name):
        return f'{name} Float (added to a shake)', '1 serving'      # "Add a Float to Any Shake"
    if r['section'] == 'Toppings' or re.search(r'^Toppings', r['heading'] or ''):
        return name, f"{oz.group(1) if oz else '1'} oz"
    return name, '1 serving'


def main():
    today = date.today()
    url = book_url()
    PDF_DIR.mkdir(parents=True, exist_ok=True)
    pdf = PDF_DIR / url.rsplit('/', 1)[1]
    if not pdf.exists():
        pdf.write_bytes(get(url))
    meta = pymupdf.open(pdf).metadata
    made = re.sub(r'^D:(\d{4})(\d{2})(\d{2}).*', r'\1-\2-\3', meta.get('creationDate') or '')

    rows, skipped_lto = parse(pdf, today)
    items, seen, dropped = [], set(), []
    for r in rows:
        name, serve = row_name(r)
        v = r['v']
        if any(v.get(k) is None for k in ('cal', 'p', 'c', 'f')) or not name or name.startswith('('):
            dropped.append(name or f"page {r['page']} row")
            continue
        key = re.sub(r'[^a-z0-9]+', ' ', name.lower()).strip()
        if key in seen:
            continue
        est = 4 * v['p'] + 4 * v['c'] + 9 * v['f']
        if v['cal'] and abs(est - v['cal']) > v['cal'] / 3 and abs(est - v['cal']) > 15 or v.get('sat') is not None and v['sat'] > v['f'] + 0.5:
            dropped.append(name)
            continue
        if v['cal'] == 0:
            continue
        seen.add(key)
        items.append({'name': name, 'cat': category(r['section'], name), 'serve': serve, 'cal': v['cal'], 'kj': None,
                      'p': v['p'], 'c': v['c'], 'f': v['f'], 'sat': v.get('sat'), 'sugar': v.get('sugar'), 'fibre': v.get('fibre'),
                      'sodium': v.get('sodium'), 'salt': None, 'contains': None, 'may': None,
                      'vg': None, 'meat': None})

    src = (f"Carvel Nutrition & Allergen Guide (US shoppes), {url.rsplit('/', 1)[1]}, made {made}. Sizes are separate rows; "
           f"toppings per 1 oz. Left out: cakes (whole-cake figures with no slice count), scooped pints and quarts (whole pack)")
    if skipped_lto:
        src += f", limited-time menus that have ended ({', '.join(skipped_lto)})"
    if dropped:
        src += f"; {len(dropped)} row(s) whose figures don't add up ({', '.join(dropped[:5])}{'…' if len(dropped) > 5 else ''})"
    src += ". The allergen grid covers only wheat, soy, milk, eggs, peanuts and tree nuts, so allergens are not listed."
    out = {'chain': 'us-carvel', 'name': 'Carvel', 'how': 'Official nutrition guide (PDF)', 'url': url, 'src': src,
           'checked': today.isoformat(), 'energy': 'cal', 'halal': False, 'items': items}
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'Carvel: {len(items)} items, {len(dropped)} dropped {dropped}, LTO skipped {skipped_lto} (book made {made})')


if __name__ == '__main__':
    main()
