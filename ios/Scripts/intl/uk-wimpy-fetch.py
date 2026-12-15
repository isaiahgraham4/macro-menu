#!/usr/bin/env python3
"""Wimpy (UK): every row of Wimpy's Allergen & Nutritional Guide PDF, linked as "Nutrition Guide" from wimpy.uk.com.

The guide (April 2026 edition, "correct at time of going to print 01/04/2026") is a two-page A3 table: per portion kJ, kcal,
fat, saturates, carbohydrate, sugars, fibre, protein and salt, then a 19-column allergen grid (wheat, rye, barley, oats,
spelt, kamut, milk, egg, soya, peanuts, nuts, sesame, mustard, celery, fish, crustacean, sulphur dioxide, lupin, mollusc).
The grid's marks are coloured dots drawn as vector shapes, read here by position:
  red    = contains as a planned ingredient
  yellow = may contain (supplier cross-contact)
  grey   = may contain (shared cooking equipment or frying oil)
Yellow and grey both go into "may". The grid covers all 14 UK allergens, so every row carries allergens.

Names, kids' rows and sauce portions: kids' menu rows get "(kids)", sauces get "(20 g)" or "(100 g dip pot)", the regular
hot drinks get "(regular)". Notes like "(Figures exclude choice of sauce)" move into "serve". Rows printed twice with the
same figures (toppings under both desserts and shakes, beans and mushrooms under breakfast and sides) are kept once;
jacket potato fillings (a bigger beans portion, coleslaw) are "(jacket filling)" extras.
Left out: the Pepsi can and bottle ranges (no figures, "see details on can"), and any row of 60 kcal or more whose kcal is
over a third away from 4p+4c+9f (named in src).

Run: python3 ios/Scripts/intl/uk-wimpy-fetch.py   (writes uk-wimpy-source.json beside this file; PDF cached in $PDF_DIR)
"""
import datetime
import json
import os
import re
import tempfile
import time
import urllib.parse
import urllib.request
from pathlib import Path

import pymupdf
import safe_fetch  # https on HOSTS only, redirects too (beside this file)

HERE = Path(__file__).parent
OUT = HERE / "uk-wimpy-source.json"
PAGE = "https://wimpy.uk.com/"
# Links on these pages are only followed to these https hosts (a leading dot: any subdomain), redirects included.
HOSTS = {"wimpy.uk.com", "www.wimpy.uk.com", "wimpy-uk.s3-eu-west-2.amazonaws.com"}
FALLBACK_PDF = "https://wimpy-uk.s3-eu-west-2.amazonaws.com/static/Nutrition%20Guide.pdf"
PDF = Path(os.environ.get("PDF_DIR", tempfile.gettempdir())) / "uk-wimpy-nutrition-guide.pdf"
UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36"
ORDER = ["gluten", "wheat", "milk", "egg", "soy", "sesame", "peanut", "treenut", "fish", "shellfish", "lupin", "sulphites"]

# allergen column header word -> app keys
COLUMNS = {
    "Wheat": ["gluten", "wheat"], "Rye": ["gluten"], "Barley": ["gluten"], "Oats": ["gluten"],
    "Spelt": ["gluten", "wheat"], "Kamut": ["gluten", "wheat"], "Milk": ["milk"], "Egg": ["egg"], "Soya": ["soy"],
    "Peanuts": ["peanut"], "Nuts": ["treenut"], "Sesame": ["sesame"], "Mustard": [], "Celery": [], "Fish": ["fish"],
    "Crustacean": ["shellfish"], "Sulphur": ["sulphites"], "Lupin": ["lupin"], "Mollusc": ["shellfish"],
}
RED, YELLOW, GREY = (0.66, 0.07, 0.17), (0.99, 0.71, 0.08), (0.33, 0.29, 0.26)

SECTIONS = {   # section heading -> (cat, name suffix)
    "BREAKFASTS": ("breakfast", ""), "MUFFINS & BREAKFAST ADD-ONS": ("extra", ""), "SIDES": ("side", ""),
    "SAUCES – SIDE PORTION (20G SERVING)": ("extra", " (20 g)"), "SAUCES – 100g DIP POTS": ("extra", " (100 g dip pot)"),
    "BURGERS": ("main", ""), "BURGER ADD-ONS": ("extra", ""), "GRILL PLATES": ("main", ""), "GRILL ADD-ONS": ("extra", ""),
    "CRISPY CHICKEN & PLANT-BASED": ("main", ""), "COMFORT EATS": ("main", ""),
    "JACKET POTATO & FILLING CHOICES": ("main", ""), "DESSERTS": ("sweet", ""), "ICE CREAM TOPPINGS": ("extra", ""),
    "COLD DRINKS": ("drink", ""), "CLASSIC THICK SHAKES": ("drink", ""), "SHAKE ADD-ONS & DRINK TOPPINGS": ("extra", ""),
    "ICE CREAM FLOATS": ("drink", ""), "HOT DRINKS": ("drink", ""), "KIDS MEAL - MAIN ITEMS": ("main", " (kids)"),
    "KIDS MEAL - SIDE CHOICES": ("side", " (kids)"), "KIDS DESSERTS": ("sweet", " (kids)"), "KIDS DRINKS": ("drink", " (kids)"),
}
SIZES = {"Reg": "regular", "Single": "single", "Shot": "1 shot"}


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "*/*", "Accept-Language": "en-GB,en;q=0.9"})
    for attempt in range(3):
        try:
            with safe_fetch.urlopen(req, HOSTS, timeout=90) as r:
                return r.read()
        except Exception:
            if attempt == 2:
                raise
            time.sleep(5)


def pdf_url():
    try:
        html = fetch(PAGE).decode("utf-8", "replace")
        m = re.search(r'href="([^"]+\.pdf)"[^>]*>[^<]*(?:<[^>]+>)*\s*Nutrition', html, re.I) or \
            re.search(r'href="([^"]*Nutrition[^"]*\.pdf)"', html, re.I)
        if m:
            return urllib.parse.urljoin(PAGE, m.group(1))
    except Exception:
        pass
    return FALLBACK_PDF


def num(t):
    v = float(t)
    return int(v) if v.is_integer() else v


def near(a, b, tol=0.06):
    return all(abs(x - y) < tol for x, y in zip(a, b))


def clean(name):
    name = re.sub(r"[®™]", "", name).replace("’", "'")
    return re.sub(r"\s+", " ", name).strip()


def parse_page(page):
    words = page.get_text("words")
    head = [w for w in words if w[4] in COLUMNS and w[1] < 210 and w[0] > 505]
    cols = sorted(((w[0] + w[2]) / 2, w[4]) for w in head)
    top = max(w[3] for w in head) + 3
    body = [w for w in words if w[1] > top]
    cy = lambda w: (w[1] + w[3]) / 2

    # numeric rows: the nine figures right of x=255
    rows = []
    for w in sorted((w for w in body if w[0] >= 255 and w[0] < 505 and re.fullmatch(r"\d+(\.\d+)?", w[4])), key=cy):
        if rows and abs(cy(w) - rows[-1]["y"]) < 2.5:
            rows[-1]["nums"].append(w)
        else:
            rows.append({"y": cy(w), "nums": [w], "name": [], "size": None, "dots": {}})
    rows = [r for r in rows if len(r["nums"]) == 9]

    # text left of the figures: section headings, names, size words
    lines = {}
    for w in body:
        if w[0] >= 255:
            continue
        lines.setdefault(round(cy(w) * 2) / 2, []).append(w)
    headings = []
    for y, ws in sorted(lines.items()):
        ws.sort(key=lambda w: w[0])
        txt = " ".join(w[4] for w in ws)
        if txt in SECTIONS:
            headings.append((y, txt))
            continue
        r = min(rows, key=lambda r: abs(r["y"] - y)) if rows else None
        if r is None or abs(r["y"] - y) > 3:
            continue
        for w in ws:
            if w[0] >= 200 and w[4] in SIZES:
                r["size"] = SIZES[w[4]]
            else:
                r["name"].append(w)
    for r in rows:
        r["section"] = max((h for h in headings if h[0] < r["y"]), default=(0, None))[1]

    # allergen dots
    for d in page.get_drawings():
        rect, fill = d["rect"], d.get("fill")
        if not fill or not (4 < rect.width < 8 and 4 < rect.height < 8) or rect.x0 < 505:
            continue
        x, y = (rect.x0 + rect.x1) / 2, (rect.y0 + rect.y1) / 2
        r = min(rows, key=lambda r: abs(r["y"] - y)) if rows else None
        if r is None or abs(r["y"] - y) > 3:
            continue
        col = min(cols, key=lambda c: abs(c[0] - x))
        if abs(col[0] - x) > 6:
            continue
        kind = "yes" if near(fill, RED) else "may" if (near(fill, YELLOW) or near(fill, GREY)) else None
        if kind is None:
            raise SystemExit(f"unknown dot colour {fill} at {x:.0f},{y:.0f}")
        r["dots"].setdefault(kind, set()).update(COLUMNS[col[1]])
    return rows


def main():
    url = pdf_url()
    PDF.parent.mkdir(parents=True, exist_ok=True)
    PDF.write_bytes(fetch(url))
    doc = pymupdf.open(PDF)
    text = "".join(p.get_text() for p in doc)
    m = re.search(r"correct at time of going to print (\d\d)/(\d\d)/(\d{4})", text)
    printed = f"{m.group(3)}-{m.group(2)}-{m.group(1)}" if m else "undated"

    items, dropped, seen = [], [], {}
    for page in doc:
        for r in parse_page(page):
            if not r["section"]:
                continue
            cat, suffix = SECTIONS[r["section"]]
            raw = clean(" ".join(w[4] for w in sorted(r["name"], key=lambda w: w[0])))
            notes = []
            for pat in (r"\s*-?\s*\((?:Figures|excludes)[^)]*\)", r"\s*\(without Cream\)"):
                for n in re.findall(pat, raw, re.I):
                    n = n.strip(" -()").replace("Figures ", "").lower()
                    notes.append(re.sub(r"^are for ", "with ", re.sub(r"^exclude\b", "excludes", n)))
                raw = re.sub(pat, "", raw, flags=re.I).strip()
            name = raw
            if re.match(r"with (.+) \(Adds\)$", name):
                name = re.sub(r"with (.+) \(Adds\)$", r"\1 (with a breakfast)", name)
                cat = "extra"
            name = re.sub(r"\bChickn\b", "Chicken", name)
            name = name.replace("Fruit & Herbal Teas (Various)", "Fruit & Herbal Tea")
            if r["section"] == "HOT DRINKS" and re.search(r"Syrup|Extra Shot|Biscuit", name):
                cat = "extra"
            if r["section"] == "KIDS DESSERTS" and name.endswith("Sauce"):
                cat = "extra"
            if r["section"] == "JACKET POTATO & FILLING CHOICES" and not name.startswith("Jacket Potato"):
                name += " (jacket filling)"
                cat = "extra"
            if r["size"] == "regular":
                name += " (regular)"
            name += suffix
            kj, kcal, fat, sat, carb, sugar, fibre, prot, salt = [num(w[4]) for w in sorted(r["nums"], key=lambda w: w[0])]
            est = 4 * prot + 4 * carb + 9 * fat
            if kcal >= 60 and abs(est - kcal) / kcal > 1 / 3:
                dropped.append(f"{name} ({kcal} kcal, macros add up to {round(est)})")
                continue
            figs = (kj, kcal, fat, sat, carb, sugar, fibre, prot, salt)
            key = name.lower()
            if key in seen:
                if seen[key] == figs:
                    continue
                raise SystemExit(f"two different rows named {name}")
            seen[key] = figs
            yes = r["dots"].get("yes", set())
            may = r["dots"].get("may", set()) - yes
            serve = {"1 shot": "1 shot", "single": "1 single shot", "regular": "regular"}.get(r["size"], "1 portion")
            if "(20 g)" in suffix:
                serve = "side portion (20 g)"
            elif "dip pot" in suffix:
                serve = "dip pot (100 g)"
            if notes:
                serve += ", " + "; ".join(notes)
            items.append({
                "name": name, "cat": cat, "serve": serve,
                "cal": kcal, "kj": kj, "p": prot, "c": carb, "f": fat,
                "sat": sat, "sugar": sugar, "fibre": fibre, "sodium": None, "salt": salt,
                "contains": [k for k in ORDER if k in yes], "may": [k for k in ORDER if k in may],
                "vg": None, "meat": None,
            })

    src = (f"Wimpy Allergen & Nutritional Guide (PDF, April 2026 edition, correct at time of going to print {printed}), "
           f"linked as Nutrition Guide from wimpy.uk.com; per portion. Allergens from the guide's dot grid: red dots are "
           f"contains; yellow (supplier cross-contact) and grey (shared cooking equipment or frying oil) are may-contain. "
           f"Rows printed twice with the same figures are kept once; kids' menu rows say (kids). Left out: the Pepsi can and "
           f"bottle ranges (no figures)")
    src += f", and {len(dropped)} whose kcal is over a third away from their macros: {'; '.join(dropped)}." if dropped else "."
    out = {
        "chain": "uk-wimpy", "name": "Wimpy", "how": "Official nutrition guide (PDF)", "url": url, "src": src,
        "checked": datetime.date.today().isoformat(), "energy": "cal", "halal": False,
        "appStoreID": 0, "appName": None,
        "covers": ORDER, "items": items,
    }
    OUT.write_text(json.dumps(out, indent=1, ensure_ascii=False) + "\n")
    print(f"{len(items)} items -> {OUT.name}; dropped {len(dropped)}: {dropped}")


if __name__ == "__main__":
    main()
