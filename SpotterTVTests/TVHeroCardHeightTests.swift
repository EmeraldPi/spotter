import SpotterModels
import SwiftUI
import Testing
import UIKit
@testable import SpotterTV

/// Featured cards sit side by side, so every game state must produce the same card height.
@MainActor @Suite struct TVHeroCardHeightTests {
    @Test
    func everyStateHasTheScheduledHeight() async throws {
        let scheduled = try await height(game(.scheduled, detail: ""))
        let live = try await height(game(.live, detail: "10:53 - 3rd"), isFavorite: true)
        let delayed = try await height(game(.live, detail: "10:53 - 3rd"), isStale: true)
        let final = try await height(game(.final, detail: "Final/OT"))
        let tennis = try await height(tennisGame(.live, detail: "3rd"))
        let tennisFinal = try await height(tennisGame(.final, detail: "Final"))
        #expect(scheduled > 0)
        #expect(tennis == scheduled)
        #expect(tennisFinal == scheduled)
        #expect(live == scheduled)
        #expect(delayed == scheduled)
        #expect(final == scheduled)
    }

    /// The demo game's id keeps its matched streams, so the header carries league, network and stream count.
    private func game(_ state: GameState, detail: String) -> Game {
        let base = PreviewData.liveGame
        return Game(
            id: base.id, league: base.league, startDate: .now.addingTimeInterval(-3600), name: base.name,
            shortName: base.shortName, status: GameStatus(state: state, shortDetail: detail, detail: detail),
            away: base.away, home: base.home, broadcasts: base.broadcasts)
    }

    private func tennisGame(_ state: GameState, detail: String) -> Game {
        let league = League(id: "tennis/atp", sport: .tennis, slug: "atp", name: "ATP", abbreviation: "ATP")
        func player(_ name: String, _ score: String, isHome: Bool) -> Competitor {
            Competitor(key: TeamKey(leagueID: league.id, teamID: name), displayName: name, shortName: name,
                       abbreviation: name, location: nil, colorHex: nil, alternateColorHex: nil,
                       logoURL: nil, logoDarkURL: nil, score: score, isHome: isHome)
        }
        return Game(
            id: PreviewData.liveGame.id, league: league, startDate: .now.addingTimeInterval(-3600), name: "United Cup",
            shortName: "United Cup", status: GameStatus(state: state, shortDetail: detail, detail: detail),
            away: player("Aleksandr Shevchenko", "3-6 7-6(7-5) 5-7", isHome: false),
            home: player("Ben Shelton", "6-3 6-7(5-7) 7-5", isHome: true), broadcasts: [])
    }

    private func height(
        _ game: Game, isFavorite: Bool = false, isStale: Bool = false
    ) async throws -> CGFloat {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        var measured: CGFloat = 0
        let view = ScrollView(.horizontal) {
            TVHeroGameCard(game: game, isFavorite: isFavorite)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measured = $0 }
        }
        .environment(\.staleLiveGameIDs, isStale ? [game.id] : [])
        .environment(PreviewData.scheduleStore())
        .environment(PreviewData.preferencesStore())
        .environment(PreviewData.demoSourcesStore())
        .environment(PreviewData.matchStore())
        .environment(PlaybackCoordinator.preview())
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        defer {
            window.rootViewController = nil
            window.isHidden = true
            window.windowScene = nil
        }
        for _ in 0..<50 where measured == 0 {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
        return measured
    }
}
