import Observation

/// Visibility that shows on interaction and hides itself after a quiet window. One cancellable task owns the
/// pending hide; every interaction cancels it and starts a fresh window. Time is injected (`PlaybackTiming`).
@MainActor
@Observable
public final class AutoHidingVisibility {
    public let delay: Duration
    public private(set) var isVisible: Bool = false

    @ObservationIgnored private let timing: PlaybackTiming
    @ObservationIgnored private var hideTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    public init(delay: Duration = .seconds(4), timing: PlaybackTiming = .live) {
        self.delay = delay
        self.timing = timing
    }

    /// Shows the content and restarts the quiet window, `duration` long for this one interaction (`delay` when nil).
    public func interact(for duration: Duration? = nil) {
        if !isVisible { isVisible = true }
        hideTask?.cancel()
        generation += 1
        let token = generation
        let sleep = timing.sleep
        let delay = duration ?? delay
        hideTask = Task { [weak self] in
            do { try await sleep(delay) } catch { return }
            guard !Task.isCancelled else { return }
            self?.hide(token: token)
        }
    }

    /// Hides immediately and cancels the pending timer.
    public func hideNow() {
        hideTask?.cancel()
        hideTask = nil
        generation += 1
        if isVisible { isVisible = false }
    }

    /// Hides when visible, otherwise shows (and starts the quiet window).
    public func toggle() {
        if isVisible { hideNow() } else { interact() }
    }

    /// Reveal-first gating: counts as an interaction either way, but runs `action` only when the content was
    /// already visible, so the tap that reveals hidden controls never triggers one. Returns whether it ran.
    @discardableResult
    public func revealOrPerform(_ action: () -> Void) -> Bool {
        revealOrPerform(performsWhileHidden: false, action)
    }

    /// As `revealOrPerform(_:)`, but with `performsWhileHidden` the action runs on the first activation too (VoiceOver
    /// keeps the controls on screen, so there is nothing to reveal first).
    @discardableResult
    public func revealOrPerform(performsWhileHidden: Bool, _ action: () -> Void) -> Bool {
        let wasVisible = isVisible
        interact()
        guard wasVisible || performsWhileHidden else { return false }
        action()
        return true
    }

    /// Cancels any pending hide (view disappeared); visibility is left as is.
    public func cancel() {
        hideTask?.cancel()
        hideTask = nil
        generation += 1
    }

    private func hide(token: Int) {
        guard token == generation else { return }
        hideTask = nil
        if isVisible { isVisible = false }
    }
}
