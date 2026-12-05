#!/bin/bash
# Mechanical AGENTS.md rules check. Exits 0 only if every check prints PASS.
cd "$(dirname "$0")/.." || exit 2
fail=0
DIRS=(Spotter SpotterTV SpotterKit/Sources)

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
        'https?://[A-Za-z0-9.-]+' Spotter SpotterTV SpotterKit/Sources \
      | sed -E 's#^https?://##; s#\.$##' | sort -u \
      | grep -vxE 'site\.api\.espn\.com|site\.web\.api\.espn\.com|github\.com|example\.com|old\.example\.com|([A-Za-z0-9-]+\.)*invalid' || true)
[ -z "$bad" ] && echo "PASS hosts" || { echo "FAIL hosts: $bad"; fail=1; }

# --- Phase 7 (tvOS) checks -------------------------------------------------
# Shared-file platform branches are seam-sized and allowlisted here (Task 4 added these three; Task 6 adds PlaybackAudioSession).
SHARED_OS_BRANCHES=(Spotter/App/Playback/MultiviewViewport.swift SpotterTests/FakePlaybackRuntime.swift SpotterTests/PlaybackAppFixtures.swift Spotter/App/Playback/PlaybackAudioSession.swift)

kit=$(grep -rlE --include='*.swift' '#if !?os\(' SpotterKit/Sources | sort || true)
want_kit=$'SpotterKit/Sources/Storage/EncryptedFileStore.swift\nSpotterKit/Sources/Storage/KeychainSecretStore.swift\nSpotterKit/Sources/Storage/StorageLocation.swift'
[ "$kit" = "$want_kit" ] && echo "PASS kit-os-branches" || { echo "FAIL kit-os-branches"; echo "$kit"; fail=1; }

shared=$(grep -rlE --include='*.swift' '#if !?os\(' Spotter SpotterTests 2>/dev/null | sort || true)
extra=""
for f in $shared; do
  ok=0
  for a in ${SHARED_OS_BRANCHES[@]+"${SHARED_OS_BRANCHES[@]}"}; do [ "$f" = "$a" ] && ok=1; done
  [ "$ok" = 1 ] || extra="$extra $f"
done
[ -z "$extra" ] && echo "PASS shared-os-branches" || { echo "FAIL shared-os-branches:$extra"; fail=1; }

idiom=$(grep -rln --include='*.swift' 'userInterfaceIdiom' Spotter SpotterTV | sort || true)
[ "$idiom" = "Spotter/App/RootTabView.swift" ] && echo "PASS tv-no-idiom" || { echo "FAIL tv-no-idiom"; echo "$idiom"; fail=1; }

# 7C Q5 (review 7E): the unscoped phone swap presenter must never be used on TV. TV owns `TVSwapDismissal.binding`, which is
# scoped to the presented tile; `MultiviewPresentation.swap` clears unconditionally. Matches the literal use and an escaped form
# (`MultiviewPresentation\.swap`, as in a pattern string), across all TV Swift sources including previews.
swap=$(grep -rnE --include='*.swift' 'MultiviewPresentation[\\]*\.swap' SpotterTV || true)
[ -z "$swap" ] && echo "PASS tv-no-unscoped-swap" || { echo "FAIL tv-no-unscoped-swap"; echo "$swap"; fail=1; }

# --- iCloud sync (Task 10) single-adapter / scope gates ---------------------------------------------------------------
# <name> <regex> <allowed file...>: the regex may appear in code only in the allowed files (comment-only lines are ignored,
# since the adapters' neighbours document them by name).
single_adapter() {
  local name="$1" pattern="$2" hits allowed f line ok
  shift 2
  hits=""
  while IFS= read -r line; do
    f="${line%%:*}"
    ok=0
    for allowed in "$@"; do [ "$f" = "$allowed" ] && ok=1; done
    [ "$ok" = 1 ] || hits="$hits$line"$'\n'
  done < <(grep -rnE --include='*.swift' "$pattern" Spotter SpotterTV SpotterKit/Sources | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//' || true)
  if [ -z "$hits" ]; then echo "PASS $name"; else echo "FAIL $name"; printf '%s' "$hits"; fail=1; fi
}
single_adapter kvs-single-adapter 'NSUbiquitousKeyValueStore' SpotterKit/Sources/CloudSync/UbiquitousKeyValueStore.swift
single_adapter ck-single-adapter 'CKDatabase|CKRecord' SpotterKit/Sources/CloudSync/CloudKitSecretsTransport.swift
# Reviewed and accepted (Task 10 review): the two backends only read the attribute back / interpret it for the in-memory fake;
# every query is BUILT in KeychainQuery.swift. Tightening the allowance to read paths is final-review business.
# Queries are BUILT only in KeychainQuery; the two backends read the attribute back / interpret it for the in-memory fake.
single_adapter keychain-sync-scope 'kSecAttrSynchronizable' SpotterKit/Sources/Storage/KeychainQuery.swift \
  SpotterKit/Sources/Storage/SecurityKeychainBackend.swift SpotterKit/Sources/Storage/InMemoryKeychainBackend.swift
check no-userdefaults 'UserDefaults|@AppStorage|@SceneStorage' "" Spotter SpotterTV SpotterKit/Sources

missing=""
for t in 'KeychainSecretStore(policy:' 'SyncCoordinator.live(' 'SyncCoordinator.disabled(' 'syncCoordinator.handleScenePhase(phase)' 'syncCoordinator.start()' 'LiveSourceLoading()' 'PlaybackRuntime.live()' \
  'MatchingDriver(isEnabled: !isDemo)' 'PlaybackDriver(isEnabled: !isDemo)' \
  '.preferredColorScheme(preferencesStore.preferences.appearance.colorScheme)' \
  'refreshIntervalsDidChange(in: phase)' 'handleScenePhase(phase)' \
  'DemoContentArgument.isUnitTestHost' '.environment(\.channelLogoCache, channelLogoCache)'; do
  for f in Spotter/App/SpotterApp.swift SpotterTV/App/SpotterTVApp.swift; do
    grep -qF -- "$t" "$f" || missing="$missing [$f: $t]"
  done
done
[ -z "$missing" ] && echo "PASS tv-app-wiring" || { echo "FAIL tv-app-wiring:$missing"; fail=1; }

# Every shared-membership entry in the pbxproj exists on disk.
gone=$(python3 -I - <<'PY'
import os, re
pb = open("Spotter.xcodeproj/project.pbxproj").read()
def entries(title):
    m = re.search(r'/\* Exceptions for "%s \*/ = \{.*?membershipExceptions = \((.*?)\);' % re.escape(title), pb, re.S)
    return [] if not m else [x.strip().rstrip(",").strip('"') for x in m.group(1).split("\n") if x.strip()]
for title, root in (('Spotter" folder in "SpotterTV" target', "Spotter"), ('SpotterTests" folder in "SpotterTVTests" target', "SpotterTests")):
    es = entries(title)
    if not es: print("no entries for", title)
    for e in es:
        if not os.path.exists(os.path.join(root, e)): print("missing", root + "/" + e)
PY
)
[ -z "$gone" ] && echo "PASS tv-manifest-exists" || { echo "FAIL tv-manifest-exists"; echo "$gone"; fail=1; }

n=$(grep -rnE --include='*.swift' --exclude-dir='Preview Content' 'URL\(string:[^)]*\)!|try!' Spotter SpotterTV SpotterKit/Sources | wc -l | tr -d ' ')
echo "INFO info-force-unwraps: $n (URL(string:)! and try! in production code)"

exit $fail
