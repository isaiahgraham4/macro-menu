#!/usr/bin/env python3
"""Auntie Anne's (UK): every item on auntieannes.co.uk/menu, with the nutrition and allergens on its own page.

Auntie Anne's UK is run by Freshly Baked Limited. The menu archive (/menu/, /menu/page/N/) lists each item as a post tagged
with its menu group (menu_group-pretzels, -pizza, -drinks, ...). Each item page carries a `variantData` array in an inline
script: one entry per variant (Original, and for the meat items Halal Beef / Halal Chicken), each with an allergen icon
list and a nutrition list (kcal, fat, saturates, salt, total carbohydrate, fibre, sugars, protein) per item as served.
Halal variants become their own rows, e.g. "Cheese Pretzel Dog (halal beef)", tagged meat beef/chicken.

Allergens: each variant shows an icon for every one of the 14 UK allergens it contains (the icon set names the 14; no
may-contain list is given, so may is null). The cereal icon is "Gluten" with no wheat icon, so covers leaves wheat out.

Left out: the feed and the DIY pretzel kit (a take-home kit), any variant without kcal, protein, carbohydrate and fat,
any row of 20 kcal or more whose kcal is over a third away from 4p+4c+9f, and rows more than 3x above or below the
median of their menu group at the same size (a few pages carry obvious typos, e.g. a milkshake at 31,043 kcal whose
macros match it); all named in src. Size variants (scoops, regular/large) whose allergen list is blank take the first
variant's list. Some figures are kept as published even where two items share identical tables (Mocha and Hot
Chocolate; Egg & Cheese and Sausage, Egg & Cheese Bun).

Run: python3 ios/Scripts/intl/uk-auntieannes-fetch.py   (writes uk-auntieannes-source.json beside this file)
"""
import datetime
import html
import json
import re
import time
import urllib.request
from pathlib import Path
import safe_fetch  # https on HOSTS only, redirects too (beside this file)

BASE = "https://www.auntieannes.co.uk"
# Links on these pages are only followed to these https hosts (a leading dot: any subdomain), redirects included.
HOSTS = {"www.auntieannes.co.uk", "auntieannes.co.uk"}
URL = BASE + "/menu/"
OUT = Path(__file__).with_name("uk-auntieannes-source.json")
UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36"
ORDER = ["gluten", "wheat", "milk", "egg", "soy", "sesame", "peanut", "treenut", "fish", "shellfish", "lupin", "sulphites"]
COVERS = [k for k in ORDER if k != "wheat"]
ICONS = {  # icon label -> app keys ([] for celery / mustard, which the app doesn't track)
    "gluten": ["gluten"], "cereals containing gluten": ["gluten"], "wheat": ["gluten", "wheat"], "milk": ["milk"],
    "egg": ["egg"], "eggs": ["egg"], "soya": ["soy"], "soy": ["soy"], "sesame": ["sesame"], "sesame seeds": ["sesame"],
    "peanut": ["peanut"], "peanuts": ["peanut"], "nuts": ["treenut"], "tree nuts": ["treenut"], "fish": ["fish"],
    "crustaceans": ["shellfish"], "crustacean": ["shellfish"], "molluscs": ["shellfish"], "mollusc": ["shellfish"],
    "lupin": ["lupin"], "sulphites": ["sulphites"], "sulphur dioxide": ["sulphites"], "sulphur dioxide & sulphites": ["sulphites"],
    "celery": [], "mustard": [],
}
GROUPS = {"pizza": "main", "pretzel-dogs": "main", "breakfast": "breakfast", "dips": "extra", "cold-drinks": "drink",
          "hot-drinks": "drink", "milkshakes": "drink", "gelato": "sweet"}   # "pretzels" goes by name below
HALAL = {"Halal Beef": ("halal beef", ["beef"]), "Halal Chicken": ("halal chicken", ["chicken"])}


def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "text/html,*/*;q=0.8", "Accept-Language": "en-GB,en;q=0.9"})
    for attempt in range(3):
        try:
            with safe_fetch.urlopen(req, HOSTS, timeout=60) as r:
                return r.read().decode("utf-8", "replace")
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return None
            if attempt == 2:
                raise
        except Exception:
            if attempt == 2:
                raise
        time.sleep(5)


def menu():
    """(url, name, groups) for every post in the menu archive."""
    out, n = {}, 1
    while True:
        page = get(URL if n == 1 else f"{URL}page/{n}/")
        if not page:
            break
        posts = re.findall(r'<article[^>]*class="([^"]*type-menu[^"]*)".*?<h4 class="entry-title">\s*<a href="([^"]+)">\s*(.*?)\s*</a>', page, re.S)
        if not posts:
            break
        for cls, url, name in posts:
            out.setdefault(url, (html.unescape(name).strip(), re.findall(r"menu_group-([a-z0-9\-]+)", cls)))
        if f"/menu/page/{n + 1}/" not in page:
            break
        n += 1
        time.sleep(0.5)
    return out


def num(t):
    m = re.match(r"\s*<?\s*(\d+(?:\.\d+)?)", t or "")
    if not m:
        return None
    v = float(m.group(1))
    return int(v) if v.is_integer() else v


def cat_for(groups, name):
    for g in groups:
        if g in GROUPS:
            return GROUPS[g]
    low = name.lower()
    if "pretzels" in groups:
        if re.search(r"cinnamon|sugar|vanilla|choco|nutella|caramel|sweet", low):
            return "sweet"
        return "side" if re.search(r"nuggets|stix|wedges", low) else "main"
    if re.search(r"dip|sauce|ketchup|mustard", low):
        return "extra"
    if re.search(r"milkshake|coke|cola|tea|coffee|latte|americano|espresso|cappuc|mocha|flat white|chocolate$|water|lemonade|fanta|sprite|pepper|red bull|fruit shoot|dutch ice", low):
        return "drink"
    if re.search(r"gelato|sorbet|pull apart|cinnamon|vanilla|choco|nutella", low):
        return "sweet"
    if re.search(r"bun", low):
        return "breakfast"
    if re.search(r"nuggets|stix|wedges", low):
        return "side"
    return "main"


def main():
    items, dropped, nofig, icons_seen = [], [], [], set()
    seen = set()
    for url, (title, groups) in sorted(menu().items()):
        if re.search(r"/(feed|diy-pretzel-kit)/?$", url):   # the RSS feed; a take-home kit, not a menu item
            continue
        page = get(url)
        time.sleep(0.5)
        if not page:
            nofig.append(title)
            continue
        m = re.search(r"var variantData = (\[.*?\]);\s*\n", page, re.S)
        if m:
            variants = json.loads(m.group(1))
        else:   # single-variant items carry the two tab panels as plain HTML
            def panel(tab):
                i = page.find(f'id="aamm-tab-{tab}-C"')
                if i < 0:
                    return ""
                ends = [j for j in (page.find('id="aamm-tab-', i + 10), page.find("</article>", i), page.find("<script", i)) if j > 0]
                return page[i:min(ends) if ends else None]
            variants = [{"label": "Original", "allergens": panel("allergens"), "nutrition": panel("nutrition")}]
        first_allergens = variants[0].get("allergens") if variants else ""
        for v in variants:
            if not (v.get("allergens") or "").strip() and v.get("label") not in HALAL:
                v["allergens"] = first_allergens   # size variants (scoops, regular/large) leave the list blank
            nut = dict((lab.strip().lower(), val) for val, lab in re.findall(
                r'aamm-nutrition-value">([^<]*)</div><div class="aamm-nutrition-label">([^<]*)<', v.get("nutrition") or ""))
            yes = set()
            for lab in re.findall(r'aamm-allergen-label">([^<]*)<', v.get("allergens") or ""):
                lab = html.unescape(lab).strip().lower()
                icons_seen.add(lab)
                if lab not in ICONS:
                    raise SystemExit(f"unknown allergen icon {lab!r} on {url}")
                yes.update(ICONS[lab])
            label = v.get("label") or "Original"
            name = re.sub(r"[®™]", "", title).replace("’", "'").strip()
            name = re.sub(r"\s+", " ", name)
            if "gelato" in groups and "gelato" not in name.lower():
                name += " Gelato"
            meat = None
            if label in HALAL:
                name += f" ({HALAL[label][0]})"
                meat = HALAL[label][1]
            elif label != "Original":
                name += f" ({label.lower()})"
            kcal, prot, carb, fat = (num(nut.get(k)) for k in ("calories kcal", "protein", "total carbohydrate", "total fat"))
            if None in (kcal, prot, carb, fat):
                nofig.append(name)
                continue
            est = 4 * prot + 4 * carb + 9 * fat
            if kcal >= 20 and abs(est - kcal) / kcal > 1 / 3:
                dropped.append(f"{name} ({kcal} kcal, macros add up to {round(est)})")
                continue
            if name.lower() in seen:
                continue
            seen.add(name.lower())
            items.append({
                "_group": (tuple(groups), label),
                "name": name, "cat": cat_for(groups, title), "serve": "1 serving",
                "cal": kcal, "kj": None, "p": prot, "c": carb, "f": fat,
                "sat": num(nut.get("saturated fat")), "sugar": num(nut.get("sugars")), "fibre": num(nut.get("dietary fibre")),
                "sodium": None, "salt": num(nut.get("salt")),
                "contains": [k for k in ORDER if k in yes], "may": None,
                "vg": None, "meat": meat,
            })
    # a few pages carry figures that are clearly typos (a milkshake at 31,043 kcal with matching macros, so the macro
    # check can't see it): drop rows more than 3x above or below the median of their menu group at the same size
    outliers, out_names = [], set()
    for key in sorted({it["_group"] for it in items}):   # sorted: a set's order changes from run to run
        group = sorted(it["cal"] for it in items if it["_group"] == key)
        if len(group) < 4 or "dips" in key[0]:   # dips range from 26 to 270 kcal for real
            continue
        med = group[len(group) // 2]
        for it in items:
            if it["_group"] == key and not (med / 3 <= it["cal"] <= med * 3):
                outliers.append(f"{it['name']} ({it['cal']} kcal against a typical {med})")
                out_names.add(it["name"])
    items = [it for it in items if it["name"] not in out_names]
    for it in items:
        del it["_group"]
    src = (f"auntieannes.co.uk menu item pages (Freshly Baked Limited, undated, read {datetime.date.today().isoformat()}), "
           "per item as served; kcal only. Halal beef and halal chicken versions are their own rows. Allergens are the "
           "page's contains icons for the 14 UK allergens (one Gluten icon, no wheat); no may-contain list is given.")
    if nofig:
        src += f" Left out {len(nofig)} with no figures: {', '.join(nofig)}."
    if outliers:
        src += f" Left out {len(outliers)} whose kcal is far off the rest of their menu group (likely typos): {'; '.join(sorted(outliers))}."
    if dropped:
        src += f" Left out {len(dropped)} whose kcal is over a third away from their macros: {'; '.join(dropped)}."
    out = {
        "chain": "uk-auntieannes", "name": "Auntie Anne's", "how": "Official online menu", "url": URL, "src": src,
        "checked": datetime.date.today().isoformat(), "energy": "cal", "halal": False,
        "appStoreID": 1438343075, "appName": "Auntie Anne's Rewards UK",
        "covers": COVERS, "items": items,
    }
    OUT.write_text(json.dumps(out, indent=1, ensure_ascii=False) + "\n")
    print(f"{len(items)} items -> {OUT.name}; dropped {dropped}; no figures {nofig}; icons {sorted(icons_seen)}")


if __name__ == "__main__":
    main()
