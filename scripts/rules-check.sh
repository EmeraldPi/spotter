#!/bin/bash
# Mechanical AGENTS.md rules check. Exits 0 only if every check prints PASS.
cd "$(dirname "$0")/.." || exit 2
fail=0
DIRS=(Spotter SpotterKit/Sources)

# check <name> <extended-regex> [-i] [dirs...]
check() {
  local name="$1" pattern="$2" flag="$3" out
  shift 3
  local dirs=("${@:-${DIRS[@]}}")
  out=$(grep -rnE $flag --include='*.swift' --exclude-dir='Preview Content' "$pattern" "${dirs[@]}" || true)
  if [ -z "$out" ]; then echo "PASS $name"; else echo "FAIL $name"; echo "$out"; fail=1; fi
}

check uikit-in-kit 'import UIKit' "" SpotterKit/Sources
check no-gcd 'DispatchQueue|DispatchGroup|dispatch_' ""
check no-anyview 'AnyView' ""
check no-geometryreader 'GeometryReader' ""
check no-logging 'print\(|NSLog|os_log|Logger\(|OSLog' ""
check no-legacy-formatters 'DateFormatter\(\)|NumberFormatter\(\)' ""
check modern-modifiers '\.foregroundColor\(|\.cornerRadius\(' ""
check no-nanosecond-sleep 'Task\.sleep\(nanoseconds|usleep|Thread\.sleep' ""
check filtering 'localizedCaseInsensitiveContains|lowercased\(\)\.contains' ""
check no-rivulet 'rivulet' "-i"

smb=$(grep -n 'AetherEngineSMB' Spotter.xcodeproj/project.pbxproj SpotterKit/Package.swift || true)
[ -z "$smb" ] && echo "PASS engine-product" || { echo "FAIL engine-product"; echo "$smb"; fail=1; }

bad=$(grep -rhoE --include='*.swift' --exclude-dir='Preview Content' \
        'https?://[A-Za-z0-9.-]+' Spotter SpotterKit/Sources \
      | sed -E 's#^https?://##; s#\.$##' | sort -u \
      | grep -vxE 'site\.api\.espn\.com|site\.web\.api\.espn\.com|github\.com|example\.com|old\.example\.com|([A-Za-z0-9-]+\.)*invalid' || true)
[ -z "$bad" ] && echo "PASS hosts" || { echo "FAIL hosts: $bad"; fail=1; }

n=$(grep -rnE --include='*.swift' --exclude-dir='Preview Content' 'URL\(string:[^)]*\)!|try!' Spotter SpotterKit/Sources | wc -l | tr -d ' ')
echo "INFO info-force-unwraps: $n (URL(string:)! and try! in production code)"

exit $fail
