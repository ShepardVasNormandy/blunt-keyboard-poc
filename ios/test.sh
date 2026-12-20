#!/bin/bash
# Builds Blunt, switches its keyboard on in a simulator of its own and runs the UI tests.
#   ios/test.sh           reuse the simulator
#   ios/test.sh --erase   start from a factory-fresh one
# BLUNT_DERIVED_DATA sets where build products go (default ios/build).
set -euo pipefail
cd "$(dirname "$0")"

NAME="Blunt Test"
MODEL="iPhone 17"
BUILD="${BLUNT_DERIVED_DATA:-$PWD/build}"
LOG="$BUILD/test.log"
RESULT="$BUILD/Blunt.xcresult"
SHOTS="$BUILD/screenshots"
START=$SECONDS

ERASE=
case "${1:-}" in
  "") ;;
  --erase) ERASE=1 ;;
  *) echo "usage: ios/test.sh [--erase]" >&2; exit 2 ;;
esac

mkdir -p "$BUILD"
: > "$LOG"

finish() {
  local code=$?
  if [ $code -eq 0 ]; then
    echo "PASS in $((SECONDS - START))s"
  else
    grep -E "error:|\*\* .* FAILED" "$LOG" | cut -c1-300 | sort -u | head -20 || true
    echo "FAIL in $((SECONDS - START))s. Full log: $LOG"
  fi
  exit $code
}
trap finish EXIT

find_simulator() {
  xcrun simctl list devices available | sed -nE "s/^ +$NAME \(([0-9A-F-]{36})\).*/\1/p" | head -1
}

UDID=$(find_simulator)
if [ -z "$UDID" ]; then
  echo "Creating simulator \"$NAME\" ($MODEL)"
  UDID=$(xcrun simctl create "$NAME" "$MODEL")
elif [ -n "$ERASE" ]; then
  echo "Erasing simulator \"$NAME\""
  xcrun simctl shutdown "$UDID" 2>/dev/null || true
  xcrun simctl erase "$UDID"
fi
echo "Booting $UDID"
xcrun simctl bootstatus "$UDID" -b >> "$LOG" 2>&1

# The test identity is fixed here so a personal Local.xcconfig cannot change what is tested.
run() {
  xcodebuild "$@" -project Blunt.xcodeproj -scheme Blunt \
    -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath "$BUILD" \
    CODE_SIGNING_ALLOWED=NO DEVELOPMENT_TEAM= BLUNT_BUNDLE_ID=com.example.blunt \
    < /dev/null >> "$LOG" 2>&1
}

echo "Building"
run build-for-testing
# Adding a keyboard changes the simulator's languages, and its install service then restarts during
# the next install, which fails. Installing here first takes that restart before xcodebuild needs it.
for _ in 1 2 3; do
  xcrun simctl install "$UDID" "$BUILD/Build/Products/Debug-iphonesimulator/Blunt.app" >> "$LOG" 2>&1 && break
  sleep 2
done

echo "Installing and running the UI tests"
rm -rf "$RESULT" "$SHOTS"
run test-without-building -resultBundlePath "$RESULT"
grep -E "^Test Case .* (passed|failed)" "$LOG"

xcrun xcresulttool export attachments --path "$RESULT" --output-path "$SHOTS" >> "$LOG" 2>&1
echo "Screenshots: $SHOTS"
