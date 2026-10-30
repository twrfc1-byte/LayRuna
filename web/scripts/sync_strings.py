#!/usr/bin/env python3
"""Repair {placeholders} in the translated strings files, and sync them to the web app.

Some translated strings renamed their {placeholders} (e.g. ca "{parells}" for
"{pairs}", ja "{パーセント}" for "{percent}") or added ones English doesn't have,
so interpolation leaves raw braces on screen. Repairs, per key, against English:
  - same number of placeholders → names that already match English stay put;
    unknown names take the unused English names, in order
  - placeholders English doesn't have → dropped
  - English placeholders missing from the translation → key removed (falls back to English)

Web-only strings belong in web/src/i18n/web.ts. A key that exists in web/src/i18n/{lang}.json but
in no iOS file is kept (and listed) rather than silently dropped.

Usage (from the repo root):
  python3 web/scripts/sync_strings.py          # copy iOS strings → web/src/i18n, repaired
  python3 web/scripts/sync_strings.py --ios    # repair LayRuna/Resources/strings*_{lang}.json in place
"""
import json, re, sys, pathlib

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / "LayRuna" / "Resources"
DST = ROOT / "web" / "src" / "i18n"
LANGS = ["en", "es", "ca", "fr", "de", "it", "pt", "ja", "ko", "zh"]
PH = re.compile(r"\{([^{}]+)\}")


def repair(en: dict, d: dict, lang: str, report: list) -> dict:
    out = {}
    for key, val in d.items():
        ref = PH.findall(en[key]) if key in en else None
        got = PH.findall(val)
        if ref is None or got == ref or sorted(set(got)) == sorted(set(ref)):
            out[key] = val
        elif len(got) == len(ref):
            leftover = iter([r for r in ref if r not in got])
            out[key] = PH.sub(lambda m: m.group(0) if m.group(1) in ref else "{" + next(leftover) + "}", val)
            report.append((lang, key, "renamed", val, out[key]))
        elif not ref:
            out[key] = re.sub(r"\s{2,}", " ", PH.sub("", val)).strip(" /·:-")
            report.append((lang, key, "dropped extra", val, out[key]))
        else:
            report.append((lang, key, "removed (falls back to English)", val, ""))
    return out


def load(p: pathlib.Path) -> dict:
    return json.loads(p.read_text(encoding="utf-8"))


def main() -> None:
    ios = "--ios" in sys.argv
    report: list = []
    families = ["strings", "strings_tutorial"]
    before = {} if ios else {lang: load(DST / f"{lang}.json") for lang in LANGS if (DST / f"{lang}.json").exists()}
    for fam in families:
        en = load(SRC / f"{fam}_en.json")
        for lang in LANGS:
            src = SRC / f"{fam}_{lang}.json"
            if not src.exists():
                continue
            fixed = repair(en, load(src), lang, report) if lang != "en" else load(src)
            if ios:
                if lang != "en":
                    src.write_text(json.dumps(fixed, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
            else:
                # Web ships one dict per language: main strings + tutorial strings merged.
                out = DST / f"{lang}.json"
                merged = json.loads(out.read_text(encoding="utf-8")) if fam != "strings" and out.exists() else {}
                merged.update(fixed)
                out.write_text(json.dumps(merged, ensure_ascii=False, indent=0), encoding="utf-8")
    for lang, old in before.items():
        out = DST / f"{lang}.json"
        merged = load(out)
        ios_keys = {k for fam in families if (SRC / f"{fam}_{lang}.json").exists() for k in load(SRC / f"{fam}_{lang}.json")}
        kept = {k: v for k, v in old.items() if k not in ios_keys}
        if kept:
            merged.update(kept)
            out.write_text(json.dumps(merged, ensure_ascii=False, indent=0), encoding="utf-8")
            print(f"{lang}\tkept {len(kept)} web-only key(s) (move them to web/src/i18n/web.ts): {', '.join(kept)}")
    for lang, key, action, was, now in report:
        print(f"{lang}\t{key}\t{action}\n\t- {was}\n\t+ {now}")
    print(f"{len(report)} strings repaired ({'iOS Resources, in place' if ios else 'web/src/i18n'})")


if __name__ == "__main__":
    main()
