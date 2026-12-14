#!/usr/bin/env python3
"""Menchie's Frozen Yogurt (Canada): every flavour on menchies.ca/frozen-yogurt-flavours, with the nutrition panel
Menchie's Canada prints on each flavour's page. Writes ca-menchies-source.json beside this file.

The flavours page groups ~130 flavours (nonfat, low fat, tart, sorbet, no sugar added, specialty); each links
/frozen-yogurt-flavours/nutrition/<id>, a per-100 g panel (Calories, total fat, saturated fat, cholesterol, sodium,
total carb, sugars, dietary fibre, protein). Rows are per 100 g, since Menchie's is self-serve and sold by weight.
Names get the group added where the flavour name alone would be ambiguous ("Butter Pecan Frozen Yogurt" vs
"Butter Pecan Frozen Yogurt (no sugar added)").

Left out: toppings (the toppings page has no nutrition) and rows whose Calories are more than a third away from
4p + 4c + 9f. No allergens: the site shows only icons such as "contains milk" and "may have contact with nuts", with no
sesame or peanut statement, so contains/may are null. The pages are undated.

Run: python3 ios/Scripts/intl/ca-menchies-fetch.py   (about 2 minutes)
"""
import datetime
import html
import json
import re
import sys
import time
import urllib.request
from pathlib import Path

BASE = "http://www.menchies.ca/"
LIST = BASE + "frozen-yogurt-flavours"
OUT = Path(__file__).with_name("ca-menchies-source.json")
UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36"
SMALL = {"a", "an", "and", "of", "de", "the", "with", "featuring"}


def get(url):
    time.sleep(0.5)
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept-Language": "en-CA,en;q=0.9"})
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
    v = round(float(s), 1)
    return int(v) if v.is_integer() else v


def title(s):
    s = s.replace("’", "'").strip()
    words = s.split()
    out = []
    for i, w in enumerate(words):
        if i and w in SMALL:
            out.append(w)
        elif w.lower() == "nutella":
            out.append("Nutella")
        elif re.fullmatch(r"(\w\.)+", w):
            out.append(w.upper())
        else:
            out.append(w[:1].upper() + w[1:])
    return " ".join(out)


def name_of(flavour, group):
    n = re.sub(r"(?i)^menchie's featuring\s+", "", title(flavour))
    low = n.lower()
    if "sorbet" in low:
        return n
    if "greek yogurt" in low:
        n = re.sub(r"(?i)greek yogurt", "Greek Frozen Yogurt", n)
    elif "yogurt" in low:
        n = re.sub(r"(?i)yogurt", "Frozen Yogurt", n)
    else:
        n += " Frozen Yogurt"
    if group == "no-sugar-added":
        n += " (no sugar added)"
    return n


def flavours(page):
    out = []
    parts = re.split(r'<div class="item-list ([^"]+)">', page)
    for k in range(1, len(parts), 2):
        group, body = parts[k].split()[0], parts[k + 1]
        for fid, alt in re.findall(r'<div class="popup-wrapper" id="popup-(\d+)">.*?<img src="[^"]+" alt="([^"]*)"', body, re.S):
            out.append((fid, group, html.unescape(alt).strip()))
    return out


def panel(page):
    t = text(page)

    def g(pat):
        m = re.search(pat, t, re.I)
        return float(m.group(1)) if m else None
    return {
        "size": re.search(r"Serving Size:\s*([\d.]+\s*(?:g|ml))", t, re.I),
        "cal": g(r"Calories:\s*([\d.]+)"), "f": g(r"Total Fat\s*([\d.]+)\s*g"), "sat": g(r"Saturated Fat\s*([\d.]+)\s*g"),
        "sodium": g(r"Sodium\s*([\d.]+)\s*mg"), "c": g(r"Total Carb\w*\s*([\d.]+)\s*g"), "sugar": g(r"Sugars\s*([\d.]+)\s*g"),
        "fibre": g(r"Dietary Fiber\s*([\d.]+)\s*g"), "p": g(r"Protein\s*([\d.]+)\s*g"),
    }


def main():
    flv = flavours(get(LIST))
    print(f"{len(flv)} flavours", file=sys.stderr)
    items, dropped, seen = [], [], set()
    for fid, group, flavour in flv:
        name = name_of(flavour, group)
        try:
            n = panel(get(f"{BASE}frozen-yogurt-flavours/nutrition/{fid}"))
        except Exception as ex:
            dropped.append(f"{name} (fetch failed: {ex})")
            continue
        if None in (n["cal"], n["p"], n["c"], n["f"]):
            dropped.append(f"{name} (no figures)")
            continue
        est = 4 * n["p"] + 4 * n["c"] + 9 * n["f"]
        if n["cal"] >= 60 and abs(est - n["cal"]) / n["cal"] > 1 / 3:
            dropped.append(f"{name} ({num(n['cal'])} Cal, macros add up to {round(est)})")
            continue
        if name.lower() in seen:
            dropped.append(f"{name} (listed twice)")
            continue
        seen.add(name.lower())
        size = re.sub(r"\s+", " ", n["size"].group(1)).replace(" ", "") if n["size"] else "100g"
        items.append({
            "name": name, "cat": "sweet", "serve": f"{size.replace('g', ' g').replace('ml', ' ml')} (sold by weight)",
            "cal": num(n["cal"]), "kj": None, "p": num(n["p"]), "c": num(n["c"]), "f": num(n["f"]),
            "sat": num(n["sat"]) if n["sat"] is not None else None, "sugar": num(n["sugar"]) if n["sugar"] is not None else None,
            "fibre": num(n["fibre"]) if n["fibre"] is not None else None,
            "sodium": num(n["sodium"]) if n["sodium"] is not None else None, "salt": None,
            "contains": None, "may": None, "vg": None, "meat": None,
        })
        print("  ok", name, n["cal"], file=sys.stderr)
    src = (f"Menchie's Canada flavour nutrition pages on menchies.ca/frozen-yogurt-flavours (undated; read "
           f"{datetime.date.today():%d %b %Y}), per 100 g as Menchie's prints them (self-serve, sold by weight). "
           f"Left out: toppings (no nutrition published)"
           + (f"; {'; '.join(dropped)}" if dropped else "")
           + ". No allergens: the site gives icons only (\"contains milk\", \"may have contact with nuts\"), no sesame or peanut statement.")
    out = {
        "chain": "ca-menchies", "name": "Menchie's", "how": "Official flavour nutrition pages",
        "url": LIST, "src": src, "checked": datetime.date.today().isoformat(), "energy": "cal", "halal": False,
        "appStoreID": 0, "appName": None,  # no Menchie's app on the Canadian App Store (checked 2026-12-14)
        "items": items,
    }
    OUT.write_text(json.dumps(out, indent=1, ensure_ascii=False) + "\n")
    print(f"{len(items)} items -> {OUT.name}; dropped {len(dropped)}: {dropped}", file=sys.stderr)


if __name__ == "__main__":
    main()
