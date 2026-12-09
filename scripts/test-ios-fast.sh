#!/bin/bash
# Fast iOS test run: unit tests plus the UI tests spread over cloned simulators.
#   scripts/test-ios-fast.sh            full run (all unit + all UI tests), 4 simulator clones
#   scripts/test-ios-fast.sh smoke      quick tier: a handful of UI classes that cover sign-in, Home, More, Property gate, Devices, Security
#   scripts/test-ios-fast.sh unit       unit tests only (no simulator clones)
# Environment: WORKERS (default 4), SIM (simulator name or UDID, default "iPhone 17 Pro"), DERIVED (derived data path, optional),
#              RESULT (.xcresult path, optional).
# UI tests run in fixture mode (RUSHIFY_UITEST): canned responses, in-memory session and cache, never a server, so clones do not share state.
# The plain `xcodebuild test -scheme Rushify` still works (UI target is parallelizable in the scheme, worker count then chosen by Xcode).
set -euo pipefail
cd "$(dirname "$0")/.."
TIER="${1:-full}"
WORKERS="${WORKERS:-4}"
SIM="${SIM:-iPhone 17 Pro}"
if [[ "$SIM" =~ ^[0-9A-Fa-f-]{36}$ ]]; then DEST="platform=iOS Simulator,id=$SIM"; else DEST="platform=iOS Simulator,name=$SIM"; fi

ARGS=(test -project Rushify.xcodeproj -scheme Rushify -destination "$DEST")
[[ -n "${DERIVED:-}" ]] && ARGS+=(-derivedDataPath "$DERIVED")
[[ -n "${RESULT:-}" ]] && ARGS+=(-resultBundlePath "$RESULT")

case "$TIER" in
  full)  ARGS+=(-parallel-testing-enabled YES -parallel-testing-worker-count "$WORKERS" -maximum-parallel-testing-workers "$WORKERS") ;;
  smoke) ARGS+=(-parallel-testing-enabled YES -parallel-testing-worker-count "$WORKERS" -maximum-parallel-testing-workers "$WORKERS"
                -only-testing:RushifyUITests/AppFlowUITests -only-testing:RushifyUITests/HomeUITests
                -only-testing:RushifyUITests/PropertyGateUITests -only-testing:RushifyUITests/DevicesUITests
                -only-testing:RushifyUITests/SecurityUITests -only-testing:RushifyUITests/VersionDisplayUITests) ;;
  unit)  ARGS+=(-only-testing:RushifyTests -parallel-testing-enabled NO) ;;
  *) echo "usage: $0 [full|smoke|unit]" >&2; exit 2 ;;
esac
exec xcodebuild "${ARGS[@]}"
