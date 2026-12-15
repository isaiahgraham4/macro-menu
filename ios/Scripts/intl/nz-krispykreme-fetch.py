#!/usr/bin/env python3
"""Krispy Kreme (New Zealand): every single item on krispykreme.co.nz/products, with the nutrition panel and allergen
statement Krispy Kreme NZ prints on each product page. Writes nz-krispykreme-source.json beside this file.

The menu page (/products) lists every product as a Magento tile; this keeps single items (doughnuts, bites, bagels,
shakes, drinks) and leaves out packs, dozens, party packs, combos, the doughnut stand and the dog treats. Each product
page holds a "View Nutrition Information" modal: a per-serving / per-100 g panel (kJ with Cal, protein, fat, saturates,
carbs, sugars, sodium), then the ingredients with a "CONTAINS:" and "MAY BE PRESENT:" statement and an "Updated
dd/mm/yyyy" date. The statements follow the FSANZ mandatory list (gluten, wheat, milk, egg, soy, sesame, peanut, tree
nuts, fish, crustacea, mollusc, lupin, sulphites), so absent keys mean "not declared". Products whose page has no
panel (most coffees, teas and bottled drinks) are left out.

robots.txt asks for Crawl-delay: 10 and no query strings: this waits 10 s between requests and fetches plain URLs.

Run: python3 ios/Scripts/intl/nz-krispykreme-fetch.py   (about 12 minutes)
"""
import datetime
import html
import json
import re
import sys
import time
import urllib.request
from pathlib import Path
import safe_fetch  # https on HOSTS only, redirects too (beside this file)

BASE = "https://www.krispykreme.co.nz"
# Links on these pages are only followed to these https hosts (a leading dot: any subdomain), redirects included.
HOSTS = {"www.krispykreme.co.nz", "krispykreme.co.nz"}
LIST = BASE + "/products"
OUT = Path(__file__).with_name("nz-krispykreme-source.json")
UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36"
DELAY = 10
SKIP = re.compile(r"dozen|pack|combo|stand|doggie|pet-treats", re.I)
ORDER = ["gluten", "wheat", "milk", "egg", "soy", "sesame", "peanut", "treenut", "fish", "shellfish", "lupin", "sulphites"]
# Matched against the statement with spaces taken out: the site splits words around bold tags ("s esame").
WORDS = [
    (r"gluten", ["gluten"]), (r"wheat", ["gluten", "wheat"]), (r"milk|dairy", ["milk"]), (r"egg", ["egg"]),
    (r"soy", ["soy"]), (r"sesame", ["sesame"]), (r"peanut", ["peanut"]),
    (r"treenut|hazelnut|almond|cashew|pistachio|walnut|pecan|macadamia|brazil|pinenut|coconut", ["treenut"]),
    (r"fish|salmon|tuna", ["fish"]), (r"crustacea|shellfish|prawn|mollus", ["shellfish"]), (r"lupin", ["lupin"]),
    (r"sulphite|sulfite|sulphur", ["sulphites"]),
]
_last = [0.0]


def get(url):
    wait = DELAY - (time.time() - _last[0])
    if wait > 0:
        time.sleep(wait)
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept-Language": "en-NZ,en;q=0.9",
                                               "Accept": "text/html,application/xhtml+xml,*/*;q=0.8"})
    try:
        with safe_fetch.urlopen(req, HOSTS, timeout=60) as r:
            return r.read().decode("utf-8", "replace")
    finally:
        _last[0] = time.time()


def text(s):
    s = re.sub(r"<(script|style)\b.*?</\1>", " ", s, flags=re.S)
    s = re.sub(r"<[^>]+>", " ", s)
    return re.sub(r"\s+", " ", html.unescape(s)).strip()


def products(page):
    out = []
    for tile in page.split('<li class="item product product-item">')[1:]:
        m = re.search(r'class="product-item-link" href="([^"]+)"\s*>\s*(.*?)\s*</a>', tile, re.S)
        if not m:
            continue
        url, name = m.group(1), text(m.group(2))
        if "?" in url or SKIP.search(url.rsplit("/", 1)[-1]):
            continue
        out.append((url, name))
    seen, uniq = set(), []
    for u, n in out:
        if u not in seen:
            seen.add(u)
            uniq.append((u, n))
    return uniq


def allergens(statement):
    found = set()
    flat = re.sub(r"\s+", "", statement or "").lower()
    for pat, keys in WORDS:
        if re.search(pat, flat):
            found.update(keys)
    return [k for k in ORDER if k in found]


def num(s):
    v = float(s)
    return int(v) if v.is_integer() else v


def clean(name):
    name = re.sub(r"[®™]", "", name).replace("’", "'")
    name = re.sub(r"\s*\((VG|I)\)\s*$", "", name)
    return re.sub(r"\s+", " ", name).strip()


def cat_of(name, url):
    n = name.lower()
    if "bagel" in n:
        return "breakfast" if re.search(r"spreads|cream cheese", n) else "main"
    if re.search(r"shake|latte|coffee|chocolate|mocha|chai|black|white|water|coke|fanta|sprite|powerade|cappuccino", n) \
            and "doughnut" not in n:
        return "drink"
    return "sweet"


V = r"(?:<\s*|Less Than\s*)?([\d.]+)"   # a figure; "< 1 g" / "Less Than 1 g" keep the bound
SIZES = r"Small|Regular|Medium|Large|Extra Large|XLarge"


def panel(seg):
    """One nutrition panel (a segment that starts at "Serving size:"): per-serving figures and its statements."""
    e = re.search(r"Energy\s+([\d,]+)\s*kJ\s*\(\s*([\d,]+)\s*Cal\s*\)", seg, re.I)
    p = re.search(rf"Protein\s+{V}\s*g", seg, re.I)
    f = re.search(rf"Fat,?\s*Total\s*-?\s*Saturated\s+{V}\s*g\s+{V}\s*g", seg, re.I)
    c = re.search(rf"Carbohydrates?\s*-?\s*Sugars\s+{V}\s*g\s+{V}\s*g", seg, re.I)
    na = re.search(rf"Sodium\s+{V}\s*mg", seg, re.I)
    if not (e and p and f and c):
        return None
    size = re.search(r"Serving size\s*:\s*([\d.]+)\s*(g|ml)", seg, re.I)
    pieces = re.search(r"\((\d+)\s*Pieces?\)", seg, re.I)
    con = re.search(r"CONTAINS\s*:?\s*(.*?)(?:\.|MAY BE PRESENT|MAY CONTAIN)", seg)
    may = re.search(r"MAY (?:BE PRESENT|CONTAIN(?: TRACES OF)?)\s*:?\s*(.*?)(?:\.|HALAL|OVO|VEGAN|Updated|Available on|$)", seg)
    contains = allergens(con.group(1)) if con else None
    if contains and "gluten" in contains and "wheat" not in contains and re.search(r"wheat", seg[:con.start()], re.I):
        # "Cereal containing gluten" with wheat flour in bold in the ingredients above
        contains = [k for k in ORDER if k in set(contains) | {"wheat"}]
    return {
        "g": f"{num(size.group(1))} {size.group(2).lower()}" if size else None,
        "pieces": pieces.group(1) if pieces else None,
        "kj": num(e.group(1).replace(",", "")), "cal": num(e.group(2).replace(",", "")),
        "p": num(p.group(1)), "c": num(c.group(1)), "f": num(f.group(1)), "sat": num(f.group(2)),
        "sugar": num(c.group(2)), "sodium": num(na.group(1)) if na else None,
        "contains": contains,
        "may": [k for k in allergens(may.group(1)) if k not in contains] if (con and may) else ([] if con else None),
    }


def parse(page, name, url):
    m = page.find('id="nutritional-information-container"')
    if m < 0:
        return None, "no nutrition panel"
    end = page.find('class="product-info-main"', m)
    t = text(page[m:end if end > m else m + 80000])
    if re.search(r"Drive Thru", t, re.I):
        return None, "separate drive-thru and in-store recipes"
    segs = re.split(r"(?i)(?=Serving size\s*:)", t)
    if len(segs) < 2:
        return None, "panel not read"
    upd = re.search(r"Updated\s*(\d{1,2}/\d{1,2}/\d{4})", t)
    badges = page[page.find('class="detail-attributes"'):page.find('id="popup-link"')] if 'class="detail-attributes"' in page else ""
    vg = "vegan" if re.search(r'class="vegan', badges) or "(VG)" in name else (
        "vegetarian" if re.search(r'class="ovo-lacto', badges) or re.search(r"VEGETARIAN SUITABLE", t) else None)
    base = clean(name)
    out = []
    for i in range(1, len(segs)):
        pn = panel(segs[i])
        if not pn:
            return None, "panel not read"
        lab = re.search(rf"-\s*({SIZES})\s*$", segs[i - 1].strip(), re.I) if len(segs) > 2 else None
        if len(segs) > 2 and not lab:
            return None, "size panels not labelled"
        size = lab.group(1).lower() if lab else None
        serve = (f"{pn['pieces']} pieces" if pn["pieces"] else (size or "1 serving")) + (f" ({pn['g']})" if pn["g"] else "")
        out.append({
            "name": f"{base} ({size})" if size else base, "cat": cat_of(base, url), "serve": serve,
            "cal": pn["cal"], "kj": pn["kj"], "p": pn["p"], "c": pn["c"], "f": pn["f"],
            "sat": pn["sat"], "sugar": pn["sugar"], "fibre": None, "sodium": pn["sodium"], "salt": None,
            "contains": pn["contains"], "may": pn["may"], "vg": vg, "meat": None,
        })
    return (out, upd.group(1) if upd else None), None


def main():
    listing = get(LIST)
    prods = products(listing)
    print(f"{len(prods)} single items on {LIST}", file=sys.stderr)
    items, dropped, dates = [], [], []
    for url, name in prods:
        try:
            got, why = parse(get(url), name, url)
        except Exception as ex:
            got, why = None, f"fetch failed ({ex})"
        if not got:
            dropped.append(f"{clean(name)} ({why})")
            print("  skip", name, why, file=sys.stderr)
            continue
        rows, upd = got
        if upd:
            dates.append(datetime.datetime.strptime(upd, "%d/%m/%Y").date())
        for it in rows:
            est = 4 * it["p"] + 4 * it["c"] + 9 * it["f"]
            if it["cal"] >= 60 and abs(est - it["cal"]) / it["cal"] > 1 / 3:
                dropped.append(f"{it['name']} ({it['cal']} Cal, macros add up to {round(est)})")
                continue
            if it["name"].startswith("Smoked Salmon Bagel"):
                it["meat"] = ["fish"]
            elif "Ham" in it["name"]:
                it["meat"] = ["pork"]
            elif "Chicken" in it["name"]:
                it["meat"] = ["chicken"]
            items.append(it)
            print("  ok", it["name"], it["kj"], file=sys.stderr)
    nopanel = [d for d in dropped if "no nutrition panel" in d]
    other = [d for d in dropped if "no nutrition panel" not in d]
    edition = f"panels updated {min(dates):%d %b %Y} to {max(dates):%d %b %Y}" if dates else "undated"
    src = (f"Krispy Kreme NZ product pages on krispykreme.co.nz/products ({edition}), per serving as sold; "
           f"kJ and Cal both printed. Left out: packs, dozens, party packs, combos, the doughnut stand and dog treats; "
           f"{len(nopanel)} items whose page has no nutrition panel ({', '.join(d.split(' (')[0] for d in nopanel)})"
           + (f"; {'; '.join(other)}" if other else "") +
           ". Allergens from each page's CONTAINS / MAY BE PRESENT (or MAY CONTAIN) statement (FSANZ list).")
    out = {
        "chain": "nz-krispykreme", "name": "Krispy Kreme", "how": "Official product pages",
        "url": LIST, "src": src, "checked": datetime.date.today().isoformat(), "energy": "kj", "halal": False,
        "appStoreID": 0, "appName": None,  # no NZ Krispy Kreme app on the NZ App Store (checked 2026-12-14)
        "covers": ORDER,
        "items": items,
    }
    OUT.write_text(json.dumps(out, indent=1, ensure_ascii=False) + "\n")
    print(f"{len(items)} items -> {OUT.name}; dropped {len(dropped)}", file=sys.stderr)


if __name__ == "__main__":
    main()
