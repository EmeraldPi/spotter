#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

# Dedicated agent simulator only; override explicitly, never infer `booted` or a name.
OWNER_SIM="E4622C39-E9F0-40EE-A185-74893B668F50"
AGENT_SIM="0F9489BB-B851-4084-BD4B-AD441DFB84C5"
CANONICAL="platform=iOS Simulator,id=$AGENT_SIM"
DESTINATION="${SPOTTER_TEST_DESTINATION:-$CANONICAL}"
# Allowlist: the canonical destination, byte for byte. Names, `booted`, other UDIDs, lowercase or extra flags are refused.
if [ "$DESTINATION" != "$CANONICAL" ]; then
  echo "error: refusing destination '$DESTINATION'; only '$CANONICAL' (the agent simulator) is allowed." >&2
  exit 2
fi
# Guard check hook for manual verification: stop after the guard.
if [ "${SPOTTER_TEST_GUARD_ONLY:-}" = "1" ]; then echo "guard ok"; exit 0; fi
DERIVED="${SPOTTER_DERIVED_DATA:-$(mktemp -d "${TMPDIR:-/tmp}/spotter-derived.XXXXXX")}"

if [ -f SpotterKit/Package.swift ]; then
  swift test --package-path SpotterKit
else
  echo "SpotterKit/Package.swift not found; skipping package tests."
fi

if [ -d Spotter.xcodeproj ]; then
  xcodebuild -project Spotter.xcodeproj -scheme Spotter \
    -destination "$DESTINATION" -derivedDataPath "$DERIVED" build
else
  echo "Spotter.xcodeproj not found; skipping xcodebuild."
fi

if [ -d Spotter.xcodeproj ] && [ -d SpotterTests ]; then
  test_status=0
  if xcodebuild test -project Spotter.xcodeproj -scheme Spotter \
    -destination "$DESTINATION" -derivedDataPath "$DERIVED" \
    -parallel-testing-enabled NO -disable-concurrent-destination-testing \
    -only-testing:SpotterTests; then
    test_status=0
  else
    test_status=$?
  fi

  app="$DERIVED/Build/Products/Debug-iphonesimulator/Spotter.app"
  mirror_status=0
  if [ -d "$app" ]; then
    # In-place upgrade on the owner's simulator (keeps data); never the test bundle, no launch.
    xcrun simctl install "$OWNER_SIM" "$app" || mirror_status=$?
  else
    echo "error: built app not found at $app; cannot mirror to the owner simulator." >&2
    mirror_status=1
  fi

  if [ "$test_status" -ne 0 ]; then exit "$test_status"; fi
  if [ "$mirror_status" -ne 0 ]; then
    echo "error: tests passed but mirroring the app to the owner simulator failed ($mirror_status)." >&2
    exit "$mirror_status"
  fi
fi
