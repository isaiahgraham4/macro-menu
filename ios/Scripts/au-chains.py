#!/usr/bin/env python3
"""Puts the Australian chains saved in the shared source format (intl/au-<id>-source.json, written by each chain's
intl/au-<id>-fetch.py) into menu-source.js and more-chains-diet.json.

The overseas menus read the same files through build-intl-menu.py; the Australian menu is built from menu-source.js, so this
copies each chain in: a CHAINS entry (after Yo-Chi's), a MENU block of [name, category, kJ, protein, carbs, fat, serve, nut]
rows, and its allergens. Running it again replaces what it wrote before. The chain id is the file's id without "au-".

- Energy: the kJ the chain publishes, or its Calories x 4.184 where only those are given.
- Rows without protein, carbs and fat, or whose energy is more than a third (and over 25 Cal) away from them, are left out.
- Allergens only where the source file says which keys its table covers ("covers"); keys outside it are "not stated".

Usage: python3 ios/Scripts/au-chains.py [id ...]   # default: every intl/au-*-source.json
"""
import datetime, json, re, sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
MENU_SOURCE = HERE / "menu-source.js"
DIET = HERE / "more-chains-diet.json"
ALL12 = ["gluten", "wheat", "milk", "egg", "soy", "sesame", "peanut", "treenut", "fish", "shellfish", "lupin", "sulphites"]
# Chains sold by weight, where the app should say so before the first log (like Yo-Chi's).
LOG_NOTES = {
    "coldrock": "Cold Rock publishes its ice creams per 100 g only, with no scoop sizes and nothing for mix-ins. Set the weight to what your ice cream weighed, and log any mix-ins yourself.",
}
CATS = {"main", "side", "drink", "sweet", "breakfast", "extra"}


def num(v):
    if v is None or v == "":
        return None
    v = float(v)
    return int(v) if v == int(v) else round(v, 1)


def slug(name):
    return re.sub(r"[^a-z0-9]+", "-", name.lower())


def js(s):
    return json.dumps(s, ensure_ascii=False)


def chain_line(cid, data):
    src = data["src"]
    if data.get("checked"):
        day = datetime.date.fromisoformat(data["checked"])
        src = src.rstrip(". ") + f" (read {day.day} {day:%b %Y})"
    # Only a web link (https, or http for a chain whose site has no working https) is shipped; any other scheme is left out.
    url = [f"url:{js(data['url'])}"] if re.match(r"https?://[^/\s]+", str(data.get("url") or "")) else []
    parts = [f"id:{js(cid)}", f"how:{js(data['how'])}", f"name:{js(data['name'])}"] + url + [f"src:{js(src)}"]
    note = data.get("logNote") or LOG_NOTES.get(cid)
    if note:
        parts.append(f"logNote:{js(note)}")
    return "  {" + ", ".join(parts) + "},\n"


# Source files saved before 15 Dec 2026 (no "allergens_v2" key) claimed keys their guide doesn't settle; read them
# conservatively until each fetcher is run again:
# - Cold Rock: "tree nuts (processing)" (may contain) was dropped without a trace, so treenut is "not stated".
# - Pancake Parlour: its table has a crustaceans column only, which doesn't rule out molluscs (shellfish).
# - Any: "gluten" may not have named a cereal, so wheat is "not stated" where gluten is listed without it (below).
OLD_COVERS = {"coldrock": lambda covers: [k for k in covers if k != "treenut"],
              "pancakeparlour": lambda covers: [k for k in covers if k != "shellfish"]}


def rows_and_diet(cid, data):
    rows, diet, dropped, seen = [], {}, [], set()
    covers = data.get("covers")
    old = not data.get("allergens_v2")
    if old and covers is not None and cid in OLD_COVERS:
        covers = OLD_COVERS[cid](covers)
    for o in data["items"]:
        p, c, f = num(o.get("p")), num(o.get("c")), num(o.get("f"))
        kj = num(o.get("kj"))
        if kj is None and o.get("cal") is not None:
            kj = round(float(o["cal"]) * 4.184)
        if None in (p, c, f, kj):
            dropped.append(o["name"] + " (no figures)")
            continue
        if abs(p * 17 + c * 17 + f * 37 - kj) > max(kj / 3, 105):
            dropped.append(o["name"] + " (energy far from its macros)")
            continue
        name = o["name"].replace("’", "'").strip()
        if slug(name) in seen:
            dropped.append(name + " (repeated)")
            continue
        seen.add(slug(name))
        cat = o.get("cat") if o.get("cat") in CATS else "sweet"
        sodium = num(o.get("sodium"))
        if sodium is None and o.get("salt") is not None:
            sodium = round(float(o["salt"]) * 400)
        nut = {k: v for k, v in (("sat", num(o.get("sat"))), ("sugar", num(o.get("sugar"))), ("fibre", num(o.get("fibre"))), ("sodium", sodium)) if v is not None}
        row = [name, cat, int(round(kj)), p, c, f, o.get("serve") or "1 serve"]
        if nut:
            row.append(nut)
        rows.append(row)
        info = {}
        if o.get("contains") is not None and covers is not None:
            info["al"] = sorted(set(o["contains"]))
            if o.get("may"):
                info["may"] = sorted(set(o["may"]) - set(o["contains"]))
            stated = set(o["contains"]) | set(o.get("may") or [])
            item_unk = set(o.get("unk") or [])
            if old and "gluten" in stated and "wheat" not in stated:
                item_unk.add("wheat")      # an old file doesn't say whether "gluten" named a cereal: wheat not stated
            unk = [k for k in ALL12 if (k not in covers or k in item_unk) and k not in stated]
            if unk:
                info["unk"] = unk
        if o.get("vg"):
            info["vg"] = o["vg"]
            info["meat"] = []
        elif o.get("meat") is not None:
            info["meat"] = sorted(o["meat"])
        if info:
            info["src"] = "labels" if "al" in info else "name"
            diet[f"{cid}:{slug(name)}"] = info
    return rows, diet, dropped


def main():
    files = sorted((HERE / "intl").glob("au-*-source.json"))
    wanted = set(sys.argv[1:])
    src = MENU_SOURCE.read_text()
    store = json.loads(DIET.read_text())
    for path in files:
        cid = path.name[3:-len("-source.json")]
        if wanted and cid not in wanted:
            continue
        data = json.loads(path.read_text())
        rows, diet, dropped = rows_and_diet(cid, data)
        if not rows:
            print(f"{cid}: no rows, skipped")
            continue
        # CHAINS entry: replace this chain's line, or add it after the last chain.
        line = chain_line(cid, data)
        pat = re.compile(r"^  \{id:['\"]" + re.escape(cid) + r"['\"].*\n", re.M)
        if pat.search(src):
            src = pat.sub(lambda _: line, src, count=1)
        else:
            src = re.sub(r"(^const CHAINS = \[\n.*?)(^\];\n)", lambda m: m.group(1) + line + m.group(2), src, count=1, flags=re.S | re.M)
        # MENU block: replace, or add before the MENU's closing brace.
        block = f"  {cid}:[\n" + ",\n".join("    " + js(r) for r in rows) + "\n  ],\n"
        mpat = re.compile(r"^  " + re.escape(cid) + r":\[\n.*?\n  \],\n", re.S | re.M)
        if mpat.search(src):
            src = mpat.sub(lambda _: block, src, count=1)
        else:
            src = re.sub(r"(^const MENU = \{\n.*?)(^\};\n)", lambda m: m.group(1) + block + m.group(2), src, count=1, flags=re.S | re.M)
        store["items"] = {k: v for k, v in store["items"].items() if not k.startswith(cid + ":")} | diet
        print(f"{cid}: {len(rows)} rows, diet info for {len(diet)}; left out {len(dropped)}: {', '.join(dropped) or 'none'}")
    MENU_SOURCE.write_text(src)
    DIET.write_text(json.dumps(store, indent=0, ensure_ascii=False))


if __name__ == "__main__":
    main()
