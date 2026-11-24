#!/usr/bin/env bash
# Clean-install capture on the dedicated agent simulator ONLY (hard-coded UDID, no override).
# usage: SPOTTER_APP=<Debug Spotter.app> scripts/agent-capture.sh <out.png> [--appearance light|dark]
#          [--content-size <simctl size>] [--wait <seconds, default 5>] [--describe <out.json>] -- <launch args...>
#        SPOTTER_APP=<Debug SpotterTV.app> scripts/agent-capture.sh <out.png> --tv [--wait <s>] -- <launch args...>
#          (--tv: the agent Apple TV simulator ONLY; <out.png> is a 1920 px-wide downscale of the 3840x2160 capture)
set -euo pipefail

UDID="0F9489BB-B851-4084-BD4B-AD441DFB84C5"
BUNDLE="com.emeraldpi.spotter"

[ $# -ge 1 ] || { echo "usage: agent-capture.sh <out.png> [opts] -- <launch args>" >&2; exit 2; }
OUT="$1"; shift
TV_UDID="8D12AB7B-BBAA-418F-BE22-3F2A0879688C"
# Phase 7 Task 3 probe results on tvOS 27.2: `idb ui describe-all` exits 1 and `simctl ui appearance` is unsupported.
TV_DESCRIBE=0
TV_APPEARANCE=0
APPEARANCE=""; SIZE=""; WAIT=5; DESCRIBE=""; TV=0
while [ $# -gt 0 ]; do
  case "$1" in
    --appearance) APPEARANCE="$2"; shift 2 ;;
    --content-size) SIZE="$2"; shift 2 ;;
    --wait) WAIT="$2"; shift 2 ;;
    --describe) DESCRIBE="$2"; shift 2 ;;
    --tv) TV=1; shift ;;
    --) shift; break ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
: "${SPOTTER_APP:?set SPOTTER_APP to the Debug Spotter.app}"

if [ "$TV" = 1 ]; then
  # Validate before any terminate/uninstall/install; every failure exits 2 with no device change.
  [ -z "$SIZE" ] || { echo "error: --content-size is not supported with --tv" >&2; exit 2; }
  [ -z "$DESCRIBE" ] || [ "$TV_DESCRIBE" = 1 ] || { echo "error: --describe is not supported on tvOS (idb describe-all unavailable)" >&2; exit 2; }
  [ -z "$APPEARANCE" ] || [ "$TV_APPEARANCE" = 1 ] || { echo "error: --appearance is not supported on tvOS (simctl ui appearance unsupported)" >&2; exit 2; }
  case "$SPOTTER_APP" in */SpotterTV.app) ;; *) echo "error: SPOTTER_APP must end in /SpotterTV.app" >&2; exit 2 ;; esac
  [ -f "$SPOTTER_APP/Info.plist" ] || { echo "error: no Info.plist in $SPOTTER_APP" >&2; exit 2; }
  [ "$(plutil -extract CFBundleIdentifier raw "$SPOTTER_APP/Info.plist" 2>/dev/null)" = "$BUNDLE" ] \
    || { echo "error: CFBundleIdentifier is not $BUNDLE" >&2; exit 2; }
  [ "$(plutil -extract DTPlatformName raw "$SPOTTER_APP/Info.plist" 2>/dev/null)" = "appletvsimulator" ] \
    || { echo "error: DTPlatformName is not appletvsimulator" >&2; exit 2; }
  xcrun simctl boot "$TV_UDID" 2>/dev/null || true
  xcrun simctl list devices -j | python3 -I -c '
import json, sys
u = sys.argv[1]
for runtime, devices in json.load(sys.stdin)["devices"].items():
    for d in devices:
        if d["udid"] == u:
            sys.exit(0 if "tvOS" in runtime and d["state"] == "Booted" else 1)
sys.exit(1)' "$TV_UDID" || { echo "error: $TV_UDID is not a booted tvOS simulator" >&2; exit 2; }
  xcrun simctl terminate "$TV_UDID" "$BUNDLE" 2>/dev/null || true
  xcrun simctl uninstall "$TV_UDID" "$BUNDLE" 2>/dev/null || true
  xcrun simctl install "$TV_UDID" "$SPOTTER_APP"
  xcrun simctl launch "$TV_UDID" "$BUNDLE" "$@" >/dev/null
  sleep "$WAIT"
  mkdir -p "$(dirname "$OUT")"
  FULL="${SPOTTER_CAPTURE_FULLRES_DIR:-${TMPDIR:-/tmp}/spotter-tv-fullres}"
  mkdir -p "$FULL"
  FULLFILE="$FULL/$(basename "$OUT")"
  xcrun simctl io "$TV_UDID" screenshot "$FULLFILE" >/dev/null 2>&1
  sips -Z 1920 "$FULLFILE" --out "$OUT" >/dev/null
  echo "full-res: $FULLFILE $(sips -g pixelWidth -g pixelHeight "$FULLFILE" | awk '/pixel/{printf "%s ", $2}')"
  echo "committed (downscaled): $OUT $(sips -g pixelWidth -g pixelHeight "$OUT" | awk '/pixel/{printf "%s ", $2}')"
  exit 0
fi

xcrun simctl boot "$UDID" 2>/dev/null || true
[ -z "$APPEARANCE" ] || xcrun simctl ui "$UDID" appearance "$APPEARANCE"
[ -z "$SIZE" ] || xcrun simctl ui "$UDID" content_size "$SIZE"
xcrun simctl terminate "$UDID" "$BUNDLE" 2>/dev/null || true
xcrun simctl uninstall "$UDID" "$BUNDLE" 2>/dev/null || true
xcrun simctl install "$UDID" "$SPOTTER_APP"
xcrun simctl launch "$UDID" "$BUNDLE" "$@" >/dev/null
sleep "$WAIT"
mkdir -p "$(dirname "$OUT")"
xcrun simctl io "$UDID" screenshot "$OUT" >/dev/null 2>&1
if [ -n "$DESCRIBE" ]; then
  mkdir -p "$(dirname "$DESCRIBE")"
  idb ui describe-all --udid "$UDID" --json > "$DESCRIBE" 2>/dev/null || idb ui describe-all --udid "$UDID" > "$DESCRIBE"
fi
