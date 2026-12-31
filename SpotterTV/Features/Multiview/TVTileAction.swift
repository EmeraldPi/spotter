import Foundation
import Playback

/// The round buttons of a TV Multiview tile. Pin and Unmute dim on the tile they already apply to but stay focusable: a
/// button that became disabled by its own click would throw focus somewhere else on the screen.
enum TVTileAction: Hashable, Sendable {
    case pin, unmute, retry, tryNext, replace, close

    var title: String {
        switch self {
        case .pin: "Pin"
        case .unmute: "Unmute"
        case .retry: "Retry"
        case .tryNext: "Next"
        case .replace: "Replace"
        case .close: "Close"
        }
    }

    func systemImage(isPinned: Bool) -> String {
        switch self {
        case .pin: isPinned ? "pin.fill" : "pin"
        case .unmute: "speaker.wave.2"
        case .retry: "arrow.clockwise"
        case .tryNext: "forward.end"
        case .replace: "shuffle"
        case .close: "xmark"
        }
    }

    /// A failed tile swaps Pin and Unmute, which it can't use, for the ways to recover. Replace and Close are always there.
    static func actions(
        status: PlaybackStatus, canStartCurrentCandidate: Bool, hasNextStream: Bool, layout: MultiviewLayout
    ) -> [TVTileAction] {
        guard status == .failed else {
            return layout == .grid ? [.unmute, .replace, .close] : [.pin, .unmute, .replace, .close]
        }
        return (canStartCurrentCandidate ? [.retry] : []) + (hasNextStream ? [.tryNext] : []) + [.replace, .close]
    }

    func isDimmed(isAudible: Bool, isPinned: Bool, isPlayable: Bool) -> Bool {
        switch self {
        case .pin: isPinned
        case .unmute: isAudible || !isPlayable
        case .retry, .tryNext, .replace, .close: false
        }
    }

    @MainActor func perform(tileID: UUID, coordinator: PlaybackCoordinator) async {
        switch self {
        case .pin: await coordinator.pin(tileID: tileID)
        case .unmute: await coordinator.selectAudio(tileID: tileID)
        case .retry: await coordinator.retry(tileID: tileID)
        case .tryNext: await coordinator.tryNext(tileID: tileID)
        case .replace: coordinator.requestSwap(tileID: tileID)
        case .close: coordinator.removeTile(tileID: tileID)
        }
    }
}
