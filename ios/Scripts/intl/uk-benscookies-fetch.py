#!/usr/bin/env python3
"""Ben's Cookies (UK): every cookie in the nutrition table on benscookies.com/nutritional-information/, with the
allergens from benscookies.com/allergens/.

The nutrition page is one HTML table, one row per cookie, figures for the whole 85 g cookie: kcal, kJ, protein, fat,
saturates, total and available carbohydrate, sugar, fibre (AOAC), sodium and salt. Carbs here are Ben's "available
carbohydrate" (UK labelling, fibre not included); the US-style total carbohydrate column is not used.

Allergens: the allergens page gives each cookie an "Allergens:" (contains) and a "May Contain:" list, drawn from the 14 UK
allergens (Ben's names sulphites and the cereal, so the list is the full legal declaration), so covers is all twelve app
keys. Ben's adds that no cookie suits egg, milk, nut, peanut, soya or sulphite allergy sufferers, and the vegan cookies are
made where milk and egg are present, so milk and egg are added to may-contain for the vegan rows. A cookie missing from the
allergens page falls back to the table's own allergen column, with that blanket list as its may-contain.

Left out: any row without all of kcal, protein, available carbohydrate and fat (named in src), and any row of 60 kcal or
more whose kcal is over a third away from 4p+4c+9f.

Run: python3 ios/Scripts/intl/uk-benscookies-fetch.py   (writes uk-benscookies-source.json beside this file)
"""
import datetime
import html
import json
import re
import time
import urllib.request
from pathlib import Path

URL = "https://www.benscookies.com/nutritional-information/"
ALLERGENS_URL = "https://www.benscookies.com/allergens/"
OUT = Path(__file__).with_name("uk-benscookies-source.json")
UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36"
BLANKET = ["egg", "milk", "treenut", "peanut", "soy", "sulphites"]   # "not suitable for ... allergy sufferers", every cookie
ORDER = ["gluten", "wheat", "milk", "egg", "soy", "sesame", "peanut", "treenut", "fish", "shellfish", "lupin", "sulphites"]
WORDS = [  # (pattern, keys), checked against each comma-separated allergen phrase
    (r"wheat", ["gluten", "wheat"]), (r"gluten|oat|barley|rye", ["gluten"]), (r"\begg", ["egg"]), (r"milk", ["milk"]),
    (r"soya|\bsoy\b", ["soy"]), (r"peanut", ["peanut"]), (r"\bnut|walnut|hazelnut|macadamia|pistachio|almond|pecan", ["treenut"]),
    (r"sulphite|sulphur", ["sulphites"]), (r"sesame", ["sesame"]), (r"lupin", ["lupin"]), (r"\bfish", ["fish"]),
    (r"crustacean|mollusc", ["shellfish"]),
]


def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "text/html,*/*;q=0.8", "Accept-Language": "en-GB,en;q=0.9"})
    for attempt in range(3):
        try:
            with urllib.request.urlopen(req, timeout=60) as r:
                return r.read().decode("utf-8", "replace")
        except Exception:
            if attempt == 2:
                raise
            time.sleep(5)


def cell(c):
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", "", c))).strip()


def keys(text):
    out = set()
    for part in re.split(r",|\band\b", text):
        part = part.strip().lower()
        for pat, ks in WORDS:
            if re.search(pat, part):
                out.update(ks)
    # "Nuts" alone must not also read as peanut, and "Peanuts" must not read as a tree nut
    return out


def nut_keys(text):
    out = keys(text)
    low = text.lower()
    if "nut" in low and not re.search(r"(?<!pea)nut", low):
        out.discard("treenut")
    return out


def norm(name):
    n = name.lower().replace("caramelised", "caramelized").replace("&", "and")
    n = re.sub(r"[^a-z ]", "", n)
    return " ".join(w[:-1] if w.endswith("s") else w for w in n.split())


def num(t):
    t = t.strip().lstrip("<").rstrip("g").strip()
    if not t:
        return None
    v = float(t)
    return int(v) if v.is_integer() else round(v, 2)


def allergen_page():
    """Each cookie on the allergens page: a name link, then an "Allergens:" and a "May Contain:" paragraph."""
    page = get(ALLERGENS_URL)
    out = {}
    pat = (r'class="h6[^"]*">([^<]+)</a>\s*<p[^>]*><span[^>]*>Allergens:</span>(.*?)</p>'
           r'\s*<p[^>]*><span[^>]*>May Contain:</span>(.*?)</p>')
    for m in re.finditer(pat, page, re.S):
        name, yes, may = cell(m.group(1)), cell(m.group(2)), re.sub(r"(?i)may contain|other", "", cell(m.group(3)))
        out[norm(name)] = (nut_keys(yes), nut_keys(may))
    return out


def main():
    page = get(URL)
    table = re.search(r"<table.*?</table>", page, re.S).group(0)
    trs = [[cell(c) for c in re.findall(r"<t[hd][^>]*>(.*?)</t[hd]>", tr, re.S)] for tr in re.findall(r"<tr.*?</tr>", table, re.S)]
    head = [h.lower() for h in trs[0]]

    def col(*want):
        return next(i for i, h in enumerate(head) if all(w in h for w in want))

    ix = {"name": col("cookie"), "size": col("size"), "all": col("allergens"), "kcal": col("kcal"), "kj": col("kj"),
          "p": col("protein"), "f": col("fat (total)"), "sat": col("saturates"), "c": col("avail"),
          "sugar": col("sugar"), "fibre": col("fiber"), "sodium": col("sodium"), "salt": col("salt")}
    allergens = allergen_page()
    items, dropped, unmatched = [], [], []
    for r in trs[1:]:
        g = lambda k: r[ix[k]] if ix[k] < len(r) else ""
        name = g("name").strip()
        kcal, prot, carb, fat = num(g("kcal")), num(g("p")), num(g("c")), num(g("f"))
        if None in (kcal, prot, carb, fat):
            dropped.append(f"{name} (no carbohydrate figure)" if carb is None else f"{name} (figures missing)")
            continue
        est = 4 * prot + 4 * carb + 9 * fat
        if kcal >= 60 and abs(est - kcal) / kcal > 1 / 3:
            dropped.append(f"{name} ({kcal} kcal, macros add up to {round(est)})")
            continue
        vegan = name.lower().startswith("vegan")
        hit = allergens.get(norm(name))
        if hit:
            yes, may = hit
            may = set(may)
        else:
            unmatched.append(name)
            yes, may = nut_keys(g("all")), set(BLANKET)
        if vegan:
            may = (may or set()) | {"milk", "egg"}
        if may is not None:
            may -= yes
        size = g("size").replace("g", " g").strip()
        items.append({
            "name": f"{name} Cookie" if not name.lower().endswith("cookie") else name,
            "cat": "sweet", "serve": f"1 cookie ({size})",
            "cal": kcal, "kj": num(g("kj")), "p": prot, "c": carb, "f": fat,
            "sat": num(g("sat")), "sugar": num(g("sugar")), "fibre": num(g("fibre")),
            "sodium": None, "salt": num(g("salt")),
            "contains": [k for k in ORDER if k in yes], "may": None if may is None else [k for k in ORDER if k in may],
            "vg": "vegan" if vegan else None, "meat": None,
        })
    src = ("Ben's Cookies nutritional index (benscookies.com/nutritional-information, undated, read "
           f"{datetime.date.today().isoformat()}), per 85 g cookie; carbs are Ben's available carbohydrate. Allergens and "
           "may-contain from benscookies.com/allergens (the 14 UK allergens); Ben's says no cookie suits egg, milk, nut, "
           "peanut, soya or sulphite allergy sufferers, and the vegan cookies are made where milk and egg are present.")
    if dropped:
        src += f" Left out {len(dropped)}: {'; '.join(dropped)}."
    if unmatched:
        src += (f" Not on the allergens page, so allergens from the nutrition table and Ben's blanket list as may-contain: "
                f"{', '.join(unmatched)}.")
    out = {
        "chain": "uk-benscookies", "name": "Ben's Cookies", "how": "Official nutrition table", "url": URL, "src": src,
        "checked": datetime.date.today().isoformat(), "energy": "cal", "halal": False,
        "appStoreID": 0, "appName": None,
        "covers": ORDER, "items": items,
    }
    OUT.write_text(json.dumps(out, indent=1, ensure_ascii=False) + "\n")
    print(f"{len(items)} items -> {OUT.name}; dropped {dropped}; no allergen-page match: {unmatched}")


if __name__ == "__main__":
    main()
