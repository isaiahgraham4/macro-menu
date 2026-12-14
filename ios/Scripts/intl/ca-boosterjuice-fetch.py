#!/usr/bin/env python3
"""Booster Juice (Canada): the Nutrition Guide and Allergen Guide PDFs linked from boosterjuice.com/en-ca.

Source: "<yyyy-mm>-NutritionGuide-ENG.pdf" and "<yyyy-mm>-AllergenGuide-ENG.pdf" on Booster Juice's Shopify CDN, found
as links on https://boosterjuice.com/en-ca so a new edition is picked up (edition used: September 2026). PDFs are
cached in $PDF_DIR, never in the repo.

Nutrition rows: name, serving (mL / oz / "1 item"), then 14 figures (Calories, Total Fat, Saturated, Trans, Protein,
Carbohydrate, Fibre, Sugar, Cholesterol, Sodium, Potassium, Calcium, Iron, Caffeine). Smoothies come in Regular (R,
710 mL) and Snack (S, 355 mL), juices in Small (S, 475 mL) and Large (L, 710 mL): each size is its own row. A name that
wraps onto two lines (the turmeric shot) is joined. Paninis and wraps share a name ("Chipotle Chicken"), so their
section word is added. Wrap figures are for the whole wheat tortilla (the guide says so).

Allergens: the guide marks contains (filled dot) and may contain (open circle) for peanuts, tree nuts, eggs, milk,
wheat, fish & shellfish, sesame, soy, sulphites, mustard and coconut. Wheat stands in for gluten only where it's
marked (no separate gluten column). The allergen guide's wraps are on a tomato tortilla, not the whole wheat one the
figures use, so wraps get no allergens. Rows of 60 kcal or more whose calories are over a third away from 4p+4c+9f
are dropped.

Run: python3 ios/Scripts/intl/ca-boosterjuice-fetch.py
"""
import datetime
import json
import os
import re
import tempfile
import time
import urllib.request
from pathlib import Path

import pymupdf

PAGE = "https://boosterjuice.com/en-ca"
OUT = Path(__file__).with_name("ca-boosterjuice-source.json")
PDFS = Path(os.environ.get("PDF_DIR", tempfile.gettempdir())) / "ca-boosterjuice"
UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36"
NUM = re.compile(r"^\d+(\.\d+)?$")
COLS = ["cal", "f", "sat", "trans", "p", "c", "fibre", "sugar", "chol", "sodium", "potassium", "calcium", "iron", "caffeine"]
SIZE = {"R": "regular", "S": "snack", "L": "large"}
JUICE_SIZE = {"S": "small", "L": "large"}
ALG_COLS = {"Peanuts": ["peanut"], "Tree": ["treenut"], "Eggs": ["egg"], "Milk": ["milk"], "Wheat": ["gluten", "wheat"],
            "Shellfish": ["fish", "shellfish"], "Sesame": ["sesame"], "Soy": ["soy"], "Sulphites": ["sulphites"],
            "Mustard": [], "Coconut": []}
ORDER = ["gluten", "wheat", "milk", "egg", "soy", "sesame", "peanut", "treenut", "fish", "shellfish", "lupin", "sulphites"]
CAT = {"SMOOTHIES": "drink", "CLASSICS": "drink", "HIGH PROTEIN": "drink", "SPIRIT": "drink", "SUPERFOOD": "drink",
       "SUPERFOOD+": "drink", "REFRESH": "drink", "BOOSTER MIX’RS": "drink", "FRESH JUICES": "drink", "SHOTS": "drink",
       "BOWLS": "breakfast", "BOOSTER BALLS": "sweet", "BOOSTER BARS": "sweet", "GRILLED FRESH": "main",
       "PANINIS": "main", "WRAPS": "main"}


def fetch(url):
    time.sleep(0.5)
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept-Language": "en-CA,en;q=0.9"})
    with urllib.request.urlopen(req, timeout=90) as r:
        return r.read()


def pdf(kind):
    page = fetch(PAGE).decode("utf-8", "replace")
    urls = sorted(set(re.findall(r'https://cdn\.shopify\.com/[^"\'\s]*?(\d{4}-\d{2})-' + kind + r'-ENG\.pdf[^"\'\s]*', page)))
    full = sorted(set(re.findall(r'https://cdn\.shopify\.com/[^"\'\s]*?\d{4}-\d{2}-' + kind + r'-ENG\.pdf[^"\'\s]*', page)))
    url = full[-1].split("\\")[0]
    PDFS.mkdir(parents=True, exist_ok=True)
    path = PDFS / url.split("?")[0].rsplit("/", 1)[1]
    if not path.exists():
        path.write_bytes(fetch(url))
    return pymupdf.open(path), url.split("?")[0], (urls[-1] if urls else None)


def word_rows(page, top):
    rows = []
    for w in sorted(page.get_text("words"), key=lambda w: (round(w[1]), w[0])):
        if w[1] < top:
            continue
        if rows and abs(w[1] - rows[-1]["y"]) < 3:
            rows[-1]["w"].append(w)
        else:
            rows.append({"y": w[1], "w": [w]})
    return rows


def num(t):
    v = float(t)
    return int(v) if v.is_integer() else v


def nutrition(doc):
    out, section, pending = [], None, []
    for page in doc:
        for r in word_rows(page, 200):
            ws = sorted((w for w in r["w"] if w[4] not in ("(g)", "(mg)", "(kcal)")), key=lambda w: w[0])
            text = " ".join(w[4] for w in ws)
            if not ws or text.startswith(("(R)", "(S)", "All wrap")):
                continue
            nums = [w for w in ws if w[0] > 190 and NUM.match(w[4])]
            name_words = [w[4] for w in ws if w[0] < 158]
            serve = " ".join(w[4] for w in ws if 158 <= w[0] < 190)
            if len(nums) == 14:
                name = " ".join(pending + name_words)
                pending = []
                out.append({"section": section, "name": name, "serve": serve, "vals": [num(w[4]) for w in nums], "y": r["y"]})
            elif name_words and not nums:
                if text.isupper() or text.startswith("BOOSTER MIX"):
                    section, pending = text, []
                elif out and out[-1]["name"] and abs(r["y"] - out[-1]["y"]) < 9 and text.startswith("&"):
                    out[-1]["name"] += " " + text      # second line of a wrapped name, under its figures
                else:
                    pending.append(text)
    return out


def allergens(doc):
    found = {}
    for page in doc:
        words = page.get_text("words")
        cols = [((w[0] + w[2]) / 2, ALG_COLS[w[4]]) for w in words if 150 < w[1] < 218 and w[4] in ALG_COLS and w[0] > 150]
        dots = [(d["rect"], d.get("fill") is not None) for d in page.get_drawings()
                if 3 < d["rect"].width < 8 and 3 < d["rect"].height < 8]
        section = None
        rows = word_rows(page, 218)
        names = []
        for r in rows:
            ws = [w for w in r["w"] if w[0] < 160]
            if not ws:
                continue
            t = " ".join(w[4] for w in ws)
            if t.isupper() or t.startswith("WRAPS"):
                section = t
                continue
            if t.startswith("&") and names:
                names[-1]["t"] += " " + t
                continue
            names.append({"t": t, "y": (ws[0][1] + ws[0][3]) / 2, "section": section})
        for n in names:
            yes, may = set(), set()
            for rect, filled in dots:
                cy, cx = (rect.y0 + rect.y1) / 2, (rect.x0 + rect.x1) / 2
                if abs(cy - n["y"]) < 5:
                    col = min(cols, key=lambda c: abs(c[0] - cx))
                    (yes if filled else may).update(col[1])
            found[(n["section"], n["t"])] = ([k for k in ORDER if k in yes], [k for k in ORDER if k in may - yes])
    return found


def key(s):
    return re.sub(r"[^a-z0-9]+", "", s.lower().replace("‘", "").replace("’", ""))


def meat_of(name):
    n = name.lower()
    out = [m for m, pat in (("chicken", "chicken"), ("beef", "steak")) if pat in n]
    return out or None


def main():
    ndoc, nurl, edition = pdf("NutritionGuide")
    adoc, aurl, aed = pdf("AllergenGuide")
    alg = {}
    for (section, name), v in allergens(adoc).items():
        if section and section.startswith("WRAPS"):
            continue
        alg.setdefault(key(name), v)
    items, dropped, seen, no_alg = [], [], set(), []
    for row in nutrition(ndoc):
        raw = row["name"]
        m = re.match(r"^(.*?)\s*\((R|S|L)\)$", raw)
        base, sz = (m.group(1), m.group(2)) if m else (raw, None)
        sec = row["section"] or ""
        if sec in ("PANINIS", "WRAPS"):
            base = f"{base} {sec.title()[:-1]}"
        name = base
        if sz:
            name += f" ({(JUICE_SIZE if sec == 'FRESH JUICES' else SIZE)[sz]})"
        f = dict(zip(COLS, row["vals"]))
        est = 4 * f["p"] + 4 * f["c"] + 9 * f["f"]
        if f["cal"] >= 60 and abs(est - f["cal"]) / f["cal"] > 1 / 3:
            dropped.append(f"{name} ({f['cal']} Cal, macros add up to {round(est)})")
            continue
        if name.lower() in seen:
            continue
        seen.add(name.lower())
        serve = row["serve"].replace(" ml", " mL")
        if sz:
            serve = f"{(JUICE_SIZE if sec == 'FRESH JUICES' else SIZE)[sz]} ({serve})"
        a = None if sec == "WRAPS" else alg.get(key(m.group(1) if m else raw)) or alg.get(key(raw.replace(" Orange Ginger", ", Orange, Ginger")))
        if a is None and sec != "WRAPS":
            no_alg.append(name)
        items.append({
            "name": name, "cat": CAT.get(sec, "main"), "serve": serve,
            "cal": f["cal"], "kj": None, "p": f["p"], "c": f["c"], "f": f["f"],
            "sat": f["sat"], "sugar": f["sugar"], "fibre": f["fibre"], "sodium": f["sodium"], "salt": None,
            "contains": a[0] if a else None, "may": a[1] if a else None,
            "vg": None, "meat": meat_of(name),
        })
    ed = datetime.datetime.strptime(edition, "%Y-%m").strftime("%B %Y") if edition else "current edition"
    src = (f"Booster Juice Nutrition Guide ({ed}, PDF) and Allergen Guide ({aed or 'same edition'}), linked from "
           "boosterjuice.com/en-ca. Smoothies are Regular 710 mL / Snack 355 mL, juices Small 475 mL / Large 710 mL; "
           "wrap figures are on a whole wheat tortilla. Allergens cover peanuts, tree nuts, eggs, milk, wheat, fish & "
           "shellfish, sesame, soy and sulphites (contains and may contain); wraps have none because the allergen "
           "guide lists them on a tomato tortilla.")
    if no_alg:
        src += f" No allergen row for: {', '.join(no_alg)}."
    if dropped:
        src += f" Left out {len(dropped)}: " + "; ".join(dropped) + "."
    data = {
        "chain": "ca-boosterjuice", "name": "Booster Juice", "how": "Official nutrition guide (PDF)", "url": PAGE,
        "src": src, "checked": datetime.date.today().isoformat(), "energy": "cal", "halal": False,
        "appStoreID": 1528598899, "appName": "Booster Rewards",
        "covers": ["wheat", "milk", "egg", "soy", "sesame", "peanut", "treenut", "fish", "shellfish", "sulphites"],
        "items": items,
    }
    OUT.write_text(json.dumps(data, ensure_ascii=False, indent=1) + "\n")
    print(f"{len(items)} items, {len(dropped)} left out, no allergen row: {no_alg} -> {OUT.name}")
    for d in dropped:
        print("  left out:", d)


if __name__ == "__main__":
    main()
