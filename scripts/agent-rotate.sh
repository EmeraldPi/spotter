#!/usr/bin/env bash
# Rotates ONLY the agent simulator, one 90-degree menu rotation per call, never looping.
# usage: scripts/agent-rotate.sh left|right|portrait
# Exit: 0 ok/no-op, 2 usage or front window is not "Spotter Agent" (nothing sent),
#       3 portrait requested from landscape with no recorded rotation (nothing sent),
#       4 shape mismatch after the single rotation (no retry).
set -euo pipefail

UDID="0F9489BB-B851-4084-BD4B-AD441DFB84C5"
STATE="${TMPDIR:-/tmp}/spotter-agent-rotation"
TARGET="${1:-}"
case "$TARGET" in left|right|portrait) ;; *) echo "usage: agent-rotate.sh left|right|portrait" >&2; exit 2 ;; esac

shape() {
  local tmp w h
  tmp="$(mktemp "${TMPDIR:-/tmp}/spotter-rotate.XXXXXX").png"
  xcrun simctl io "$UDID" screenshot "$tmp" >/dev/null 2>&1
  w="$(sips -g pixelWidth "$tmp" | awk '/pixelWidth/{print $2}')"
  h="$(sips -g pixelHeight "$tmp" | awk '/pixelHeight/{print $2}')"
  rm -f "$tmp" "${tmp%.png}"
  echo "$w $h"
}

read -r W H < <(shape) || true
case "${W:-}${H:-}" in
  ""|*[!0-9\ ]*) echo "could not read simulator shape; nothing sent" >&2; exit 2 ;;
esac
{ [[ "${W:-}" =~ ^[0-9]+$ ]] && [[ "${H:-}" =~ ^[0-9]+$ ]]; } || { echo "could not read simulator shape; nothing sent" >&2; exit 2; }

# 1. Aspect first.
if [ "$TARGET" = "portrait" ]; then
  if [ "$H" -gt "$W" ]; then rm -f "$STATE"; exit 0; fi
  [ -f "$STATE" ] || { echo "landscape with no recorded rotation; refusing to guess" >&2; exit 3; }
  case "$(cat "$STATE")" in left) ITEM="Rotate Right" ;; right) ITEM="Rotate Left" ;; *) echo "bad state file" >&2; exit 3 ;; esac
else
  if [ "$W" -gt "$H" ]; then exit 0; fi
  if [ "$TARGET" = "left" ]; then ITEM="Rotate Left"; else ITEM="Rotate Right"; fi
fi

# 3. Front-window check and the single click in one osascript call.
set +e
osascript <<EOF
tell application "Simulator" to activate
delay 0.4
tell application "System Events"
  tell process "Simulator"
    set raised to false
    repeat with w in windows
      if name of w contains "Spotter Agent" then
        perform action "AXRaise" of w
        set raised to true
        exit repeat
      end if
    end repeat
    if not raised then error "no agent window" number 41
    delay 0.3
    if (name of window 1) does not contain "Spotter Agent" then error "front window is not Spotter Agent" number 42
    click menu item "$ITEM" of menu "Device" of menu bar item "Device" of menu bar 1
  end tell
end tell
EOF
RC=$?
set -e
if [ $RC -ne 0 ]; then echo "window check or menu click failed (osascript $RC); nothing retried" >&2; exit 2; fi

# 4. Settle and verify.
sleep 1
read -r W H < <(shape) || true
{ [[ "${W:-}" =~ ^[0-9]+$ ]] && [[ "${H:-}" =~ ^[0-9]+$ ]]; } || { echo "could not verify shape after rotation (menu click was sent once)" >&2; exit 4; }
if [ "$TARGET" = "portrait" ]; then
  [ "$H" -gt "$W" ] || { echo "expected portrait, observed ${W}x${H}" >&2; exit 4; }
  rm -f "$STATE"
else
  [ "$W" -gt "$H" ] || { echo "expected landscape, observed ${W}x${H}" >&2; exit 4; }
  echo "$TARGET" > "$STATE"
fi
