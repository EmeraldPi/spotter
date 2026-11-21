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

    /// Shows the content and restarts the quiet window.
    public func interact() {
        if !isVisible { isVisible = true }
        hideTask?.cancel()
        generation += 1
        let token = generation
        let sleep = timing.sleep
        let delay = delay
        hideTask = Task { [weak self] in
            do { try await sleep(delay) } catch { return }
            guard !Task.isCancelled else { return }
            self?.hide(token: token)
        }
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
