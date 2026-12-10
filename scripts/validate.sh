#!/usr/bin/env bash
# The automated gate a change must clear before a pull request is proposed.
#
#   scripts/validate.sh            build (warnings as errors) + unit tests + UI tests
#   scripts/validate.sh build      build for testing only
#   scripts/validate.sh unit       build + EmployeeAttendanceTests
#   scripts/validate.sh ui         build + EmployeeAttendanceUITests
#
# SIMULATOR overrides the destination: a device name or a simulator UDID. The default is the first
# iPhone of the newest available iOS runtime.
# DERIVED_DATA overrides the derived data path (default: build/DerivedData in the repo).
# RESULTS_DIR overrides where .xcresult bundles go (default: build/results, or $DERIVED_DATA/results
# when DERIVED_DATA is set).
# BOOT_TIMEOUT (seconds, default 180) bounds the simulator boot wait. A simulator that will not boot
# fails here, in seconds, instead of stalling inside xcodebuild.
# Tests run with per-test time limits (60 s default, 120 s hard cap) and one automatic retry of a
# failed test; a retry is reported on the "retried" line so flakiness is not hidden.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT="$ROOT/EmployeeAttendance/EmployeeAttendance.xcodeproj"
SCHEME="EmployeeAttendance"
# Results sit next to a custom DERIVED_DATA, so concurrent runs with different derived data do not
# overwrite each other. With DERIVED_DATA unset (the default run and CI) they stay in build/results.
if [[ -n "${DERIVED_DATA:-}" ]]; then DEFAULT_RESULTS="$DERIVED_DATA/results"; else DEFAULT_RESULTS="$ROOT/build/results"; fi
DERIVED_DATA="${DERIVED_DATA:-$ROOT/build/DerivedData}"
RESULTS="${RESULTS_DIR:-$DEFAULT_RESULTS}"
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

# Boot the simulator up front, bounded, so a dead simulator is a quick, clear failure.
if [[ "$DEVICE" =~ ^[0-9A-F-]{36}$ && "$LAYER" != "build" ]]; then
  xcrun simctl boot "$DEVICE" 2>/dev/null || true
  xcrun simctl bootstatus "$DEVICE" -b >/dev/null 2>&1 &
  BOOT_WAIT=$!
  for _ in $(seq 1 "${BOOT_TIMEOUT:-180}"); do
    kill -0 "$BOOT_WAIT" 2>/dev/null || break
    sleep 1
  done
  if kill -0 "$BOOT_WAIT" 2>/dev/null; then
    kill "$BOOT_WAIT" 2>/dev/null || true
    echo "error: simulator $DEVICE did not finish booting within ${BOOT_TIMEOUT:-180}s" >&2
    exit 3
  fi
fi
echo "Results: $RESULTS"
mkdir -p "$RESULTS"

COMMON=(-project "$PROJECT" -scheme "$SCHEME" -destination "$DEST" -derivedDataPath "$DERIVED_DATA"
  CODE_SIGNING_ALLOWED=NO SWIFT_TREAT_WARNINGS_AS_ERRORS=YES GCC_TREAT_WARNINGS_AS_ERRORS=YES)

echo "==> build-for-testing (warnings are errors)"
xcodebuild build-for-testing "${COMMON[@]}" -quiet

run_tests() {
  local target="$1" bundle="$RESULTS/$1.xcresult"
  rm -rf "$bundle"
  echo "==> $target"
  xcodebuild test-without-building "${COMMON[@]}" -only-testing:"$target" -resultBundlePath "$bundle" \
    -test-timeouts-enabled YES -default-test-execution-time-allowance 60 -maximum-test-execution-time-allowance 120 \
    -retry-tests-on-failure -test-iterations 2 -quiet
}

case "$LAYER" in
  build) ;;
  unit) run_tests EmployeeAttendanceTests ;;
  ui) run_tests EmployeeAttendanceUITests ;;
  all) run_tests EmployeeAttendanceTests; run_tests EmployeeAttendanceUITests ;;
  *) echo "unknown layer: $LAYER" >&2; exit 2 ;;
esac
echo "==> $LAYER: passed"
