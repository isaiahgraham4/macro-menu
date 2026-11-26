#!/usr/bin/env python3
"""Merge translator output into every Localizable.xcstrings that contains the key.

Usage: merge_translations.py <lang> <translations.json> [more.json ...]
Translation files map key -> value, where value is either
  - a string, or
  - {"one": "...", "other": "..."} (plus optional "zero"/"few"/"many") for a plural key, or
  - null to mean "same as English" (stored as a translated copy so the key counts as done).
For lang "en" only plural objects are merged (the English base gets plural variants).
Format specifiers in each value are checked against the key; mismatches are reported and skipped.
"""
import json, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CATALOGS = ["MacroMenu/Localizable.xcstrings", "LeanrWidgets/Localizable.xcstrings",
            "LeanrWatch/Localizable.xcstrings", "LeanrWatchWidgets/Localizable.xcstrings"]
SPEC = re.compile(r"%(?:(\d+)\$)?(lld|ld|d|@|f|\.\d+f|lf|u|llu)")


def specs(s):
    """Multiset of specifier types, ignoring positional indices (translators may reorder with %1$@)."""
    return sorted(m.group(2) for m in SPEC.finditer(s))


def unit(v):
    return {"stringUnit": {"state": "translated", "value": v}}


def check(key, value):
    vals = value.values() if isinstance(value, dict) else [value]
    want = specs(key)
    for v in vals:
        got = specs(v)
        # A plural "one" form may drop the number (e.g. "1 item" -> "Un élément").
        if got != want and not (isinstance(value, dict) and v is value.get("one") and len(got) < len(want)):
            return f"specifiers {got} != {want}"
    return None


def main():
    lang, files = sys.argv[1], sys.argv[2:]
    tr = {}
    for f in files:
        tr.update(json.load(open(f, encoding="utf-8")))
    cats = {c: json.load(open(os.path.join(ROOT, c), encoding="utf-8")) for c in CATALOGS
            if os.path.exists(os.path.join(ROOT, c))}
    done = skipped = missing = 0
    for key, value in tr.items():
        if value is None:
            value = key
        if lang == "en" and not isinstance(value, dict):
            continue
        err = check(key, value)
        if err:
            print(f"SKIP [{lang}] {key!r}: {err}")
            skipped += 1
            continue
        hit = False
        for c, data in cats.items():
            entry = data["strings"].get(key)
            if entry is None:
                continue
            hit = True
            locs = entry.setdefault("localizations", {})
            if isinstance(value, dict):
                locs[lang] = {"variations": {"plural": {cat: unit(v) for cat, v in value.items()}}}
            else:
                locs[lang] = unit(value)
        done += hit
        missing += not hit
    for c, data in cats.items():
        with open(os.path.join(ROOT, c), "w", encoding="utf-8") as fh:
            fh.write(json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True, separators=(",", " : ")) + "\n")
    print(f"[{lang}] merged {done}, skipped {skipped}, not in any catalog {missing}")


if __name__ == "__main__":
    main()
