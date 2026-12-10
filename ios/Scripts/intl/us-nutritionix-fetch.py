#!/usr/bin/env python3
"""Eleven US chains whose nutrition guides Nutritionix hosts, each saved as us-<chain>-source.json in the shared format.

Each chain's interactive nutrition menu (restaurant.nutritionix.com/<brand>/...) loads its whole menu from one public data file,
nix-vue-inm.s3.amazonaws.com/restaurant/<brand>/data/menu-latest.json.gz (no key), plus settings.json, whose "menuLastUpdated" is
the edition date. This is the same data us-jimmyjohns-fetch.py reads; brands whose data file is not public are not used.

- Items with their own figures are one row each, as the guide shows them (FDA label rounding applied to the unrounded data).
- Items that only get figures once something is picked (a drink flavour, a sauce, a soup, a chicken piece) are one row per option,
  as long as there is a single pick to make. Build-your-own items with several picks (bread, protein, cheese...) are left out,
  because the guide gives parts, not the sandwich or pizza people order.
- Allergens are the guide's Contains flags, for the keys the chain's guide covers ("covers"); an item missing any of those
  flags gets none. There is no may-contain list.
- Left out: alcohol, catering and party trays, preview items, rows with no calories, and rows whose calories are more than a
  third away from 4p + 4c + 9f (counted in src).

Wawa's guide was tried and left out (10 Dec 2026): its hoagies are listed without the roll (a cheesesteak at 5 g carbs) and its
lattes without the milk, so the figures aren't what people order.

Run: python3 ios/Scripts/intl/us-nutritionix-fetch.py [chain ...]
"""
import gzip
import html
import json
import pathlib
import re
import sys
import urllib.request
from datetime import date

HERE = pathlib.Path(__file__).parent
DATA = 'https://nix-vue-inm.s3.amazonaws.com/restaurant/'
UA = 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Safari/537.36'

def pizza_hut_name(n):
    """"Buffalo Chicken - Small Hand Tossed Slice" -> "Buffalo Chicken Pizza (small hand tossed, 1 slice)"."""
    n = re.sub(r'^Create your own ', '', n, flags=re.I)
    m = re.match(r'^(.*?)(?: - |\s+)((?:Personal|Small|Medium|Large|Big|Rectangle|Caulicrust|Udi).*?)(?: Slice)?$', n)
    if not m or 'Melt' in n:
        return n
    what, crust = m.group(1).strip(), m.group(2).replace("Udi's Gluten-Free Crust", 'gluten-free crust')
    what = what if re.search(r'pizza$', what, re.I) else what + ' Pizza'
    return f'{what} ({crust[0].lower() + crust[1:]}, 1 slice)'


def slice_name(n):
    """"BLT - Large Hand Tossed Slice" -> "BLT Pizza (large hand tossed, 1 slice)"."""
    m = re.match(r'^(.*?) - (.*?) Slice$', n)
    if not m:
        return n
    what, crust = m.group(1).strip(), m.group(2).strip()
    what = what if re.search(r'pizza$', what, re.I) else what + ' Pizza'
    return f'{what} ({crust[0].lower() + crust[1:]}, 1 slice)'


# chain id: (Nutritionix brand, name, guide page, how the chain's site links it, options)
CHAINS = {
    'us-culvers': ('culvers', "Culver's", 'https://www.culvers.com/nutrition-and-allergen-guide',
                   "the Nutritionix-hosted interactive menu behind culvers.com's Nutrition & Allergen Guide (it links Culver's own guide PDF)", {}),
    'us-kfc': ('kfc', 'KFC', 'https://www.nutritionix.com/kfc/portal',
               "KFC US's Nutritionix-hosted nutrition calculator (which refers to kfc.com)", {'expand_all': ['Chicken On The Bone']}),
    'us-pizzahut': ('pizza-hut', 'Pizza Hut', 'https://www.nutritionix.com/pizza-hut/portal', "Pizza Hut US's Nutritionix-hosted nutrition guide",
                    {'rename': lambda n: pizza_hut_name(n)}),
    'us-potbelly': ('potbelly', 'Potbelly', 'https://www.nutritionix.com/potbelly/portal', "Potbelly's Nutritionix-hosted nutrition guide", {}),
    'us-mcalisters': ('mcalisters-deli', "McAlister's Deli", 'https://www.nutritionix.com/mcalisters-deli/menu/premium',
                      "the Nutritionix-hosted nutrition menu mcalistersdeli.com links", {'rename': lambda n: n.replace('(Choose 2 Portion)', '(half, Choose 2)')}),
    'us-marcos': ('marcos-pizza', "Marco's Pizza", 'https://www.nutritionix.com/marcos-pizza/portal', "the Nutritionix portal marcos.com links", {}),
    'us-papamurphys': ('papa-murphys', "Papa Murphy's", 'https://www.nutritionix.com/papa-murphys/portal',
                       "Papa Murphy's Nutritionix-hosted nutrition guide (figures are for the pizza once baked)", {'rename': lambda n: slice_name(n)}),
    'us-blaze': ('blaze-pizza', 'Blaze Pizza', 'https://www.nutritionix.com/blaze-pizza/portal', "Blaze Pizza's Nutritionix-hosted nutrition guide",
                 {'skip': r'build your own|^byo\b|1 top / 2 top'}),
    'us-tacojohns': ('taco-johns', "Taco John's", 'https://tacojohns.com/nutrition', "the Nutritionix interactive menu on tacojohns.com/nutrition", {}),
    'us-jets': ('jets-pizza', "Jet's Pizza", 'https://www.nutritionix.com/jets-pizza/menu/premium/', "the Nutritionix-hosted nutrition menu jetspizza.com links",
                {'rename': lambda n: slice_name(n)}),
    'us-sheetz': ('sheetz', 'Sheetz', 'https://www.nutritionix.com/sheetz/nutrition-calculator/premium', "the Nutritionix nutrition calculator sheetz.com links", {}),
}

ALLERGENS = {'gluten': 'gluten', 'wheat': 'wheat', 'milk': 'milk', 'eggs': 'egg', 'soy': 'soy', 'sesame': 'sesame', 'peanuts': 'peanut',
             'treeNuts': 'treenut', 'fish': 'fish', 'shellfish': 'shellfish', 'sulfites': 'sulphites'}
MEATS = [('ham', 'pork'), ('capicola', 'pork'), ('capocollo', 'pork'), ('salami', 'pork'), ('pepperoni', 'pork'), ('bacon', 'pork'),
         ('sausage', 'pork'), ('pork', 'pork'), ('prosciutto', 'pork'), ('bratwurst', 'pork'), ('brat\\b', 'pork'), ('turkey', 'turkey'),
         ('roast beef', 'beef'), ('beef', 'beef'), ('steak', 'beef'), ('burger', 'beef'), ('butterburger', 'beef'), ('meatball', 'beef'),
         ('pot roast', 'beef'), ('brisket', 'beef'), ('chicken', 'chicken'), ('wing', 'chicken'), ('tender', 'chicken'), ('nugget', 'chicken'),
         ('tuna', 'fish'), ('cod', 'fish'), ('walleye', 'fish'), ('fish', 'fish'), ('shrimp', 'seafood'), ('clam', 'seafood')]
SKIP_CATEGORY = re.compile(r'beer|wine|catering|party tray|family feast|preview', re.I)
SKIP_ITEM = re.compile(r'\b(beer|wine|seltzer \(alc)|catering|party tray', re.I)
GENERIC = re.compile(r'^(shweetz.*|breakfast breads|pretzels|drinks?|beverages?|other (drinks|beverages)|bottled beverages|dipping sauces?|sauces?|sides?|chips|dessert|desserts.*|soup|'
                     r'sidekicks|cookies.*|.*fountain (drinks|beverages).*|lemonade|colonel.s teas|flavor of the day.*|mac & cheese|bowl|cup|'
                     r'side of soup|mini murph.s|p.zone|.*\(per serving\)|.*wings)$', re.I)


def get(url):
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Accept-Language': 'en-US,en;q=0.9'})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read()


def step(v, s):
    return int(round(v / s) * s) if s >= 1 else round(round(v / s) * s, 1)


def fda(key, v):
    """FDA label rounding, as the guides show it."""
    if v is None:
        return None
    if key == 'cal':
        return 0 if v < 5 else step(v, 5) if v <= 50 else step(v, 10)
    if key in ('f', 'sat'):
        r = 0 if v < 0.5 else step(v, 0.5) if v < 5 else step(v, 1)
        return int(r) if r == int(r) else r
    if key == 'sodium':
        return 0 if v < 5 else step(v, 5) if v <= 140 else step(v, 10)
    return 0 if v < 0.5 else 1 if v < 1 else step(v, 1)


def tidy(name):
    n = html.unescape(name or '')
    n = re.sub(r'[®™©]|\(R\)|\(TM\)', '', n)
    n = n.lstrip('*').strip()
    return re.sub(r'\s+', ' ', n).strip(' -,')


NUT = {'cal': 'calories', 'p': 'protein', 'c': 'totalCarb', 'f': 'totalFat', 'sat': 'saturatedFat', 'sugar': 'sugars', 'fibre': 'fiber', 'sodium': 'sodium'}


def raw(n):
    out = {}
    for k, key in NUT.items():
        calc = n.get('calculated' + key[0].upper() + key[1:])
        out[k] = calc if calc is not None else n.get(key)
    return out


def category(sect, name):
    s, n = sect.lower(), name.lower()
    if re.search(r'sauce|dip|dressing|condiment|extras|syrup caddy', s) or re.search(r'\b(sauce|dressing|ranch|dip|dippers?|syrup)( cups?)?$', n):
        return 'extra'
    if re.search(r'custard|dessert|lemon ice|sweet|shweetz|donut|pastr|cookie|brownie|cinna|bakery', s) and not re.search(r'cooler', n):
        return 'sweet'
    if re.search(r'drink|beverage|coffee|latte|tea|lemonade|cooler|smoothie|cappuc|espresso|americano|red alert|refresher|recharger|chai|matcha|hot chocolate|milkshake', s) \
            or re.search(r'\b(coffee|latte|tea|lemonade|soda|water|juice|milk|shake|malt|smoothie|cooler|pepsi|coke|coca-cola|sprite|dr pepper|mountain dew|root beer)\b', n) and not re.search(r'cake|cookie|cone|sundae|concrete', n):
        return 'drink'
    if re.search(r'\b(cookies?|brownies?|sundaes?|cones?|concrete mixers?|cakes?|(apple|cherry|pecan|pumpkin|key lime|cream) pies?|donuts?|cinnamon|desserts?|custard)\b', n):
        return 'sweet'
    if re.search(r'breakfast|brekkie', s):
        return 'breakfast'
    if re.search(r'\bsides?\b|chips|appz|fries|hushpuppy|soups? \(cup\)', s) or re.search(r'\b(pickles|fries|chips|tots|curds|onion rings|coleslaw|cole slaw|mashed potatoes|side salad|breadsticks?|garlic bread|biscuit|corn|beans|potato oles?)\b', n):
        return 'side'
    return 'main'


def meat(text):
    t = text.lower()
    out = []
    for word, m in MEATS:
        if re.search(r'\b' + word + r'(s|es)?\b', t) and m not in out:
            out.append(m)
    return out or None


SIZE = re.compile(r'(?:,\s*|\s+-\s+)(small|medium|regular|large|extra large|kids?|mini|value|\d+ (?:scoops?|piece|pc)|\d+(?:\.\d+)? ?(?:fl )?oz)$', re.I)


def qualifier(item):
    """The size a picker item stands for: "Fountain Drink, Large" -> large, "Fountain Beverages (16 fl oz)" -> 16 fl oz."""
    m = SIZE.search(item) or re.search(r'\(([^)]*\d+ ?(?:fl )?oz[^)]*)\)', item) or re.match(r'^(\d+ ?fl oz)\b', item, re.I) \
        or re.search(r',\s*(\d+ Scoops?)$', item, re.I) or re.search(r'\b(Bowl|Cup|Half|Whole|Large|Medium|Small|Regular)\b', item)
    return m.group(1).lower() if m else ''


def named(item, option):
    """The row name for one option of a picker item."""
    size = qualifier(item)
    base = re.sub(r'\s*\((?:[^)]*oz[^)]*)\)\s*$', '', item)
    if re.search(r'flavor of the day', item, re.I):
        return f'{option} Custard ({size})' if size else f'{option} Custard'
    if GENERIC.match(base) or GENERIC.match(item) or re.search(r'fountain|beverages|drinks', base, re.I):
        return f'{option} ({size})' if size and size.lower() not in option.lower() else option
    if option.lower() == SIZE.sub('', item).strip().lower() or option.lower() in item.lower():
        return item
    if option.lower().startswith(base.lower()) or base.lower() in option.lower():
        return option
    return f'{item} ({option})'


def chain_rows(cid):
    brand, name, url, how, opt = CHAINS[cid]
    settings = json.loads(get(f'{DATA}{brand}/settings.json'))
    data = json.loads(gzip.decompress(get(f'{DATA}{brand}/data/menu-latest.json.gz')))
    edition = settings['menuLastUpdated'][:10]
    fields = data.get('availableAllergenFields') or {}
    covers = sorted({ALLERGENS[k] for k, on in fields.items() if on and k in ALLERGENS})
    byid = {i['id']: i for i in data['items']}
    mods = {m['id']: m for m in data['modifiers']}
    groups = {g['id']: g for g in data['groups']}
    templates = {t['id']: t for t in data['templates']}

    def allergens(al):
        al = al or {}
        keys = [k for k in ALLERGENS if fields.get(k)]
        if not keys or not all((al.get(k) or {}).get('presence', -1) in (0, 1) for k in keys):
            return None
        return sorted({ALLERGENS[k] for k in keys if al[k]['presence'] == 1})

    items, dropped, skipped, seen = [], [], [], set()

    def add(rname, sect, v, serve, al, text):
        rname = opt.get('rename', lambda n: n)(tidy(rname))
        key = re.sub(r'[^a-z0-9]+', ' ', rname.lower()).strip()
        if not rname or key in seen or SKIP_ITEM.search(rname) or opt.get('skip') and re.search(opt['skip'], rname, re.I):
            return
        v = {k: fda(k, x) for k, x in v.items()}
        if not v['cal'] or v['p'] is None or v['c'] is None or v['f'] is None:
            return
        est = 4 * v['p'] + 4 * v['c'] + 9 * v['f']
        if abs(est - v['cal']) > v['cal'] / 3 and abs(est - v['cal']) > 15 or v['sat'] is not None and v['sat'] > v['f']:
            dropped.append(rname)
            return
        seen.add(key)
        cat = category(sect, rname)
        if cat != 'drink' and re.search(r'\boz\b', serve):
            serve = '1 serving'
        items.append({'name': rname, 'cat': cat, 'serve': serve, 'cal': v['cal'], 'kj': None,
                      'p': v['p'], 'c': v['c'], 'f': v['f'], 'sat': v['sat'], 'sugar': v['sugar'], 'fibre': v['fibre'],
                      'sodium': v['sodium'], 'salt': None, 'contains': allergens(al), 'may': None, 'vg': None, 'meat': meat(text)})

    def serving(obj, fallback='1 serving'):
        unit = tidy(obj.get('servingUnitName') or '').lower()
        n = obj.get('nutrition') or {}
        g = n.get('calculatedServingWeight') or n.get('servingWeight')
        if not unit or unit in ('order', 'each', 'grams', 'gram', 'g', 'serving'):
            s = fallback
        elif re.match(r'^(fl )?oz', unit):
            q = n.get('servingUnitQuantity')
            s = f'{q:g} fl oz' if q else fallback
        else:
            s = f'1 {unit}'
        cal = raw(n)['cal'] or 0
        ok = g and g * 9 >= cal          # more than 9 Cal a gram can't be right: the weight is a part's, not the item's
        return s + (f' ({round(g)} g)' if ok and 'g)' not in s and not re.search(r'oz', s) else '')

    for cat in data['categories']:
        sect = tidy(cat['name'])
        if cat.get('previewOnly') or SKIP_CATEGORY.search(sect):
            continue
        for iid in cat['items']:
            it = byid.get(iid)
            if not it or not it.get('isActive'):
                continue
            iname = tidy(it['name'])
            v = raw(it.get('nutrition') or {})
            if not it.get('zeroNutrition') and v['cal']:
                parts = ' '.join(tidy((mods.get(dm.get('id')) or {}).get('name', '')) for dm in it.get('defaultModifiers', []) if isinstance(dm, dict))
                add(iname, sect, v, serving(it), it.get('allergens'), f'{iname} {parts}')
                continue
            t = templates.get(it.get('templateId'))
            tg = [(groups[g['id']], g.get('multiplier') or 1) for g in (t['groups'] if t else []) if g['id'] in groups]
            required = [x for x in tg if x[0].get('multipleSelect') == 0]
            if iname in opt.get('expand_all', []):
                pick = tg
            elif len(required) == 1:
                pick = required
            elif not required and len(tg) == 1:
                pick = tg
            else:
                skipped.append(iname)
                continue
            rest = [g for g, _ in tg if all(g is not x for x, _ in pick)]
            if any(re.search(r'protein|cheese|topping|meat', g['name'], re.I) for g in rest) or re.match(r'^MTO\b', iname):
                skipped.append(iname)
                continue
            # A picker named after one drink ("Diet Pepsi, Medium") whose list is every drink: keep just that drink.
            base = SIZE.sub('', iname).strip().lower()
            names = [tidy(mods[e['id']]['name']).lower() for g, _ in pick for e in g['modifiers'] if e['id'] in mods]
            want = None
            if not GENERIC.match(iname) and not GENERIC.match(base) and iname not in opt.get('expand_all', []) and len(names) > 3:
                if any(n == base or base in n or n in base for n in names):
                    want = lambda o, base=base: o.lower() == base or base in o.lower() or o.lower() in base
                elif any('hidden' in g['name'].lower() for g, _ in pick):
                    skipped.append(iname)
                    continue
            for g, gm in pick:
                for entry in g['modifiers']:
                    m = mods.get(entry['id'])
                    if not m or not m.get('isActive', 1) or m.get('zeroNutrition'):
                        continue
                    mul = (entry.get('multiplier') or 1) * gm
                    mv = {k: (x * mul if x is not None else None) for k, x in raw(m.get('nutrition') or {}).items()}
                    oname = re.sub(r'\s*\(Retail Pint Only\)|\s+Flavor of the Day', '', tidy(m['name']))
                    if want and not want(oname):
                        continue
                    size = qualifier(iname)
                    rname = oname if iname in opt.get('expand_all', []) else named(iname, oname)
                    add(rname, sect, mv, ('1 ' + size) if re.match(r'^(bowl|cup|half|whole)$', size) else size or serving(m),
                        m.get('allergens'), f'{iname} {oname}')

    src = (f"{name} nutrition guide (US), {how}, menu last updated {edition}. Figures are the guide's own, with FDA label rounding; "
           f"where an item needs one pick (a flavour, sauce, size or piece), each option is its own row. Allergens are the guide's Contains "
           f"flags; there is no may-contain list. Left out: alcohol, catering, preview items")
    if skipped:
        src += f", {len(skipped)} build-your-own item(s) the guide gives only as parts ({', '.join(sorted(set(skipped))[:6])}{'…' if len(set(skipped)) > 6 else ''})"
    if dropped:
        src += f"; {len(dropped)} row(s) whose calories don't match their macros"
    out = {'chain': cid, 'name': name, 'how': 'Official nutrition guide (Nutritionix data)', 'url': url, 'src': src + '.',
           'checked': date.today().isoformat(), 'energy': 'cal', 'halal': False, 'covers': covers, 'items': items}
    (HERE / f'{cid}-source.json').write_text(json.dumps(out, ensure_ascii=False, indent=1))
    print(f'{name}: {len(items)} items, {len(dropped)} dropped, {len(set(skipped))} build-your-own skipped (edition {edition})')


if __name__ == '__main__':
    for cid in sys.argv[1:] or CHAINS:
        chain_rows(cid)
