#!/usr/bin/env python3
"""Muffin Break (New Zealand): every menu item page on muffinbreak.co.nz/our-menu, with the nutrition table and
allergen statement Muffin Break NZ prints on each. Writes nz-muffinbreak-source.json beside this file.

The menu is grouped into product types (/our-menu/product-type/<type>/: breakfast, coffee, cold drinks, croissants,
duffins, hot drinks, lunch, muffins, sweet treats, toasties, traditional); each type page links every item page in that
group. Item pages carry "Nutritional Info": serving size, then per serving / per 100 g energy (kJ with Cal), protein,
fat, saturates, carbohydrate, sugars and sodium; then "Contains:" and usually "This product may also contain traces
of ...". The statements follow the FSANZ mandatory list (gluten, wheat, milk, egg, soy, sesame, peanut, tree nuts, fish,
crustacea, mollusc, lupin, sulphites), so absent keys mean "not declared".

Left out: links WordPress marks as deleted ("__trashed"), pages with no nutrition table, and rows whose energy is more
than a third away from 4p + 4c + 9f. Coffee sizes are their own pages and come through as "(Regular)" / "(Large)" rows.

Run: python3 ios/Scripts/intl/nz-muffinbreak-fetch.py   (about 5 minutes)
"""
import datetime
import html
import json
import re
import sys
import time
import urllib.request
from pathlib import Path

BASE = "https://muffinbreak.co.nz"
MENU = BASE + "/our-menu/"
OUT = Path(__file__).with_name("nz-muffinbreak-source.json")
UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36"
TYPES = ["breakfast", "croissant-2", "toasties-2", "lunch", "muffins", "duffin-2", "traditional-2", "sweet-treats",
         "coffee", "hot-drinks", "cold-drink"]
CAT = {"breakfast": "breakfast", "croissant-2": "breakfast", "toasties-2": "main", "lunch": "main", "muffins": "sweet",
       "duffin-2": "sweet", "traditional-2": "sweet", "sweet-treats": "sweet", "coffee": "drink", "hot-drinks": "drink",
       "cold-drink": "drink"}
ORDER = ["gluten", "wheat", "milk", "egg", "soy", "sesame", "peanut", "treenut", "fish", "shellfish", "lupin", "sulphites"]
WORDS = [
    (r"gluten|\boats?\b|barley|\brye\b|spelt", ["gluten"]), (r"wheat|spelt", ["gluten", "wheat"]), (r"milk|dairy", ["milk"]),
    (r"\beggs?\b", ["egg"]), (r"\bsoy|soya", ["soy"]), (r"sesame", ["sesame"]), (r"peanut", ["peanut"]),
    (r"tree ?nut|hazelnut|almond|cashew|pistachio|walnut|pecan|macadamia|brazil|pine ?nut", ["treenut"]),
    (r"\bfish\b", ["fish"]), (r"crustacea|shellfish|prawn|shrimp|mollus", ["shellfish"]), (r"lupin", ["lupin"]),
    (r"sulphite|sulfite|sulphur", ["sulphites"]),
]


def get(url):
    time.sleep(0.5)
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept-Language": "en-NZ,en;q=0.9"})
    for attempt in range(3):
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                return r.read().decode("utf-8", "replace")
        except Exception:
            if attempt == 2:
                raise
            time.sleep(3)


def text(s):
    s = re.sub(r"<(script|style)\b.*?</\1>", " ", s, flags=re.S)
    s = re.sub(r"<[^>]+>", " ", s)
    return re.sub(r"\s+", " ", html.unescape(s)).strip()


def num(s):
    v = float(s)
    return int(v) if v.is_integer() else v


def allergens(s):
    found = set()
    for pat, keys in WORDS:
        if re.search(pat, s or "", re.I):
            found.update(keys)
    return [k for k in ORDER if k in found]


def clean(name):
    name = re.sub(r"[®™]", "", name).replace("’", "'").replace("‘", "'")
    name = re.sub(r"\s+", " ", name).strip()
    m = re.match(r"^(.*?)\s*[-\u2013\u2014]?\s*\(?\s*(Regular|Large|Small|Medium|Reg|Med)\s*\)?$", name, re.I)
    if m and m.group(1):
        size = {"reg": "regular", "med": "medium"}.get(m.group(2).lower(), m.group(2).lower())
        name = f"{m.group(1).strip()} ({size})"
    name = re.sub(r"\s+GF$", " (gluten free)", name)
    name = re.sub(r"\s+\(?GF\)?(?=\s|$)", " (gluten free)", name)
    return name


def parse(page):
    h1 = re.search(r'<h1 class="page-hero__title[^"]*">(.*?)</h1>', page, re.S)
    main = page[page.find('<main class="col-md-9">'):]
    main = main[:main.find("</main>")]
    t = text(main)
    i = t.find("Nutritional Info")
    if not h1 or i < 0:
        return None
    t = t[i:]
    size = re.search(r"Serving Size:\s*([\d.]+)\s*(g|ml|mL)", t, re.I)
    e = re.search(r"Energy\s+([\d.,]+)\s*kj\s*\(?\s*([\d.,]+)\s*k?cal", t, re.I)
    p = re.search(r"Protein\s+([\d.]+)\s*g", t, re.I)
    f = re.search(r"Fat,?\s*Total\s+([\d.]+)\s*g", t, re.I)
    sat = re.search(r"Saturated\s+([\d.]+)\s*g", t, re.I)
    c = re.search(r"Carbohydrates?\s+([\d.]+)\s*g", t, re.I)
    sug = re.search(r"Sugars?\s+([\d.]+)\s*g", t, re.I)
    fib = re.search(r"(?:Dietary )?Fibre\s+([\d.]+)\s*g", t, re.I)
    na = re.search(r"Sodium\s+([\d.]+)\s*mg", t, re.I)
    if not (e and p and f and c):
        return None
    con = re.search(r"Contains:\s*(.*?)(?:This product may|May contain|$)", t, re.I)
    may = re.search(r"may (?:also )?contain(?: traces of)?\s*:?\s*(.*)$", t, re.I)
    serve = f"1 serving ({num(size.group(1))} {size.group(2).lower()})" if size else "1 serving"
    return {
        "name": clean(text(h1.group(1))), "serve": serve,
        "cal": num(e.group(2).replace(",", "")), "kj": num(e.group(1).replace(",", "")),
        "p": num(p.group(1)), "c": num(c.group(1)), "f": num(f.group(1)),
        "sat": num(sat.group(1)) if sat else None, "sugar": num(sug.group(1)) if sug else None,
        "fibre": num(fib.group(1)) if fib else None,
        "sodium": num(na.group(1)) if na else None, "salt": None,
        "contains": allergens(con.group(1)) if con else None,
        "may": None,
    } | ({"may": [k for k in (allergens(may.group(1)) if may else []) if k not in allergens(con.group(1))]} if con else {})


def meat_of(name, ingredients):
    n = name.lower()
    out = []
    for word, kind in (("chicken", "chicken"), ("bacon", "pork"), ("ham", "pork"), ("salami", "pork"), ("beef", "beef"),
                       ("tuna", "fish"), ("salmon", "fish"), ("turkey", "turkey"), ("lamb", "lamb")):
        if re.search(rf"\b{word}\b", n) and kind not in out:
            out.append(kind)
    return out or None


def main():
    slugs = {}
    for ty in TYPES:
        page = get(f"{MENU}product-type/{ty}/")
        for s in re.findall(r'href="(?:https://muffinbreak\.co\.nz)?/our-menu/([a-z0-9\-_]+)/"', page):
            if s not in ("product-type", "page") and "__trashed" not in s:
                slugs.setdefault(s, ty)
    print(f"{len(slugs)} item pages", file=sys.stderr)
    items, dropped, seen = [], [], set()
    for slug, ty in slugs.items():
        try:
            it = parse(get(f"{MENU}{slug}/"))
        except Exception as ex:
            dropped.append(f"{slug} (fetch failed: {ex})")
            continue
        if not it:
            dropped.append(f"{slug} (no nutrition table)")
            continue
        est = 4 * it["p"] + 4 * it["c"] + 9 * it["f"]
        if it["cal"] >= 60 and abs(est - it["cal"]) / it["cal"] > 1 / 3:
            dropped.append(f"{it['name']} ({it['cal']} Cal, macros add up to {round(est)})")
            continue
        vg = "vegan" if re.search(r"\bvegan\b", slug + " " + it["name"], re.I) else (
            "vegetarian" if re.search(r"\(V\)", it["name"]) else None)
        it["name"] = re.sub(r"\s*\(V\)", "", it["name"])
        if ty == "muffins" and not re.search(r"muffin|duffin|scone", it["name"], re.I):
            base, gf, _ = it["name"].partition(" (gluten free)")
            it["name"] = f"{base} Muffin" + (" (gluten free)" if gf else "")
        it["name"] = re.sub(r"Savory Muffin", "Savoury Muffin", it["name"])
        if it["name"].lower() in seen:
            continue
        seen.add(it["name"].lower())
        cat = CAT[ty]
        if ty == "muffins" and re.search(r"savou?ry|feta|cheese.*chive|satay|spinach|chickpea|bacon|\bham\b", it["name"], re.I) \
                and not re.search(r"cream cheese muffin", it["name"], re.I):
            cat = "side"
        if ty == "traditional-2" and re.search(r"scone", it["name"], re.I) and re.search(r"cheese|chive", it["name"], re.I):
            cat = "side"
        item = {"name": it["name"], "cat": cat, "serve": it["serve"], "cal": it["cal"], "kj": it["kj"],
                "p": it["p"], "c": it["c"], "f": it["f"], "sat": it["sat"], "sugar": it["sugar"], "fibre": it["fibre"],
                "sodium": it["sodium"], "salt": None, "contains": it["contains"], "may": it["may"],
                "vg": vg,
                "meat": meat_of(it["name"], "")}
        items.append(item)
        print("  ok", item["name"], item["kj"], file=sys.stderr)
    bad = [d for d in dropped if "macros add up" in d]
    none = [d for d in dropped if "no nutrition" in d]
    fail = [d for d in dropped if "fetch failed" in d]
    src = (f"Muffin Break NZ menu item pages on muffinbreak.co.nz/our-menu (read {datetime.date.today():%d %b %Y}; "
           f"pages are undated), per serving as sold; kJ and Cal both printed. Left out: deleted (\"__trashed\") links, "
           f"{len(none)} pages with no nutrition table"
           + (f", {len(bad)} of 60 Cal or more whose energy is over a third away from their macros ({'; '.join(bad)})" if bad else "")
           + (f", {len(fail)} pages that failed to load" if fail else "")
           + ". Allergens from each page's Contains / may contain traces statement (FSANZ list).")
    out = {
        "chain": "nz-muffinbreak", "name": "Muffin Break", "how": "Official menu item pages",
        "url": MENU, "src": src, "checked": datetime.date.today().isoformat(), "energy": "kj", "halal": False,
        "appStoreID": 0, "appName": None,  # no NZ Muffin Break app on the NZ App Store (checked 2026-12-14)
        "covers": ORDER,
        "items": items,
    }
    OUT.write_text(json.dumps(out, indent=1, ensure_ascii=False) + "\n")
    print(f"{len(items)} items -> {OUT.name}; dropped {len(dropped)}: {dropped}", file=sys.stderr)


if __name__ == "__main__":
    main()
