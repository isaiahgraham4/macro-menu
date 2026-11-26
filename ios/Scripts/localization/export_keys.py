#!/usr/bin/env python3
"""Export the keys of every Localizable.xcstrings that still need a translation into JSON chunks.

Usage: export_keys.py <out_dir> [--lang fr] [--chunk 300]
Each chunk is a list of {"key", "comment", "files"} for keys missing <lang> (default: any target language).
"files" names the Swift files that contain the key text, to give translators context.
"""
import glob, json, os, re, sys, argparse

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CATALOGS = ["MacroMenu/Localizable.xcstrings", "LeanrWidgets/Localizable.xcstrings",
            "LeanrWatch/Localizable.xcstrings", "LeanrWatchWidgets/Localizable.xcstrings"]
LANGS = ["en-US", "fr", "es", "zh-Hans", "hi"]


def swift_sources():
    out = {}
    for d in ["MacroMenu", "Shared", "LeanrWidgets", "LeanrWatch", "LeanrWatchWidgets", "WatchShared"]:
        for f in glob.glob(os.path.join(ROOT, d, "**/*.swift"), recursive=True):
            out[os.path.relpath(f, ROOT)] = open(f, encoding="utf-8").read()
    return out


def key_probe(key):
    """The longest literal run of the key with format specifiers removed, to find it in source."""
    parts = re.split(r"%(?:\d+\$)?(?:lld|ld|d|@|f|\.\d+f|lf|u|llu)", key)
    return max(parts, key=len).strip()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("--lang")
    ap.add_argument("--chunk", type=int, default=300)
    a = ap.parse_args()
    langs = [a.lang] if a.lang else LANGS
    src = swift_sources()
    keys = {}
    for cat in CATALOGS:
        path = os.path.join(ROOT, cat)
        if not os.path.exists(path):
            continue
        data = json.load(open(path, encoding="utf-8"))
        for k, v in data["strings"].items():
            if v.get("shouldTranslate") is False or not k.strip():
                continue
            locs = v.get("localizations", {})
            if all(l in locs for l in langs):
                continue
            e = keys.setdefault(k, {"key": k, "comment": v.get("comment", ""), "files": []})
            e["catalogs"] = sorted(set(e.get("catalogs", []) + [cat.split("/")[0]]))
    for e in keys.values():
        probe = key_probe(e["key"])
        if len(probe) >= 3:
            e["files"] = sorted({os.path.basename(f) for f, t in src.items() if probe in t})[:4]
    items = sorted(keys.values(), key=lambda e: (e["files"][:1], e["key"]))
    os.makedirs(a.out, exist_ok=True)
    n = 0
    for i in range(0, len(items), a.chunk):
        n += 1
        json.dump(items[i:i + a.chunk], open(os.path.join(a.out, f"chunk{n:02d}.json"), "w", encoding="utf-8"),
                  ensure_ascii=False, indent=1)
    print(f"{len(items)} keys -> {n} chunks in {a.out}")


if __name__ == "__main__":
    main()
