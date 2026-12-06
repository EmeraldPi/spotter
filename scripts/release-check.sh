#!/usr/bin/env bash
# Release recipe: builds Release for the agent simulator and verifies hygiene. Exits 0 only if every check passes.
# Usage: scripts/release-check.sh [derived-data-dir]
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"

AGENT_UDID="0F9489BB-B851-4084-BD4B-AD441DFB84C5"
D="${1:-$(mktemp -d "${TMPDIR:-/tmp}/spotter-release.XXXXXX")}"
TV_UDID="8D12AB7B-BBAA-418F-BE22-3F2A0879688C"
APP="$D/Build/Products/Release-iphonesimulator/Spotter.app"
TVAPP="$D/Build/Products/Release-appletvsimulator/SpotterTV.app"
FAILED=0

pass() { echo "PASS $1"; }
fail() { echo "FAIL $1${2:+ ($2)}"; FAILED=1; }


DEMO_PATTERN='SpotterDemoContent|SpotterUnitTestHost|SpotterInitialTab|SpotterInitialDay|SpotterOpenGame|SpotterOpenSourceEditor|SpotterInitialStreamKind|SpotterPhase5Demo|SpotterPlaybackDemo|SpotterMultiviewDemo|SpotterProgressDemo|SpotterChromeRevealDemo|Phase5PreviewData|GhostGuardPreview|SpotterSurfaceSpike|SpotterSurfaceSpikeTiles|TVSurfaceSpike|SpotterEmptyLibrary|SpotterOfflineSchedule|SpotterNoLogos|SpotterSyncDemo|SyncPreviewData'
EXPECTED_FW="AetherLibavcodec.framework
AetherLibavfilter.framework
AetherLibavformat.framework
AetherLibavutil.framework
AetherLibdav1d.framework
AetherLibswresample.framework
AetherLibswscale.framework
AetherLibzimg.framework
AetherLibzvbi.framework"
LIC_SRC="SpotterKit/Sources/SpotterAbout/Resources/Licenses"

# Each check_* takes the built app (and binary name) and prints PASS/FAIL under <prefix><name>; returns 0 on PASS.
check_fixtures() { # <app> <label>
  if [ -z "$(find "$1" \( -name header-nba.json -o -name header-soccer-discovery.json \))" ]; then pass "$2"; else fail "$2"; fi
}
check_manifests() {
  if plutil -lint "$1/PrivacyInfo.xcprivacy" >/dev/null 2>&1 \
    && [ -f "$1/AetherEngine_AetherEngine.bundle/PrivacyInfo.xcprivacy" ]; then pass "$2"; else fail "$2"; fi
}
check_demo_strings() { # <app> <binary> <label>
  if [ -z "$(find "$1" -name '*.debug.dylib')" ] \
    && ! strings -a "$1/$2" | grep -E "$DEMO_PATTERN" >/dev/null; then pass "$3"; else fail "$3"; fi
}
check_ffmpeg() {
  if [ "$(ls "$1/Frameworks" | sort)" = "$EXPECTED_FW" ]; then pass "$2"; else fail "$2"; fi
}
check_licenses() {
  local lic="$1/SpotterKit_SpotterAbout.bundle" ok=1 f
  [ "$(find "$lic" -name '*.txt' | wc -l | tr -d ' ')" = "9" ] || ok=0
  while IFS= read -r f; do
    cmp -s "$f" "$LIC_SRC/$(basename "$f")" || ok=0
  done < <(find "$lic" -name '*.txt')
  if [ "$ok" = 1 ]; then pass "$2"; else fail "$2"; fi
}
check_tv_plist() {
  local plist="$1/Info.plist" ok=1
  [ "$(plutil -extract CFBundleIdentifier raw "$plist" 2>/dev/null)" = "com.emeraldpi.spotter" ] || ok=0
  [ "$(plutil -extract UIDeviceFamily json -o - "$plist" 2>/dev/null)" = "[3]" ] || ok=0
  [ "$(plutil -extract MinimumOSVersion raw "$plist" 2>/dev/null)" = "26.0" ] || ok=0
  [ "$(plutil -extract NSAppTransportSecurity.NSAllowsArbitraryLoads raw "$plist" 2>/dev/null)" = "true" ] || ok=0
  [ "$(plutil -extract CFBundleDisplayName raw "$plist" 2>/dev/null)" = "Spotter" ] || ok=0
  [ "$(plutil -extract UIUserInterfaceStyle raw "$plist" 2>/dev/null)" = "Automatic" ] || ok=0
  if [ "$ok" = 1 ]; then pass "$2"; else fail "$2"; fi
}

check_entitlements_files() { # <label> <ios entitlements> <tvos entitlements> — both hold EXACTLY the four
  # sync keys plus aps-environment (App Store validation requires it on any app containing icloud-services:
  # CloudKit needs it internally; the app registers no push). iOS gained it when TestFlight subscription saves
  # failed with invalidArguments while dev builds (Xcode-injected development APS) succeeded.
  local label="$1"; shift
  if python3 -I - "$@" <<'PY2'
import plistlib, sys
base = {
    "aps-environment": "development",
    "com.apple.developer.ubiquity-kvstore-identifier": "$(TeamIdentifierPrefix)com.emeraldpi.spotter",
    "com.apple.developer.icloud-container-identifiers": ["iCloud.com.emeraldpi.spotter"],
    "com.apple.developer.icloud-services": ["CloudKit"],
    "keychain-access-groups": ["$(AppIdentifierPrefix)com.emeraldpi.spotter"],
}
want_tv = dict(base)
ios, tvos = sys.argv[1], sys.argv[2]
with open(ios, "rb") as f:
    got_ios = plistlib.load(f)
with open(tvos, "rb") as f:
    got_tv = plistlib.load(f)
assert got_ios == base, "%s: %r" % (ios, got_ios)
assert got_tv == want_tv, "%s: %r" % (tvos, got_tv)
PY2
  then pass "$label"; else fail "$label"; fi
}
check_entitlements_build_settings() { # <label> — both app targets point CODE_SIGN_ENTITLEMENTS at their file in Debug AND Release
  local ok=1 t want c
  for t in Spotter:Spotter/Spotter.entitlements SpotterTV:SpotterTV/SpotterTV.entitlements; do
    want="${t#*:}"
    for c in Debug Release; do
      [ "$(xcodebuild -project Spotter.xcodeproj -scheme "${t%%:*}" -configuration "$c" -showBuildSettings 2>/dev/null \
          | sed -n 's/^ *CODE_SIGN_ENTITLEMENTS = //p' | sort -u)" = "$want" ] || ok=0
    done
  done
  if [ "$ok" = 1 ]; then pass "$1"; else fail "$1"; fi
}

# Probe hook for negative tests (no build): SPOTTER_RELEASE_CHECK_PROBE="demo-strings <app> <binary>"
if [ -n "${SPOTTER_RELEASE_CHECK_PROBE:-}" ]; then
  read -r kind probe_app probe_bin <<<"$SPOTTER_RELEASE_CHECK_PROBE"
  case "$kind" in
    demo-strings) check_demo_strings "$probe_app" "$probe_bin" "probe-demo-strings" ;;
    entitlements-files) check_entitlements_files "probe-entitlements-files" "$probe_app" "$probe_bin" ;;
    *) echo "unknown probe '$kind'" >&2; exit 2 ;;
  esac
  exit "$FAILED"
fi

xcodebuild -project Spotter.xcodeproj -scheme Spotter -configuration Release \
  -destination "platform=iOS Simulator,id=$AGENT_UDID" -derivedDataPath "$D" build >"$D/release-build.log" 2>&1 \
  || { echo "Release build failed; see $D/release-build.log"; tail -30 "$D/release-build.log"; exit 1; }


xcodebuild -project Spotter.xcodeproj -scheme SpotterTV -configuration Release \
  -destination "platform=tvOS Simulator,id=$TV_UDID" -derivedDataPath "$D" build >"$D/release-build-tv.log" 2>&1 \
  || { echo "tvOS Release build failed; see $D/release-build-tv.log"; tail -30 "$D/release-build-tv.log"; exit 1; }

check_fixtures "$APP" fixtures
check_manifests "$APP" manifests
check_demo_strings "$APP" Spotter demo-strings
UNCOVERED=""
while IFS= read -r flag; do
  name="${flag//\"/}"; name="${name#-}"
  if ! echo "$name" | grep -E "^($DEMO_PATTERN)$" >/dev/null; then UNCOVERED="$UNCOVERED $name"; fi
done < <(grep -rhoE '"-Spotter[A-Za-z0-9]+"' Spotter SpotterTV | sort -u)
if [ -z "$UNCOVERED" ]; then pass demo-strings-list; else fail demo-strings-list "uncovered:$UNCOVERED"; fi
check_ffmpeg "$APP" ffmpeg-set
check_licenses "$APP" licenses

# 6. lockfiles
if python3 -I - SpotterKit/Package.resolved Spotter.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved <<'PY'
import json, sys
def load(p):
    d = json.load(open(p))
    pins = d["pins"] if "pins" in d else d["object"]["pins"]
    out = set()
    for pin in pins:
        st = pin["state"]
        out.add((pin.get("identity") or pin["package"].lower(), pin.get("location") or pin["repositoryURL"],
                 st.get("version"), st["revision"]))
    return out
a, b = load(sys.argv[1]), load(sys.argv[2])
assert a == b, "lockfiles differ: %r" % (a ^ b)
want = {"aetherengine": ("7.70.0", "3cfe848"), "ffmpegbuild": ("3.15.0", "d445e6d"),
        "libdovi": ("2.2.0", "caff700"), "smbclient": ("0.3.1", "e636c2b")}
seen = {}
for ident, _loc, ver, rev in a:
    if ident.lower() in want:
        seen[ident.lower()] = (ver, rev)
for k, (ver, rev) in want.items():
    assert k in seen, "missing " + k
    assert seen[k][0] == ver and seen[k][1].startswith(rev), "%s pin mismatch: %r" % (k, seen[k])
PY
then pass lockfiles; else fail lockfiles; fi

# 7. no-debug-parsers: compile and RUN assertion programs outside the repo.
T="$(mktemp -d "${TMPDIR:-/tmp}/spotter-parsers.XXXXXX")"
cat >"$T/main.swift" <<'SWIFT'
var cases = 0
var nonNil = 0
for s in Phase5DemoScenario.allCases {
    cases += 1
    if InitialPhase5Argument.parse(["-SpotterDemoContent", "-SpotterPhase5Demo", s.rawValue]) != nil { nonNil += 1 }
}
for s in PlaybackDemoScenario.allCases {
    cases += 1
    if InitialPlaybackArgument.parse(["-SpotterDemoContent", "-SpotterPlaybackDemo", s.rawValue]) != nil { nonNil += 1 }
}
for s in MultiviewDemoScenario.allCases {
    cases += 1
    if InitialMultiviewArgument.parse(["-SpotterDemoContent", "-SpotterMultiviewDemo", s.rawValue]) != nil { nonNil += 1 }
}
print("cases: \(cases)")
print("non-nil: \(nonNil)")
print("failures: \(CommandLine.arguments.contains("--expect-debug") ? cases - nonNil : nonNil)")
SWIFT
PARSER_FILES=(Spotter/App/InitialPhase5Argument.swift Spotter/App/Phase5DemoScenario.swift
  Spotter/App/InitialPlaybackArgument.swift Spotter/App/PlaybackDemoScenario.swift
  Spotter/App/InitialMultiviewArgument.swift Spotter/App/MultiviewDemoScenario.swift)
PARSER_OK=0
if xcrun swiftc -o "$T/check" "$T/main.swift" "${PARSER_FILES[@]/#/$ROOT/}" >"$T/build.log" 2>&1; then
  OUT="$("$T/check")" || true
  if echo "$OUT" | grep -qx 'failures: 0' && ! echo "$OUT" | grep -qx 'cases: 0'; then PARSER_OK=1; fi
fi
if [ "$PARSER_OK" = 1 ]; then pass no-debug-parsers; else fail no-debug-parsers; fi
SANITY_OK=0
if xcrun swiftc -D DEBUG -o "$T/check-debug" "$T/main.swift" "${PARSER_FILES[@]/#/$ROOT/}" >"$T/build-debug.log" 2>&1; then
  OUT="$("$T/check-debug" --expect-debug)" || true
  if echo "$OUT" | grep -qx 'failures: 0' && ! echo "$OUT" | grep -qx 'cases: 0'; then SANITY_OK=1; fi
fi
if [ "$SANITY_OK" = 1 ]; then pass no-debug-parsers-sanity; else fail no-debug-parsers-sanity; fi
rm -rf "$T"

check_fixtures "$TVAPP" tv-fixtures
check_manifests "$TVAPP" tv-manifests
check_demo_strings "$TVAPP" SpotterTV tv-demo-strings
check_ffmpeg "$TVAPP" tv-ffmpeg-set
check_licenses "$TVAPP" tv-licenses
check_tv_plist "$TVAPP" tv-plist

# iCloud sync (Task 10). Simulator builds carry entitlements only as simulated, so the SIGNED-archive check (effective KVS
# identifier + CloudKit container on both targets, matching Cloud-managed profiles) is an owner check on the Xcode Cloud build.
check_entitlements_files entitlements-files Spotter/Spotter.entitlements SpotterTV/SpotterTV.entitlements
check_entitlements_build_settings entitlements-build-settings

exit "$FAILED"
