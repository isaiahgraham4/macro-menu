#!/usr/bin/env python3
"""Check a translator's output against its key chunk(s).

Usage: check_translations.py <lang> <out.json> <chunk.json> [chunk.json ...] [--partial]
Reports: invalid JSON, keys missing from the output (unless --partial), extra keys, format-specifier mismatches,
plural objects with unknown categories, untranslated copies of long English strings (non-en languages).
Exit code 1 when anything is wrong.
"""
import json, re, sys

SPEC = re.compile(r"%(?:(\d+)\$)?(lld|ld|d|@|f|\.\d+f|lf|u|llu)")
CATS = {"zero", "one", "two", "few", "many", "other"}


def specs(s):
    return sorted(m.group(2) for m in SPEC.finditer(s))


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    partial = "--partial" in sys.argv
    lang, out, chunks = args[0], args[1], args[2:]
    keys = [e["key"] for c in chunks for e in json.load(open(c, encoding="utf-8"))]
    try:
        tr = json.load(open(out, encoding="utf-8"))
    except Exception as e:
        print(f"INVALID JSON: {e}")
        sys.exit(1)
    problems = []
    if not partial:
        for k in keys:
            if k not in tr:
                problems.append(f"missing: {k!r}")
    ks = set(keys)
    for k, v in tr.items():
        if k not in ks:
            problems.append(f"extra key (not in chunk, check exact spelling incl. curly quotes): {k!r}")
            continue
        if v is None:
            continue
        vals = list(v.values()) if isinstance(v, dict) else [v]
        if isinstance(v, dict):
            bad = set(v) - CATS
            if bad or "other" not in v:
                problems.append(f"plural categories {sorted(v)} for {k!r}")
        for i, s in enumerate(vals):
            if not isinstance(s, str):
                problems.append(f"non-string value for {k!r}")
                continue
            got, want = specs(s), specs(k)
            is_one = isinstance(v, dict) and s is v.get("one")
            if got != want and not (is_one and len(got) < len(want)):
                problems.append(f"specifiers {got} != {want} in {k!r} -> {s!r}")
        if not lang.startswith("en") and isinstance(v, str) and v == k and len(re.findall(r"[A-Za-z]{3,}", k)) >= 3:
            problems.append(f"looks untranslated: {k!r}")
    for p in problems[:200]:
        print(p)
    print(f"{len(tr)} entries, {len(problems)} problems")
    sys.exit(1 if problems else 0)


if __name__ == "__main__":
    main()
