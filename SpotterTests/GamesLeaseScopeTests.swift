import SpotterModels
import SwiftUI
import Testing
@testable import Spotter

/// Each visible Games screen owns its own polling demand: a feed covered by a pushed page holds no lease.
/// Hosted in a real (non-key) window so the SwiftUI appear/disappear lifecycle is the one under test.
@MainActor @Suite struct GamesLeaseScopeTests {
    private let noon = Calendar.current.startOfDay(for: .now).addingTimeInterval(12 * 3600)

    private func game(_ id: String, state: GameState, start: Date) -> Game {
        let league = League(id: "basketball/x", sport: .basketball, slug: "x", name: "X", abbreviation: "X")
        func side(_ abbr: String, home: Bool) -> Competitor {
            Competitor(
                key: TeamKey(leagueID: league.id, teamID: "\(id)\(abbr)"), displayName: abbr, shortName: abbr,
                abbreviation: abbr, location: nil, colorHex: nil, alternateColorHex: nil, logoURL: nil, logoDarkURL: nil,
                score: nil, isHome: home)
        }
        return Game(
            id: id, league: league, startDate: start, name: "A at H", shortName: "A@H",
            status: GameStatus(state: state, shortDetail: "", detail: ""),
            away: side("A", home: false), home: side("H", home: true), broadcasts: [])
    }

    /// Hosts the feed with `path` already pushed and returns how many poll sleeps are pending once it settles.
    private func pendingSleeps(path: [GameRoute]) async throws -> Int {
        let clock = ManualPlaybackClock()
        // The pinned clock is noon: `soon` starts five minutes later (needs polling), `done` is final.
        let games = [
            game("soon", state: .scheduled, start: noon.addingTimeInterval(5 * 60)),
            game("done", state: .final, start: noon.addingTimeInterval(-3600)),
        ]
        let store = ScheduleStore(previewGames: games, feedNow: noon, sleep: { try await clock.sleep($0) })
        let root = GamesView(initialDay: .today, initialPath: path)
            .environment(store)
            .environment(PreviewData.preferencesStore())
            .environment(PreviewData.demoSourcesStore())
            .environment(PreviewData.matchStore())
            .environment(PlaybackCoordinator.preview())
            .environment(\.scenePhase, .active)  // a bare hosting controller has no scene-driven phase
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            Issue.record("no window scene")
            return -1
        }
        let window = UIWindow(windowScene: scene)
        defer {
            window.rootViewController = nil
            window.isHidden = true
            window.windowScene = nil
        }
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.rootViewController = UIHostingController(rootView: root)
        window.isHidden = false  // never makeKey
        for _ in 0..<20 {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
        }
        let pending = clock.pendingSleeps
        store.setLiveContentVisible(false, owner: UUID())  // no-op; keeps `store` alive through the settle
        return pending
    }

    @Test func visibleFeedWithASoonGameHoldsTheLease() async throws {
        #expect(try await pendingSleeps(path: []) == 1)
    }

    @Test func feedCoveredByAFinalGamePageHoldsNoLease() async throws {
        #expect(try await pendingSleeps(path: [.game(id: "done")]) == 0)
    }

    @Test func visibleDetailOwnsItsOwnLease() async throws {
        #expect(try await pendingSleeps(path: [.game(id: "soon")]) == 1)
    }
}
