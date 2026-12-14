#!/usr/bin/env python3
"""The Belgian Waffle Co. (India) -> in-bwc-source.json (normalised format, see SOURCE-FORMAT.md).

Source: the "Nutritional Sheet" PDF linked as Nutritional Information in the footer of thebelgianwaffle.co
(thebelgianwaffle.co/assets/images/nutritional-sheet.pdf, file dated 21 Aug 2026). Five pages of tables, one row per item:
serving size (g), energy (kcal), protein, total fat, saturated fat, trans fat, cholesterol, carbohydrate, total and added
sugars, sodium, each with its %RDA, then an allergen note. Rows are read from the text layer line by line (name, then the
17 numbers in the order above); pymupdf's table finder splits the columns differently on every table.

The PDF draws a few headings and item names in a font with its own character codes (the Waffle Strips, the Cold Coffees);
those names are mapped by hand in CIPHER below, and the script stops if it meets one it doesn't know. Ligatures in the
other names are spelled out (WaƏ-Wich = Waff-Wich, WaƑe = Waffle).

Kept as separate rows: each Waff-Wich, Mini Pancakes, Sundae (large, mini), Mini Waff-Wich, Waffle Cake (whole cake and
one serving of it), Gourmet Waffle (whole and one of two servings), Waffle Roll, Cheesecake Waff-Wich, drink and "Extra
goodness" topping. The drinks that appear in more than one table (the shakes and Signature Cold Coffee are listed under
Beverages twice and again under "Improved Shake") keep only the last listing, the improved recipe.

Left out: the assorted boxes (combos of the Mini Waff-Wiches that are listed one by one); rows repeated with the same
figures; the Add On rows (allergens only); rows whose energy is far (more than a third) from 4p + 4c + 9f.
Allergens are not carried: the allergen column overlaps itself in the text layer and can't be read reliably, and it
follows India's FSSAI list (no sesame for most rows). BWC doesn't say it is halal certified; the menu is eggless and has
no meat.

Run: python3 ios/Scripts/intl/in-bwc-fetch.py   (needs pymupdf)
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
OUT = HERE / 'in-bwc-source.json'
PDF_DIR = pathlib.Path(os.environ.get('PDF_DIR', tempfile.gettempdir()))
PDF_URL = 'https://thebelgianwaffle.co/assets/images/nutritional-sheet.pdf'
PAGE_URL = 'https://thebelgianwaffle.co/'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36'

NUM = re.compile(r'^-?\d+(?:\.\d+)?$')
LIGATURES = {'Ə': 'ff', 'Ƒ': 'ffl', 'Ɠ': 'fl', 'ƒ': 'fi'}
# item names drawn in the PDF's private-encoding font (some capitals don't come through at all)
CIPHER = {
    'ïŔĎǢïŔĎǢµÈƑïǢŚšŔĎőŚ': 'Peri Peri Waffle Strips',
    'ċïïŚïǢµÈƑïǢšŔĎőŚ': 'Cheese Waffle Strips',
    'ĲģêǢ ĲƏïïǢǹĎąīÈšŦŔï': 'Cold Coffee - Signature',
    'ĲģêǢ ĲƏïïǢǹbĲäċÈǢ>Ŧêąï': 'Cold Coffee - Mocha Fudge',
    'ĲģêǢ ĲƏïïǢǹǢĲÈŚšïêǢEÈƋïģīŦš': 'Cold Coffee - Roasted Hazelnut',
    'ĲÈŚšïêǢEÈƋïģīŦšǢ ĲģêǢ ĲƏïï': 'Roasted Hazelnut Cold Coffee',
    'ċĲäĲǢ ŔĲżīĎïǢ ĲģêǢ ĲƏïï': 'Choco Brownie Cold Coffee',
    'ĎąīÈšŦŔïǢäĲģêǢäĲƏïï': 'Signature Cold Coffee',
}
SMALL = {'and', 'of', 'with', 'a', '&', '-'}
IMPLAUSIBLE = {'Vanilla Ice Cream (extra)': '50 g listed at 13 kcal and 2.9 g carbs'}
ODD = re.compile(r'[ĲģêǢǹÈŚšïĎċäŔőżīŦąƋµ]')
# section headings as they come out of the text layer -> (key, app category)
SECTIONS = [
    (r'^®?\s*µÈƏǹµĎäċ$', 'waffwich', 'sweet'), (r'MiniMiniPancakes', 'pancakes', 'sweet'),
    (r'Sundaes$', 'sundae', 'sweet'), (r'Ice CreamǢµÈƏǹµĎäċ', 'icwaffwich', 'sweet'),
    (r'bĎīĎǢµÈƏǹµĎäċ Combos', 'combos', 'sweet'), (r'^WaƑe Cake$', 'cake', 'sweet'),
    (r'^Potato Pops$', 'pops', 'side'), (r'^Cheesecake µÈƏǹµĎäċ', 'cheesecake', 'sweet'),
    (r'^Bevergaes$|^Beverages$', 'drinks', 'drink'), (r'^Extra [Gg]oodness$', 'extra', 'extra'),
    (r'^Add On', 'addon', None), (r'^Gourmet WaƑe$', 'gourmet', 'sweet'), (r'^WaƑe Roll$', 'roll', 'sweet'),
    (r'^µÈƑïǢšŔĎőŚ$', 'strips', 'side'), (r'^Cappuccino World$', 'cappuccino', 'drink'),
    (r'^Coolers$', 'coolers', 'drink'), (r'^Gourmet Shake$', 'gshake', 'drink'), (r'^Indulgent$', 'indulgent', 'drink'),
    (r'^Smoothie$', 'smoothie', 'drink'), (r'^Improved Shake$', 'improved', 'drink'),
]


def download():
    PDF_DIR.mkdir(parents=True, exist_ok=True)
    path = PDF_DIR / 'bwc-nutritional-sheet.pdf'
    req = urllib.request.Request(PDF_URL, headers={'User-Agent': UA})
    with urllib.request.urlopen(req, timeout=90) as r:
        path.write_bytes(r.read())
    time.sleep(0.3)
    return path


def misprinted(cal, p, c, f):
    est = 4 * p + 4 * c + 9 * f
    if cal >= 60 and abs(est - cal) / cal > 1 / 3:
        return f'{cal:g} kcal vs {est:.0f} from macros'
    if est >= 30 and cal < est / 2:
        return f'{cal:g} kcal vs {est:.0f} from macros'
    return None


def tidy(name):
    name = name.strip().strip('Ǣ').strip()
    if name in CIPHER:
        return CIPHER[name]
    name = re.sub(r'WaƏǹ$', 'WaƏ-Wich', name)  # "Waff-" wraps, "Wich" is on the next line
    if ODD.search(name):
        raise SystemExit(f'BWC: name in the private-encoding font not in CIPHER: {name!r}')
    for k, v in LIGATURES.items():
        name = name.replace(k, v)
    name = name.replace('®', '').replace('Waff- Wich', 'Waff-Wich').replace('Waffwich', 'Waff-Wich').replace('waffwich', 'Waff-Wich')
    name = re.sub(r'Waff-Wich\s*ǹ?$', 'Waff-Wich', name).replace('ǹ', '-')
    name = re.sub(r'\bwaffle\b', 'Waffle', name)
    name = re.sub(r'\bMilK\b', 'Milk', name).replace('Bluberry', 'Blueberry').replace('Snikers', 'Snickers')
    name = re.sub(r'\bsnickers\b', 'Snickers', name).replace('nutella', 'Nutella').replace('Icecream', 'Ice Cream')
    name = re.sub(r'\s+', ' ', name).strip()
    return name[0].upper() + name[1:] if name else name


def lines(path):
    """Yield (page, kind, text, numbers) per text line: kind 'row' for a name with its figures, 'text' otherwise."""
    for page in pymupdf.open(path):
        for line in page.get_text(sort=True).split('\n'):
            line = re.sub(r'[\x00-\x08\x0b-\x1f\x7f-\x9f]', '', line)  # the private font's missing capitals
            toks = line.split()
            if not toks:
                continue
            i = 0
            while i < len(toks) and not NUM.match(toks[i]):
                i += 1
            nums, j = [], i
            while j < len(toks) and NUM.match(toks[j]):
                nums.append(float(toks[j]))
                j += 1
            if len(nums) >= 16:
                yield page.number, 'row', ' '.join(toks[:i]), nums
            else:
                yield page.number, 'text', line.strip(), None


def section_of(text):
    for pat, key, cat in SECTIONS:
        if re.search(pat, text):
            return key, cat
    return None


def main():
    path = download()
    sec, cat = None, None
    prev_text = ''
    whole = None       # (name, grams) of the last whole cake / gourmet waffle, for its "(n servings)" rows
    raw, dropped, notes = [], [], []
    for page, kind, text, nums in lines(path):
        if kind == 'text':
            s = section_of(text)
            if s:
                sec, cat = s
                prev_text = ''
            elif not re.search(r'RDA|Protein|Total|Contain|Allergen|Origin|Lecithin|Menu Items|Energy|Serv|Sodium|Choles|Sugar|'
                               r'traces|nuts\.|celery|^%|^"|\(g\)', text):
                prev_text = text
            continue
        name = text
        grams, cal, p, f, sat, carb, sugar, sodium = nums[0], nums[1], nums[3], nums[4], nums[6], nums[11], nums[12], nums[15]
        if sec == 'addon' or sec is None:
            continue
        if sec == 'combos':
            if not re.search(r'\(Mini WaƏ-Wich®\)$|WaƏwich$|waƏwich$|Mini WaƏ-Wich®$', name):
                dropped.append(f'combo box / unnamed row ({grams:g} g, {cal:g} kcal)')
                continue
        if sec in ('cake', 'gourmet'):
            m = re.search(r'\((\d) servings\)|^\(?\d? ?servings?\)?$|^layer|\(2$|^$', name)
            is_part = whole and any(abs(grams * k - whole[1]) < 1.5 for k in (2, 4)) and (m or name.startswith(whole[0][:12]) or not name)
            if is_part:
                k = 2 if abs(grams * 2 - whole[1]) < 1.5 else 4
                name = f'{whole[0]} (1 of {k} servings)'
            else:
                if not name or name.startswith('('):
                    name = prev_text
                base = tidy(name)
                if sec == 'cake':
                    base = re.sub(r'cake (single|double)\s*(layer)?$', lambda x: f'Cake ({x.group(1).lower()} layer)', base, flags=re.I)
                    base = re.sub(r'Waffle Cake Double$', 'Waffle Cake (double layer)', base)
                    base = re.sub(r'Waffle cake single$', 'Waffle Cake (single layer)', base, flags=re.I)
                whole = (base, grams)
                name = f'{base} (whole)' if sec == 'cake' else base
        else:
            whole = None
            if not name:
                dropped.append(f'unnamed row ({grams:g} g, {cal:g} kcal)')
                continue
            name = tidy(name)
        if sec == 'combos':
            name = re.sub(r'\s*\(Mini Waff-Wich\)$', '', name)
            name = re.sub(r'\s*(Mini )?Waff-Wich$', '', name, flags=re.I) + ' Mini Waff-Wich'
        if sec == 'sundae':
            name = re.sub(r' (Large|Mini)$', lambda x: f' ({x.group(1).lower()})', name)
        elif sec == 'pancakes':
            name = re.sub(r'Mini Pancake$', 'Mini Pancakes', name)
            name = re.sub(r'Fudge Mini$', 'Fudge Mini Pancakes', name)
        elif sec == 'cheesecake':
            name = f'{name} Waff-Wich'
        elif sec == 'cappuccino' and name in ('Caramel', 'Roasted Hazelnut', 'French Vanilla', 'Irish Cream', 'Salted Caramel'):
            name = f'{name} Cappuccino'
        elif sec == 'coolers':
            name = f'{name} Cooler'
        elif sec == 'gshake' and 'shake' not in name.lower():
            name = f'{name} Shake'
        elif sec == 'extra':
            name = re.sub(r'^Extra ', '', name) + ' (extra)'
        elif sec == 'waffwich' and not re.search(r'Waff-Wich$', name):
            name = f'{name} Waff-Wich'  # "Almond Flour Belgian Milk": the rest of the name doesn't fit the cell
        name = ' '.join(w if w in SMALL or not w[:1].islower() else w[:1].upper() + w[1:] for w in name.split(' '))
        name = name.replace(') (whole)', ', whole)').replace(') (1 of', ', 1 of')
        name = re.sub(r'\(([^)]*)\)', lambda m: '(' + m.group(1).lower() + ')', name)
        raw.append({'sec': sec, 'cat': cat, 'name': name, 'grams': grams, 'cal': cal, 'p': p, 'c': carb, 'f': f,
                    'sat': sat, 'sugar': sugar, 'sodium': sodium})

    # drinks listed in more than one table: keep the last listing (the "Improved Shake" table comes last)
    last = {}
    for i, r in enumerate(raw):
        if r['cat'] == 'drink':
            last[r['name'].lower()] = i
    items, seen, seen_figs = [], set(), set()
    for i, r in enumerate(raw):
        if r['cat'] == 'drink' and last[r['name'].lower()] != i:
            dropped.append(f'{r["name"]} ({r["cal"]:g} kcal, an earlier listing)')
            continue
        key = (r['name'].lower(), r['cal'], r['p'], r['c'], r['f'])
        figs = (r['grams'], r['cal'], r['p'], r['c'], r['f'])
        if key in seen or (r['cat'] == 'drink' and figs in seen_figs):
            continue  # the same drink under two names (Lemon Ice Tea, Lemon Tea) keeps the first
        seen.add(key)
        seen_figs.add(figs)
        if r['name'] in IMPLAUSIBLE:
            dropped.append(f'{r["name"]} ({IMPLAUSIBLE[r["name"]]})')
            continue
        if r['sodium'] > 5000:
            notes.append(f'{r["name"]}: sodium left blank (listed as {r["sodium"]:g} mg)')
            r['sodium'] = None
        why = misprinted(r['cal'], r['p'], r['c'], r['f'])
        if why:
            dropped.append(f'{r["name"]} ({why})')
            continue
        if r['sat'] is not None and r['sat'] > r['f'] + 0.5:
            dropped.append(f'{r["name"]} ({r["sat"]:g} g saturated fat but {r["f"]:g} g fat)')
            continue
        items.append({
            'name': r['name'], 'cat': r['cat'], 'serve': f'1 serving ({r["grams"]:g} g)',
            'cal': round(r['cal']), 'kj': None, 'p': round(r['p'], 1), 'c': round(r['c'], 1), 'f': round(r['f'], 1),
            'sat': round(r['sat'], 1), 'sugar': round(r['sugar'], 1), 'fibre': None, 'sodium': None if r['sodium'] is None else round(r['sodium']),
            'salt': None, 'contains': None, 'may': None, 'vg': None, 'meat': None,
        })
    names = [i['name'] for i in items]
    dupes = {n for n in names if names.count(n) > 1}
    if dupes:
        raise SystemExit(f'BWC: same name, different figures: {sorted(dupes)}')

    src = ("The Belgian Waffle Co. Nutritional Sheet (PDF linked from thebelgianwaffle.co, file dated 21 Aug 2026), per serving "
           "as listed; whole waffle cakes and gourmet waffles also per serving of them. Calories as published. No allergens: the "
           "allergen column can't be read reliably from the PDF. Not stated to be halal; no meat on the menu. "
           f"Left out {len(dropped)} row(s): " + '; '.join(dropped) + '. ' + ' '.join(n + '.' for n in notes))
    out = {
        'chain': 'in-bwc', 'name': 'The Belgian Waffle Co.', 'how': 'Official nutritional sheet (PDF)',
        'url': PAGE_URL, 'src': src, 'checked': date.today().isoformat(),
        'energy': 'cal', 'halal': False, 'appStoreID': 0, 'appName': 'The Belgian Waffle Co.', 'items': items,
    }
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'BWC IN: {len(items)} items -> {OUT.name}; left out {len(dropped)}: {dropped}; {notes}')


if __name__ == '__main__':
    main()
