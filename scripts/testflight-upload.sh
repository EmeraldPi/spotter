#!/usr/bin/env bash
#
# testflight-upload.sh — Archive, export, and upload Spotter to TestFlight.
#
# Repurposed from Barb's scripts/testflight-upload.sh. This replaces the
# Xcode Cloud automatic builds (the owner is turning those off), so pushing
# to main no longer ships anything by itself — publishing happens only when
# this script is invoked.
#
# For each target (iOS `Spotter`, tvOS `SpotterTV`) under one shared build
# number:
#   1. xcodebuild archive   (CURRENT_PROJECT_VERSION passed on the CLI,
#                             so no project file changes)
#   2. xcodebuild -exportArchive (method app-store-connect, automatic signing)
#   3. xcrun altool --upload-app
#
# Usage:
#   ./scripts/testflight-upload.sh [BUILD_NUMBER]
#
# BUILD_NUMBER defaults to UTC date-based (e.g. 202612132131), which is
# monotonic. Pass an explicit number to continue the ASC sequence
# (max ASC build + 1).
#
# Guardrails: no Python/pip, no manual provisioning profiles, no signing
# changes, never edit CURRENT_PROJECT_VERSION in the project. The .p8 key
# is referenced by path only — never print, copy, or commit it (or any JWT
# derived from it). Publishing is the caller's decision — this script only
# runs when you invoke it. On failure the work directory is retained for
# debugging; on success it is deleted.
#
set -euo pipefail

TEAM_ID="36A3B5W6RS"
BUNDLE_ID="com.emeraldpi.spotter"
KEY_ID="6L75VC7B9S"
KEY_FILE="$HOME/.appstoreconnect/AuthKey_${KEY_ID}.p8"
ISSUER_FILE="$HOME/.appstoreconnect/issuer_${KEY_ID}"

BUILD_NUMBER="${1:-$(date -u +%Y%m%d%H%M)}"
[[ "$BUILD_NUMBER" =~ ^[0-9]+$ ]] || { echo "error: BUILD_NUMBER must be numeric: $BUILD_NUMBER" >&2; exit 1; }

WORK_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/Spotter-testflight-${BUILD_NUMBER}.XXXXXX")"
EXPORT_PLIST="$WORK_ROOT/ExportOptions.plist"

cd "$(dirname "$0")/.."

command -v xcodebuild >/dev/null || { echo "error: xcodebuild not found" >&2; exit 1; }
command -v xcrun >/dev/null || { echo "error: xcrun not found" >&2; exit 1; }
[[ -f "$KEY_FILE" ]] || { echo "error: API key missing: $KEY_FILE" >&2; exit 1; }
[[ -f "$ISSUER_FILE" ]] || { echo "error: issuer file missing: $ISSUER_FILE" >&2; exit 1; }
chmod 600 "$KEY_FILE" "$ISSUER_FILE"

ISSUER_ID="$(cat "$ISSUER_FILE")"
[[ -n "$ISSUER_ID" ]] || { echo "error: issuer file is empty: $ISSUER_FILE" >&2; exit 1; }

cat >"$EXPORT_PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key>
  <string>app-store-connect</string>
  <key>teamID</key>
  <string>${TEAM_ID}</string>
  <key>signingStyle</key>
  <string>automatic</string>
  <key>destination</key>
  <string>export</string>
</dict>
</plist>
EOF

build_and_upload() {
  local label="$1" scheme="$2" destination="$3" platform="$4"
  local archive_path="$WORK_ROOT/${label}.xcarchive"
  local export_dir="$WORK_ROOT/${label}-export"

  echo "==> Archiving ${label} (build ${BUILD_NUMBER})…"
  xcodebuild archive \
    -project Spotter.xcodeproj \
    -scheme "$scheme" \
    -configuration Release \
    -destination "$destination" \
    -archivePath "$archive_path" \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER"

  echo "==> Exporting ${label}…"
  mkdir -p "$export_dir"
  xcodebuild -exportArchive \
    -archivePath "$archive_path" \
    -exportPath "$export_dir" \
    -exportOptionsPlist "$EXPORT_PLIST" \
    -allowProvisioningUpdates \
    -authenticationKeyPath "$KEY_FILE" \
    -authenticationKeyID "$KEY_ID" \
    -authenticationKeyIssuerID "$ISSUER_ID"

  local ipas=( "$export_dir"/*.ipa )
  [[ -f "${ipas[0]}" ]] || { echo "error: no .ipa in $export_dir" >&2; exit 1; }
  [[ "${#ipas[@]}" -eq 1 ]] || { echo "error: expected exactly one .ipa in $export_dir, found ${#ipas[@]}" >&2; exit 1; }

  echo "==> Uploading ${ipas[0]}…"
  xcrun altool --upload-app \
    -f "${ipas[0]}" \
    -t "$platform" \
    --api-key "$KEY_ID" \
    --api-issuer "$ISSUER_ID" \
    --p8-file-path "$KEY_FILE"
}

echo "==> Work directory: $WORK_ROOT"
build_and_upload ios Spotter 'generic/platform=iOS' ios
build_and_upload tvos SpotterTV 'generic/platform=tvOS' appletvos

rm -rf "$WORK_ROOT"

echo "==> Uploaded build ${BUILD_NUMBER} (iOS + tvOS). It appears in TestFlight once Apple finishes processing."
