#!/usr/bin/env python3
"""Milky Lane (South Africa) -> za-milkylane-source.json (normalised format, see SOURCE-FORMAT.md).

Source: milkylane.co.za/nutritional-information, a plain HTML page of tables (one per menu section: Dreamy milkyshakes,
Swirly whirly whizzers, Superlicious sunnydaes, waffles, Cool & chillicious, Warm & fuzzies with iced coffees, Kiddies,
NiceCream Cakes, Stix, Conez, Cones, Toppings, Extras). Each row gives carbohydrate, protein and fat (g) and energy (kJ)
for the item as served; items sold in sizes (milkshakes small to double-thick large, waffles with NiceCream or cream, hot
drinks regular or large) have a heading row with the item name and its allergens, then one row per size. The page has no
date; it is read as it stands on the day the script runs.

Energy is published in kilojoules only, so `energy` is "kj" and Calories are left to the build.
Left out: rows whose energy is far (more than a third) from 4p + 4c + 9f, counted in kJ / 4.184.
Allergens are not carried: Milky Lane lists cow's milk, gluten, wheat, soya, egg, nuts and sulphates, with no sesame,
peanut, fish or shellfish. Milky Lane doesn't say it is halaal certified.

Run: python3 ios/Scripts/intl/za-milkylane-fetch.py
"""
import html
import json
import pathlib
import re
import time
import urllib.request
from datetime import date

HERE = pathlib.Path(__file__).parent
OUT = HERE / 'za-milkylane-source.json'
URL = 'https://milkylane.co.za/nutritional-information/'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36'

# section heading -> (app category, suffix added to a name that doesn't already say what it is)
SECTIONS = {
    'Dreamy milkyshakes': ('drink', 'Milkyshake'), 'Swirly whirly whizzers': ('drink', None),
    'Superlicious sunnydaes': ('sweet', 'Sunnydae'), 'Oh-so-sweet waffles': ('sweet', None),
    'Flavoury savoury waffles': ('main', None), 'Cool & chillicious': ('drink', None), 'Warm & fuzzies': ('drink', None),
    'Kiddies': ('sweet', None), 'NiceCream Cakes': ('sweet', 'NiceCream Cake'), 'NiceCream Stix': ('sweet', 'NiceCream Stix'),
    'NiceCream Conez': ('sweet', 'NiceCream Cone'), 'Cones': ('sweet', None), 'Toppings': ('extra', None),
    'Extras': ('extra', None),
}
VARIANT = re.compile(r'^(Small|Regular|Large|Double-Thick Regular|Double-Thick Large|With NiceCream|With Cream|Reg\b.*|'
                     r'\(Ceylon/Rooibos\))$')


def text(s):
    s = re.sub(r'<sup>.*?</sup>', '', s, flags=re.S)
    s = re.sub(r'<[^>]+>', ' ', s)
    return re.sub(r'\s+', ' ', html.unescape(s)).replace('’', "'").replace('®', '').strip()


def num(s):
    try:
        return float(s)
    except ValueError:
        return None


def misprinted(kj, p, c, f):
    cal = kj / 4.184
    est = 4 * p + 4 * c + 9 * f
    if cal >= 60 and abs(est - cal) / cal > 1 / 3:
        return f'{kj:g} kJ ({cal:.0f} Cal) vs {est:.0f} Cal from macros'
    if est >= 30 and cal < est / 2:
        return f'{kj:g} kJ ({cal:.0f} Cal) vs {est:.0f} Cal from macros'
    return None


def name_for(section, parent, label):
    cat, suffix = SECTIONS[section]
    if parent:
        base = parent
        if suffix and suffix.lower() not in base.lower():
            base = f'{base} {suffix}'
        base = base.replace('Milkyshakes', 'Milkyshake')
        if parent == 'Americano':
            return f'Americano ({label.replace("Reg ", "regular, ").replace("(", "").replace(")", "")})'
        if parent == 'Tea':
            return f'Tea {label}'
        v = label.lower().replace('double-thick', 'double thick').replace('nicecream', 'NiceCream')
        return f'{base} ({v})'
    m = re.match(r'Coffee ?(Reg|Large) \((.+)\)$', label)
    if m:
        return f'Coffee ({"regular" if m.group(1) == "Reg" else "large"}, {m.group(2)})'
    m = re.match(r'(.+?) (Regular|Large)$', label)
    if m and section in ('Cool & chillicious', 'Cones'):
        return f'{m.group(1)} ({m.group(2).lower()})'
    m = re.match(r'Ice Cream Tub – (\w+) \((\d+g)\)$', label)
    if m:
        return f'Ice Cream Tub ({m.group(1).lower()})'
    if section == 'Toppings':
        return re.sub(r' \((ML\d+)\)$', r' topping (\1)', label) if '(ML' in label else f'{label} (topping)'
    if section == 'Extras':
        label = re.sub(r'\s*\(\d+ ?ml\)$', '', label)
        return label if re.search(r'Sauce', label) else f'{label} (extra)'
    if section == 'NiceCream Cakes' and 'Cake' not in label:
        return f'{label} {suffix}'
    if suffix and suffix.lower() not in label.lower() and not re.search(r'Stix|Cone', label):
        return f'{label} {suffix}'
    return label


def serve_for(name, label):
    m = re.search(r'\((\d+) ?(g|ml)\)', label)
    if m:
        return f'{m.group(1)} {m.group(2)}'
    m = re.search(r'\((small|regular|large|double thick regular|double thick large|medium)\b', name)
    if m:
        return f'1 {m.group(1)}'
    if 'whole cake' in name or 'NiceCream Cake' in name:
        return '1 whole cake'
    return '1 serving'


def main():
    req = urllib.request.Request(URL, headers={'User-Agent': UA})
    with urllib.request.urlopen(req, timeout=60) as r:
        page = r.read().decode('utf-8', 'ignore')
    time.sleep(0.3)
    items, dropped, seen = [], [], set()
    section, pos = None, 0
    for m in re.finditer(r'<table.*?</table>', page, flags=re.S):
        heads = [text(h) for h in re.findall(r'<h[1-6][^>]*>(.*?)</h[1-6]>', page[pos:m.start()], flags=re.S)]
        pos = m.end()
        for h in heads:
            if h in SECTIONS:
                section = h
        if section is None:
            continue
        cat = SECTIONS[section][0]
        parent = None
        for row in re.findall(r'<tr.*?</tr>', m.group(0), flags=re.S):
            cells = [text(c) for c in re.findall(r'<t[dh][^>]*>(.*?)</t[dh]>', row, flags=re.S)]
            if not cells or cells[0] == 'DESCRIPTION':
                continue
            vals = [num(c) for c in cells[1:5]] if len(cells) >= 5 else []
            if len(vals) < 4 or None in vals:
                head = cells[0]
                if head.startswith('Allergens') or re.match(r'^(Gluten|Soya|Cow)', head):
                    continue
                parent = re.split(r'\s*Allergens:', head)[0].strip()
                if parent == 'Iced Coffees':
                    parent, cat = None, 'drink'
                continue
            label = cells[0]
            if parent and not VARIANT.match(label):
                parent = None
            name = name_for(section, parent, label)
            item_cat = cat
            if section == 'Warm & fuzzies' and parent == 'Brownie Cappuccino Combo':
                item_cat = 'sweet'
            if section == 'Extras' and 'Tub' in name:
                item_cat = 'sweet'
            if section == 'Kiddies' and re.search(r'Milkyshake', name):
                item_cat = 'drink'
            c, p, f, kj = vals
            if name in seen:
                dropped.append(f'{name} (listed twice)')
                continue
            seen.add(name)
            why = misprinted(kj, p, c, f)
            if why:
                dropped.append(f'{name} ({why})')
                continue
            items.append({
                'name': name, 'cat': item_cat, 'serve': serve_for(name, label),
                'cal': None, 'kj': round(kj), 'p': p, 'c': c, 'f': f,
                'sat': None, 'sugar': None, 'fibre': None, 'sodium': None, 'salt': None,
                'contains': None, 'may': None, 'vg': None, 'meat': None,
            })

    src = ("Milky Lane nutritional information page (milkylane.co.za/nutritional-information, undated, read "
           f"{date.today().isoformat()}), per item as served and per size. Kilojoules as published, with carbs, protein and fat "
           "only. No allergens: Milky Lane's list has no sesame, peanut, fish or shellfish. Not stated to be halaal. "
           f"Left out {len(dropped)} row(s)" + (': ' + '; '.join(dropped) if dropped else '') + '.')
    out = {
        'chain': 'za-milkylane', 'name': 'Milky Lane', 'how': 'Official website nutrition tables',
        'url': URL, 'src': src, 'checked': date.today().isoformat(),
        'energy': 'kj', 'halal': False, 'appStoreID': 1527545018, 'appName': 'Milky Lane South Africa', 'items': items,
    }
    OUT.write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'Milky Lane ZA: {len(items)} items -> {OUT.name}; left out {len(dropped)}: {dropped}')


if __name__ == '__main__':
    main()
