#!/usr/bin/env python3
"""Report JSON localization keys present in en but missing in other language files."""
from __future__ import annotations

import json
import sys
from pathlib import Path

LANGUAGES = ["en", "es", "ca", "fr", "de", "it", "pt", "ja", "ko", "zh"]


def main() -> int:
    root = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else Path.cwd()
    res_dir = root / "LayRuna" / "Resources"
    if not res_dir.is_dir():
        res_dir = root / "Resources"
    if not res_dir.is_dir():
        print("Could not find LayRuna/Resources or Resources under", root, file=sys.stderr)
        return 1

    base: dict[str, str] = {}
    en_path = res_dir / "strings_en.json"
    if en_path.is_file():
        base = json.loads(en_path.read_text(encoding="utf-8"))
    else:
        print("Missing", en_path, file=sys.stderr)
        return 1

    en_keys = set(base.keys())
    total_missing = 0

    for lang in LANGUAGES:
        if lang == "en":
            continue
        path = res_dir / f"strings_{lang}.json"
        if not path.is_file():
            print(f"MISSING FILE: {path}")
            total_missing += len(en_keys)
            continue
        other = json.loads(path.read_text(encoding="utf-8"))
        other_keys = set(other.keys())
        missing = sorted(en_keys - other_keys)
        for k in missing:
            print(f"MISSING [{lang}]: {k}")
        total_missing += len(missing)

    if total_missing:
        print(f"\nTotal missing key entries: {total_missing}", file=sys.stderr)
        return 1
    print("OK: all languages include every key from strings_en.json")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
