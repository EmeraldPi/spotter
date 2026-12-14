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
mkdir -p "$DERIVED/results"

# summarize/run_scheme mirror scripts/test-tv.sh: the ios-ui leg fails closed on an unreadable
# result bundle, zero executions, any failure or skip, or a missing required case.
summarize() {
  local bundle="$1" label="$2"; shift 2
  python3 -I - "$bundle" "$label" "$@" <<'PY'
import json, subprocess, sys
bundle, label, required = sys.argv[1], sys.argv[2], sys.argv[3:]
try:
    out = subprocess.check_output(["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", bundle], stderr=subprocess.DEVNULL)
    tree = json.loads(out)
except Exception as e:
    print(f"{label}: FAIL result bundle unreadable ({e.__class__.__name__})"); sys.exit(1)
cases, suites = [], set()
def walk(n, suite=None):
    ty = n.get("nodeType")
    if ty == "Test Suite": suite = n.get("name"); suites.add(suite)
    if ty == "Test Case": cases.append((suite, n))
    for c in n.get("children", []): walk(c, suite)
for n in tree.get("testNodes", []): walk(n)
def executions(case):
    args = [x for x in case.get("children", []) if x.get("nodeType") == "Arguments"]
    return args if args else [case]
execs = [x for _, c in cases for x in executions(c)]
r = [x.get("result") for x in execs]
p, f, s = r.count("Passed"), r.count("Failed"), r.count("Skipped")
print(f"{label}: passed={p} failed={f} skipped={s} (functions={len(cases)} executions={len(execs)})")
bad = False
if p + f == 0: print(f"{label}: FAIL zero executed tests"); bad = True
if f > 0: print(f"{label}: FAIL {f} failed"); bad = True
if s > 0: print(f"{label}: FAIL {s} skipped (skipped is not green)"); bad = True
if len(execs) != p + f + s: print(f"{label}: FAIL {len(execs) - p - f - s} executions neither passed, failed nor skipped"); bad = True
# Required identities: "Suite/function()=N" means that case must exist with exactly N executions, all passed.
for need in required:
    ident, _, count = need.rpartition("=")
    suite, _, name = ident.partition("/")
    found = [c for su, c in cases if su == suite and c.get("name") == name]
    if not found:
        print(f"{label}: FAIL required case missing: {ident}"); bad = True; continue
    ex = executions(found[0])
    if len(ex) != int(count) or any(x.get("result") != "Passed" for x in ex):
        print(f"{label}: FAIL {ident}: expected {count} passed executions, found {len(ex)} ({[x.get('result') for x in ex]})"); bad = True
sys.exit(1 if bad else 0)
PY
}

# run_scheme <scheme> <only-testing> <label> <Suite/function()=executions>...
run_scheme() {
  local scheme="$1" only="$2" label="$3"; shift 3
  local bundle="$DERIVED/results/$label.$(date +%s).xcresult" status=0
  xcodebuild test -project Spotter.xcodeproj -scheme "$scheme" \
    -destination "$DESTINATION" -derivedDataPath "$DERIVED" \
    -parallel-testing-enabled NO -disable-concurrent-destination-testing \
    -resultBundlePath "$bundle" -only-testing:"$only" ${RUN_SCHEME_EXTRA[@]+"${RUN_SCHEME_EXTRA[@]}"} || status=$?
  local sum=0
  summarize "$bundle" "$label" "$@" || sum=$?
  if [ "$status" -ne 0 ]; then exit "$status"; fi
  if [ "$sum" -ne 0 ]; then exit "$sum"; fi
}

IOS_UI_REQUIRED=(
  "PlayerUITests/testPlayerAppearsWithControls()=1"
  "PlayerUITests/testSubtitlesPickerChangesValue()=1"
  "PlayerUITests/testAudioPickerChangesValue()=1"
  "PlayerUITests/testStreamInfoSheetStaysOpenPastChromeFade()=1"
  "PlayerUITests/testChromeFadesAndTapReshows()=1"
  "PlayerUITests/testAirPlayMovableNoticeShowsShowOnAirPlay()=1"
)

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

  if [ "${SPOTTER_IOS_SKIP_UI:-}" = "1" ]; then
    echo "ios-ui: SKIPPED (not green)"
    exit 1
  fi
  if [ ! -d SpotterUITests ]; then
    echo "ios-ui: FAIL SpotterUITests/ missing"
    exit 1
  fi
  run_scheme SpotterUI "${SPOTTER_UI_ONLY_TESTING:-SpotterUITests}" ios-ui "${IOS_UI_REQUIRED[@]}"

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
