#!/usr/bin/env bash
# Phase 7E: runs ONE gated assistive-setting UI test (voiceover | reduce-motion | differentiate-without-color) on the agent Apple TV
# simulator ONLY, with the setting switched on for the run and independently restored afterwards.
#
# Safety (review Q5):
#   * the three preference keys are snapshotted FIRST (value or absent); the restore trap is registered BEFORE anything is changed
#   * the effective OS-level state is OBSERVED by a UI-test process before the run and again after the restore
#   * a setting already on at the start, an unconfirmed write, a failed run or an unconfirmed restore is reported and exits non-zero;
#     after any uncertain state STOP: do not start another run until the TV simulator is inspected.
# Usage: scripts/test-tv-assistive.sh <setting> [derived-data-dir]
set -uo pipefail
cd "$(dirname "$0")/.."

TV_UDID="8D12AB7B-BBAA-418F-BE22-3F2A0879688C"
DESTINATION="platform=tvOS Simulator,id=$TV_UDID"
SETTING="${1:-}"
DERIVED="${2:-$(mktemp -d "${TMPDIR:-/tmp}/spotter-tv-assistive.XXXXXX")}"
DOMAIN="com.apple.Accessibility"

case "$SETTING" in
  voiceover) KEY="VoiceOverTouchEnabled"; METHOD="testVoiceOver" ;;
  reduce-motion) KEY="ReduceMotionEnabled"; METHOD="testReduceMotion" ;;
  differentiate-without-color) KEY="DifferentiateWithoutColor"; METHOD="testDifferentiateWithoutColor" ;;
  *) echo "error: setting must be voiceover | reduce-motion | differentiate-without-color (got '$SETTING')" >&2; exit 2 ;;
esac
ALL_SETTINGS=(voiceover reduce-motion differentiate-without-color)
ALL_KEYS=(VoiceOverTouchEnabled ReduceMotionEnabled DifferentiateWithoutColor)

sim_state=$(xcrun simctl list devices | grep "$TV_UDID" || true)
case "$sim_state" in *"(Booted)"*) ;; *) echo "error: the agent Apple TV $TV_UDID is not booted" >&2; exit 2 ;; esac

defaults_read() { xcrun simctl spawn "$TV_UDID" defaults read "$DOMAIN" "$1" 2>/dev/null; }
INITIAL=()   # one entry per key: "absent" or the raw value read
for i in 0 1 2; do
  if v=$(defaults_read "${ALL_KEYS[$i]}"); then INITIAL+=("$v"); else INITIAL+=("absent"); fi
done
echo "snapshot: ${ALL_KEYS[0]}=${INITIAL[0]} ${ALL_KEYS[1]}=${INITIAL[1]} ${ALL_KEYS[2]}=${INITIAL[2]}"
EXPECT=""
for i in 0 1 2; do
  on=0; [ "${INITIAL[$i]}" = "1" ] && on=1
  EXPECT="$EXPECT${EXPECT:+ }${ALL_SETTINGS[$i]}=$on"
done
for i in 0 1 2; do
  if [ "${INITIAL[$i]}" = "1" ]; then echo "error: ${ALL_KEYS[$i]} is already ON at the start (uncertain state); refusing to run." >&2; exit 3; fi
done

restored_ok=1
restore_all() {
  for i in 0 1 2; do
    if [ "${INITIAL[$i]}" = "absent" ]; then
      xcrun simctl spawn "$TV_UDID" defaults delete "$DOMAIN" "${ALL_KEYS[$i]}" >/dev/null 2>&1 || true
    else
      v="YES"; [ "${INITIAL[$i]}" = "0" ] && v="NO"
      xcrun simctl spawn "$TV_UDID" defaults write "$DOMAIN" "${ALL_KEYS[$i]}" -bool "$v" >/dev/null 2>&1 || true
    fi
  done
  restored_ok=1
  for i in 0 1 2; do
    if now=$(defaults_read "${ALL_KEYS[$i]}"); then :; else now="absent"; fi
    if [ "$now" != "${INITIAL[$i]}" ]; then restored_ok=0; echo "RESTORE FAILED: ${ALL_KEYS[$i]} is '$now', was '${INITIAL[$i]}'" >&2; fi
  done
}
trap 'restore_all' EXIT          # registered before the first mutation; also covers early exits and failures
trap 'exit 130' INT TERM

# xcodebuild one gated method; prints the executions summary; returns non-zero unless exactly one execution passed.
run_method() {  # <setting-env> <method> <extra-env-assignment-or-empty>
  local env_setting="$1" method="$2" expect="$3" bundle="$DERIVED/results/$2.$(date +%s).xcresult" status=0
  mkdir -p "$DERIVED/results"
  env "TEST_RUNNER_SPOTTER_AT_SETTING=$env_setting" ${expect:+"TEST_RUNNER_SPOTTER_AT_EXPECT=$expect"} \
    xcodebuild test -project Spotter.xcodeproj -scheme SpotterTVUI -destination "$DESTINATION" -derivedDataPath "$DERIVED" \
      -parallel-testing-enabled NO -disable-concurrent-destination-testing -resultBundlePath "$bundle" \
      -only-testing:"SpotterTVUITests/TVAssistiveSettingsUITests/$method" > "$DERIVED/results/$method.log" 2>&1 || status=$?
  echo "result bundle: $bundle (xcodebuild exit $status)"
  python3 -I - "$bundle" "$method" <<'PY' || return 1
import json, subprocess, sys
bundle, name = sys.argv[1], sys.argv[2]
try:
    tree = json.loads(subprocess.check_output(["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", bundle], stderr=subprocess.DEVNULL))
except Exception as e:
    print(f"{name}: FAIL result bundle unreadable ({e.__class__.__name__})"); sys.exit(1)
cases = []
def walk(n):
    if n.get("nodeType") == "Test Case": cases.append(n)
    for c in n.get("children", []): walk(c)
for n in tree.get("testNodes", []): walk(n)
res = [c.get("result") for c in cases if c.get("name") == f"{name}()"]
print(f"{name}: executions={len(res)} results={res}")
sys.exit(0 if res == ["Passed"] else 1)
PY
  [ "$status" -eq 0 ]
}

overall=0
echo "== observe the INITIAL effective state ($EXPECT)"
run_method observe testObservedStateMatchesTheSnapshot "$EXPECT" || { echo "BLOCKED: the initial effective state is not what the snapshot says"; exit 4; }

echo "== switch $SETTING ON ($KEY)"
xcrun simctl spawn "$TV_UDID" defaults write "$DOMAIN" "$KEY" -bool YES
if [ "$(defaults_read "$KEY" || echo absent)" != "1" ]; then echo "BLOCKED: $KEY did not read back as 1 after the write"; exit 4; fi
echo "read-back: $KEY=1"

echo "== run $METHOD"
run_method "$SETTING" "$METHOD" "" || overall=1

echo "== restore and verify"
restore_all
if [ "$restored_ok" -ne 1 ]; then echo "BLOCKED: restoration NOT confirmed; STOP and inspect the TV simulator"; exit 4; fi
echo "restored (read-back equals the snapshot)"
run_method observe testObservedStateMatchesTheSnapshot "$EXPECT" || { echo "BLOCKED: the effective state after the restore differs from the snapshot"; exit 4; }
[ "$overall" -eq 0 ] && echo "tv-assistive[$SETTING]: PASS (1 execution; setting effective; restored)" || echo "tv-assistive[$SETTING]: FAIL (restored; see $DERIVED/results)"
exit "$overall"
