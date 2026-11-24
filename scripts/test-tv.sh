#!/usr/bin/env bash
# tvOS build + hosted unit tests on the agent Apple TV simulator ONLY. Never mirrors or installs elsewhere.
# Fails closed: build/test failure, unreadable result bundle, zero executions, any failure, any skip,
# or a missing required suite all exit non-zero.
set -euo pipefail

cd "$(dirname "$0")/.."

TV_UDID="8D12AB7B-BBAA-418F-BE22-3F2A0879688C"
CANONICAL="platform=tvOS Simulator,id=$TV_UDID"
DESTINATION="${SPOTTER_TV_TEST_DESTINATION:-$CANONICAL}"
# Allowlist: the canonical destination, byte for byte. Names, `booted`, other UDIDs, lowercase or extra flags are refused.
if [ "$DESTINATION" != "$CANONICAL" ]; then
  echo "error: refusing destination '$DESTINATION'; only '$CANONICAL' (the agent Apple TV simulator) is allowed." >&2
  exit 2
fi
if [ "${SPOTTER_TV_TEST_GUARD_ONLY:-}" = "1" ]; then echo "guard ok"; exit 0; fi

DERIVED="${SPOTTER_DERIVED_DATA:-$(mktemp -d "${TMPDIR:-/tmp}/spotter-tv-derived.XXXXXX")}"
mkdir -p "$DERIVED/results"

xcodebuild -project Spotter.xcodeproj -scheme SpotterTV \
  -destination "$DESTINATION" -derivedDataPath "$DERIVED" build

# summarize <bundle> <label> <required-suite>...  (prints "<label>: passed=P failed=F skipped=S"; exit 1 on any gate failure)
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
def walk(n):
    ty = n.get("nodeType")
    if ty == "Test Case": cases.append(n)
    if ty == "Test Suite": suites.add(n.get("name"))
    for c in n.get("children", []): walk(c)
for n in tree.get("testNodes", []): walk(n)
execs = []
for c in cases:
    args = [x for x in c.get("children", []) if x.get("nodeType") == "Arguments"]
    execs.extend(args if args else [c])
r = [x.get("result") for x in execs]
p, f, s = r.count("Passed"), r.count("Failed"), r.count("Skipped")
print(f"{label}: passed={p} failed={f} skipped={s} (functions={len(cases)} executions={len(execs)})")
bad = False
if p + f == 0: print(f"{label}: FAIL zero executed tests"); bad = True
if f > 0: print(f"{label}: FAIL {f} failed"); bad = True
if s > 0: print(f"{label}: FAIL {s} skipped (skipped is not green)"); bad = True
if len(execs) != p + f + s: print(f"{label}: FAIL {len(execs) - p - f - s} executions neither passed, failed nor skipped"); bad = True
for need in required:
    if need not in suites: print(f"{label}: FAIL required suite missing: {need}"); bad = True
sys.exit(1 if bad else 0)
PY
}

# run_scheme <scheme> <only-testing> <label> <required-suite>...
run_scheme() {
  local scheme="$1" only="$2" label="$3"; shift 3
  local bundle="$DERIVED/results/$label.$(date +%s).xcresult" status=0
  xcodebuild test -project Spotter.xcodeproj -scheme "$scheme" \
    -destination "$DESTINATION" -derivedDataPath "$DERIVED" \
    -parallel-testing-enabled NO -disable-concurrent-destination-testing \
    -resultBundlePath "$bundle" -only-testing:"$only" || status=$?
  local sum=0
  summarize "$bundle" "$label" "$@" || sum=$?
  if [ "$status" -ne 0 ]; then exit "$status"; fi
  if [ "$sum" -ne 0 ]; then exit "$sum"; fi
}

run_scheme SpotterTV "${SPOTTER_TV_ONLY_TESTING:-SpotterTVTests}" tv-unit TVBundleTests PrivacyManifestTests

if [ "${SPOTTER_TV_SKIP_UI:-}" = "1" ]; then
  echo "tv-ui: SKIPPED (not green)"
else
  run_scheme SpotterTVUI "${SPOTTER_TV_UI_ONLY_TESTING:-SpotterTVUITests}" tv-ui TVShellUITests
fi
