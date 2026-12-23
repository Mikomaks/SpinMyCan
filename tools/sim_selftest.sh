#!/bin/bash
# Runs the app's self-tests (MySpin/FeatureSelfTest.swift) in an iOS Simulator and prints the result.
#   tools/sim_selftest.sh path/to/MySpin.app [simulator name or UDID]
# Without a simulator it takes a booted one, or boots the first available iPhone (CI).
# Exit code: 0 = every check passed.
set -u
APP="${1:?usage: tools/sim_selftest.sh path/to/MySpin.app [simulator]}"
BID=$(/usr/libexec/PlistBuddy -c "Print CFBundleIdentifier" "$APP/Info.plist") || exit 2
SIM="${2:-}"
if [ -z "$SIM" ]; then
  SIM=$(xcrun simctl list devices booted | grep -Eo '[A-F0-9-]{36}' | head -1)
  [ -z "$SIM" ] && SIM=$(xcrun simctl list devices available | grep iPhone | grep -Eo '[A-F0-9-]{36}' | head -1)
fi
[ -z "$SIM" ] && { echo "No iPhone simulator available"; exit 2; }
xcrun simctl bootstatus "$SIM" -b >/dev/null 2>&1
xcrun simctl install "$SIM" "$APP" || exit 2
RESULT="$(xcrun simctl get_app_container "$SIM" "$BID" data)/Documents/featuretest/result.txt"

# The very first launch after an install sometimes comes up without the environment — try again.
for attempt in 1 2 3; do
  rm -f "$RESULT"
  xcrun simctl terminate "$SIM" "$BID" >/dev/null 2>&1
  SIMCTL_CHILD_FEATURE_TEST=1 xcrun simctl launch "$SIM" "$BID" >/dev/null || continue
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
