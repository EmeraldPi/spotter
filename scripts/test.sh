#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

if [ -f SpotterKit/Package.swift ]; then
  swift test --package-path SpotterKit
else
  echo "SpotterKit/Package.swift not found; skipping package tests."
fi

if [ -d Spotter.xcodeproj ]; then
  xcodebuild -project Spotter.xcodeproj -scheme Spotter \
    -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build
else
  echo "Spotter.xcodeproj not found; skipping xcodebuild."
fi

if [ -d Spotter.xcodeproj ] && [ -d SpotterTests ]; then
  xcodebuild test -project Spotter.xcodeproj -scheme Spotter \
    -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -only-testing:SpotterTests
fi
