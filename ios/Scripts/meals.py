#!/usr/bin/env python3
"""Meals: combos, value meals, boxes, kids meals and meal deals, built from items already on the menu.

Restaurants mostly publish each part of a meal (the burger, the chips, the drink) rather than the meal. A meal here is
the sum of its parts' published figures, so it only ever uses numbers the restaurant itself gives. Each part that can
be changed when ordering is a slot with a default and the choices the restaurant offers (a different side, a bigger
size, another drink). Every other choice becomes a swap on the meal, worth the difference between the two parts'
figures. All the swaps for one slot share an id, so the app's swap groups (Modifier.group) let only one be on at a time.

Definitions live in meals.json, by region and chain:
    {"AU": {"lists": {"kfc-drinks": ["kfc:pepsi-regular", ...]},
            "kfc": [{"name": "{main} Combo", "mains": ["kfc:zinger-burger", ...], "parts": [],
                     "slots": [{"slot": "side", "default": "kfc:chips-regular", "choices": "@kfc-sides"},
                               {"slot": "drink", "default": "kfc:pepsi-regular", "choices": "@kfc-drinks"}]}]}}

- "name" is the meal's name; "{main}" is replaced by each main's name, giving one meal per main.
- "mains" (optional) are item ids; "parts" are ids that always come with it (KFC's 1 Piece of Chicken in a box).
- A part can be "id*4" (four of that item), or {"name": "Pepsi Max (large)", "derive": true} for a part with no menu
  row of its own ("like": an item id whose dietary info it shares): with "official" (the restaurant's published figures for the whole meal: kj, p, c, f, sat, sugar, sodium,
  g), it's worked out as the meal less its other parts. One per meal. Without a derived part, "official" still stands for
  the meal's figures, and a big gap from the parts is reported.
- A slot's "choices" is a list of ids or "@list"; the default is always one of them. "label" names the slot in swaps.
- "note" is added to the serve line, such as a part the restaurant publishes no figures for.
- "cat" sets the meal's category (default: the main's, or main).
- A main's own options (take off the pickles, add cheese) come with its meal, because they change it the same way.

Each meal's dietary info is put together from its default parts: the meats and allergens in any of them, may-contain
from any, and vegetarian or vegan only when every part is. Anything a part doesn't state stays unstated for the meal.

Used by export-menu.cjs (Australia, through stdin/stdout). Run directly with --report to see what it would add.
"""
import json
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
DEFS = HERE / 'meals.json'
# Words Modifier.group (Models.swift) reads in a swap's id; a slot named with one would join that group.
GROUP_WORDS = ('rice', 'beans', 'cheese', 'caesar-dressing', 'fries', 'sour-cream', 'guacamole', 'pico', 'lettuce', 'tomatillo', 'corn-chips', 'jalapeno')
NUTS = ('sat', 'sugar', 'fibre', 'sodium')
NOTE = ("Meals add up this restaurant's published figures for each part, and swapping a side, drink or size in a meal "
        "is the difference between the two parts' figures.")


def slug(name):
    return re.sub(r'^-|-$', '', re.sub(r'[^a-z0-9]+', '-', name.lower()))


def r1(x):
    return round(x * 10) / 10


def grams(serve):
    m = re.match(r'^\s*(\d+(?:\.\d+)?)\s*(?:g|mL|ml)\b', serve or '')
    return float(m.group(1)) if m else None


def total(parts):
    """The meal's figures: every part added up. Anything a part leaves out is left out of the meal."""
    out = {'kj': round(sum(p['kj'] for p in parts)), 'p': r1(sum(p['p'] or 0 for p in parts))}
    for key in ('c', 'f'):
        out[key] = r1(sum(p[key] for p in parts)) if all(p.get(key) is not None for p in parts) else None
    nut = {k: r1(sum(p['nut'][k] for p in parts)) for k in NUTS if all((p.get('nut') or {}).get(k) is not None for p in parts)}
    if nut:
        out['nut'] = nut
    return out


def times(f, n):
    """n of an item, as one part: "4 × Dinner Roll"."""
    out = {'id': f"{f['id']}*{n}", 'name': f"{n} × {f['name']}", 'cat': f['cat'], 'kj': f['kj'] * n, 'p': (f['p'] or 0) * n}
    for key in ('c', 'f'):
        out[key] = f[key] * n if f.get(key) is not None else None
    if f.get('nut'):
        out['nut'] = {k: v * n for k, v in f['nut'].items() if v is not None}
    w = grams(f.get('serve'))
    if w is not None:
        out['serve'] = f'{w * n:g} g'
    if f.get('diet'):
        out['diet'] = f['diet']
    return out


def published(o):
    """meals.json "official": the restaurant's own figures for the whole meal."""
    out = {'kj': round(o['kj']), 'p': o.get('p')}
    for key in ('c', 'f'):
        out[key] = o.get(key)
    nut = {k: o[k] for k in NUTS if o.get(k) is not None}
    if nut:
        out['nut'] = nut
    return out


def difference(new, old):
    out = {'kj': round(new['kj'] - old['kj']), 'p': r1((new['p'] or 0) - (old['p'] or 0))}
    for key in ('c', 'f'):
        if new.get(key) is not None and old.get(key) is not None:
            out[key] = r1(new[key] - old[key])
    nut = {k: r1(new['nut'][k] - old['nut'][k]) for k in NUTS
           if (new.get('nut') or {}).get(k) is not None and (old.get('nut') or {}).get(k) is not None}
    if nut:
        out['nut'] = nut
    return out


def combined_diet(parts):
    """Dietary info for a meal from its parts, or None when a part has none at all."""
    diets = [p.get('diet') for p in parts]
    if not diets or not all(diets):
        return None
    out = {}
    if all(d.get('meat') is not None for d in diets):
        out['meat'] = sorted({m for d in diets for m in d['meat']})
    al = sorted({a for d in diets for a in d.get('al') or []}) if all(d.get('al') is not None for d in diets) else None
    if al is not None:
        out['al'] = al
    may = sorted({a for d in diets for a in d.get('may') or []} - set(al or []))
    if may:
        out['may'] = may
    unk = sorted({a for d in diets for a in d.get('unk') or []} - set(al or []) - set(may))
    if al is None:
        # A part that publishes no allergens leaves the whole meal's allergens unknown.
        unk = []
    if unk:
        out['unk'] = unk
    labels = [d.get('vg') for d in diets]
    if all(v == 'vegan' for v in labels):
        out['vg'] = 'vegan'
    elif all(v in ('vegan', 'vegetarian') for v in labels):
        out['vg'] = 'vegetarian'
    src = diets[0].get('src')
    if src and out:
        out['src'] = src
    return out or None


NAMES = set()   # chain + name of every row, so short() can tell "Chicken BLT Burger" (roast) from "Chicken BLT Burger (fillet)"


def short(food):
    """A part's name, with the kind its serve gives ("· roast") when a sibling row is the same name with a bracket."""
    name = food['name']
    tag = re.search(r'·\s*([a-z]+)\s*$', food.get('serve') or '')
    if '(' not in name and tag and any(n.startswith(f"{food['chain']}|{name} (") for n in NAMES):
        return f'{name} ({tag.group(1)})'
    return name


# What the app calls a slot, from its name when that's a plain word, otherwise from what the included part is.
SLOT_WORDS = {'drink': 'Drink', 'drinks': 'Drink', 'softdrink': 'Drink', 'bottle': 'Drink', 'coffee': 'Coffee', 'shake': 'Shake',
              'side': 'Side', 'sides': 'Side', 'chips': 'Chips', 'mash': 'Mash', 'gravy': 'Gravy', 'soup': 'Soup',
              'chicken': 'Chicken', 'burger': 'Burger', 'wrap': 'Wrap', 'taco': 'Taco', 'sandwich': 'Sandwich', 'slider': 'Slider',
              'roll': 'Roll', 'bowl': 'Bowl', 'nuggets': 'Nuggets', 'wings': 'Wings', 'tender': 'Tender', 'tenders': 'Tenders',
              'piece': 'Piece', 'sauce': 'Sauce', 'dip': 'Dip', 'cookie': 'Cookie', 'dessert': 'Dessert', 'biscuit': 'Biscuit',
              'croissanwich': 'Croissanwich', 'mcmuffin': 'McMuffin', 'entree': 'Entrée', 'entre': 'Entrée', 'main': 'Main'}
CAT_WORDS = {'drink': 'Drink', 'side': 'Side', 'sweet': 'Dessert', 'extra': 'Extra', 'main': 'Main', 'breakfast': 'Main'}


def slot_titles(slots):
    """ "Drink", "Side 1", "Side 2": numbered when a meal has two slots with the same title."""
    titles = []
    for slot, _, default, choices in slots:
        word = SLOT_WORDS.get(slot.split('-')[0])
        if word is None:
            cat = next((c.get('cat') for c in [default] + choices if c.get('cat')), None)
            word = CAT_WORDS.get(cat, 'Choice')
        titles.append(word)
    counts = {t: titles.count(t) for t in titles}
    seen = {}
    out = []
    for t in titles:
        if counts[t] > 1:
            seen[t] = seen.get(t, 0) + 1
            out.append(f'{t} {seen[t]}')
        else:
            out.append(t)
    return out


def add_meals(foods, defs, log=print):
    """Returns (foods with meals added, ids of chains that got any, the meals added)."""
    by_id = {f['id']: f for f in foods}
    NAMES.clear()
    NAMES.update(f"{f['chain']}|{f['name']}" for f in foods)
    lists = defs.get('lists', {})
    added, chains = [], set()

    def item(ref, where):
        if isinstance(ref, dict):
            # A part with no menu row of its own, worked out from the meal's published total (see "official").
            part = {'id': 'derived:' + slug(ref['name']), 'name': ref['name'], 'derived': True, 'kj': 0, 'p': 0}
            if ref.get('like') in by_id and by_id[ref['like']].get('diet'):
                part['diet'] = by_id[ref['like']]['diet']   # the same drink in another size, for its allergens
            return part
        ref, _, n = ref.partition('*')
        f = by_id.get(ref)
        if f is None:
            raise SystemExit(f'meals.json: {where}: no menu item {ref}')
        return times(f, int(n)) if n else f

    def resolve(choices, where):
        if isinstance(choices, str):
            if not choices.startswith('@') or choices[1:] not in lists:
                raise SystemExit(f'meals.json: {where}: unknown list {choices}')
            choices = lists[choices[1:]]
        return [item(c, where) for c in choices]

    for chain, meals in defs.items():
        if chain == 'lists':
            continue
        for meal in meals:
            where = f"{chain} {meal['name']}"
            fixed = [item(p, where) for p in meal.get('parts', [])]
            slots = []
            for s in meal.get('slots', []):
                # The swap group is the id meal-<slot>; Modifier.group treats ids naming these as their own groups.
                if not re.fullmatch(r'[a-z]+(-\d)?', s['slot']) or any(w in s['slot'] for w in GROUP_WORDS):
                    raise SystemExit(f"meals.json: {where}: slot name {s['slot']!r} can't be a swap group")
                default = item(s['default'], where)
                choices = resolve(s.get('choices', [s['default']]), where)
                if default['id'] not in {c['id'] for c in choices}:
                    choices = [default] + choices
                slots.append((s['slot'], s.get('label'), default, choices))
            mains = [item(m, where) for m in meal['mains']] if meal.get('mains') else [None]
            for main in mains:
                name = meal['name'].replace('{main}', main['name']) if main else meal['name']
                fid = f"{chain}:{slug(name)}"
                if fid in by_id:
                    log(f'  {chain}: {name} is already on the menu, left alone')
                    continue
                parts = ([main] if main else []) + fixed + [d for _, _, d, _ in slots]
                known = [p for p in parts if not p.get('derived')]
                figures = total(known)
                if meal.get('official'):
                    official = published(meal['official'])
                    derived = [p for p in parts if p.get('derived')]
                    if derived:
                        # One part has no menu row: it's whatever the published meal has beyond the other parts.
                        if len(derived) > 1 or official['p'] is None or official['c'] is None or official['f'] is None:
                            raise SystemExit(f'meals.json: {where}: a derived part needs one per meal and full published figures')
                        part = derived[0]
                        part.update(difference(official, figures))
                        part.setdefault('nut', {})
                        if part['kj'] < -40 or min(part['p'], part.get('c', 0), part.get('f', 0)) < -1.5:
                            log(f"  {chain}: {name} left out: its parts come to more than the published meal ({part['kj']} kJ for {part['name']})")
                            continue
                        for key in ('kj', 'p', 'c', 'f'):
                            part[key] = max(0, part[key])
                        part['nut'] = {k: max(0, v) for k, v in part['nut'].items()}
                        log(f"  {chain}: {name}: {part['name']} worked out as {part['kj']} kJ, {part['p']}/{part.get('c')}/{part.get('f')} g")
                    elif abs(figures['kj'] - official['kj']) > max(60, 0.05 * official['kj']):
                        log(f"  {chain}: {name}: parts add up to {figures['kj']} kJ, published {official['kj']} kJ; using the published figures")
                    # The published figures stand for the meal; where they leave something out, the parts fill it in.
                    figures = {**figures, **{k: v for k, v in official.items() if v is not None and k != 'nut'},
                               'nut': {**(figures.get('nut') or {}), **(official.get('nut') or {})}}
                    if not figures['nut']:
                        del figures['nut']
                weights = [grams(p.get('serve')) for p in parts if not p.get('derived')]
                serve = ' + '.join(short(p) for p in parts)
                if meal.get('official', {}).get('g'):
                    serve += f" · {round(meal['official']['g'])} g"
                elif all(w is not None for w in weights) and len(weights) == len(parts):
                    serve += f' · {round(sum(weights))} g'
                if meal.get('note'):
                    serve += f" · {meal['note']}"
                mods = []
                if main:
                    mods += [dict(m) for m in main.get('modifiers') or [] if not m.get('key', '').startswith('s:meal-')]
                titles = slot_titles(slots)
                for (slot, label, default, choices), title in zip(slots, titles):
                    # "Swap to Sprite (regular)", unless another slot offers the same thing (a box's two sides): then say which part goes.
                    offered = {c['id'] for c in choices}
                    shared = any(offered & {c['id'] for c in other} for s2, _, _, other in slots if s2 != slot)
                    first = True
                    for c in choices:
                        if c['id'] == default['id']:
                            continue
                        d = difference(c, default)
                        swap = f"Swap {label or short(default)} for {short(c)}" if shared else f"Swap to {short(c)}"
                        mod = {'key': f"s:meal-{slot}-{slug(c['name'])}", 'id': f'meal-{slot}', 'kind': 's', 'name': swap, **d}
                        # The app shows each slot as one choice ("Drink: Pepsi Max (regular)"). Only the slot's first swap says
                        # what the slot is and what comes in the meal, and "to" is only needed when the name isn't "Swap to …".
                        if first:
                            mod['slot'], mod['from'] = title, short(default)
                            first = False
                        if shared:
                            mod['to'] = short(c)
                        mods.append(mod)
                food = {'id': fid, 'chain': chain, 'name': name,
                        'cat': meal.get('cat') or (main['cat'] if main and main['cat'] in ('main', 'breakfast') else 'main'),
                        'kj': figures['kj'], 'cal': round(figures['kj'] / 4.184), 'p': figures['p'],
                        'c': figures['c'], 'f': figures['f'], 'serve': serve}
                if figures.get('nut'):
                    food['nut'] = figures['nut']
                food['modifiers'] = mods
                diet = combined_diet(parts)
                if diet:
                    food['diet'] = diet
                for k in ('c', 'f'):
                    if food[k] is None:
                        del food[k]
                foods.append(food)
                by_id[fid] = food
                added.append(food)
                chains.add(chain)
    return foods, chains, added


def noted(src):
    src = (src or '').rstrip()
    if NOTE in src:
        return src
    return f"{src}{'' if not src or src[-1] in '.)!' else '.'} {NOTE}".strip()


def load(region):
    return json.loads(DEFS.read_text()).get(region, {})


PARTS = HERE / 'meal-parts.json'


def add_parts(foods, region):
    """Overseas menus: parts a meal needs that the menu's source leaves out (the small drink, the kids side), from
    meal-parts.json {"US": [{"chain", "name", "cat", "cal" or "kj", "p", "c", "f", "serve", "nut", "like"?, "why"}]}.
    Each carries the restaurant's (or the product maker's) published figures; "like" copies another row's dietary info."""
    rows = json.loads(PARTS.read_text()).get(region, []) if PARTS.exists() else []
    by_id = {f['id']: f for f in foods}
    out = list(foods)
    for r in rows:
        fid = f"{r['chain']}:{slug(r['name'])}"
        if fid in by_id:
            raise SystemExit(f'meal-parts.json: {fid} is already on the {region} menu')
        kj = r.get('kj') if r.get('kj') is not None else round(r['cal'] * 4.184)
        food = {'id': fid, 'chain': r['chain'], 'name': r['name'], 'cat': r['cat'], 'kj': round(kj)}
        food['cal'] = r['cal'] if r.get('cal') is not None else round(kj / 4.184)
        food.update({k: r.get(k) for k in ('p', 'c', 'f')})
        food['serve'] = r.get('serve') or '1 serving'
        nut = {k: v for k, v in (r.get('nut') or {}).items() if v is not None}
        if nut:
            food['nut'] = nut
        like = by_id.get(r.get('like') or '')
        if like and like.get('diet'):
            food['diet'] = dict(like['diet'])
        food['modifiers'] = []
        out.append(food)
        by_id[fid] = food
    return out


if __name__ == '__main__':
    region = next((a.split('=', 1)[1] for a in sys.argv if a.startswith('--region=')), 'AU')
    if '--report' in sys.argv:
        path = HERE.parent / 'MacroMenu' / ('MenuData.json' if region == 'AU' else f'MenuData-{region}.json')
        data = json.loads(path.read_text())
        foods = [f for f in data['foods'] if not any(m.get('key', '').startswith('s:meal-') for m in f.get('modifiers') or [])]
        _, _, added = add_meals(foods, load(region))
        for m in added:
            swaps = sum(1 for x in m['modifiers'] if x['key'].startswith('s:meal-'))
            print(f"  {m['chain']:10} {m['name']:55} {m['kj']:>6} kJ  {m['p']}/{m.get('c')}/{m.get('f')}  {swaps} swaps")
        print(f'{len(added)} meals')
    else:
        data = json.load(sys.stdin)
        data['foods'], chains, added = add_meals(data['foods'], load(region), log=lambda s: print(s, file=sys.stderr))
        for c in data['chains']:
            if c['id'] in chains:
                c['src'] = noted(c.get('src'))
        print(f'Added {len(added)} meals.', file=sys.stderr)
        json.dump(data, sys.stdout, ensure_ascii=False)
