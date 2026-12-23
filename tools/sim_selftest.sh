#!/bin/bash
# Runs the app's self-tests (SpinMyCan/FeatureSelfTest.swift) in an iOS Simulator and prints the result.
#   tools/sim_selftest.sh path/to/SpinMyCan.app [simulator name]      (default: iPhone 17)
# The simulator is always picked by its exact name, never "whichever is booted" — another
# project may have its own simulator running. Only CI falls back to any available iPhone.
# Exit code: 0 = every check passed.
set -u
APP="${1:?usage: tools/sim_selftest.sh path/to/SpinMyCan.app [simulator]}"
BID=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$APP/Info.plist") || exit 2
NAME="${2:-${SIM_NAME:-iPhone 17}}"
udid() { xcrun simctl list devices available | grep -E "^ *$1" | grep -Eo '[A-F0-9-]{36}' | head -1; }
SIM=$(udid "$NAME \(")
[ -z "$SIM" ] && [ -n "${CI:-}" ] && SIM=$(udid "iPhone")
[ -z "$SIM" ] && { echo "No simulator named \"$NAME\""; exit 2; }
echo "Simulator: $NAME ($SIM)"
xcrun simctl bootstatus "$SIM" -b >/dev/null 2>&1
xcrun simctl install "$SIM" "$APP" || exit 2
RESULT="$(xcrun simctl get_app_container "$SIM" "$BID" data)/Documents/featuretest/result.txt"

# The checks compare Polish texts (the source language), whatever language the simulator uses.
# The very first launch after an install sometimes comes up without the environment — try again.
for attempt in 1 2 3; do
  rm -f "$RESULT"
  xcrun simctl terminate "$SIM" "$BID" >/dev/null 2>&1
  SIMCTL_CHILD_FEATURE_TEST=1 xcrun simctl launch "$SIM" "$BID" -AppleLanguages "(pl)" -AppleLocale pl_PL >/dev/null || continue
  for _ in $(seq 1 100); do
    # The summary line is written last.
    grep -q "^WYNIK" "$RESULT" 2>/dev/null && break 2
    sleep 0.3
  done
  echo "No result after launch $attempt"
done
xcrun simctl terminate "$SIM" "$BID" >/dev/null 2>&1
[ -f "$RESULT" ] || { echo "The self-tests did not run"; exit 2; }
grep "^FAIL" "$RESULT"
echo "$(grep -c '^OK' "$RESULT") passed, $(grep -c '^FAIL' "$RESULT") failed"
! grep -q "^FAIL" "$RESULT"
