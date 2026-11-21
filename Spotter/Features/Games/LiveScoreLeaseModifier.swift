import SwiftUI

/// Thin adapter from a screen's lifecycle (appear/disappear, scene phase, live state) to `ScreenLiveLease`.
struct LiveScoreLeaseModifier: ViewModifier {
    let hasLive: Bool
    @Environment(ScheduleStore.self) private var scheduleStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var lease: ScreenLiveLease?
    @State private var owner = UUID()
    @State private var isPresented = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                isPresented = true
                apply()
            }
            .onDisappear {
                isPresented = false
                apply()
            }
            .onChange(of: hasLive) { apply() }
            .onChange(of: scenePhase) { apply() }
    }

    private func apply() {
        let lease = lease ?? ScreenLiveLease(owner: owner) { [scheduleStore] visible, owner in
            scheduleStore.setLiveContentVisible(visible, owner: owner)
        }
        self.lease = lease
        lease.update(hasLive: hasLive, isPresented: isPresented, isForeground: scenePhase != .background)
    }
}

extension View {
    /// Holds this screen's own live-score polling lease while it is visible, live and in the foreground.
    func liveScoreLease(hasLive: Bool) -> some View { modifier(LiveScoreLeaseModifier(hasLive: hasLive)) }
}
