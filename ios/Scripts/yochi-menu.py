#!/usr/bin/env python3
"""Builds Yo-Chi for Leanr from Yo-Chi's own nutritional information and allergen guide.

yochi.com.au/nutritional-and-allergen-information/ links two PDFs: a nutrition sheet (toppings, soft serve yogurts and
Greek style take-home tubs, each per serve and per 100 g) and an allergen guide (Y/N for peanuts, tree nuts, soy, coconut
milk, dairy milk, wheat, eggs and, for toppings, sesame, with gluten friendly and vegan friendly ticks). Both are text PDFs,
so the words are read by where they sit on the page.

- Yo-Chi is self-serve and sold by weight. Its sheet prints the soft serve per 50 g; Leanr uses the per-100 g column, so a
  cup's weight can be typed in. The take-home tubs are per 100 g too, because the sheet doesn't give a tub size.
- Toppings are per Yo-Chi's own serve. They're their own items rather than add-ons on a yogurt: the app scales a
  customised item by its weight, so a topping added to 300 g of yogurt would be counted three times.
- A figure printed as "<1" is worked out from the per-100 g column where that gives a number, otherwise it's 0 for protein,
  carbs and fat and left blank for the rest.
- Rows whose energy is more than a third (and over 25 Cal) away from their macros are left out (Fresh Figs: 338 kJ for
  7 g of carbs).
- Allergens: Y means contains or may contain. Yo-Chi says every item may come into contact with wheat, gluten, eggs, soy,
  sesame, tree nuts, peanuts and milk, so those are "may contain" wherever the row doesn't already say contains. Coconut milk has no key in the app and is dropped. Wheat counts as gluten.
  An item without the gluten friendly tick and without wheat has gluten as not stated, as does sesame for the yogurts and
  tubs (their table has no sesame column). Vegan comes from the vegan friendly tick, except where the same row says dairy
  (Kataifi Pastry, Edible Spoons), and only vegan items are marked meat-free. Fresh fruit isn't in the allergen guide, so
  it stays unknown.

Usage:
    python3 ios/Scripts/yochi-menu.py fetch   # reads both PDFs into ios/Scripts/yochi-source.json
    python3 ios/Scripts/yochi-menu.py build   # writes the rows into menu-source.js and the diet info into more-chains-diet.json
"""
import collections, datetime, html, json, re, subprocess, sys, tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
SOURCE = HERE / "yochi-source.json"
DIET = HERE / "more-chains-diet.json"
MENU_SOURCE = HERE / "menu-source.js"
PAGE = "https://yochi.com.au/nutritional-and-allergen-information/"
UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

COLUMNS = {"PEANUTS": "peanut", "TREE": "treenut", "SOY": "soy", "DAIRY": "milk", "WHEAT": "wheat", "EGGS": "egg",
           "SESAME": "sesame", "COCONUT": None}
# The app's allergen keys the guide has no column for at all: "not stated" on every item, never "doesn't contain".
NO_COLUMN = ["fish", "shellfish", "lupin", "sulphites"]
# Yo-Chi says any item may come into contact with these (the guide's own cross-contact note), so each is "may contain"
# on every item that doesn't already list it.
CROSS_CONTACT = ["wheat", "gluten", "egg", "soy", "sesame", "treenut", "peanut", "milk"]
# Nutrition sheet name -> allergen guide name, where they differ.
ALLERGEN_NAMES = {
    "Beechworth Honey": "HONEY", "Boys, BC & Apple Compote": "BOYSENBERRY + BC COMPOTE", "Buenazzo (Warm)": "BUENAZZO SAUCE",
    "Chocolate Wafer Roll": "CHOC WAFER ROLL", "Crispy Oat Granola": "CRISPY OATS GRANOLA",
    "Dark Choc Covered Pretzels": "CHOC COVERED PRETZELS", "Milk Chocolate Sauce": "CHOCOLATE SAUCE", "Mini M&M's": "MNM'S",
    "Nutella (Warm)": "NUTELLA", "Passionfruit & Lemon Curd": "LEMON & PASSIONFRUIT CURD", "Waffles Bites": "WAFFLES",
    "Edible Waffle Cones": "WAFFLE CONES", "Banana + Cinnamon (VF)": "CINNAMON BANANA", "Cookies & Cream": "COOKIES + CREAM",
    "Strawberry Cream": "STRAWBERRY", "Natural/Original": "ORIGINAL",
}
# Names as the app shows them, where the sheet's need tidying.
NAMES = {"Waffles Bites": "Waffle Bites", "Boys, BC & Apple Compote": "Boysenberry, BC & Apple Compote",
         "Natural/Original": "Natural"}


def get(url, binary=False):
    out = subprocess.run(["curl", "-sfL", "-A", UA, "-m", "60", url], capture_output=True, check=True).stdout
    return out if binary else out.decode("utf-8", "replace")


def vertical(w):
    return len(w[4]) > 2 and w[3] - w[1] > w[2] - w[0]


def read_nutrition(path):
    import pymupdf
    page = pymupdf.open(path)[0]
    rows, keys = collections.defaultdict(list), []
    for w in sorted(page.get_text("words"), key=lambda w: (w[1] + w[3]) / 2):
        # The table sits right of the photo and below its two header rows.
        if not (520 < w[0] < 1660 and 135 < w[1] < 1180):
            continue
        y = (w[1] + w[3]) / 2
        key = next((k for k in keys if abs(k - y) < 4), None)
        if key is None:
            keys.append(key := y)
        rows[key].append(w)
    out = []
    for y in sorted(rows):
        words = sorted(rows[y], key=lambda w: w[0])
        name = " ".join(w[4] for w in words if w[0] < 780)
        cells = [w[4] for w in words if w[0] >= 780]
        merged = []
        for c in cells:
            if merged and merged[-1] == "<":
                merged[-1] = "<" + c
            else:
                merged.append(c)
        if len(merged) != 15:
            raise SystemExit(f"Nutrition row {name!r} has {len(merged)} cells: {merged}")
        out.append({"name": name, "weight": merged[0], "cells": merged[1:]})
    return out


def read_allergens(path):
    import pymupdf
    words = pymupdf.open(path)[0].get_text("words")
    panels = {"yogurt": (0, 300, 165, 390), "tub": (0, 300, 457, 560), "topping": (300, 600, 166, 842)}
    out = []
    for panel, (x0, x1, y0, y1) in panels.items():
        cols = sorted(((w[0] + w[2]) / 2, w[4]) for w in words if vertical(w) and x0 <= w[0] < x1 and abs(w[3] - y0) < 12
                      and w[4] in ("PEANUTS", "TREE", "SOY", "COCONUT", "DAIRY", "WHEAT", "EGGS", "SESAME", "GLUTEN", "VEGAN"))
        rows = collections.defaultdict(list)
        for w in words:
            if x0 <= w[0] < x1 and y0 < w[1] < y1 and not vertical(w):
                rows[round(w[1] / 4)].append(w)
        for key in sorted(rows):
            ws = sorted(rows[key], key=lambda w: w[0])
            first = cols[0][0] - 8
            name = " ".join(w[4] for w in ws if w[0] < first)
            cells = {min(cols, key=lambda c: abs(c[0] - (w[0] + w[2]) / 2))[1]: w[4]
                     for w in ws if w[0] >= first and w[4] in ("Y", "N", "✓")}
            if name and cells:
                out.append({"panel": panel, "name": name, "cells": cells})
    return out


def fetch():
    page = html.unescape(get(PAGE))
    pdfs = sorted(set(re.findall(r'href="(https://yochi\.com\.au/wp-content/uploads/[^"]+\.pdf)"', page)))
    nutrition = [u for u in pdfs if re.search(r"Nutritional", u, re.I)]
    allergen = [u for u in pdfs if u not in nutrition]
    if len(nutrition) != 1 or len(allergen) != 1:
        raise SystemExit(f"Expected one nutrition and one allergen PDF on {PAGE}, found {pdfs}")
    with tempfile.TemporaryDirectory() as tmp:
        n, a = Path(tmp) / "nutrition.pdf", Path(tmp) / "allergens.pdf"
        n.write_bytes(get(nutrition[0], binary=True))
        a.write_bytes(get(allergen[0], binary=True))
        data = {"fetched": datetime.date.today().isoformat(), "nutrition_url": nutrition[0], "allergen_url": allergen[0],
                "nutrition": read_nutrition(n), "allergens": read_allergens(a)}
    SOURCE.write_text(json.dumps(data, indent=1, ensure_ascii=False) + "\n")
    print(f"{len(data['nutrition'])} nutrition rows, {len(data['allergens'])} allergen rows -> {SOURCE.name}")


def number(text):
    try:
        return float(text)
    except ValueError:
        return None


def section(rows):
    """Toppings come first, then the soft serve (from Acai, 50 g), then the tubs (56 g)."""
    start = next(i for i, r in enumerate(rows) if r["name"].startswith("Acai"))
    for i, r in enumerate(rows):
        yield r, "topping" if i < start else "tub" if r["weight"] == "56g" else "yogurt"


def figures(cells, grams, per100):
    """[kJ, protein, fat, sat, carbs, sugar, sodium] for a serve (or for 100 g when per100)."""
    out = []
    for i in range(7):
        serve, hundred = cells[2 * i], cells[2 * i + 1]
        value = number(hundred) if per100 else number(serve)
        if value is None and not per100 and number(hundred) is not None and serve.startswith("<"):
            value = number(hundred) * grams / 100
        out.append(value)
    return out


def tidy(x):
    return None if x is None else round(x, 1) if x % 1 else int(x)


def build():
    data = json.loads(SOURCE.read_text())
    allergens = {(a["panel"], a["name"]): a["cells"] for a in data["allergens"]}
    rows, diet, dropped, counts = [], {}, [], collections.Counter()
    for r, kind in section(data["nutrition"]):
        grams = number(r["weight"].rstrip("g"))
        kj, p, f, sat, c, sugar, sodium = figures(r["cells"], grams, per100=kind != "topping")
        p, f, c = p or 0, f or 0, c or 0
        if abs(p * 17 + c * 17 + f * 37 - kj) > max(kj / 3, 105):   # 105 kJ = the app's 25 Cal floor
            dropped.append(r["name"])
            continue
        base = re.sub(r"\s*\(VF\)$", "", NAMES.get(r["name"], r["name"]))
        if kind == "yogurt":
            name, cat, serve = f"{base} Frozen Yogurt", "sweet", "100 g · self-serve, sold by weight"
        elif kind == "tub":
            name, cat, serve = f"Greek Style {base} Yogurt (take-home tub)", "sweet", "100 g · Yo-Chi doesn't give the tub size"
        else:
            name, cat, serve = base, "extra", f"{tidy(grams)} g, Yo-Chi's serve"
        nut = {k: tidy(v) for k, v in (("sat", sat), ("sugar", sugar), ("sodium", sodium)) if v is not None}
        rows.append([name, cat, int(round(kj)), tidy(p), tidy(c), tidy(f), serve, nut])
        counts[kind] += 1
        label = allergens.get((kind, ALLERGEN_NAMES.get(r["name"], re.sub(r"\s*\(VF\)$", "", r["name"]).upper())))
        if label is None:
            continue
        al = sorted({COLUMNS[k] for k, v in label.items() if v == "Y" and COLUMNS.get(k)})
        unk = []
        if label.get("GLUTEN") != "✓" and "wheat" not in al:
            unk.append("gluten")
        if kind != "topping":
            unk.append("sesame")
        may = sorted(set(CROSS_CONTACT) - set(al))
        unk = sorted(set(unk + NO_COLUMN) - set(al) - set(may))
        info = {"al": al}
        if may:
            info["may"] = may
        if unk:
            info["unk"] = unk
        if label.get("VEGAN") == "✓" and label.get("DAIRY") != "Y" and label.get("EGGS") != "Y":
            info.update(meat=[], vg="vegan")
        info["src"] = "labels"
        diet["yochi:" + re.sub(r"[^a-z0-9]+", "-", name.lower())] = info
    lines = ",\n".join("    " + json.dumps(row, ensure_ascii=False) for row in rows)
    block = f"  yochi:[\n{lines}\n  ],\n"
    src = MENU_SOURCE.read_text()
    if re.search(r"^  yochi:\[", src, re.M):
        src = re.sub(r"^  yochi:\[\n.*?\n  \],\n", lambda _: block, src, count=1, flags=re.S | re.M)
    else:
        src = re.sub(r"(^  jiro:\[\n.*?\n  \],\n)", lambda m: m.group(1) + block, src, count=1, flags=re.S | re.M)
    MENU_SOURCE.write_text(src)
    store = json.loads(DIET.read_text())
    store["items"] = {k: v for k, v in store["items"].items() if not k.startswith("yochi:")} | diet
    DIET.write_text(json.dumps(store, indent=0, ensure_ascii=False))
    print(f"{len(rows)} rows ({dict(counts)}), allergens for {len(diet)}; left out: {', '.join(dropped) or 'none'}")


if __name__ == "__main__":
    {"fetch": fetch, "build": build}[sys.argv[1] if len(sys.argv) > 1 else ""]()
