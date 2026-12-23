#!/usr/bin/env python3
"""Finds Swift files that use a framework without importing it themselves.

With "member import visibility" on, Xcode 26 (GitHub Actions) rejects them, while newer Xcodes
let some through — so this catches it before pushing.   tools/imports_check.py [--fix]
"""
import glob
import re
import sys

# module: what gives its use away, modules that bring it along for sure
RULES = {
    "CoreLocation": (r"\bCLLocation|\.latitude\b|\.longitude\b|\bCLAuthorization", {"MapKit"}),
    "MapKit": (r"\bMK[A-Z]\w+|\bMapPolyline\b|\bMapCamera", set()),
    "Combine": (r"@Published\b|\bObservableObject\b|\.autoconnect\(", set()),
    "UIKit": (r"\bUI(?:Image|Color|Font|Device|Application|BezierPath|Graphics|Screen|View|Pasteboard)\w*\b", {"SwiftUI"}),
    "UniformTypeIdentifiers": (r"\bUTType\b|contentType: \.|exportedContentType", set()),
    "AVFoundation": (r"\bAV(?:Audio|Player|Speech|Asset|Capture)\w+", set()),
    "Charts": (r"\b(?:BarMark|LineMark|AreaMark|RuleMark)\b", set()),
    "UserNotifications": (r"\bUN[A-Z]\w+", set()),
    "CoreBluetooth": (r"\bCB(?:Central|Peripheral|UUID|Characteristic|Advertisement)\w*", set()),
}

# Files compiled into both the app and the widget.
TWINS = ["RideActivityAttributes.swift", "TachoLogo.swift", "WidgetData.swift"]


def main():
    fix, bad = "--fix" in sys.argv, 0
    for path in sorted(glob.glob("SpinMyCan/**/*.swift", recursive=True) + glob.glob("ride_widget/*.swift") + glob.glob("share_extension/*.swift")):
        src = open(path, encoding="utf-8").read()
        code = re.sub(r"//[^\n]*", "", src)
        have = set(re.findall(r"^import (\w+)", src, re.M))
        for module, (pattern, enough) in RULES.items():
            if module in have or have & enough or not re.search(pattern, code):
                continue
            bad += 1
            print(f"{path}: uses {module}, does not import it")
            if fix:
                last = list(re.finditer(r"^import \w+\n", src, re.M))[-1]
                src = src[:last.end()] + f"import {module}\n" + src[last.end():]
        if fix:
            open(path, "w", encoding="utf-8").write(src)
    for name in TWINS:
        if open(f"SpinMyCan/{name}").read() != open(f"ride_widget/{name}").read():
            print(f"{name}: the copies in SpinMyCan/ and ride_widget/ differ")
            return 1
    print(f"imports: {bad} missing" + (" (added)" if fix and bad else ""))
    return 1 if bad and not fix else 0


if __name__ == "__main__":
    sys.exit(main())
