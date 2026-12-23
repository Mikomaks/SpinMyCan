#!/usr/bin/env python3
"""Checks the String Catalogs against the Swift sources.

  tools/strings_check.py          report texts without an English translation and keys nobody uses
  tools/strings_check.py --fix    also delete the unused keys

Polish literals in the code are the localization keys (see CLAUDE.md). Exit code 1 = a text
shown to the user has no translation, or a catalog holds an unused key.
"""
import glob
import json
import re
import sys

TARGETS = {
    "SpinMyCan/Localizable.xcstrings": ["SpinMyCan/**/*.swift"],
    "ride_widget/Localizable.xcstrings": ["ride_widget/**/*.swift"],
    "share_extension/Localizable.xcstrings": ["share_extension/**/*.swift"],
}
HOLE = "\x00"
SPEC = re.compile(r"%(?:\d+\$)?[-+0 #]*\d*(?:\.\d+)?(?:lld|llu|ld|lu|lf|[@dfuxXsc])")
# What stands right before a literal that SwiftUI / Foundation will look up in the catalog.
LOOKUP = re.compile(
    r"(?:String\(localized:\s*|\b(?:Text|Label|Button|Toggle|Picker|Section|TextField|Menu|LabeledContent|CardHeader)\(\s*"
    r"|\.(?:navigationTitle|alert|confirmationDialog|accessibilityLabel)\(\s*)$")
# Names and abbreviations that read the same in every language.
SAME = {"OK", "Spotify", "SpinMyCan", "Dynamic Island", "Snake", "Disco", "Back", "Client ID", "GPX", "CSV",
        "MR", "SP", "auto", "km/h", "Start BT", "Stop BT", "Terminal CAN"}


def same(text):
    """True for names and units, whatever emoji or punctuation surrounds them."""
    return re.sub(r"[^\w/ ]+", "", text.replace(HOLE, "")).strip() in SAME


def literals(src):
    """Yields (start, text with interpolations replaced by HOLE) for every string literal, nested ones too."""
    i, n = 0, len(src)
    while i < n:
        c = src[i]
        if src.startswith("//", i):
            i = src.find("\n", i)
            if i < 0:
                return
        elif src.startswith("/*", i):
            i = src.find("*/", i) + 2
        elif src.startswith('"""', i):
            i = src.find('"""', i + 3) + 3
        elif c == '"':
            start, out = i, []
            i += 1
            while i < n and src[i] != '"':
                if src[i] == "\\" and src[i + 1] == "(":
                    depth, j = 1, i + 2
                    while depth:
                        if src[j] == '"':                       # a literal inside the interpolation
                            k = j + 1
                            while src[k] != '"':
                                k += 2 if src[k] == "\\" else 1
                            j = k
                        depth += {"(": 1, ")": -1}.get(src[j], 0)
                        j += 1
                    yield from ((i + 2 + s, t) for s, t in literals(src[i + 2:j - 1]))
                    out.append(HOLE)
                    i = j
                elif src[i] == "\\":
                    out.append({"n": "\n", "t": "\t"}.get(src[i + 1], src[i + 1]))
                    i += 2
                else:
                    out.append(src[i])
                    i += 1
            i += 1
            yield start, "".join(out)
        else:
            i += 1


def norm(key):
    return SPEC.sub(HOLE, key).replace("%%", "%")


def main():
    fix, bad = "--fix" in sys.argv, 0
    for catalog, patterns in TARGETS.items():
        raw = open(catalog, encoding="utf-8").read()
        data = json.loads(raw)
        strings = data["strings"]
        known = {norm(k) for k in strings}
        used, missing = set(), {}
        for path in sorted({f for p in patterns for f in glob.glob(p, recursive=True)}):
            if path.endswith("FeatureSelfTest.swift"):
                continue
            src = open(path, encoding="utf-8").read()
            for start, text in literals(src):
                key = norm(text)
                used.add(key)
                plain = key.replace(HOLE, "")
                if (LOOKUP.search(src[max(0, start - 60):start]) and key not in known
                        and re.search(r"[^\W\d_]{2}", plain) and not same(plain)):
                    missing[text.replace(HOLE, "\\(…)")] = f"{path}:{src.count(chr(10), 0, start) + 1}"
        unused = [k for k in strings if norm(k) not in used]
        untranslated = [k for k, v in strings.items()
                        if "en" not in v.get("localizations", {}) and v.get("shouldTranslate", True)
                        and re.search(r"[^\W\d_]{2}", norm(k).replace(HOLE, "")) and not same(k)]
        for text, where in missing.items():
            print(f"{where}: not in {catalog}: {text!r}")
        for k in untranslated:
            print(f"{catalog}: no English translation: {k!r}")
        for k in unused:
            print(f"{catalog}: {'removed' if fix else 'unused'}: {k!r}")
        if fix and unused:
            for k in unused:
                del strings[k]
            open(catalog, "w", encoding="utf-8").write(
                json.dumps(data, ensure_ascii=False, indent=2) + ("\n" if raw.endswith("\n") else ""))
        bad += len(missing) + len(untranslated) + (0 if fix else len(unused))
        print(f"{catalog}: {len(strings)} keys")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
