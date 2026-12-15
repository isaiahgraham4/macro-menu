#!/usr/bin/env python3
"""The Pancake Parlour (Australia): its Healthy Choices Guide "Treat Sheet" (Spring 2024), saved as au-pancakeparlour-source.json.

The guide is a PDF on The Pancake Parlour's own website storage (Squarespace, the same account as its /s/allergens-table.pdf),
made 30 Aug 2024 and uploaded 15 Nov 2024. It is the only place the chain publishes nutrition: the menu page, the me&u
ordering pages and the allergen table carry no figures (checked 14 Dec 2026). It gives Calories, protein, fat and carbs for a
short list of dishes, not the whole menu.

How it is read: each dish is a text block (name, then its description) with its table beneath it, so every table goes with the
nearest dish name above it on the same page. The crepes have an entrée and a main row; each is its own item.

Left out:
- the five Powercakes (protein pancakes) and the Berry Power Smoothie: the guide gives only Calories and protein for them;
- Pure Organic Maple Syrup: its protein and fat are the Garlic Mushrooms' figures repeated (181 Cal against macros adding up
  to about 350), a misprint;
- Blueberries pancakes: no longer on the menu at pancakeparlour.com.au/menu (14 Dec 2026).
The sweet pancakes come with a choice of cream or ice cream; the guide doesn't say which one its figures include.
The design-your-own extras (eggs, tomato, mushrooms) are "Brekkie Extra:" rows, so the app only offers them with breakfasts.
Allergens come from The Pancake Parlour's allergen table (/s/allergens-table.pdf, "last updated November 2026"), read by
position: a tick is contains, CCR (cross-contamination risk) is may contain, a dash is neither. Its columns are dairy, gluten,
peanuts, tree nuts, soy, fish, crustaceans, egg, sulphites, sesame and lupin; crustaceans counts as shellfish. Gluten is one
column, so wheat is "not stated" where gluten is ticked and ruled out where it isn't. Each dish uses the table's row of the same
dish (ALLERGEN_ROWS); the eggs extras use "Free Range Egg" and the short stack "Buttermilk pancakes". The sweet pancakes' row
is the dish as listed, before the cream or ice cream.

Run: python3 ios/Scripts/intl/au-pancakeparlour-fetch.py   (the PDF is saved under $PDF_DIR or the system temp folder)
"""
import json
import os
import pathlib
import re
import subprocess
import tempfile
from datetime import date

import pymupdf

HERE = pathlib.Path(__file__).parent
OUT = HERE / 'au-pancakeparlour-source.json'
PDF_DIR = pathlib.Path(os.environ.get('PDF_DIR') or tempfile.gettempdir()) / 'au-pancakeparlour'
PDF = ('https://static1.squarespace.com/static/5934a8cb46c3c4bfed65ba53/t/6736d6672cde910d8a43968f/1731647105593/'
       '2024-lam-spring-healthy-choices-guide.pdf')
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15'

# Guide name -> (app name, category, serve)
DISHES = {
    'Traditional Bacon & Eggs': ('Traditional Bacon & Eggs', 'breakfast', '1 serve: two pancakes, eggs your way, bacon, whipped butter & maple flavoured syrup'),
    'Short Stack': ('Short Stack', 'breakfast', '1 short stack'),
    'Fried Eggs': ('Brekkie Extra: Fried Eggs', 'extra', '1 serve'),
    'Poached Eggs': ('Brekkie Extra: Poached Eggs', 'extra', '1 serve'),
    'Grilled Tomato': ('Brekkie Extra: Grilled Tomato', 'extra', '1 serve'),
    'Garlic Mushrooms': ('Brekkie Extra: Garlic Mushrooms', 'extra', '1 serve'),
    'Mexican Chicken Crepes': ('Mexican Chicken Crepes', 'main', None),
    'Mexican Beef Crepes': ('Mexican Beef Crepes', 'main', None),
    'Spinach And Feta Crepes': ('Spinach & Feta Crepes', 'main', None),
    'Tabriz Crepes': ('Tabriz Crepes', 'main', None),
    'Barramundi': ('Barramundi', 'main', '1 main, with potato, herb & onion pancake, cottage fries, tartare sauce & salad'),
    'Fresh Stawberries': ('Fresh Strawberry Pancakes', 'sweet', "1 serve, with cream or ice cream (the guide doesn't say which)"),
    'Jamaican Banana': ('Jamaican Banana Pancakes', 'sweet', "1 serve, with cream or ice cream (the guide doesn't say which)"),
}
LEFT_OUT = {'Pure Organic Maple Syrup', 'Blueberries'}
MEAT = {'Traditional Bacon & Eggs': ['pork'], 'Mexican Chicken Crepes': ['chicken'], 'Mexican Beef Crepes': ['beef'],
        'Tabriz Crepes': ['beef', 'pork'], 'Barramundi': ['fish']}
NUM = r'(\d+(?:\.\d+)?)'
ALLERGEN_PDF = 'https://www.pancakeparlour.com.au/s/allergens-table.pdf'
# Guide name -> the allergen table's row for it.
ALLERGEN_ROWS = {   # guide name -> (the table's section, its row)
    'Traditional Bacon & Eggs': ('Breakfast', 'Traditional Bacon and Eggs'), 'Short Stack': ('Pancake Stacks', 'Buttermilk pancakes'),
    'Fried Eggs': ('Lovely Extras', 'Free Range Egg'), 'Poached Eggs': ('Lovely Extras', 'Free Range Egg'),
    'Grilled Tomato': ('Lovely Extras', 'Grilled Tomato'), 'Garlic Mushrooms': ('Lovely Extras', 'Garlic Buttered Mushrooms'),
    'Mexican Chicken Crepes': ('Savoury Menu', 'Mexican Chicken Crepes'), 'Mexican Beef Crepes': ('Savoury Menu', 'Mexican Beef Crepes'),
    'Spinach And Feta Crepes': ('Savoury Menu', 'Spinach & Feta Crepes'), 'Tabriz Crepes': ('Savoury Menu', 'Tabriz Crepes'),
    'Barramundi': ('Savoury Menu', 'Barramundi Fillets'),
    'Fresh Stawberries': ('Sweet Menu', 'Fresh Strawberries'), 'Jamaican Banana': ('Sweet Menu', 'Jamaican Banana'),
}
COLUMNS = {'DAIRY': 'milk', 'GLUTEN': 'gluten', 'PEANUTS': 'peanut', 'TREE': 'treenut', 'SOY': 'soy', 'FISH': 'fish',
           'CRUSTACEANS': 'shellfish', 'EGG': 'egg', 'SULPHITES': 'sulphites', 'SESAME': 'sesame', 'LUPIN': 'lupin'}
# Crustaceans only: the app's shellfish key also means molluscs, which the table doesn't state, so shellfish isn't covered.
COVERS = sorted((set(COLUMNS.values()) | {'wheat'}) - {'shellfish'})


def download(url=PDF, name='healthy-choices-guide.pdf'):
    PDF_DIR.mkdir(parents=True, exist_ok=True)
    path = PDF_DIR / name
    subprocess.run(['curl', '-sfL', '-A', UA, '-m', '120', '-o', str(path), url], check=True)
    return path


def allergens(path):
    """(section, row name) -> (contains, may). Each mark sits under its column heading, on the row name's line. The section is
    the page's heading (the same name can be a topping in Lovely Extras and a dish in Sweet Menu)."""
    out = {}
    for page in pymupdf.open(path):
        lines = [l.strip() for l in page.get_text().split('\n') if l.strip()]
        section = lines[1] if len(lines) > 1 else ''
        words = page.get_text('words')
        heads = [((w[0] + w[2]) / 2, COLUMNS[w[4]]) for w in words if w[4] in COLUMNS]
        for block in page.get_text('dict')['blocks']:
            for line in block.get('lines', []):
                text = ''.join(s['text'] for s in line['spans']).strip()
                if (section, text) not in ALLERGEN_ROWS.values() or (section, text) in out:
                    continue
                x1, mid = line['bbox'][2], (line['bbox'][1] + line['bbox'][3]) / 2
                contains, may, seen = set(), set(), set()
                for w in words:
                    if w[0] <= x1 + 5 or abs((w[1] + w[3]) / 2 - mid) > 6 or w[4] not in ('✓', 'CCR', '—'):
                        continue
                    x = (w[0] + w[2]) / 2
                    col = min(heads, key=lambda h: abs(h[0] - x))
                    if abs(col[0] - x) > 12:
                        continue
                    seen.add(col[1])
                    (contains if w[4] == '✓' else may if w[4] == 'CCR' else set()).add(col[1])
                if len(seen) != len(COLUMNS):
                    raise SystemExit(f'allergen row {text!r}: read {len(seen)} of {len(COLUMNS)} columns')
                out[section, text] = (contains, may)
    return out


def figures(text):
    """'Entrée | 312 | 17.2 | 19.3 | 15.9' or '477 | 12.9 | 8.6 | 83.6' -> (size or None, cal, p, f, c)."""
    m = re.match(r'^\s*(Entrée|Main)?\s*' + r'\s+'.join([NUM] * 4) + r'\s*$', text.replace('\n', ' '))
    if not m:
        return None
    size, cal, p, f, c = m.groups()
    return size, float(cal), float(p), float(f), float(c)


def read(path):
    doc = pymupdf.open(path)
    out = []
    for page in doc:
        blocks = sorted(page.get_text('blocks'), key=lambda b: (b[1], b[0]))
        names = []   # (y, guide name) of each dish block on the page
        for b in blocks:
            first = b[4].split('\n')[0].strip()
            if first in DISHES or first in LEFT_OUT:
                names.append((b[1], first))
        # Page 2 is a list: "Item | Calories | Protein | Fat | Carbs" rows, one per extra, and the Bacon & Eggs table.
        lines = [l.strip() for l in page.get_text().split('\n') if l.strip()]
        for i, l in enumerate(lines):
            if l in ('Short Stack', 'Fried Eggs', 'Poached Eggs', 'Grilled Tomato', 'Garlic Mushrooms', 'Pure Organic Maple Syrup') and i + 4 < len(lines):
                vals = lines[i + 1:i + 5]
                if all(re.fullmatch(NUM, v) for v in vals):
                    out.append((l, None, *map(float, vals)))
        for b in blocks:
            got = figures(b[4])
            if not got:
                continue
            above = [n for y, n in names if y < b[1]]
            if not above:
                # Bacon & Eggs: its figures are printed as a column list, not a row block.
                continue
            out.append((above[-1], *got))
        if 'Traditional Bacon & Eggs' in page.get_text():
            t = page.get_text()
            m = re.search(r'Carbs \(g\)\n' + r'\n'.join([NUM] * 4) + r'\nDesign your own', t)
            if m:
                cal, p, f, c = map(float, m.groups())
                out.append(('Traditional Bacon & Eggs', None, cal, p, f, c))
    return out


def main():
    rows, dropped, seen = [], [], set()
    marks = allergens(download(ALLERGEN_PDF, 'allergens-table.pdf'))
    if set(ALLERGEN_ROWS.values()) - set(marks):
        raise SystemExit(f'not in the allergen table: {sorted(set(ALLERGEN_ROWS.values()) - set(marks))}')
    for guide, size, cal, p, f, c in read(download()):
        if guide in LEFT_OUT:
            dropped.append(guide)
            continue
        name, cat, serve = DISHES[guide]
        if size and guide != 'Barramundi':   # one size only, printed as "Main"
            name = f'{name} ({size.lower().replace("é", "e")})'
            serve = f'1 {size.lower()} serve, with salad'
        if name in seen:
            continue
        seen.add(name)
        if abs(4 * p + 4 * c + 9 * f - cal) > cal / 3:
            dropped.append(name)
            continue
        contains, may = marks[ALLERGEN_ROWS[guide]]
        if 'gluten' not in contains and 'gluten' not in may:
            unk = []
        else:
            unk = ['wheat']   # one gluten column: which cereal isn't said
        rows.append({'name': name, 'cat': cat, 'serve': serve, 'cal': cal, 'kj': None, 'p': p, 'c': c, 'f': f,
                     'sat': None, 'sugar': None, 'fibre': None, 'sodium': None, 'salt': None,
                     'contains': sorted(contains), 'may': sorted(may - contains), 'unk': unk,
                     'vg': 'vegetarian' if guide == 'Spinach And Feta Crepes' else None, 'meat': MEAT.get(guide)})
    missing = set(DISHES) - {r for r in DISHES if any(x['name'].startswith(DISHES[r][0]) for x in rows)}
    if missing:
        raise SystemExit(f'not found in the guide: {sorted(missing)}')
    data = {
        'chain': 'au-pancakeparlour', 'name': 'The Pancake Parlour', 'how': 'Official healthy choices guide', 'url': PDF,
        'src': ("The Pancake Parlour's Healthy Choices Guide (Treat Sheet, Spring 2024), the only nutrition the chain publishes. "
                "It covers a short list of dishes, not the whole menu. Calories as published; kilojoules are worked out. Left out: the "
                "Powercakes and Berry Power Smoothie (Calories and protein only), Pure Organic Maple Syrup (its figures repeat another "
                "row's) and the Blueberries pancakes (no longer on the menu). The sweet pancakes come with cream or ice cream, and the "
                "guide doesn't say which its figures include. Allergens are from its allergen table (November 2026), where CCR "
                "(cross-contamination risk) is shown as may contain; it has one gluten column, so wheat isn't stated"),
        'checked': date.today().isoformat(), 'energy': 'cal', 'halal': False, 'covers': COVERS, 'allergens_v2': True,
        'appStoreID': 1352143185, 'appName': 'The Pancake Parlour', 'items': rows,
    }
    OUT.write_text(json.dumps(data, indent=1, ensure_ascii=False) + '\n')
    print(f'{len(rows)} rows; left out: {", ".join(dropped)}')


if __name__ == '__main__':
    main()
