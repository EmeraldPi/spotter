import Foundation

/// One screen's live-poll lease: held only while the screen is presented, needs live-score polling (live, or about to start) and the scene is not
/// backgrounded (`.inactive` alone keeps it). Pure policy so it is testable without SwiftUI; deduplicated and
/// idempotent, and it only ever touches its own owner's demand.
@MainActor
final class ScreenLiveLease {
    private let owner: UUID
    private let setVisibility: @MainActor (Bool, UUID) -> Void
    private var isLeased = false

    init(owner: UUID, setVisibility: @escaping @MainActor (Bool, UUID) -> Void) {
        self.owner = owner
        self.setVisibility = setVisibility
    }

    func update(needsPolling: Bool, isPresented: Bool, isForeground: Bool) {
        let wanted = needsPolling && isPresented && isForeground
        guard wanted != isLeased else { return }
        isLeased = wanted
        setVisibility(wanted, owner)
    }
}
