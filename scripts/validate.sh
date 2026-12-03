#!/usr/bin/env bash
# The automated gate a change must clear before a pull request is proposed.
#
#   scripts/validate.sh            build (warnings as errors) + unit tests + UI tests
#   scripts/validate.sh build      build for testing only
#   scripts/validate.sh unit       build + EmployeeAttendanceTests
#   scripts/validate.sh ui         build + EmployeeAttendanceUITests
#
# SIMULATOR overrides the destination device name (default: first available iPhone).
# DERIVED_DATA overrides the derived data path (default: build/DerivedData in the repo).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="$ROOT/EmployeeAttendance/EmployeeAttendance.xcodeproj"
SCHEME="EmployeeAttendance"
DERIVED_DATA="${DERIVED_DATA:-$ROOT/build/DerivedData}"
RESULTS="$ROOT/build/results"
LAYER="${1:-all}"

pick_simulator() {
  if [[ -n "${SIMULATOR:-}" ]]; then echo "$SIMULATOR"; return; fi
  xcrun simctl list devices available -j | /usr/bin/python3 -c '
import json, sys
runtimes = json.load(sys.stdin)["devices"]
ios = sorted((r for r in runtimes if "iOS" in r), reverse=True)
for r in ios:
    for d in runtimes[r]:
        if d["name"].startswith("iPhone"):
            print(d["udid"]); sys.exit(0)
sys.exit("no available iPhone simulator")'
}

DEVICE="$(pick_simulator)"
if [[ "$DEVICE" =~ ^[0-9A-F-]{36}$ ]]; then DEST="platform=iOS Simulator,id=$DEVICE"; else DEST="platform=iOS Simulator,name=$DEVICE"; fi
echo "Destination: $DEST"
mkdir -p "$RESULTS"

COMMON=(-project "$PROJECT" -scheme "$SCHEME" -destination "$DEST" -derivedDataPath "$DERIVED_DATA"
  CODE_SIGNING_ALLOWED=NO SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES)

echo "==> build-for-testing (warnings are errors)"
xcodebuild build-for-testing "${COMMON[@]}" -quiet

run_tests() {
  local target="$1" bundle="$RESULTS/$1.xcresult"
  rm -rf "$bundle"
  echo "==> $target"
  xcodebuild test-without-building "${COMMON[@]}" -only-testing:"$target" -resultBundlePath "$bundle" -quiet
}

case "$LAYER" in
  build) ;;
  unit) run_tests EmployeeAttendanceTests ;;
  ui) run_tests EmployeeAttendanceUITests ;;
  all) run_tests EmployeeAttendanceTests; run_tests EmployeeAttendanceUITests ;;
  *) echo "unknown layer: $LAYER" >&2; exit 2 ;;
esac
echo "==> $LAYER: passed"
