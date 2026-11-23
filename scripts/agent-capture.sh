#!/usr/bin/env bash
# Clean-install capture on the dedicated agent simulator ONLY (hard-coded UDID, no override).
# usage: SPOTTER_APP=<Debug Spotter.app> scripts/agent-capture.sh <out.png> [--appearance light|dark]
#          [--content-size <simctl size>] [--wait <seconds, default 5>] [--describe <out.json>] -- <launch args...>
set -euo pipefail

UDID="0F9489BB-B851-4084-BD4B-AD441DFB84C5"
BUNDLE="com.emeraldpi.spotter"

[ $# -ge 1 ] || { echo "usage: agent-capture.sh <out.png> [opts] -- <launch args>" >&2; exit 2; }
OUT="$1"; shift
APPEARANCE=""; SIZE=""; WAIT=5; DESCRIBE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --appearance) APPEARANCE="$2"; shift 2 ;;
    --content-size) SIZE="$2"; shift 2 ;;
    --wait) WAIT="$2"; shift 2 ;;
    --describe) DESCRIBE="$2"; shift 2 ;;
    --) shift; break ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
: "${SPOTTER_APP:?set SPOTTER_APP to the Debug Spotter.app}"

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
