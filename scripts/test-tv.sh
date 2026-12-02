#!/usr/bin/env bash
# tvOS build + hosted unit tests on the agent Apple TV simulator ONLY. Never mirrors or installs elsewhere.
# Fails closed: build/test failure, unreadable result bundle, zero executions, any failure, any skip,
# or a missing required suite all exit non-zero.
set -euo pipefail

cd "$(dirname "$0")/.."

TV_UDID="8D12AB7B-BBAA-418F-BE22-3F2A0879688C"
CANONICAL="platform=tvOS Simulator,id=$TV_UDID"
DESTINATION="${SPOTTER_TV_TEST_DESTINATION:-$CANONICAL}"
# Allowlist: the canonical destination, byte for byte. Names, `booted`, other UDIDs, lowercase or extra flags are refused.
if [ "$DESTINATION" != "$CANONICAL" ]; then
  echo "error: refusing destination '$DESTINATION'; only '$CANONICAL' (the agent Apple TV simulator) is allowed." >&2
  exit 2
fi
if [ "${SPOTTER_TV_TEST_GUARD_ONLY:-}" = "1" ]; then echo "guard ok"; exit 0; fi

DERIVED="${SPOTTER_DERIVED_DATA:-$(mktemp -d "${TMPDIR:-/tmp}/spotter-tv-derived.XXXXXX")}"
mkdir -p "$DERIVED/results"

xcodebuild -project Spotter.xcodeproj -scheme SpotterTV \
  -destination "$DESTINATION" -derivedDataPath "$DERIVED" build

# summarize <bundle> <label> <Suite/function()=executions>...  (prints "<label>: passed=P failed=F skipped=S"; exit 1 on any gate failure)
summarize() {
  local bundle="$1" label="$2"; shift 2
  python3 -I - "$bundle" "$label" "$@" <<'PY'
import json, subprocess, sys
bundle, label, required = sys.argv[1], sys.argv[2], sys.argv[3:]
try:
    out = subprocess.check_output(["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", bundle], stderr=subprocess.DEVNULL)
    tree = json.loads(out)
except Exception as e:
    print(f"{label}: FAIL result bundle unreadable ({e.__class__.__name__})"); sys.exit(1)
cases, suites = [], set()
def walk(n, suite=None):
    ty = n.get("nodeType")
    if ty == "Test Suite": suite = n.get("name"); suites.add(suite)
    if ty == "Test Case": cases.append((suite, n))
    for c in n.get("children", []): walk(c, suite)
for n in tree.get("testNodes", []): walk(n)
def executions(case):
    args = [x for x in case.get("children", []) if x.get("nodeType") == "Arguments"]
    return args if args else [case]
execs = [x for _, c in cases for x in executions(c)]
r = [x.get("result") for x in execs]
p, f, s = r.count("Passed"), r.count("Failed"), r.count("Skipped")
print(f"{label}: passed={p} failed={f} skipped={s} (functions={len(cases)} executions={len(execs)})")
bad = False
if p + f == 0: print(f"{label}: FAIL zero executed tests"); bad = True
if f > 0: print(f"{label}: FAIL {f} failed"); bad = True
if s > 0: print(f"{label}: FAIL {s} skipped (skipped is not green)"); bad = True
if len(execs) != p + f + s: print(f"{label}: FAIL {len(execs) - p - f - s} executions neither passed, failed nor skipped"); bad = True
# Required identities: "Suite/function()=N" means that case must exist with exactly N executions, all passed.
for need in required:
    ident, _, count = need.rpartition("=")
    suite, _, name = ident.partition("/")
    found = [c for su, c in cases if su == suite and c.get("name") == name]
    if not found:
        print(f"{label}: FAIL required case missing: {ident}"); bad = True; continue
    ex = executions(found[0])
    if len(ex) != int(count) or any(x.get("result") != "Passed" for x in ex):
        print(f"{label}: FAIL {ident}: expected {count} passed executions, found {len(ex)} ({[x.get('result') for x in ex]})"); bad = True
sys.exit(1 if bad else 0)
PY
}

# run_scheme <scheme> <only-testing> <label> <Suite/function()=executions>...
run_scheme() {
  local scheme="$1" only="$2" label="$3"; shift 3
  local bundle="$DERIVED/results/$label.$(date +%s).xcresult" status=0
  xcodebuild test -project Spotter.xcodeproj -scheme "$scheme" \
    -destination "$DESTINATION" -derivedDataPath "$DERIVED" \
    -parallel-testing-enabled NO -disable-concurrent-destination-testing \
    -resultBundlePath "$bundle" -only-testing:"$only" ${RUN_SCHEME_EXTRA[@]+"${RUN_SCHEME_EXTRA[@]}"} || status=$?
  local sum=0
  summarize "$bundle" "$label" "$@" || sum=$?
  if [ "$status" -ne 0 ]; then exit "$status"; fi
  if [ "$sum" -ne 0 ]; then exit "$sum"; fi
}

TV_UNIT_REQUIRED=(
  "PrivacyManifestTests/appManifestDeclaresNoTrackingAndOnlyBootTimeReason()=1"
  "PrivacyManifestTests/engineManifestIsBundled()=1"
  "TVBundleTests/allowsPlainHTTPForUserSources()=1"
  "TVBundleTests/identityIsTheAppleTVApp()=1"
  "TVBundleTests/linkedEngineIsThePinnedDisclosure()=1"
  "TVBundleTests/everyBundledLicenseLoads(_:)=9"
  "TVBundleTests/debugHostBundlesThePreviewFixtures()=1"
  "TVDemoFixtureTests/liveDemoGameIDIsStable()=1"
  "TVDemoFixtureTests/tomorrowDemoGameIsStable()=1"
  "TVLeagueRowTests/singularGameCountUsesTheSingularWord()=1"
  "TVLeagueRowTests/pluralGameCountUsesThePluralWord()=1"
  "TVViewportTests/televisionLimitIsTheExpandedLimit()=1"
  "TVViewportTests/fourTilesStayVisibleAndAFifthOpensTheChooser()=1"
  "TVAudioSessionPolicyTests/tvDeclaresLongFormAudioLikeTheEngine()=1"
  "TVSurfaceSpikeArgumentTests/parsesURL()=1"
  "TVSurfaceSpikeArgumentTests/rejectsNonHTTPURLsAndMissingURL()=1"
  "TVSurfaceSpikeArgumentTests/rejectsEverythingButTheExactLoopbackFixture()=1"
  "TVSurfaceSpikeArgumentTests/aRejectedValueIsStillARequestSoStartupStaysInert()=1"
  "TVSurfaceSpikeArgumentTests/needsNoDemoContentFlag()=1"
  "TVDemoFixtureTests/noMatchDemoGameIDIsStable()=1"
  "TVDemoFixtureTests/liveGameHasANonBestRow()=1"
  "TVStreamRowTests/guideRowShowsProgrammeAndTimes()=1"
  "TVStreamRowTests/nameRowShowsGroupAndSource()=1"
  "TVStreamRowTests/accessibilityTextListsAlsoInAndPinned()=1"
  "TVGameStreamsTests/nonBestRowAddCarriesThatRowsChannel()=1"
  "TVGameStreamsTests/noMatchGameSearchPrefillIsPinned()=1"
  "TVMenuDismissalTests/menuOnThePlayerClosesOnlyThePresentedPlayer()=1"
  "TVMenuDismissalTests/staleMenuDismissalNeverClosesANewerPlayer()=1"
  "TVMenuDismissalTests/menuOnTheChooserOverThePlayerCancelsOnlyTheAddition()=1"
  "TVMultiviewCommandsTests/focusChangeOnlyHighlights()=1"
  "TVMultiviewCommandsTests/clickMovesAudioByVolumeOnly()=1"
  "TVMultiviewCommandsTests/clickOnTheAudibleTileIsANoOp()=1"
  "TVMultiviewCommandsTests/removingTheHighlightedTileLeavesASaneState()=1"
  "TVMultiviewCommandsTests/reconcileKeepsAHighlightWhoseTileSurvives()=1"
  "TVMultiviewCommandsTests/menuItemsFollowTileState()=1"
  "TVMultiviewCommandsTests/performRoutesRemoveAndSwap()=1"
  "TVSurfaceSpikeArgumentTests/parsesFourTiles()=1"
  "TVSurfaceSpikeArgumentTests/rejectsOtherTileCounts(_:)=6"
  "TVSwapDismissalTests/shouldClearOnlyForThePresentedTile()=1"
  "TVSwapDismissalTests/staleSwapDismissalNeverClearsNewerPicker()=1"
  "TVSwapDismissalTests/presentedSwapDismissalClearsItAndTouchesNoEngine()=1"
  "TVSwapDismissalTests/aNonNilSetNeverClears()=1"
  "TVLaunchArgumentTests/emptyLibraryFlagIsPresenceOnly()=1"
  "TVLaunchArgumentTests/offlineScheduleFlagIsPresenceOnlyAndDemoContentWins()=1"
  "TVSimulatedFileLossTests/missingChannelCacheUnderFreshMetadataWaitsForRefreshNow()=1"
  "TVSimulatedFileLossTests/missingChannelCacheIsRestoredByRefreshNow()=1"
  "TVSimulatedFileLossTests/missingIndexWithSecretsPresentReadsEmptyAndReAddWorks()=1"
  "TVSyncPurgeRestoreTests/aTotalPurgeRestoresTheListAndTheSecretsFromTheCloudWithNoDeletion()=1"
  "TVSyncPurgeRestoreTests/aFilesOnlyPurgeKeepsTheKeychainAndStillRestoresTheList()=1"
  "TVSyncPurgeRestoreTests/aPurgeWithSyncOffStaysOffAndTouchesNothing()=1"
  "TVLaunchArgumentTests/noLogosFlagIsPresenceOnlyAndStripsOnlyLogos()=1"
  "TVSearchResultsListTests/restrictingDropsDisabledSourcesNeverGrowsAndKeepsFlags()=1"
  "TVHourStepperTests/staysInsideEachRange()=1"
  "TVReorderPersistenceTests/favoritesMoveDownThenUpRoundTrips()=1"
  "TVReorderPersistenceTests/removeFavoriteKeepsTheOthersInOrder()=1"
  "TVReorderPersistenceTests/edgeMoveNeverFreezesTheAutomaticLeagueOrder()=1"
  "TVReorderPersistenceTests/leagueMoveKeepsAbsentSavedIDs()=1"
  "TVReorderPersistenceTests/stepperRoutesThroughTheSetterAndKeepsTheSibling()=1"
  "TVReorderStepTests/edgesAndOutOfRangeAreNil()=1"
  "TVReorderStepTests/movesMatchSwiftUIMoveSemantics()=1"
  "TVLicenseParagraphsTests/splitRoundTripsEveryBundledLicense(_:)=9"
  "TVRowEndFixtureTests/featuredRowOrderIsStable()=1"
  "TVRowEndFixtureTests/firstLeagueRowOrderIsStable()=1"
  "TVPlaybackPolicyTests/tvSingleUsesStandardPolicyAndTodaysCalls()=1"
  "TVSyncSectionTests/liveStateReadsTheCoordinator()=1"
  "TVSyncSectionTests/liveToggleDoesNotInventState()=1"
  "TVSyncSectionTests/demoClickFlipsOnToOffAndBack()=1"
  "TVSyncSectionTests/demoUseOtherAndKeepEachRemoveOnlyThatRow()=1"
  "TVSyncSectionTests/demoNeverTouchesTheCoordinator()=1"
  "TVSyncSectionTests/footerAndConflictCopyComeFromTheSharedPresentation()=1"
)
TV_UI_REQUIRED=(
  "TVShellUITests/testRemoteMovesFocusAcrossTabs()=1"
  "TVShellUITests/testTabBarListsFiveTabs()=1"
  "TVGamesUITests/testDayButtonsSwitchOnClickNotOnFocus()=1"
  "TVGamesUITests/testDownMovesBetweenRowsAndRightWithinARow()=1"
  "TVGamesUITests/testLongPressOnACardOffersFavoriteItems()=1"
  "TVGamesUITests/testCardOpensTheGamePage()=1"
  "TVGamePageUITests/testWatchHasInitialFocus()=1"
  "TVGamePageUITests/testKindButtonsChangeOnClickOnly()=1"
  "TVGamePageUITests/testRowMenuOffersPinAndWrongGame()=1"
  "TVGamePageUITests/testNonBestRowAddUsesTheRowsAddAction()=1"
  "TVGamePageUITests/testNoStreamsOffersSearchChannels()=1"
  "TVPlayerUITests/testMenuClosesThePlayer()=1"
  "TVPlayerUITests/testMenuReturnsFocusToTheOpener()=1"
  "TVPlayerUITests/testMenuFromStreamInfoReturnsToThePlayer()=1"
  "TVPlayerUITests/testArrowsCannotReachTabsUnderThePlayer()=1"
  "TVPlayerUITests/testPlayPauseButtonOnTheRemoteToggles()=1"
  "TVPlayerUITests/testSelectRevealsFadedControls()=1"
  "TVPlayerUITests/testArrowRevealsFadedControls()=1"
  "TVPlayerUITests/testControlFocusMovementResetsTheFade()=1"
  "TVMultiviewUITests/testArrowingHighlightsAndSelectMovesAudio()=1"
  "TVMultiviewUITests/testArrowingReachesEveryTileAndStaysOnTilesAtTheEdge()=1"
  "TVMultiviewUITests/testStopAllAsksThenClears()=1"
  "TVMultiviewUITests/testLayoutChangesOnClickOnly()=1"
  "TVMultiviewUITests/testTileMenuOffersSwapAndRemove()=1"
  "TVMultiviewUITests/testRemovingTheFocusedTileKeepsFocusOnATile()=1"
  "TVMultiviewUITests/testEmptyStateOffersBrowseGames()=1"
  "TVMultiviewUITests/testReplacementChooserHoldsFocusUntilMenu()=1"
  "TVMultiviewUITests/testChooserCancelButtonCancels()=1"
  "TVMultiviewUITests/testSwapPickerOpensAndMenuCancels()=1"
  "TVMultiviewUITests/testSwapPickerChoiceReplacesOnlyThatTile()=1"
  "TVMultiviewUITests/testTileMenuSwapOpensThePicker()=1"
  "TVPlayerUITests/testMenuOnTheChooserReturnsToThePlayer()=1"
  "TVSourcesUITests/testEmptyLibraryOffersAddSource()=1"
  "TVSourcesUITests/testTypedPlaylistURLReachesTheField()=1"
  "TVSourcesUITests/testEditorCancelReturnsFocusToTheSameRow()=1"
  "TVSourcesUITests/testRowMenuOffersSourceActions()=1"
  "TVSourcesUITests/testDeleteAsksFirstAndCancelKeepsTheSource()=1"
  "TVSourcesUITests/testInvalidAddressShowsTheErrorAndCancelStillCloses()=1"
  "TVSearchUITests/testPrefilledQueryShowsResults()=1"
  "TVSearchUITests/testChannelRowPlaysThatChannel()=1"
  "TVSearchUITests/testTeamStarTogglesFavoriteWithoutOpeningTheGame()=1"
  "TVSearchUITests/testTypingInTheSearchFieldChangesResults()=1"
  "TVSettingsUITests/testFavoritesMoveDownReordersAndRemoveDrops()=1"
  "TVSettingsUITests/testHiddenLeagueUnhideRemovesTheRow()=1"
  "TVSettingsUITests/testLeagueOrderMoveUpSwapsTheFirstTwoRows()=1"
  "TVSettingsUITests/testHourStepperChangesOnClickOnly()=1"
  "TVSettingsUITests/testAppearancePickerSelectsOnClick()=1"
  "TVSettingsUITests/testLicenseScrollsToTheEndWithTheRemote()=1"
  "TVSettingsUITests/testAboutListsTheEngineVersion()=1"
  "TVSettingsUITests/testDiagnosticsToggleFlipsOnClick()=1"
  "TVRemoteAuditUITests/testSelectedChoiceShowsACheckmark()=1"
  "TVAccessibilityAuditUITests/testAuditAbout()=1"
  "TVAccessibilityAuditUITests/testAuditChooser()=1"
  "TVAccessibilityAuditUITests/testAuditDiagnostics()=1"
  "TVAccessibilityAuditUITests/testAuditEditorM3U()=1"
  "TVAccessibilityAuditUITests/testAuditEditorXtream()=1"
  "TVAccessibilityAuditUITests/testAuditFavorites()=1"
  "TVAccessibilityAuditUITests/testAuditGamePage()=1"
  "TVAccessibilityAuditUITests/testAuditGames()=1"
  "TVAccessibilityAuditUITests/testAuditHidden()=1"
  "TVAccessibilityAuditUITests/testAuditLeagueOrder()=1"
  "TVAccessibilityAuditUITests/testAuditLicense()=1"
  "TVAccessibilityAuditUITests/testAuditMultiviewEmpty()=1"
  "TVAccessibilityAuditUITests/testAuditMultiviewFour()=1"
  "TVAccessibilityAuditUITests/testAuditPlayer()=1"
  "TVAccessibilityAuditUITests/testAuditSearch()=1"
  "TVAccessibilityAuditUITests/testAuditSettings()=1"
  "TVAccessibilityAuditUITests/testAuditSyncSettings()=1"
  "TVSyncSettingsUITests/testToggleFlipsOnClickAndFocusStaysOnIt()=1"
  "TVSyncSettingsUITests/testMovingFocusAcrossTheSectionNeverFlipsTheToggle()=1"
  "TVSyncSettingsUITests/testBothConflictButtonsAreReachable()=1"
  "TVSyncSettingsUITests/testUseRemovesTheRowAndFocusMovesToTheNextControl()=1"
  "TVSyncSettingsUITests/testKeepRemovesTheRow()=1"
  "TVSyncSettingsUITests/testFooterIsAFocusStop()=1"
  "TVAccessibilityAuditUITests/testAuditSources()=1"
  "TVAccessibilityAuditUITests/testAuditSwapPicker()=1"
  "TVRemoteAuditUITests/testFeaturedRowRightEndStaysOnTheLastCard()=1"
  "TVRemoteAuditUITests/testLeagueRowRightEndStaysInTheRow()=1"
  "TVRemoteAuditUITests/testSwapPickerCancelRowCancels()=1"
  "TVRemoteAuditUITests/testChooserIsPresentedExactlyOnce()=1"
  "TVRemoteAuditUITests/testFailedTileMenuOffersRetryAndTryNext()=1"
  "TVRemoteAuditUITests/testStopAllLandsOnBrowseGames()=1"
  "TVRemoteAuditUITests/testPinFlipsTheRowMenuToItsInverseAndBack()=1"
  "TVRemoteAuditUITests/testWrongGameIsOfferedSelectableAndClosesTheMenu()=1"
  "TVRemoteAuditUITests/testConfirmedDeleteRemovesTheSourceAndRecordsTheLanding()=1"
)

run_scheme SpotterTV "${SPOTTER_TV_ONLY_TESTING:-SpotterTVTests}" tv-unit "${TV_UNIT_REQUIRED[@]}"

if [ "${SPOTTER_TV_SKIP_UI:-}" = "1" ]; then
  # A skipped UI run is never green: report it and fail.
  echo "tv-ui: SKIPPED (not green)"
  exit 1
fi
# The surface spike is gated on a loopback fixture and skips without it, so the default run excludes it (D3).
# It is NOT green: its result lives in the spike record, never in the tv-ui line.
# The 7D loopback class (source → search → validated player, plain-HTTP save/reopen) is gated the same way (D1): its cases skip
# without the fixture URL, so the default run excludes the class; the slice gate runs each method by hand on a fresh container.
# The 7E assistive-settings class (VoiceOver / Reduce Motion / Differentiate Without Color) mutates simulator-global preferences, so it is
# gated on SPOTTER_AT_SETTING and driven only by scripts/test-tv-assistive.sh (which switches the setting on and restores it).
RUN_SCHEME_EXTRA=(-skip-testing:SpotterTVUITests/TVSpikeUITests -skip-testing:SpotterTVUITests/TVLoopbackUITests -skip-testing:SpotterTVUITests/TVAssistiveSettingsUITests)
# The gated loopback class never runs here, so a deleted or renamed case would go unnoticed: require every gated method to exist.
for gated in testPlainHTTPPlaylistLoadsChannelsAndSurvivesRelaunch testLoopbackSourceToPlayerJoinsValidation testCancelDuringAHeldCheckClosesTheEditorAndSavesNothing; do
  if ! grep -q "func $gated()" SpotterTVUITests/TVLoopbackUITests.swift; then
    echo "tv-loopback: FAIL gated case missing: $gated"; exit 1
  fi
done
for gated in testVoiceOver testReduceMotion testDifferentiateWithoutColor testObservedStateMatchesTheSnapshot; do
  if ! grep -q "func $gated()" SpotterTVUITests/TVAssistiveSettingsUITests.swift; then
    echo "tv-assistive: FAIL gated case missing: $gated"; exit 1
  fi
done
run_scheme SpotterTVUI "${SPOTTER_TV_UI_ONLY_TESTING:-SpotterTVUITests}" tv-ui "${TV_UI_REQUIRED[@]}"
echo "tv-spike: NOT RUN (gated; not green) — evidence in docs/superpowers/verification/2026-11-24-phase-7-surface-spike.md"
echo "tv-loopback: NOT RUN (gated; not green) — evidence in docs/superpowers/verification/2026-11-25-phase-7d-loopback.md"
echo "tv-assistive: NOT RUN (gated; not green) — evidence in docs/superpowers/verification/2026-11-25-phase-7-tvos.md"
