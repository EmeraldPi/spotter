/// Decides when Settings goes back to its main list: after two minutes or more away from it (another tab, or the app in the
/// background). Shorter trips keep the open screen. Time spent on a Settings screen never counts. Nothing runs while away:
/// the elapsed time is checked on return.
struct TVSettingsReturnPolicy {
    static let limit = Duration.seconds(120)

    /// Bumped on each reset; `TVSettingsView` pops to its list when it changes.
    private(set) var resetCount = 0
    private var leftAt: ContinuousClock.Instant?

    /// Reports whether Settings is open in the foreground. `ContinuousClock` keeps counting while the device sleeps.
    mutating func settingsOpenChanged(_ isOpen: Bool, now: ContinuousClock.Instant = .now) {
        guard isOpen else {
            if leftAt == nil { leftAt = now }
            return
        }
        if let leftAt, leftAt.duration(to: now) >= Self.limit { resetCount += 1 }
        leftAt = nil
    }
}
