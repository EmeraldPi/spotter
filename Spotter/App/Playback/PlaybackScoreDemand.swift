import Foundation
import SpotterModels

/// Decides whether the playback layer currently shows live score chrome, and holds (or releases) one polling lease
/// for it under its own owner ID. Pure policy: the view modifier only forwards snapshots to `update` and calls
/// `release`. It never starts a timer itself — `setVisibility` is the schedule store's per-owner lease.
@MainActor
final class PlaybackScoreDemand {
    private let owner: UUID
    private let setVisibility: @MainActor (Bool, UUID) -> Void
    private let now: @MainActor () -> Date
    private var isLeased = false

    init(
        owner: UUID, now: @escaping @MainActor () -> Date = Date.init,
        setVisibility: @escaping @MainActor (Bool, UUID) -> Void
    ) {
        self.owner = owner
        self.now = now
        self.setVisibility = setVisibility
    }

    /// - Parameters:
    ///   - singleGame: the game of the presented single player, if it has one.
    ///   - multiviewGames: games of the *visible* Multiview tiles only (hidden assignments never count).
    ///   - rendersSingle: a single player is presented; it takes precedence over Multiview.
    ///   - rendersMultiview: the Multiview tab is the rendered content.
    ///   - isForeground: the scene is not backgrounded (`.inactive` alone still counts as foreground).
    func update(
        singleGame: Game?, multiviewGames: [Game], rendersSingle: Bool, rendersMultiview: Bool, isForeground: Bool
    ) {
        let wanted: Bool
        let date = now()
        if !isForeground {
            wanted = false
        } else if rendersSingle {
            wanted = singleGame?.isLive(at: date) == true
        } else if rendersMultiview {
            wanted = multiviewGames.contains { $0.isLive(at: date) }
        } else {
            wanted = false
        }
        apply(wanted)
    }

    func update(_ context: PlaybackScoreContext) {
        update(
            singleGame: context.singleGame, multiviewGames: context.multiviewGames,
            rendersSingle: context.rendersSingle, rendersMultiview: context.rendersMultiview,
            isForeground: context.isForeground)
    }

    /// Drops this helper's lease. Idempotent; a later `update` may lease again.
    func release() { apply(false) }

    private func apply(_ wanted: Bool) {
        guard wanted != isLeased else { return }
        isLeased = wanted
        setVisibility(wanted, owner)
    }
}
