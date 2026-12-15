#!/usr/bin/env python3
"""Cora (Canada): the Nutrition Guide PDF and the allergen chart PDF linked from chezcora.com/en, with Cora's own figures.

Source: the English nutrition guide (ValeurNutritive_EN_<edition>.pdf, edition "EN_1026" = October 2026) and the
allergen chart for restaurants outside Quebec (Allergens-menu_HQC_EN_<edition>.pdf, dated 2026-10), both found as links
on https://www.chezcora.com/en/ so a new edition is picked up. PDFs are cached in $PDF_DIR, never in the repo.

Nutrition rows hold 13 figures in fixed columns (Calories, Fat, Saturated, Trans, Cholesterol, Sodium, Carbohydrate,
Fibre, Sugars, Protein, Potassium, Calcium, Iron); names sit in the left column and are tied to rows by position. A
name that wraps onto a second line is joined. Section headers (12 pt) give the category; dish names get their section
word added where the name alone is ambiguous ("Triple chocolate" -> "Triple chocolate pancakes").

Plates marked * in the guide are served with 2 slices of toast that the figures leave out (the guide says to add a
Bread row), so their serve says so. "Choice of ..." rows are the meat added to the plate above them, so they ship as
extras named after it. (GS) = gluten-sensitive option, dropped from names.

Allergens: the chart marks wheat, milk, eggs, soy, sulphites, sesame, peanuts, nuts, fish, crustaceans/molluscs and
mustard with a dot (image) per column; it gives no item-level may-contain (only a blanket statement), so "may" is null.
Its items run in the guide's order and are matched by sequence; an item the chart doesn't list gets null. The Quebec
chart (QC) is not used. Rows of 60 kcal or more whose calories are over a third away from 4p+4c+9f are dropped.

Run: python3 ios/Scripts/intl/ca-cora-fetch.py
"""
import datetime
import difflib
import json
import os
import re
import tempfile
import unicodedata
import time
import urllib.request
from pathlib import Path

import pymupdf

HOME = "https://www.chezcora.com/en/"
OUT = Path(__file__).with_name("ca-cora-source.json")
PDFS = Path(os.environ.get("PDF_DIR", tempfile.gettempdir())) / "ca-cora"
UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36"
NUM = re.compile(r"^<?\d+(\.\d+)?$")
COLS = ["cal", "f", "sat", "trans", "chol", "sodium", "c", "fibre", "sugar", "p", "potassium", "calcium", "iron"]

# allergen chart column header -> app keys
ALG_HEAD = {"Wheat": ["wheat", "gluten"], "Milk": ["milk"], "Eggs": ["egg"], "Soybeans": ["soy"], "Sulphites": ["sulphites"],
            "Sesame": ["sesame"], "Peanuts": ["peanut"], "Nuts": ["treenut"], "Fish": ["fish"], "Crustaceans/": ["shellfish"],
            "Mustard": []}
ORDER = ["gluten", "wheat", "milk", "egg", "soy", "sesame", "peanut", "treenut", "fish", "shellfish", "lupin", "sulphites"]

SECTION = {  # section header -> (cat, word added to names that lack it)
    "Beverages": ("drink", None), "Fresh fruit": ("breakfast", None), "French Toast": ("breakfast", "French toast"),
    "Fruit crêpes": ("sweet", "crêpe"), "Pancakes": ("breakfast", "pancakes"), "Waffles": ("breakfast", "waffle"),
    "Savoury crêpes": ("breakfast", "crêpe"), "Egg skillets": ("breakfast", "skillet"), "Sweet' n salty": ("breakfast", None),
    "Ben et Dictine": ("breakfast", "Ben et Dictine"), "Teen's favourites!": ("breakfast", None), "Eggs": ("breakfast", None),
    "Omelettes": ("breakfast", "omelette"), "Crêpomelettes": ("breakfast", "crêpomelette"),
    "Feast to share": ("breakfast", None), "The breakfast pizzas": ("breakfast", "breakfast pizza"),
    "Sandwiches & Co.": ("main", None), "Extras": ("extra", None), "Value Menu": ("breakfast", None),
    "Lunch Menu": ("main", None), "Kid's menu": ("breakfast", None), "Bread": ("side", None),
}
EGG_ADDONS = {"pickle lovers", "sweet'n savoury potatoes", "grated cheddar cheese", "caramelized onions", "mushrooms",
              "three toppings", "poutine style"}
TYPOS = [("potaotes", "potatoes"), ("grilleed", "grilled"), ("Frunkfurters", "Frankfurters"), ("Bananes", "Banana"),
         ("smoke salmon", "smoked salmon"), ("  ", " ")]
# the chart used is the one for restaurants outside Quebec: its "Gargantuan Breakfast" is the HorsQuébec plate
ALIGN_AS = {"Festin Gargantua- HorsQuébec": "Gargantuan Breakfast", "Gargantuan Breakfast-Québec": "(Quebec plate, not in this chart)"}
KIDS_DRINKS = {"orange juice", "apple juice", "chocolate milk", "hot chocolate", "milk"}


def fetch(url):
    time.sleep(0.5)
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept-Language": "en-CA,en;q=0.9"})
    with urllib.request.urlopen(req, timeout=90) as r:
        return r.read()


def pdf_links():
    page = fetch(HOME).decode("utf-8", "replace")
    nut = sorted(set(re.findall(r'https://www\.chezcora\.com/wp-content/uploads/[^"\']*ValeurNutritive_EN[^"\']*\.pdf', page)))
    alg = sorted(set(re.findall(r'https://www\.chezcora\.com/wp-content/uploads/[^"\']*Allergens-menu_HQC_EN[^"\']*\.pdf', page)))
    return nut[-1], (alg[-1] if alg else None)


def cached(url):
    PDFS.mkdir(parents=True, exist_ok=True)
    path = PDFS / url.rsplit("/", 1)[1]
    if not path.exists():
        path.write_bytes(fetch(url))
    return pymupdf.open(path)


def lines(page):
    out = []
    for b in page.get_text("dict")["blocks"]:
        for l in b.get("lines", []):
            t = " ".join(s["text"] for s in l["spans"]).strip()
            if t:
                s = l["spans"][0]
                out.append({"x": l["bbox"][0], "y": (l["bbox"][1] + l["bbox"][3]) / 2, "size": s["size"],
                            "bold": "Medium" in s["font"], "t": t})
    return out


def num(t):
    v = float(t.lstrip("<"))
    return int(v) if v.is_integer() else v


def guide_rows(doc):
    """Yield (section, subhead, indent, name, figures) in page order."""
    section = sub = None
    for page in list(doc)[1:]:
        ls = lines(page)
        nums = [l for l in ls if l["x"] >= 240 and NUM.match(l["t"]) and 80 < l["y"] < 600]
        rows = []
        for l in sorted(nums, key=lambda l: l["y"]):
            if rows and abs(l["y"] - rows[-1]["y"]) < 3:
                rows[-1]["cells"].append(l)
            else:
                rows.append({"y": l["y"], "cells": [l]})
        rows = [r for r in rows if len(r["cells"]) == 13]
        names = [l for l in ls if l["x"] < 240 and 80 < l["y"] < 560 + 40 and l["size"] >= 7 and not l["t"].startswith("Note")
                 and not l["t"].startswith("(GS)") and "Copyright" not in l["t"]]
        events = []
        used = set()
        for r in rows:
            near = [i for i, n in enumerate(names) if abs(n["y"] - r["y"]) < 3]
            if not near:  # a name wrapped over two lines, centred on the row
                near = [i for i, n in enumerate(names) if abs(n["y"] - r["y"]) < 9 and n["size"] < 10 and not n["bold"]]
            used.update(near)
            name = " ".join(names[i]["t"] for i in sorted(near, key=lambda i: names[i]["y"]))
            x = min(names[i]["x"] for i in near) if near else 0
            vals = [num(c["t"]) for c in sorted(r["cells"], key=lambda c: c["x"])]
            events.append((r["y"], "row", name, x, vals))
        for i, n in enumerate(names):
            if i not in used:
                events.append((n["y"], "head", n["t"], n["x"], n["size"]))
        for ev in sorted(events, key=lambda e: e[0]):
            if ev[1] == "head":
                if ev[4] >= 11:
                    section, sub = ev[2].strip(), None
                else:
                    sub = ev[2].strip()
                continue
            yield section, sub, ev[3], ev[2], ev[4]


def clean(name):
    name = name.strip().strip('"').replace("’", "'")
    for a, b in TYPOS:
        name = name.replace(a, b)
    name = re.sub(r"\((GS|SG)\)", "", name)
    star = "*" in name
    name = name.replace("*", "")
    return re.sub(r"\s+", " ", name).strip(), star


def norm(s):
    s = unicodedata.normalize("NFKD", s.replace("’", "'").lower())
    s = re.sub(r"\((gs|sg)\)|\*|^choice\s*(-|of)\s*", "", s).replace("omelette", "omelet").replace("april", "avril").replace("vegeterian", "vegetarian")
    return re.sub(r"[^a-z0-9]+", "", s)


def align(chart, names):
    """Walk the guide's items in order; each takes the closest chart name a few lines ahead of the last match."""
    out, pos = {}, 0
    keys = [norm(n) for n, _ in chart]
    for i, name in enumerate(names):
        k = norm(name)
        best, score = None, 0.0
        for j in range(pos, min(pos + 8, len(chart))):
            r = 1.0 if keys[j] == k else difflib.SequenceMatcher(None, keys[j], k).ratio()
            if r > score:
                best, score = j, r
        if best is not None and score >= 0.8:
            # Only a chart row with the item's own name counts: a near name may be a heading or the next dish, so a
            # fuzzy match keeps the walk in step but leaves the item's allergens not stated (None).
            out[i] = chart[best][1] if score == 1.0 else None
            pos = best + 1
    return out


def allergen_chart(doc):
    """List of (name, contains) in chart order."""
    out = []
    for page in doc:
        words = page.get_text("words")
        cols = []
        for w in words:
            if 95 < w[1] < 120 and w[4] in ALG_HEAD:
                cols.append(((w[0] + w[2]) / 2, ALG_HEAD[w[4]]))
        dots = [((im["bbox"][0] + im["bbox"][2]) / 2, (im["bbox"][1] + im["bbox"][3]) / 2)
                for im in page.get_image_info() if im["bbox"][2] - im["bbox"][0] < 12]
        names = []
        for l in lines(page):
            if l["x"] < 230 and 125 < l["y"] < 575 and l["t"] != "MENU":
                if names and names[-1]["t"].count("(") > names[-1]["t"].count(")") and l["t"][:1].islower():
                    names[-1]["t"] += " " + l["t"]   # a name wrapped onto a second line
                    names[-1]["ys"].append(l["y"])
                else:
                    names.append(dict(l, ys=[l["y"]]))
        for n in names:
            got = set()
            for dx, dy in dots:
                if min(abs(dy - y) for y in n["ys"]) < 4:
                    col = min(cols, key=lambda c: abs(c[0] - dx))
                    if abs(col[0] - dx) < 15:
                        got.update(col[1])
            # No dot found isn't "contains none": it may be a heading, a note or dots the reader missed. Not stated (None).
            out.append((n["t"], [k for k in ORDER if k in got] or None))
    return out


def with_word(name, word):
    if not word or word.lower().split()[0] in name.lower() or (word == "crêpe" and "crepe" in name.lower()) \
            or (word == "Ben et Dictine" and "ben" in name.lower().split()):
        return name
    m = re.match(r"^(.*?)\s+-\s*(.+)$", name)
    if m:  # "Tasty strawberries - Custard" -> "Tasty strawberries crêpe (custard)"
        return f"{m.group(1)} {word} ({m.group(2).lower()})"
    m = re.match(r"^(.*?)\s*(\(.+\))$", name)
    if m:  # "Théo (egg white option)" -> "Théo omelette (egg white option)"
        return f"{m.group(1)} {word} {m.group(2)}"
    return f"{name} {word}"


def meat_of(name):
    n = name.lower()
    out = []
    if re.search(r"ham|bacon|sausage|bologna|prosciutto|chorizo|peameal|pepperoni", n) \
            and "plant-based" not in n:
        out.append("pork")
    if re.search(r"beef|burger|steak|smoked meat", n) and "black bean" not in n and "chicken" not in n:
        out.append("beef")
    if "chicken" in n:
        out.append("chicken")
    if "turkey" in n:
        out = [m for m in out if m != "pork"] + ["turkey"]
    if re.search(r"salmon|tuna|lox", n):
        out.append("fish")
    return out or None


def main():
    nut_url, alg_url = pdf_links()
    guide = cached(nut_url)
    edition = re.search(r"EN_(\d{4})", guide[1].get_text())
    items, dropped, seen = [], [], set()
    parent = None
    prev_vals = prev_name = None
    for section, sub, x, raw, v in guide_rows(guide):
        if not raw:
            dropped.append("(unnamed row)")
            continue
        name, star = clean(raw)
        cat, word = SECTION.get(section, ("main", None))
        serve = "1 plate, toast not included" if star else "1 serving"
        if re.match(r"(?i)^choice\s*(-|of)\s*", name):
            choice = re.sub(r"(?i)^choice\s*(-|of)\s*", "", name)
            name = f"{choice[0].upper() + choice[1:]} (choice for {parent})"
            cat, serve = "extra", f"meat choice added to {parent}"
        else:
            if section == "Eggs" and name.lower() in EGG_ADDONS:
                cat, serve = "extra", "add-on to an eggs plate"
            elif section == "Ben et Dictine" and "sauce" in name.lower():
                cat = "extra"
            elif section == "Beverages" and name.startswith("Coffee Flavor"):
                name = name.replace("Coffee Flavor - ", "Flavoured coffee (") + ")"
            elif section == "Feast to share":
                name = f"Feast to share: {name}"
                serve = "1 portion of the platter"
            elif section == "Kid's menu" and "bread" in name.lower():
                pass
            elif section == "Kid's menu":
                if name.lower() in KIDS_DRINKS:
                    cat = "drink"
                name = f"Kids {name[0].lower() + name[1:]}"
            elif section == "Eggs" and name.startswith("Festin Gargantua"):
                name = "Gargantuan Breakfast (outside Quebec)"
            elif section == "Eggs" and name.startswith("Gargantuan Breakfast"):
                name = "Gargantuan Breakfast (Quebec)"
            else:
                name = with_word(name, word)
            if section == "Fruit crêpes" and name.startswith("13-inch"):
                cat = "sweet"
            parent = name
        if section == "Bread" or re.search(r"bread \(\d slices?\)", name):
            cat = "side"
        f = dict(zip(COLS, v))
        if prev_vals == v and prev_name and cat != "extra" and v[0] >= 300:
            dropped.append(f"{name} (same 13 figures as {prev_name}, the row above it; looks like a copy slip in the guide)")
            prev_vals = v
            continue
        prev_vals, prev_name = v, name
        est = 4 * f["p"] + 4 * f["c"] + 9 * f["f"]
        if f["cal"] >= 60 and abs(est - f["cal"]) / f["cal"] > 1 / 3:
            dropped.append(f"{name} ({f['cal']} Cal, macros add up to {round(est)})")
            continue
        key = name.lower()
        if key in seen:
            dropped.append(f"{name} (listed twice)")
            continue
        seen.add(key)
        items.append({
            "name": name, "cat": cat, "serve": serve,
            "cal": f["cal"], "kj": None, "p": f["p"], "c": f["c"], "f": f["f"],
            "sat": f["sat"], "sugar": f["sugar"], "fibre": f["fibre"], "sodium": f["sodium"], "salt": None,
            "contains": None, "may": None, "vg": None, "meat": meat_of(name),
            "_raw": raw,
        })

    matched = 0
    alg_date = None
    if alg_url:
        adoc = cached(alg_url)
        m = re.search(r"\b(20\d\d-\d\d)\b", adoc[0].get_text())
        alg_date = m.group(1) if m else None
        chart = allergen_chart(adoc)
        for i, contains in align(chart, [ALIGN_AS.get(clean(it["_raw"])[0], clean(it["_raw"])[0]) for it in items]).items():
            items[i]["contains"] = contains
            matched += 1
    for it in items:
        it.pop("_raw")
    ed = f"edition EN_{edition.group(1)}" if edition else "current edition"
    src = (f"Cora Nutrition Guide (English PDF, {ed}, i.e. October 2026), linked from chezcora.com/en. Plates marked * in "
           "the guide are served with 2 slices of toast that the figures leave out (add a bread row). "
           "\"Choice of ...\" rows are the meat added to the plate they follow. ")
    if alg_url:
        src += (f"Allergens from Cora's allergen chart for restaurants outside Quebec ({alg_date}): wheat, milk, eggs, soy, "
                f"sulphites, sesame, peanuts, tree nuts, fish, crustaceans/molluscs, mustard; no item-level may-contain. "
                f"{len(items) - matched} rows the chart doesn't list have no allergens. ")
    if dropped:
        src += f"Left out {len(dropped)}: " + "; ".join(dropped) + "."
    data = {
        "chain": "ca-cora", "name": "Cora", "how": "Official nutrition guide (PDF)", "url": HOME,
        "src": src.strip(), "checked": datetime.date.today().isoformat(), "energy": "cal", "halal": False,
        "appStoreID": 0, "appName": None,
        "covers": ["wheat", "milk", "egg", "soy", "sesame", "peanut", "treenut", "fish", "shellfish", "sulphites"],
        "empty_is_none": True,     # no [] is written: a chart row without dots, or a fuzzy match, is null
        "items": items,
    }
    OUT.write_text(json.dumps(data, ensure_ascii=False, indent=1) + "\n")
    print(f"{len(items)} items, {matched} with allergens, {len(dropped)} left out -> {OUT.name}")
    for d in dropped:
        print("  left out:", d)


if __name__ == "__main__":
    main()
