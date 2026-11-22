#!/usr/bin/env bash
# Release recipe: builds Release for the agent simulator and verifies hygiene. Exits 0 only if every check passes.
# Usage: scripts/release-check.sh [derived-data-dir]
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT="$PWD"

AGENT_UDID="0F9489BB-B851-4084-BD4B-AD441DFB84C5"
D="${1:-$(mktemp -d "${TMPDIR:-/tmp}/spotter-release.XXXXXX")}"
APP="$D/Build/Products/Release-iphonesimulator/Spotter.app"
FAILED=0

pass() { echo "PASS $1"; }
fail() { echo "FAIL $1${2:+ ($2)}"; FAILED=1; }

xcodebuild -project Spotter.xcodeproj -scheme Spotter -configuration Release \
  -destination "platform=iOS Simulator,id=$AGENT_UDID" -derivedDataPath "$D" build >"$D/release-build.log" 2>&1 \
  || { echo "Release build failed; see $D/release-build.log"; tail -30 "$D/release-build.log"; exit 1; }

# 1. fixtures
if [ -z "$(find "$APP" \( -name header-nba.json -o -name header-soccer-discovery.json \))" ]; then
  pass fixtures
else
  fail fixtures
fi

# 2. manifests
if plutil -lint "$APP/PrivacyInfo.xcprivacy" >/dev/null 2>&1 \
  && [ -f "$APP/AetherEngine_AetherEngine.bundle/PrivacyInfo.xcprivacy" ]; then
  pass manifests
else
  fail manifests
fi

# 3. demo-strings
DEMO_PATTERN='SpotterDemoContent|SpotterUnitTestHost|SpotterInitialTab|SpotterInitialDay|SpotterOpenGame|SpotterOpenSourceEditor|SpotterInitialStreamKind|SpotterPhase5Demo|SpotterPlaybackDemo|SpotterMultiviewDemo|SpotterProgressDemo|SpotterChromeRevealDemo|Phase5PreviewData|GhostGuardPreview'
if [ -z "$(find "$APP" -name '*.debug.dylib')" ] \
  && ! strings -a "$APP/Spotter" | grep -E "$DEMO_PATTERN" >/dev/null; then
  pass demo-strings
else
  fail demo-strings
fi
UNCOVERED=""
while IFS= read -r flag; do
  name="${flag//\"/}"; name="${name#-}"
  if ! echo "$name" | grep -E "^($DEMO_PATTERN)$" >/dev/null; then UNCOVERED="$UNCOVERED $name"; fi
done < <(grep -rhoE '"-Spotter[A-Za-z0-9]+"' Spotter | sort -u)
if [ -z "$UNCOVERED" ]; then pass demo-strings-list; else fail demo-strings-list "uncovered:$UNCOVERED"; fi

# 4. ffmpeg-set
EXPECTED_FW="AetherLibavcodec.framework
AetherLibavfilter.framework
AetherLibavformat.framework
AetherLibavutil.framework
AetherLibdav1d.framework
AetherLibswresample.framework
AetherLibswscale.framework
AetherLibzimg.framework
AetherLibzvbi.framework"
if [ "$(ls "$APP/Frameworks" | sort)" = "$EXPECTED_FW" ]; then pass ffmpeg-set; else fail ffmpeg-set; fi

# 5. licenses
LIC="$APP/SpotterKit_SpotterAbout.bundle"
SRC="SpotterKit/Sources/SpotterAbout/Resources/Licenses"
LIC_OK=1
[ "$(find "$LIC" -name '*.txt' | wc -l | tr -d ' ')" = "9" ] || LIC_OK=0
while IFS= read -r f; do
  cmp -s "$f" "$SRC/$(basename "$f")" || LIC_OK=0
done < <(find "$LIC" -name '*.txt')
if [ "$LIC_OK" = 1 ]; then pass licenses; else fail licenses; fi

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

exit "$FAILED"
