#!/usr/bin/env python3
"""Baskin-Robbins (Canada): the 2026 Nutritional Guide PDF linked from baskinrobbins.ca/nutrition_allergens.

Source: https://www.baskinrobbins.ca/assets_baskin_robin/pdf/NutritionGuide_BRCanada.pdf ("2026 Nutritional Guide,
last Updated 2/4/26"), cached in $PDF_DIR, never in the repo. Each product has its Canadian Nutrition Facts table as
an image; this script pulls those images out and reads them with macOS Vision (ocr-pages.swift in this folder, compiled
into the cache on first run). Flavours have two tables, a 2.5 oz (71 g) and a 4 oz (113 g) scoop; Cappuccino Blasts and
smoothies have one per cup size; each becomes its own row. The product a table belongs to is the title printed above it
in the same column of the page; the page banner (Pre-Pack Flavours, Polar Pizza, Take Home Sundae, Non-Dairy
Smoothies, Cappuccino Blasts) is kept in the name.

Every OCR'd row is checked against the label's own % Daily Values (fat vs 75 g, saturated + trans vs 20 g, sugars vs
100 g, fibre vs 28 g, sodium vs 2300 mg, cholesterol vs 300 mg) and against 4p+4c+9f; a row that fails is left out (noted in src),
so a misread number can't ship.

Left out: cakes (the guide says nutrition isn't available online for made-to-order cakes). Allergens are left out:
the guide's allergen icons cover eggs, milk, gluten, peanuts, tree nuts, soy and sulphites but not sesame, fish or
shellfish.

Run: python3 ios/Scripts/intl/ca-baskinrobbins-fetch.py   (macOS only: needs swiftc and Vision)
"""
import datetime
import json
import os
import re
import subprocess
import tempfile
import time
import urllib.request
from pathlib import Path

import pymupdf

PAGE = "https://www.baskinrobbins.ca/nutrition_allergens"
PDF_URL = "https://www.baskinrobbins.ca/assets_baskin_robin/pdf/NutritionGuide_BRCanada.pdf"
HERE = Path(__file__).parent
OUT = HERE / "ca-baskinrobbins-source.json"
CACHE = Path(os.environ.get("PDF_DIR", tempfile.gettempdir())) / "ca-baskinrobbins"
UA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0 Safari/537.36"
SKIP_TITLES = {"INGREDIENT STATEMENT", "NUTRITIONAL DATA", "NSA", "NF", "ND", "LEGEND", "CONTAINS", "ALLERGENS"}
FIELDS = {  # label start -> key; value is the first number + unit on the line
    "calories": "cal", "fat": "f", "saturated": "sat", "+ trans": "trans", "carbohydrate": "c", "fibre": "fibre",
    "sugars": "sugar", "protein": "p", "cholesterol": "chol", "sodium": "sodium",
}


def fetch(url):
    time.sleep(0.5)
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept-Language": "en-CA,en;q=0.9"})
    with urllib.request.urlopen(req, timeout=120) as r:
        return r.read()


def guide():
    page = fetch(PAGE).decode("utf-8", "replace")
    m = re.search(r'["\']/?(assets_baskin_robin/pdf/[^"\']+\.pdf)', page)
    url = "https://www.baskinrobbins.ca/" + m.group(1) if m else PDF_URL
    CACHE.mkdir(parents=True, exist_ok=True)
    path = CACHE / url.rsplit("/", 1)[1]
    if not path.exists():
        path.write_bytes(fetch(url))
    return pymupdf.open(path), url


def ocr_tool():
    exe = CACHE / "ocr-pages"
    if not exe.exists():
        subprocess.run(["swiftc", "-O", "-o", str(exe), str(HERE / "ocr-pages.swift")], check=True)
    return exe


def page_lines(page):
    out = []
    for b in page.get_text("dict")["blocks"]:
        for l in b.get("lines", []):
            t = " ".join(s["text"] for s in l["spans"]).strip()
            if t:
                out.append((l["bbox"][0], l["bbox"][1], l["spans"][0]["size"], re.sub(r"\s+", " ", t)))
    return out


def title_case(s):
    s = s.replace("‘", "'").replace("’", "'").replace("®", "").replace("™", "")
    s = re.sub(r"\s+", " ", s).strip(" /")
    words = []
    for w in s.split(" "):
        lw = w.lower()
        if lw in ("'n", "n'", "and", "of", "on", "the", "with", "de", "a") and words:
            words.append(lw)
        elif lw.startswith("#"):
            words.append(w)
        else:
            words.append("-".join(p[:1].upper() + p[1:] for p in lw.split("-")))
    return " ".join(words).replace("Mom's Makin' Cookies", "Mom's Makin' Cookies")


def products(doc):
    """(page, image xref, bbox, title, descriptors, banner) for every table image after the cover pages."""
    banner, out = None, []
    for pno in range(1, doc.page_count):
        page = doc[pno]
        ls = page_lines(page)
        if "unable to provide" in page.get_text():
            continue
        big = " ".join(t for x, y, sz, t in ls if sz >= 15 and any(c.isalpha() for c in t))
        if big:
            banner = big
        for im in page.get_image_info(xrefs=True):
            if im["width"] < 300 or not im["xref"]:
                continue
            x0, y0 = im["bbox"][0], im["bbox"][1]
            right = x0 >= 270
            cand = [(y, sz, t) for x, y, sz, t in ls if (x >= 270) == right and y < y0 and 7.4 <= sz < 15
                    and t.upper() == t and t not in SKIP_TITLES and not t.startswith("BR#") and any(c.isalpha() for c in t)]
            heads = [c for c in cand if c[1] >= 10]
            if not heads:
                continue
            top = max(h[0] for h in heads if not any(0 < h[0] - g[0] < 20 for g in heads))
            group = sorted(c for c in cand if top - 8 <= c[0] <= top + 22)
            title = " ".join(t for y, sz, t in group if sz >= 10)
            desc = [t for y, sz, t in group if sz < 10]
            badge = [t for x, y, sz, t in ls if (x >= 270) == right and t == "NSA" and top - 8 <= y <= top + 22]
            if badge and not any("SUGAR" in d for d in desc):
                desc.insert(0, "NO SUGAR ADDED")
            brs = [t[3:].strip() for x, y, sz, t in ls if (x >= 270) == right and t.startswith("BR#") and "Polar Pizza" in t]
            out.append({"page": pno, "xref": im["xref"], "bbox": im["bbox"], "title": title, "desc": desc,
                        "banner": banner or "", "polar": brs[0] if brs else None})
    return out


def ocr(doc, prods):
    paths = []
    for pr in prods:
        p = CACHE / f"p{pr['page']}-x{pr['xref']}.png"
        if not p.exists() or not p.stat().st_size:
            # render the table's area of the page (about the image's own resolution) rather than export the image:
            # some are in colour spaces PNG can't hold
            pix = doc[pr["page"]].get_pixmap(clip=pymupdf.Rect(pr["bbox"]), dpi=300)
            pix.save(p)
        pr["png"] = p
        paths.append(str(p))
    res = subprocess.run([str(ocr_tool())] + paths, capture_output=True, text=True, check=True).stdout
    by_file = {}
    for line in res.splitlines():
        d = json.loads(line)
        by_file[d["file"]] = d["lines"]
    return by_file


def panels(lines):
    """Split one image's OCR lines into Nutrition Facts tables (side by side) and read each one."""
    starts = sorted(l["x"] for l in lines if l["t"].strip().lower().startswith("nutrition facts"))
    tables = []
    for i, sx in enumerate(starts):
        ex = starts[i + 1] if i + 1 < len(starts) else 1.01
        mine = [l for l in lines if sx - 0.03 <= l["x"] < ex - 0.03]
        tables.append(read_table(mine))
    return tables


def number(s):
    m = re.search(r"(\d+(?:[.,]\d+)?)\s*(g|mg|$)", s)
    return float(m.group(1).replace(",", ".")) if m else None


def read_table(lines):
    t = {"pct": {}}
    labels = [l for l in lines if not re.fullmatch(r"\s*\d+\s*%\s*", l["t"])]
    pcts = [l for l in lines if re.fullmatch(r"\s*\d+\s*%\s*", l["t"])]
    for l in labels:
        low = l["t"].strip().lower()
        if low.startswith("per "):
            t.setdefault("serve", l["t"].strip())       # the first "Per ..." line is the serving
            continue
        for start, key in FIELDS.items():
            if low.startswith(start):
                body = re.sub(r"\s\d+\s*%\s*$", "", l["t"])          # a % printed on the same line
                inline = re.search(r"\s(\d+)\s*%\s*$", l["t"])
                head = body.split("/", 1)
                if key == "cal":
                    m = re.search(r"\d+", body[len(start):])
                    val = float(m.group(0)) if m else None
                else:
                    val = number(head[1] if len(head) > 1 else body)
                if key == "sodium":
                    val = number(body[6:])
                t[key] = val
                p = int(inline.group(1)) if inline else None
                if p is None:
                    near = [q for q in pcts if abs(q["y"] - l["y"]) < 0.025]
                    if near:
                        p = int(re.sub(r"\D", "", near[0]["t"]))
                if p is not None and key != "trans":
                    t["pct"][key] = p
                elif key == "trans":
                    near = [q for q in pcts if abs(q["y"] - (l["y"] - 0.02)) < 0.03]
                    if near and "sat" not in t["pct"]:
                        t["pct"]["sat"] = int(re.sub(r"\D", "", near[0]["t"]))
                break
    if t.get("cal") is None:   # Vision sometimes reads the calorie figure as its own line beside the label
        lab = [l for l in labels if l["t"].strip().lower().startswith("calories")]
        nums = [l for l in labels if re.fullmatch(r"\s*\d+\s*", l["t"])]
        if lab:
            near = [n for n in nums if abs(n["y"] - lab[0]["y"]) < 0.02 and n["x"] > lab[0]["x"]]
            if near:
                t["cal"] = float(near[0]["t"])
    return t


def check(t, nsa=False):
    """Problems with an OCR'd table, judged by the label's own % Daily Values and its calories. No-sugar-added
    products count sugar alcohols as carbohydrate at well under 4 Cal/g, so they get the usual one-third leeway."""
    bad = []
    need = ["cal", "f", "c", "p"]
    if any(t.get(k) is None for k in need):
        return ["missing " + ", ".join(k for k in need if t.get(k) is None)]
    est = 4 * t["p"] + 4 * t["c"] + 9 * t["f"]
    if abs(est - t["cal"]) > max((1 / 3 if nsa else 0.2) * t["cal"], 15):
        bad.append(f"{t['cal']:g} Cal vs macros {est:g}")
    dv = {"f": 75, "sugar": 100, "sodium": 2300, "chol": 300, "fibre": 28}
    for k, d in dv.items():
        if k in t["pct"] and t.get(k) is not None and abs(t[k] / d * 100 - t["pct"][k]) > 1.6:
            bad.append(f"{k} {t[k]:g} vs {t['pct'][k]}%")
    if "sat" in t["pct"] and t.get("sat") is not None:
        st = t["sat"] + (t.get("trans") or 0)
        if abs(st / 20 * 100 - t["pct"]["sat"]) > 2.6:
            bad.append(f"sat+trans {st:g} vs {t['pct']['sat']}%")
    return bad


def size_of(serve):
    m = re.match(r"(?i)per\s+(.+?)\s*(\((.*?)\))?\s*(/\s*(pour|par)\b.*)?$", serve or "")
    if not m:
        return None, serve
    amount = re.sub(r"(?i)(\d)\s*(oz|g)\b", r"\1 \2", m.group(1)).strip()
    amount = amount.lower().replace("ml", "mL")
    paren = m.group(3)
    return amount, f"{amount} ({paren})" if paren else amount


def name_for(pr):
    b = pr["banner"].lower()
    title = title_case(pr["title"])
    desc = [d.lower().replace("’", "'").replace("®", "").strip() for d in pr["desc"]]
    if pr["polar"]:
        base = title_case(re.sub(r"\s*-\s*", " ", pr["polar"]).replace("Polar Pizza", "").strip())
        return f"Polar Pizza {base}", desc, "sweet"
    title = re.sub(r"\s*/\s*(Cookie|Brownie) Base$", "", title)
    if "cappuccino" in b:
        return title, desc, "drink"
    if "smoothie" in b:
        return f"{title} Non-Dairy Smoothie", desc, "drink"
    if "sundae" in b:
        return f"Take Home Sundae {title}", desc, "sweet"
    if "pre-pack" in b:
        return title, desc + ["pre-pack"], "sweet"
    return title, desc, "sweet"


def main():
    doc, url = guide()
    upd = re.search(r"(?i)last updated\s*([\d/]+)", doc[0].get_text())
    prods = products(doc)
    texts = ocr(doc, prods)
    items, dropped, seen = [], [], set()
    for pr in prods:
        base, desc, cat = name_for(pr)
        for t in panels(texts.get(pr["png"].name, [])):
            amount, serve = size_of(t.get("serve"))
            tag = ", ".join([d for d in desc if d] + ([amount] if amount else []))
            name = base + (f" ({tag})" if tag else "")
            bad = check(t, nsa=any("sugar added" in d for d in desc))
            if bad:
                dropped.append(f"{name} (OCR check failed: {'; '.join(bad)})")
                continue
            if name.lower() in seen:
                continue
            seen.add(name.lower())
            iv = lambda v: None if v is None else (int(v) if float(v).is_integer() else v)
            items.append({
                "name": name, "cat": cat, "serve": serve or "1 serving",
                "cal": iv(t["cal"]), "kj": None, "p": iv(t["p"]), "c": iv(t["c"]), "f": iv(t["f"]),
                "sat": iv(t.get("sat")), "sugar": iv(t.get("sugar")), "fibre": iv(t.get("fibre")),
                "sodium": iv(t.get("sodium")), "salt": None,
                "contains": None, "may": None, "vg": None,
                "meat": None,
            })
    src = (f"Baskin-Robbins Canada 2026 Nutritional Guide (PDF, last updated {upd.group(1) if upd else 'Feb 2026'}), "
           "linked from baskinrobbins.ca/nutrition_allergens. The figures are images of Canadian Nutrition Facts tables, "
           "read with OCR and checked against each table's own % Daily Values and calories. Flavours have a 2.5 oz (71 g) "
           "and a 4 oz (113 g) scoop row. Cakes are left out (made to order; the guide gives no nutrition). No allergens: "
           "the guide's allergen icons have no sesame, fish or shellfish. As published: the scoop Rainbow Sherbet table gives "
           "7 g fat per 2.5 oz (the pre-pack Rainbow Sherbet 2.5 g per 3/4 cup), and the Chocolate Brownie Deluxe and "
           "Cookie Dough Deluxe take-home sundaes carry identical tables.")
    if dropped:
        src += f" Left out {len(dropped)} rows that failed the OCR check: " + "; ".join(dropped) + "."
    data = {
        "chain": "ca-baskinrobbins", "name": "Baskin-Robbins", "how": "Official nutrition guide (PDF)", "url": PAGE,
        "src": src, "checked": datetime.date.today().isoformat(), "energy": "cal", "halal": False,
        "appStoreID": 6593686611, "appName": "Baskin Robbins International",
        "items": items,
    }
    OUT.write_text(json.dumps(data, ensure_ascii=False, indent=1) + "\n")
    print(f"{len(items)} items from {len(prods)} tables, {len(dropped)} failed the check -> {OUT.name}")
    for d in dropped:
        print("  left out:", d)


if __name__ == "__main__":
    main()
